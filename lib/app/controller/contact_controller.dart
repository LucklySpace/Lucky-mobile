import 'package:flutter_im/app/core/base/base_controller.dart';
import 'package:flutter_im/app/core/auth/session_user_mixin.dart';
import 'package:flutter_im/utils/performance.dart';
import 'package:get/get.dart';

import '../database/app_database.dart';
import '../models/friend.dart';
import '../models/friend_request.dart';
import '../models/group.dart';

/// 联系人管理控制器
///
/// 功能：
/// - 好友列表管理（增删改查）
/// - 好友请求处理（发送、接受、拒绝）
/// - 好友搜索
/// - 本地数据同步
class ContactController extends BaseController with SessionUserMixin {
  // ==================== 依赖注入 ====================

  final _db = Get.find<AppDatabase>();

  AuthEventSubscription? _authSubscription;

  // 响应式状态
  final RxList<Friend> contactsList = <Friend>[].obs; // 好友列表
  final RxList<Group> groupsList = <Group>[].obs; // 群列表
  final RxList<FriendRequest> friendRequests = <FriendRequest>[].obs; // 好友请求列表
  final RxList<Friend> searchResults = <Friend>[].obs; // 搜索结果
  final RxInt newFriendRequestCount = 0.obs; // 未处理好友请求计数
  final RxBool isLoadingRequests = false.obs; // 加载好友请求状态
  final RxBool isSearching = false.obs; // 搜索状态

  @override
  void onReady() {
    super.onReady();
    _authSubscription = bindAuthEvents(onSessionCleared: resetOnLogout);
  }

  @override
  void onClose() {
    _authSubscription?.cancel();
    super.onClose();
  }

  /// 登出时清空内存状态，避免切换账号后展示旧数据
  void resetOnLogout() {
    contactsList.clear();
    groupsList.clear();
    friendRequests.clear();
    searchResults.clear();
    newFriendRequestCount.value = 0;
  }

  /// 获取群列表
  Future<void> fetchGroups() async {
    if (!ensureLoggedIn(showMessage: false)) return;

    final parsedId = int.tryParse(userId.value);
    if (parsedId == null) {
      showError('用户ID未初始化');
      return;
    }
    final response = await apiService.getGroupList({'userId': parsedId});
    handleApiResponse(response, onSuccess: (data) {
      groupsList.value = data;
      Get.log('✅ 群列表已更新: ${data.length} 个');
    }, silent: true);
  }

  /// 获取好友列表（增量同步 + 本地刷新）
  Future<void> fetchContacts() async {
    try {
      isLoading.value = true;
      if (!ensureLoggedIn(showMessage: false)) return;

      Get.log('📥 开始获取好友列表');

      // 查询本地最大的sequence（用于增量同步）
      final localMaxSequence = await _db.friendDao.getMaxSequence(userId.value);

      // 从服务器获取好友列表
      final response = await apiService.getFriendList({
        'sequence': localMaxSequence ?? 0,
        'userId': userId.value,
      });

      handleApiResponse(response, onSuccess: (data) async {
        if (data.isEmpty) {
          Get.log('✅ 好友列表为空或已是最新');
          return;
        }

        Get.log('📥 收到 ${data.length} 个好友更新');

        // 批量保存到本地数据库
        await Performance.batchExecute(
          data,
          (friend) async => await _db.friendDao.insertOrUpdate(friend),
          batchSize: 20,
        );

        Get.log('✅ 好友列表更新完成');
      });
    } finally {
      isLoading.value = false;
      // 刷新好友列表
      await _loadContactsFromDb();
    }
  }

  /// 从数据库加载好友列表
  Future<void> _loadContactsFromDb() async {
    if (!ensureLoggedIn(showMessage: false)) return;

    // 从数据库加载好友列表
    final friends = await _db.friendDao.list(userId.value);
    if (friends != null) {
      // 过滤掉已拉黑的好友
      contactsList.value = friends.where((friend) => friend.isNormal).toList();
      Get.log('📚 从数据库加载了 ${contactsList.length} 个好友');
    }
  }

  /// 获取好友信息
  Future<Friend> getFriend(String targetId, String friendId) async {
    Friend? result;

    if (targetId.isNotEmpty) {
      final response = await apiService
          .getFriendInfo({'fromId': targetId, 'toId': friendId});
      handleApiResponse(response, onSuccess: (data) {
        result = data;
      });
    }

    return result ?? Friend(userId: targetId, friendId: friendId, name: '');
  }

  /// 删除好友
  Future<bool> deleteFriend(String friendId) async {
    if (!ensureLoggedIn() || friendId.isEmpty) return false;

    final response = await apiService.deleteContact({
      'fromId': userId.value,
      'toId': friendId,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      await _removeFriendLocally(friendId);
      showSuccess('已删除好友');
    });
    return success;
  }

  /// 本地移除好友并刷新列表
  Future<void> _removeFriendLocally(String friendId) async {
    if (userId.value.isEmpty) return;
    await _db.friendDao.deleteFriend(userId.value, friendId);
    contactsList.removeWhere((friend) => friend.friendId == friendId);
    contactsList.refresh();
  }

  /// 更新本地好友请求状态
  void _patchRequestStatus(String requestId, int approveStatus) {
    final index = friendRequests.indexWhere((item) => item.id == requestId);
    if (index == -1) return;

    final current = friendRequests[index];
    friendRequests[index] = FriendRequest(
      id: current.id,
      fromId: current.fromId,
      toId: current.toId,
      name: current.name,
      avatar: current.avatar,
      message: current.message,
      approveStatus: approveStatus,
      createTime: current.createTime,
      handleTime: DateTime.now().millisecondsSinceEpoch,
    );
    friendRequests.refresh();
    newFriendRequestCount.value =
        friendRequests.where((request) => request.approveStatus == 0).length;
  }

  /// 审批通过后同步新好友到本地
  Future<void> _syncApprovedFriend(String friendId, {String? remark}) async {
    if (!ensureLoggedIn() || friendId.isEmpty) return;

    final friend = await getFriend(userId.value, friendId);
    friend.flag = 1;

    if (remark != null && remark.isNotEmpty) {
      await updateFriendRemark(friendId, remark, silent: true);
      friend.remark = remark;
    }

    await _db.friendDao.insertOrUpdate(friend);
    await _loadContactsFromDb();
  }

  // --- 好友请求管理 ---

  /// 获取好友请求列表，并更新未处理请求计数
  Future<void> fetchFriendRequests() async {
    if (!ensureLoggedIn()) return;

    isLoadingRequests.value = true;
    final response =
        await apiService.getRequestFriendList({'userId': userId.value});
    handleApiResponse(response, onSuccess: (data) {
      friendRequests.value = data;
      newFriendRequestCount.value =
          data.where((request) => request.approveStatus == 0).length;
    }, silent: true);
    isLoadingRequests.value = false;
  }

  /// 发送好友请求
  Future<bool> sendFriendRequest(String targetUserId, String reason) async {
    if (!ensureLoggedIn() || targetUserId.isEmpty) return false;

    final response = await apiService.requestContact({
      'fromId': userId.value,
      'toId': targetUserId,
      'message': reason,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      showSuccess('好友请求已发送');
    });
    return success;
  }

  /// 审批联系人；[remark] 仅在同意时可选设置
  Future<bool> handleFriendApprove(
    String requestId,
    bool approve, {
    String? remark,
  }) async {
    if (!ensureLoggedIn() || requestId.isEmpty) return false;

    final response = await apiService.approveContact({
      'id': int.tryParse(requestId) ?? requestId,
      'approveStatus': approve ? 1 : 2,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      _patchRequestStatus(requestId, approve ? 1 : 2);

      if (approve) {
        final request =
            friendRequests.firstWhereOrNull((item) => item.id == requestId);
        if (request != null) {
          await _syncApprovedFriend(request.fromId, remark: remark);
        } else {
          await fetchContacts();
        }
      }

      showSuccess(approve ? '已接受好友请求' : '已拒绝好友请求');
      await fetchFriendRequests();
    });
    return success;
  }

  /// 更新好友备注（同步服务端 Redis 别名存储）
  Future<bool> updateFriendRemark(
    String friendId,
    String remark, {
    bool silent = false,
    bool refresh = true,
  }) async {
    if (!ensureLoggedIn()) return false;
    final response = await apiService.updateFriendRemark({
      'fromId': int.tryParse(userId.value) ?? userId.value,
      'toId': int.tryParse(friendId) ?? friendId,
      'remark': remark.trim(),
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      if (refresh) {
        await fetchContacts();
      }
      if (!silent) {
        showSuccess('备注已更新');
      }
    }, silent: silent);
    return success;
  }

  // --- 黑名单（单向：拉黑对方无感知） ---

  /// 拉黑。成功后对方会从联系人列表消失（服务端 contacts 已过滤），故刷新一次。
  Future<bool> blockFriend(String friendId, {String? reason}) async {
    if (!ensureLoggedIn()) return false;
    final response = await apiService.blockFriend({
      'fromId': int.tryParse(userId.value) ?? userId.value,
      'toId': int.tryParse(friendId) ?? friendId,
      if (reason != null && reason.isNotEmpty) 'reason': reason,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      await fetchContacts();
      showSuccess('friend.blocked'.tr);
    });
    return success;
  }

  /// 解除拉黑。成功后对方恢复出现在通讯录。
  Future<bool> unblockFriend(String friendId) async {
    if (!ensureLoggedIn()) return false;
    final response = await apiService.unblockFriend({
      'fromId': int.tryParse(userId.value) ?? userId.value,
      'toId': int.tryParse(friendId) ?? friendId,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) async {
      success = true;
      await fetchContacts();
      showSuccess('friend.unblocked'.tr);
    });
    return success;
  }

  /// 拉取黑名单列表。失败返回空列表，由页面展示空态。
  Future<List<Friend>> fetchBlacklist() async {
    if (!ensureLoggedIn()) return [];
    final response = await apiService.getBlacklist({
      'userId': int.tryParse(userId.value) ?? userId.value,
    });

    List<Friend> result = [];
    handleApiResponse(response, onSuccess: (data) async {
      result = data;
    });
    return result;
  }

  // --- 搜索功能 ---

  /// 搜索用户
  Future<void> searchUser(String keyword) async {
    isSearching.value = true;
    searchResults.clear();
    final response =
        await apiService.searchFriendInfoList({'keyword': keyword});
    handleApiResponse(response, onSuccess: (data) {
      searchResults.value = data;
      if (data.isEmpty) {
        showInfo('搜索用户不存在');
      }
    });
    isSearching.value = false;
  }

  /// 更新好友请求计数
  void updateNewFriendRequestCount(int count) {
    newFriendRequestCount.value = count;
  }
}
