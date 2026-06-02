import 'dart:io';

import 'package:dio/dio.dart' as dio;
import 'package:get/get.dart';

import '../../../constants/group_mute_status.dart';
import '../../../exceptions/app_exception.dart';
import '../../models/group.dart';
import '../../models/group_invite_request.dart';
import '../../../routes/app_routes.dart';
import '../../models/group_member.dart';
import 'chat_base_controller.dart';

/// 聊天群组控制器
///
/// 职责：
/// - 管理群组成员列表
/// - 加载和缓存群组信息
/// - 提供群成员查询接口
///
/// 设计原则：
/// - 单一职责：只负责群组相关功能
/// - 缓存优化：避免重复请求群成员信息
/// - 懒加载：按需加载群成员
class ChatGroupController extends ChatBaseController {
  /// GetBuilder 刷新 id：消息页群成员昵称/头像（避免 RxMap 触发后台 Obx）
  static const String groupMembersUiId = 'group_members_ui';

  // ==================== 响应式状态 ====================

  /// 群成员列表
  /// Map结构：groupId -> Map(userId -> GroupMember)
  final RxMap<String, Map<String, GroupMember>> groupMembers =
      <String, Map<String, GroupMember>>{}.obs;

  /// 群详情缓存
  final RxMap<String, Group> groupInfoCache = <String, Group>{}.obs;

  /// 待审批入群/邀请申请（groupId -> 列表）
  final RxMap<String, List<GroupInviteRequest>> pendingInviteRequests =
      <String, List<GroupInviteRequest>>{}.obs;

  /// 加载状态
  final RxBool isLoadingMembers = false.obs;
  final RxBool isLoadingInfo = false.obs;

  /// 进行中的群成员请求（按 groupId 去重，避免并发重复加载）
  final Map<String, Future<void>> _memberLoadFutures = {};

  /// 仅消息页可见时刷新 Rx，避免群设置等页面改成员时触发后台 Obx 崩溃
  bool _shouldRefreshGroupMembersRx() =>
      Get.currentRoute.contains(Routes.MESSAGE);

  void _commitGroupMembersBucket(
    String groupId,
    Map<String, GroupMember> bucket,
  ) {
    groupMembers[groupId] = bucket;
    refreshMessageMemberUiIfNeeded();
  }

  /// 仅在消息页可见时通知 UI 重建（不触发 RxMap.refresh，避免群设置页改资料时崩溃）
  void refreshMessageMemberUiIfNeeded() {
    if (_shouldRefreshGroupMembersRx()) {
      update([groupMembersUiId]);
    }
  }

  // ==================== 公共方法 ====================

  /// 获取群成员列表
  ///
  /// 参数：
  /// - [groupId] 群组ID
  /// - [forceRefresh] 是否强制刷新（默认false，使用缓存）
  Future<Map<String, GroupMember>?> getGroupMembers(
    String groupId, {
    bool forceRefresh = false,
  }) async {
    // 如果有缓存且不强制刷新，直接返回缓存
    if (!forceRefresh && groupMembers.containsKey(groupId)) {
      return groupMembers[groupId];
    }

    await _ensureMembersLoaded(groupId, forceRefresh: forceRefresh);
    return groupMembers[groupId];
  }

  /// 获取单个群成员信息
  ///
  /// 参数：
  /// - [groupId] 群组ID
  /// - [userId] 用户ID
  GroupMember? getGroupMember(String groupId, String userId) {
    return GroupMember.findInMap(groupMembers[groupId], userId);
  }

  /// 群消息发送者展示（昵称优先群内备注，头像为完整 URL）
  GroupSenderDisplay resolveSenderDisplay(String groupId, String senderId) {
    return GroupMember.resolveSenderDisplay(
      groupMembers[groupId],
      senderId,
    );
  }

  Future<void> _ensureMembersLoaded(
    String groupId, {
    bool forceRefresh = false,
  }) async {
    if (groupId.isEmpty) return;
    if (!forceRefresh && groupMembers.containsKey(groupId)) return;

    final inFlight = _memberLoadFutures[groupId];
    if (inFlight != null) {
      await inFlight;
      return;
    }

    final task = fetchGroupMembers(groupId);
    _memberLoadFutures[groupId] = task;
    try {
      await task;
    } finally {
      _memberLoadFutures.remove(groupId);
    }
  }

  /// 加载群成员列表
  ///
  /// 参数：
  /// - [groupId] 群组ID
  Future<void> fetchGroupMembers(String groupId) async {
    if (groupId.isEmpty) return;

    isLoadingMembers.value = true;
    try {
      final response = await apiService.getGroupMembers({
        'groupId': groupId,
        'userId': userId.value,
      });

      handleApiResponse(
        response,
        onSuccess: (data) {
          _commitGroupMembersBucket(groupId, data);
          Get.log('✅ 已加载群组 $groupId 的 ${data.length} 个成员');
        },
      );
    } finally {
      isLoadingMembers.value = false;
    }
  }

  /// 更新群成员信息
  ///
  /// 参数：
  /// - [groupId] 群组ID
  /// - [member] 群成员信息
  void updateGroupMember(String groupId, GroupMember member) {
    final current = groupMembers[groupId];
    if (current == null) return;
    final bucket = Map<String, GroupMember>.from(current);
    bucket[member.memberId] = member;
    _commitGroupMembersBucket(groupId, bucket);
  }

  void removeGroupMember(String groupId, String userId) {
    final current = groupMembers[groupId];
    if (current == null) return;
    final bucket = Map<String, GroupMember>.from(current);
    bucket.remove(userId);
    _commitGroupMembersBucket(groupId, bucket);
  }

  /// 批量更新群成员
  ///
  /// 参数：
  /// - [groupId] 群组ID
  /// - [members] 群成员列表
  void updateGroupMembers(String groupId, List<GroupMember> members) {
    final memberMap = <String, GroupMember>{};
    for (final member in members) {
      memberMap[member.memberId] = member;
    }
    _commitGroupMembersBucket(groupId, memberMap);
  }

  /// 创建群聊（邀请好友建群）
  Future<bool> createGroup(String groupName, List<String> memberIds) async {
    if (memberIds.isEmpty) {
      showError(BusinessException('请至少选择一位好友'));
      return false;
    }
    if (groupName.trim().isEmpty) {
      showError(BusinessException('请输入群名称'));
      return false;
    }

    final response = await apiService.createGroup({
      'userId': userId.value,
      'memberIds': memberIds,
      'groupName': groupName.trim(),
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      showSuccess('群聊创建成功');
    });
    return success;
  }

  /// 清除群成员缓存
  ///
  /// 参数：
  /// - [groupId] 群组ID，如果为null则清除所有缓存
  void clearGroupMembersCache([String? groupId]) {
    if (groupId != null) {
      groupMembers.remove(groupId);
    } else {
      groupMembers.clear();
    }
  }

  /// 检查用户是否在群组中
  ///
  /// 参数：
  /// - [groupId] 群组ID
  /// - [userId] 用户ID
  bool isMemberInGroup(String groupId, String userId) {
    return getGroupMember(groupId, userId) != null;
  }

  /// 获取群组成员数量
  ///
  /// 参数：
  /// - [groupId] 群组ID
  int getGroupMemberCount(String groupId) {
    return groupMembers[groupId]?.length ?? 0;
  }

  Group? getGroupInfo(String groupId) => groupInfoCache[groupId];

  GroupMember? getCurrentMember(String groupId) =>
      groupMembers[groupId]?[userId.value];

  bool isOwner(String groupId) => getCurrentMember(groupId)?.isOwner ?? false;

  bool isAdmin(String groupId) => getCurrentMember(groupId)?.isAdmin ?? false;

  bool hasAdminPermission(String groupId) =>
      isOwner(groupId) || isAdmin(groupId);

  List<GroupMember> getSortedMembers(String groupId) {
    final members = groupMembers[groupId]?.values.toList() ?? [];
    int rank(int? role) {
      if (role == GroupMemberRole.owner.code) return 0;
      if (role == GroupMemberRole.admin.code) return 1;
      return 2;
    }

    members.sort((a, b) {
      final roleCompare = rank(a.role).compareTo(rank(b.role));
      if (roleCompare != 0) return roleCompare;
      return a.displayName.compareTo(b.displayName);
    });
    return members;
  }

  Future<Group?> fetchGroupInfo(String groupId, {bool forceRefresh = false}) async {
    if (!forceRefresh && groupInfoCache.containsKey(groupId)) {
      return groupInfoCache[groupId];
    }

    isLoadingInfo.value = true;
    Group? result;
    final response = await apiService.getGroupInfo({
      'groupId': groupId,
      'userId': userId.value,
    });
    handleApiResponse(response, onSuccess: (data) {
      groupInfoCache[groupId] = data;
      result = data;
    });
    isLoadingInfo.value = false;
    return result;
  }

  Future<bool> inviteMembers(String groupId, List<String> memberIds) async {
    if (memberIds.isEmpty) return false;

    final response = await apiService.inviteGroupMembers({
      'groupId': groupId,
      'userId': userId.value,
      'memberIds': memberIds,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      showSuccess('邀请已发送');
    });
    return success;
  }

  Future<bool> updateGroupName(String groupId, String groupName) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限修改群名称'));
      return false;
    }

    final response = await apiService.updateGroupInfo({
      'groupId': groupId,
      'userId': userId.value,
      'groupName': groupName.trim(),
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final cached = groupInfoCache[groupId];
      if (cached != null) {
        groupInfoCache[groupId] = Group(
          groupId: cached.groupId,
          groupName: groupName.trim(),
          groupAvatar: cached.groupAvatar,
          ownerId: cached.ownerId,
          groupType: cached.groupType,
          memberCount: cached.memberCount,
          introduction: cached.introduction,
          announcement: cached.announcement,
          createTime: cached.createTime,
          joinType: cached.joinType,
          muteAll: cached.muteAll,
          status: cached.status,
        );
        groupInfoCache.refresh();
      }
    });
    return success;
  }

  Future<bool> setAnnouncement(String groupId, String content) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限设置群公告'));
      return false;
    }

    final response = await apiService.setGroupAnnouncement({
      'groupId': groupId,
      'userId': userId.value,
      'notification': content.trim(),
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final cached = groupInfoCache[groupId];
      if (cached != null) {
        groupInfoCache[groupId] = Group(
          groupId: cached.groupId,
          groupName: cached.groupName,
          groupAvatar: cached.groupAvatar,
          ownerId: cached.ownerId,
          groupType: cached.groupType,
          memberCount: cached.memberCount,
          introduction: cached.introduction,
          announcement: content.trim(),
          createTime: cached.createTime,
          joinType: cached.joinType,
          muteAll: cached.muteAll,
          status: cached.status,
        );
        groupInfoCache.refresh();
      }
    });
    return success;
  }

  Future<bool> setMuteAll(String groupId, bool enabled) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限设置全员禁言'));
      return false;
    }

    final muteAll =
        enabled ? GroupMuteStatus.muted : GroupMuteStatus.normal;
    final response = await apiService.muteGroupAll({
      'groupId': groupId,
      'userId': userId.value,
      'muteAll': muteAll,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final cached = groupInfoCache[groupId];
      if (cached != null) {
        groupInfoCache[groupId] = Group(
          groupId: cached.groupId,
          groupName: cached.groupName,
          groupAvatar: cached.groupAvatar,
          ownerId: cached.ownerId,
          groupType: cached.groupType,
          memberCount: cached.memberCount,
          introduction: cached.introduction,
          announcement: cached.announcement,
          createTime: cached.createTime,
          joinType: cached.joinType,
          muteAll: muteAll,
          status: cached.status,
        );
        groupInfoCache.refresh();
      }
    });
    return success;
  }

  Future<bool> kickMember(String groupId, String targetUserId) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限踢出成员'));
      return false;
    }

    final response = await apiService.kickGroupMember({
      'groupId': groupId,
      'userId': userId.value,
      'targetUserId': targetUserId,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      removeGroupMember(groupId, targetUserId);
    });
    return success;
  }

  Future<bool> setAdmin(
    String groupId,
    String targetUserId, {
    required bool asAdmin,
  }) async {
    if (!isOwner(groupId)) {
      showError(BusinessException('只有群主才能设置管理员'));
      return false;
    }

    final response = await apiService.setGroupAdmin({
      'groupId': groupId,
      'userId': userId.value,
      'targetUserId': targetUserId,
      'role': asAdmin
          ? GroupMemberRole.admin.code
          : GroupMemberRole.member.code,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final existing = getGroupMember(groupId, targetUserId);
      if (existing != null) {
        updateGroupMember(
          groupId,
          existing.copyWith(
            role: asAdmin
                ? GroupMemberRole.admin.code
                : GroupMemberRole.member.code,
          ),
        );
      }
    });
    return success;
  }

  Future<bool> transferOwner(String groupId, String targetUserId) async {
    if (!isOwner(groupId)) {
      showError(BusinessException('只有群主才能转让群主'));
      return false;
    }

    final response = await apiService.transferGroupOwner({
      'groupId': groupId,
      'userId': userId.value,
      'targetUserId': targetUserId,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final me = getCurrentMember(groupId);
      final target = getGroupMember(groupId, targetUserId);
      if (me != null) {
        updateGroupMember(
          groupId,
          me.copyWith(role: GroupMemberRole.member.code),
        );
      }
      if (target != null) {
        updateGroupMember(
          groupId,
          target.copyWith(role: GroupMemberRole.owner.code),
        );
      }
    });
    return success;
  }

  Future<bool> muteMember(String groupId, String targetUserId, bool mute) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限禁言成员'));
      return false;
    }

    final response = await apiService.muteGroupMember({
      'groupId': groupId,
      'userId': userId.value,
      'targetUserId': targetUserId,
      'mute': mute ? GroupMuteStatus.muted : GroupMuteStatus.normal,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final existing = getGroupMember(groupId, targetUserId);
      if (existing != null) {
        updateGroupMember(
          groupId,
          existing.copyWith(
            mute: mute ? GroupMuteStatus.muted : GroupMuteStatus.normal,
          ),
        );
      }
    });
    return success;
  }

  Future<bool> quitGroup(String groupId) async {
    final response = await apiService.quitGroup({
      'groupId': groupId,
      'userId': userId.value,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      clearGroupMembersCache(groupId);
      groupInfoCache.remove(groupId);
    });
    return success;
  }

  Future<bool> dismissGroup(String groupId) async {
    if (!isOwner(groupId)) {
      showError(BusinessException('只有群主才能解散群聊'));
      return false;
    }

    final response = await apiService.dismissGroup({
      'groupId': groupId,
      'userId': userId.value,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      clearGroupMembersCache(groupId);
      groupInfoCache.remove(groupId);
    });
    return success;
  }

  Future<bool> updateMyAlias(String groupId, String alias) async {
    final response = await apiService.updateGroupMember({
      'groupId': groupId,
      'userId': userId.value,
      'alias': alias.trim(),
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      final me = getCurrentMember(groupId);
      if (me != null) {
        updateGroupMember(groupId, me.copyWith(alias: alias.trim()));
      }
    });
    return success;
  }

  Future<bool> setJoinMode(String groupId, int joinMode) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限修改加入方式'));
      return false;
    }

    final response = await apiService.setGroupJoinMode({
      'groupId': groupId,
      'userId': userId.value,
      'applyJoinType': joinMode,
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      _patchGroupInfo(groupId, (g) => g.copyWith(joinType: joinMode));
    });
    return success;
  }

  Future<bool> updateGroupIntroduction(String groupId, String introduction) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限修改群简介'));
      return false;
    }

    final response = await apiService.updateGroupInfo({
      'groupId': groupId,
      'userId': userId.value,
      'introduction': introduction.trim(),
    });

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      _patchGroupInfo(
        groupId,
        (g) => g.copyWith(introduction: introduction.trim()),
      );
    });
    return success;
  }

  Future<bool> updateGroupAvatar(String groupId, File file) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('没有权限修改群头像'));
      return false;
    }

    try {
      final identifier = file.path.hashCode.abs().toString();
      final formData = dio.FormData.fromMap({
        'file': await dio.MultipartFile.fromFile(
          file.path,
          filename: file.path.split('/').last,
        ),
      });
      final uploadRes = await apiService.uploadImage(identifier, formData);
      if (!uploadRes.isSuccess || uploadRes.data == null) {
        throw BusinessException(uploadRes.message);
      }

      final data = uploadRes.data!;
      final avatar = (data['url'] ?? data['path'] ?? '').toString();
      if (avatar.isEmpty) {
        throw BusinessException('头像上传失败');
      }

      final response = await apiService.updateGroupInfo({
        'groupId': groupId,
        'userId': userId.value,
        'avatar': avatar,
      });

      var success = false;
      handleApiResponse(response, onSuccess: (_) {
        success = true;
        _patchGroupInfo(groupId, (g) => g.copyWith(groupAvatar: avatar));
      });
      return success;
    } catch (e) {
      showError(e);
      return false;
    }
  }

  Future<bool> approveGroupInvite({
    required String requestId,
    required String groupId,
    required String inviterId,
    required bool accept,
  }) async {
    if (requestId.isEmpty || groupId.isEmpty) {
      showError(BusinessException('邀请信息不完整'));
      return false;
    }

    final payload = <String, dynamic>{
      'requestId': requestId,
      'groupId': groupId,
      'userId': userId.value,
      'approveStatus': accept ? 1 : 2,
    };
    if (inviterId.isNotEmpty) {
      payload['inviterId'] = inviterId;
    }

    final response = await apiService.approveGroup(payload);

    var success = false;
    handleApiResponse(response, onSuccess: (_) {
      success = true;
      if (accept && inviterId.isNotEmpty) {
        showSuccess('已加入群聊');
      }
      _removePendingInvite(groupId, requestId);
    });
    return success;
  }

  /// 查询待审批的入群/邀请申请（群主/管理员）
  Future<List<GroupInviteRequest>> fetchPendingInviteRequests(
    String groupId, {
    bool forceRefresh = false,
  }) async {
    if (!hasAdminPermission(groupId)) {
      pendingInviteRequests[groupId] = [];
      return const [];
    }

    if (!forceRefresh && pendingInviteRequests.containsKey(groupId)) {
      return pendingInviteRequests[groupId] ?? const [];
    }

    final response = await apiService.getGroupInviteList({
      'groupId': groupId,
      'userId': userId.value,
      'status': 0,
    });

    var items = <GroupInviteRequest>[];
    handleApiResponse(response, onSuccess: (data) {
      items = data;
      pendingInviteRequests[groupId] = items;
      pendingInviteRequests.refresh();
    });
    return items;
  }

  /// 管理员审批入群申请
  Future<bool> approveInviteAsAdmin({
    required String requestId,
    required String groupId,
    required bool accept,
  }) async {
    if (!hasAdminPermission(groupId)) {
      showError(BusinessException('无权限执行此操作'));
      return false;
    }

    final ok = await approveGroupInvite(
      requestId: requestId,
      groupId: groupId,
      inviterId: '',
      accept: accept,
    );
    if (ok) {
      await fetchGroupMembers(groupId);
      showSuccess(accept ? '已同意入群' : '已拒绝入群');
    }
    return ok;
  }

  void _removePendingInvite(String groupId, String requestId) {
    final list = pendingInviteRequests[groupId];
    if (list == null) return;
    pendingInviteRequests[groupId] =
        list.where((e) => e.requestId != requestId).toList();
    pendingInviteRequests.refresh();
  }

  void _patchGroupInfo(String groupId, Group Function(Group current) patch) {
    final cached = groupInfoCache[groupId];
    if (cached == null) return;
    groupInfoCache[groupId] = patch(cached);
    groupInfoCache.refresh();
  }
}
