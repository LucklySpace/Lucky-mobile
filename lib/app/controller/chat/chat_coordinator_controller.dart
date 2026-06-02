import 'dart:io';

import 'package:get/get.dart';

import '../../core/auth/session_user_mixin.dart';
import '../../../config/backend_reachability.dart';
import '../../../constants/app_message.dart';
import '../../../constants/group_operation_type.dart';
import '../../../routes/app_routes.dart';
import '../../models/chats.dart';
import '../../models/friend.dart';
import '../../models/group_member.dart';
import '../../models/message_receive.dart';
import '../../services/group_operation_handler.dart';
import '../../services/message_action_handler.dart';
import '../../services/message_normalizer.dart';
import '../../services/notification_service.dart';
import 'chat_base_controller.dart';
import 'chat_group_controller.dart';
import 'chat_message_controller.dart';
import 'chat_session_controller.dart';
import 'chat_video_controller.dart';

/// 聊天协调器控制器
///
/// 职责：
/// - 协调各个子控制器的工作
/// - 提供统一的对外接口（向后兼容）
/// - 处理子控制器之间的通信
/// - 管理控制器的生命周期
///
/// 设计原则：
/// - 单一职责：只负责协调，不包含业务逻辑
/// - 开闭原则：对扩展开放，对修改关闭
/// - 里氏替换：可以完全替代原有的ChatController
/// - 依赖倒置：依赖抽象而非具体实现
///
/// 架构优势：
/// - 避免循环依赖：子控制器之间通过协调器通信
/// - 易于测试：可以单独测试每个子控制器
/// - 易于维护：每个控制器职责清晰
/// - 易于扩展：新增功能只需添加新的子控制器
class ChatCoordinatorController extends ChatBaseController {
  // ==================== 子控制器 ====================

  /// 会话管理控制器
  late final ChatSessionController session;

  /// 消息管理控制器
  late final ChatMessageController message;

  /// 群组管理控制器
  late final ChatGroupController group;

  /// 视频通话控制器
  late final ChatVideoController video;

  // ==================== 向后兼容的属性 ====================

  /// 会话列表（代理到session）
  RxList<Chats> get chatList => session.chatList;

  /// 消息列表（代理到message）
  RxList<IMessage> get messageList => message.messageList;

  /// 群成员列表（代理到group）
  RxMap<String, Map<String, GroupMember>> get groupMembers =>
      group.groupMembers;

  /// 当前会话（代理到session）
  Rx<Chats?> get currentChat => session.currentChat;

  /// 加载更多状态（代理到message）
  RxBool get isLoadingMore => message.isLoadingMore;

  /// 是否还有更多消息（代理到message）
  RxBool get hasMoreMessages => message.hasMoreMessages;

  /// 分页大小（代理到message）
  int get pageSize => message.pageSize;

  DateTime? _lastSyncAt;
  bool _syncInFlight = false;

  AuthEventSubscription? _authSubscription;

  // ==================== 生命周期 ====================

  @override
  void onInit() {
    super.onInit();

    // 创建子控制器
    _initControllers();

    // 建立子控制器之间的连接
    _setupConnections();

    Get.log('✅ ChatCoordinator 初始化完成');
  }

  @override
  void onReady() {
    super.onReady();
    _authSubscription = bindAuthEvents(onSessionCleared: resetOnLogout);
  }

  @override
  void onClose() {
    _authSubscription?.cancel();
    Get.delete<ChatSessionController>(tag: 'chat_session');
    Get.delete<ChatMessageController>(tag: 'chat_message');
    Get.delete<ChatGroupController>(tag: 'chat_group');
    Get.delete<ChatVideoController>(tag: 'chat_video');
    super.onClose();
    Get.log('✅ ChatCoordinator 已清理');
  }

  // ==================== 初始化方法 ====================

  /// 初始化子控制器
  void _initControllers() {
    session = Get.put(ChatSessionController(), tag: 'chat_session');
    message = Get.put(ChatMessageController(), tag: 'chat_message');
    group = Get.put(ChatGroupController(), tag: 'chat_group');
    video = Get.put(ChatVideoController(), tag: 'chat_video');
  }

  /// 建立子控制器之间的连接
  ///
  /// 这里通过回调注入的方式，避免子控制器之间的直接依赖
  void _setupConnections() {
    // 当会话切换时，通知消息控制器加载消息
    session.onChatChanged = (Chats chat) async {
      // 群聊先拉成员，避免消息列表先渲染成「未知用户」
      if (chat.chatType == MessageType.groupMessage.code) {
        await group.getGroupMembers(chat.toId);
      }

      await message.loadMessages(chat);

      Get.find<LocalNotificationService>().cancelChatNotifications(chat.chatId);
    };

    message.onIngest = (IMessage raw, {Chats? chatHint, bool fromHistorySync = false}) =>
        ingestMessage(raw, chatHint: chatHint, fromHistorySync: fromHistorySync);

    // 当会话需要添加消息时，调用消息控制器
    session.onMessageReceived = (IMessage dto, Chats chat) async {
      await message.addMessageToList(dto, chat);

      final isMe = MessageNormalizer.isFromUser(dto, userId.value);
      final isCurrentChat = session.currentChat.value?.chatId == chat.chatId;

      if (!isMe && !isCurrentChat) {
        if (chat.isMute == 1) return;

        Get.find<LocalNotificationService>().showMessageNotification(
          chatId: chat.chatId,
          senderName: chat.name,
          content: MessageNormalizer.previewText(dto),
        );
      }
    };

    // 注入获取当前会话的回调
    message.getCurrentChat = () => session.currentChat.value;
  }

  // ==================== 会话管理（代理到session） ====================

  /// 加载会话列表
  Future<void> fetchChats() => session.fetchChats();

  /// 设置当前会话
  Future<void> setCurrentChat(Chats chat) => session.setCurrentChat(chat);

  /// 根据好友设置当前会话
  Future<bool> setCurrentChatByFriend(Friend friend) =>
      session.setCurrentChatByFriend(friend);

  /// 删除会话
  Future<void> removeChat(Chats chat) => session.removeChat(chat);

  /// 统一消息入口：WS / 发送回包 / 历史同步
  Future<void> ingestMessage(
    IMessage raw, {
    Chats? chatHint,
    bool fromHistorySync = false,
  }) async {
    var targetId = MessageNormalizer.resolveTargetId(raw, userId.value);

    // HTTP 发送回包或 WS 载荷缺 toId 时，用当前打开的会话补全路由
    if ((targetId == null ||
            targetId.isEmpty ||
            MessageNormalizer.isSameUser(targetId, userId.value)) &&
        chatHint != null &&
        chatHint.toId.isNotEmpty &&
        !MessageNormalizer.isSameUser(chatHint.toId, userId.value)) {
      targetId = chatHint.toId;
    }

    if (targetId == null ||
        targetId.isEmpty ||
        MessageNormalizer.isSameUser(targetId, userId.value)) {
      Get.log(
        '⚠️ 忽略无效路由(to self): messageId=${raw.messageId}, from=${raw.fromId}, to=${raw.toId}',
      );
      return;
    }

    final chat = chatHint ??
        await session.findChatByTargetId(targetId, raw.messageType);
    final normalized = chat != null
        ? MessageNormalizer.enrichWithChat(raw, chat, userId.value)
        : raw;
    final isMe = MessageNormalizer.isFromUser(normalized, userId.value);

    await session.handleCreateOrUpdateChat(
      normalized,
      targetId,
      isMe,
      fromHistorySync: fromHistorySync,
    );
  }

  // ==================== 消息管理（代理到message） ====================

  /// 加载消息列表
  Future<void> handleSetMessageList(Chats chat, {bool loadMore = false}) =>
      message.loadMessages(chat, loadMore: loadMore);

  /// 发送消息
  Future<void> sendMessage(String text) => message.sendTextMessage(text);

  /// 发送图片
  Future<void> sendImageMessage(File file) => message.sendImageMessage(file);

  /// 撤回消息
  Future<void> recallMessage(IMessage message) =>
      this.message.recallMessage(message);

  /// 更新会话设置
  Future<bool> updateChatSettings(
    Chats chat, {
    bool? isMute,
    bool? isTop,
  }) =>
      session.updateChatSettings(chat, isMute: isMute, isTop: isTop);

  /// 清空聊天记录
  Future<bool> clearChatHistory(Chats chat) async {
    final ok = await session.clearChatHistory(chat);
    if (ok) {
      message.resetOpenChatAfterClear(chat);
    }
    return ok;
  }

  /// 打开群聊
  Future<void> openGroupChat(String groupId, {String? name, String? avatar}) =>
      session.openGroupChat(groupId, name: name, avatar: avatar);

  /// 同步消息与会话（防抖 + 顺序：会话 → 消息）
  Future<void> fetchMessages() async {
    if (_syncInFlight) return;

    final now = DateTime.now();
    if (_lastSyncAt != null &&
        now.difference(_lastSyncAt!) < const Duration(seconds: 3)) {
      return;
    }

    _syncInFlight = true;
    try {
      final unreachable = await BackendReachability.unreachableMessage();
      if (unreachable != null) {
        Get.log('⚠️ 同步跳过: $unreachable');
        return;
      }
      await session.syncFromServer();
      await message.syncMessages();
      _lastSyncAt = DateTime.now();
    } finally {
      _syncInFlight = false;
    }
  }

  /// 预览图片
  void previewImage(String currentUrl) => message.previewImage(currentUrl);

  // ==================== 群组管理（代理到group） ====================

  /// 获取群成员列表
  Future<Map<String, GroupMember>?> getGroupMembers(
    String groupId, {
    bool forceRefresh = false,
  }) =>
      group.getGroupMembers(groupId, forceRefresh: forceRefresh);

  /// 获取单个群成员
  GroupMember? getGroupMember(String groupId, String userId) =>
      group.getGroupMember(groupId, userId);

  /// 群消息发送者展示（昵称 + 头像 URL）
  GroupSenderDisplay resolveGroupMessageSender({
    required String groupId,
    required String senderId,
  }) =>
      group.resolveSenderDisplay(groupId, senderId);

  /// 加载群成员
  Future<void> fetchGroupMembers(String groupId) =>
      group.fetchGroupMembers(groupId);

  /// 创建群聊
  Future<bool> createGroup(String groupName, List<String> memberIds) =>
      group.createGroup(groupName, memberIds);

  // ==================== 视频通话（代理到video） ====================

  /// 发起视频通话
  Future<bool> handleCallVideo(Friend friend) => video.initiateCall(friend);

  /// 处理视频通话消息
  Future<void> handleCallMessage(MessageVideoCallDto dto) =>
      video.handleCallMessage(dto);

  /// WS 1006：远程撤回
  Future<void> handleMessageOperation(dynamic data) async {
    final recalledId = MessageActionHandler.parseRecalledMessageId(data);
    if (recalledId == null || recalledId.isEmpty) return;

    await message.applyRemoteRecall(recalledId);
  }

  /// WS 1005：群组操作
  Future<void> handleGroupOperation(dynamic data) async {
    GroupOperationHandler.apply(data);

    if (data is! Map) return;
    final bodyRaw = data['messageBody'];
    if (bodyRaw is! Map) return;

    final body = GroupOperationMessageBody.fromJson(
      Map<String, dynamic>.from(bodyRaw),
    );
    final targetId = body.targetUserId ?? '';
    final groupId = body.groupId;

    if (body.operationType == GroupOperationType.kickFromGroup &&
        targetId == userId.value) {
      final chat = await session.findChatByTargetId(
        groupId,
        MessageType.groupMessage.code,
      );
      if (chat != null) {
        await session.removeChat(chat);
      }
    }

    if (body.operationType == GroupOperationType.removeGroup) {
      final chat = await session.findChatByTargetId(
        groupId,
        MessageType.groupMessage.code,
      );
      if (chat != null) {
        await session.removeChat(chat);
      }
    }
  }

  // ==================== 页面交互 ====================

  /// 处理菜单选择
  void onMenuSelected(String value) {
    switch (value) {
      case 'create_group':
        Get.toNamed('${Routes.HOME}${Routes.CREATE_GROUP}');
        break;
      case 'scan':
        openScan();
        break;
      case 'add_friend':
        openAddFriend();
        break;
    }
  }

  /// 打开聊天详情
  Future<void> changeCurrentChat(Chats chat) async {
    setCurrentChat(chat);
    Get.toNamed('${Routes.HOME}${Routes.MESSAGE}');
  }

  /// 登出时清空内存状态，避免切换账号后展示旧数据
  void resetOnLogout() {
    session.chatList.clear();
    session.currentChat.value = null;
    message.clear();
    group.groupMembers.clear();
  }
}
