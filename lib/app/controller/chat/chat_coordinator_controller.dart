import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/session_user_mixin.dart';
import '../../../config/backend_reachability.dart';
import '../../../constants/app_message.dart';
import '../../../constants/group_operation_type.dart';
import '../../../routes/app_routes.dart';
import '../../models/call_session.dart';
import '../../models/chats.dart';
import '../../models/friend.dart';
import '../../models/group_member.dart';
import '../../models/message_receive.dart';
import '../../models/sticker.dart';
import '../../services/group_operation_handler.dart';
import '../../services/message_action_handler.dart';
import '../../services/message_normalizer.dart';
import '../../services/message_ordering.dart';
import '../../services/network_service.dart';
import '../../services/websocket_service.dart';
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

  // ==================== 正在输入（typing） ====================

  /// 各会话「对方正在输入」状态，键为 chatId。UI 观察此表渲染副标题。
  final RxMap<String, bool> typingBySession = <String, bool>{}.obs;

  /// 收到 typing 后的自动过期定时器（键为 chatId）；对端持续输入会不断续期。
  final Map<String, Timer> _typingExpiryTimers = {};

  /// 上次发出 typing 的时间，用于节流。
  DateTime _lastTypingSentAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// typing 信号发送节流窗口。须小于 [_typingExpiry] 以保证对端指示不闪断。
  static const Duration _typingThrottle = Duration(seconds: 3);

  /// 对端 typing 指示的存活时长，超时未再收到则自动消失。
  static const Duration _typingExpiry = Duration(seconds: 5);

  // ==================== 消息多选（批量转发/删除） ====================

  /// 是否处于多选模式。
  final RxBool selectionMode = false.obs;

  /// 已选中的消息（保序，供批量转发按原始顺序发送）。
  final RxList<IMessage> selectedMessages = <IMessage>[].obs;

  DateTime? _lastSyncAt;
  bool _syncInFlight = false;

  AuthEventSubscription? _authSubscription;
  StreamSubscription<void>? _onlineSubscription;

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

    // 网络从离线恢复时冲刷离线队列（断网期间发的消息在这里自动补发）
    _onlineSubscription = Get.find<NetworkService>()
        .onOnlineRestored
        .listen((_) => flushOutbox());
  }

  @override
  void onClose() {
    _onlineSubscription?.cancel();
    _authSubscription?.cancel();
    for (final timer in _typingExpiryTimers.values) {
      timer.cancel();
    }
    _typingExpiryTimers.clear();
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
      // 群成员并行拉取、**不阻塞消息渲染**：晚到后由 groupMembersUiId 的 GetBuilder 刷新发送人
      // 昵称/头像（见 message_page 群成员区）。此前 await 成员会让「首次进群」等成员拉完才渲染消息。
      // 成员已缓存时 getGroupMembers 立即返回，无网络往返；仅首次进群会有短暂「未知用户→昵称」。
      if (chat.chatType == MessageType.groupMessage.code) {
        unawaited(group.getGroupMembers(chat.toId));
      }

      await message.loadMessages(chat);

      Get.find<LocalNotificationService>().cancelChatNotifications(chat.chatId);
    };

    message.onIngest = ingestMessage;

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
    message.findChatByTargetId = session.findChatByTargetId;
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

  /// 触发离线消息补发（注册成功 / 重连后调用）
  Future<void> replayOfflineMessages() => message.replayOfflineMessages();

  /// 冷启动兜底：上次进程被杀时残留的「发送中」永远不会有结果，放回排队待自动重试
  Future<void> requeueStaleSending() => message.requeueStaleSending();

  /// 冲刷离线队列（网络恢复时调用）
  Future<void> flushOutbox() => message.flushOutbox();

  /// WS 211：多端已读同步。
  ///
  /// 本人在其他设备读了某会话后，服务端广播已读游标，此端据此清未读，避免红点残留。
  Future<void> applyReadCursor(dynamic data) => session.applyReadCursor(data);

  /// 统一消息入口：WS / 发送回包 / 历史同步
  Future<void> ingestMessage(
    IMessage raw, {
    Chats? chatHint,
    bool fromHistorySync = false,
  }) async {
    // 离线补发的消息必须 ACK，否则服务端 outbox 不会清理，每次重连都重复投递
    message.acknowledgeIfNeeded(raw, userId.value);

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

    final chat =
        chatHint ?? await session.findChatByTargetId(targetId, raw.messageType);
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

  /// 发送消息（群聊里可携带 @ 提及）
  Future<void> sendMessage(
    String text, {
    List<String>? mentionedUserIds,
    bool mentionAll = false,
    IMessage? replyTo,
  }) =>
      message.sendTextMessage(
        text,
        mentionedUserIds: mentionedUserIds,
        mentionAll: mentionAll,
        replyTo: replyTo,
      );

  /// 发送图片
  Future<void> sendImageMessage(File file) => message.sendImageMessage(file);

  Future<void> sendLocationMessage({
    required String title,
    required String address,
    required double latitude,
    required double longitude,
  }) =>
      message.sendLocationMessage(
          title: title,
          address: address,
          latitude: latitude,
          longitude: longitude);

  Future<void> sendLocationShareSignal({
    required String sessionId,
    required String status,
  }) =>
      message.sendLocationShareSignal(sessionId: sessionId, status: status);

  /// 发送视频
  Future<void> sendVideoFileMessage(File file, {int? durationSec}) =>
      message.sendVideoFileMessage(file, durationSec: durationSec);

  /// 发送语音
  Future<void> sendAudioMessage(File file, {required int durationSec}) =>
      message.sendAudioMessage(file, durationSec: durationSec);

  /// 发送文件
  Future<void> sendFileMessage(File file) => message.sendFileMessage(file);

  /// 发送表情包
  Future<void> sendStickerMessage(Sticker sticker) =>
      message.sendStickerMessage(sticker);

  /// 撤回消息
  Future<void> recallMessage(IMessage message) =>
      this.message.recallMessage(message);

  /// 重发一条失败的消息
  Future<void> resendMessage(IMessage message) =>
      this.message.resendMessage(message);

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
      // 全量拉会话列表（full: true）：多端追平要拿到「本人其他端新建 / 有活动」的会话。
      // 增量游标是本地会话 MAX(sequence)，而 sequence 是**会话内**序号（跨会话不可比）——
      // 序号更低的会话会被 `sequence > 游标` 漏掉，从而不进本地列表，syncMessages 也就拉不到它的历史。
      await session.syncFromServer(full: true);
      await message.syncMessages();
      _lastSyncAt = DateTime.now();
    } finally {
      _syncInFlight = false;
    }
  }

  /// 预览图片（以消息为准定位，见 ChatMessageController.previewImage）
  void previewImage(IMessage current) => message.previewImage(current);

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

  /// 全量重拉会话列表（服务端 → 本地库 → 内存）。
  /// 用于「改群名 / 改备注」——它们不 bump 会话 sequence，增量同步拿不到；
  /// 且会话标题由服务端按「我的备注 > 公共名」解析，读本地库只会拿到旧名字。
  Future<void> refreshChatsFromServer() => session.syncFromServer(full: true);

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

  /// 发起通话。[isVideo] 为 false 时发起语音通话（底层信令已支持，见 [ChatVideoController.initiateCall]）。
  Future<bool> handleCallVideo(Friend friend, {bool isVideo = true}) =>
      video.initiateCall(friend, isVideo: isVideo);

  /// 处理视频通话消息（旧 relay 链路）
  Future<void> handleCallMessage(MessageVideoCallDto dto) =>
      video.handleCallMessage(dto);

  /// 处理服务端权威状态帧 call.state（阶段2）
  Future<void> handleCallState(CallStateFrame frame) =>
      video.handleCallState(frame);

  /// WS 1006：消息操作。457=正在输入（瞬时，不落库）；其余=远程撤回。
  Future<void> handleMessageOperation(dynamic data) async {
    final contentType = data is Map ? _asInt(data['messageContentType']) : null;
    if (contentType == MessageContentType.typing.code) {
      _applyRemoteTyping(data);
      return;
    }

    if (contentType == MessageContentType.editMessage.code) {
      final edit = MessageActionHandler.parseEdit(data);
      if (edit != null) await message.applyRemoteEdit(edit);
      return;
    }

    final recalledId = MessageActionHandler.parseRecalledMessageId(data);
    if (recalledId == null || recalledId.isEmpty) return;

    await message.applyRemoteRecall(recalledId);
  }

  /// 用户在输入框打字时调用。节流后经 WS 上行转发给对端（仅单聊）；
  /// 尽力而为——不落库、不做 ACK，对端 [_typingExpiry] 后自动消失。
  void notifyTyping() {
    final chat = currentChat.value;
    if (chat == null || chat.chatType != MessageType.singleMessage.code) return;

    final now = DateTime.now();
    if (now.difference(_lastTypingSentAt) < _typingThrottle) return;

    final ws = Get.find<WebSocketService>();
    if (!ws.isConnected) return;
    _lastTypingSentAt = now;

    ws.sendEnvelope(
      code: MessageType.messageOperation.code,
      requestId: const Uuid().v4(),
      data: {
        'fromId': userId.value,
        'toId': chat.toId,
        'messageType': MessageType.messageOperation.code,
        'messageContentType': MessageContentType.typing.code,
        'messageBody': {'typing': true},
      },
    );
  }

  /// 收到对端 typing：定位与该发送者的单聊会话，置位并（重）启过期定时器。
  void _applyRemoteTyping(Map data) {
    final fromId = data['fromId']?.toString();
    if (fromId == null || fromId.isEmpty) return;

    final chat = chatList.firstWhereOrNull((c) =>
        c.chatType == MessageType.singleMessage.code && c.toId == fromId);
    if (chat == null) return;

    final key = chat.chatId;
    typingBySession[key] = true;
    _typingExpiryTimers[key]?.cancel();
    _typingExpiryTimers[key] = Timer(_typingExpiry, () {
      typingBySession.remove(key);
      _typingExpiryTimers.remove(key);
    });
  }

  /// 把群操作（1005）作为系统灰条插入群聊会话流。
  ///
  /// 走与普通群消息同一条 [ingestMessage] 入口（落库+插列表+会话预览），内容类型 400-421 会被
  /// 渲染成系统气泡。失败仅告警——群状态更新是主链路，灰条只是展示，不能因它中断。
  Future<void> _insertGroupOperationMessage(dynamic data) async {
    try {
      final raw = IMessage.fromPayload(
        data,
        envelopeMessageType: MessageType.groupMessage.code,
      );
      if (raw.messageId.isEmpty && (raw.messageTempId ?? '').isEmpty) return;
      await ingestMessage(raw);
    } catch (e) {
      Get.log('⚠️ 群操作系统消息插入失败(忽略): $e');
    }
  }

  int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is String) return int.tryParse(v);
    if (v is num) return v.toInt();
    return null;
  }

  // ==================== 消息多选 ====================

  /// 消息唯一键：优先 messageId，未发出的回退 messageTempId。
  String _msgKey(IMessage m) =>
      m.messageId.isNotEmpty ? m.messageId : (m.messageTempId ?? '');

  bool isSelected(IMessage m) {
    final key = _msgKey(m);
    return selectedMessages.any((e) => _msgKey(e) == key);
  }

  /// 进入多选模式，并默认选中触发的那条消息。
  void enterSelectionMode([IMessage? first]) {
    selectedMessages.clear();
    if (first != null) selectedMessages.add(first);
    selectionMode.value = true;
  }

  void exitSelectionMode() {
    selectionMode.value = false;
    selectedMessages.clear();
  }

  void toggleSelect(IMessage m) {
    final key = _msgKey(m);
    if (key.isEmpty) return;
    final idx = selectedMessages.indexWhere((e) => _msgKey(e) == key);
    if (idx >= 0) {
      selectedMessages.removeAt(idx);
    } else {
      selectedMessages.add(m);
    }
  }

  /// 批量删除已选消息（本地删除）。
  Future<void> deleteSelectedMessages() async {
    if (selectedMessages.isEmpty) return;
    await message.deleteMessagesLocal(List<IMessage>.from(selectedMessages));
    exitSelectionMode();
  }

  /// 批量转发已选消息到目标会话（按消息原始顺序、逐会话发送）。
  Future<void> forwardSelectedMessages(List<Chats> targets) async {
    if (selectedMessages.isEmpty || targets.isEmpty) return;
    // 按会话内权威顺序（sequence）正序转发，保证目标会话里顺序自然
    final ordered = List<IMessage>.from(selectedMessages)
      ..sort(MessageOrdering.ascending);
    for (final target in targets) {
      for (final msg in ordered) {
        await message.forwardMessage(msg, target);
      }
    }
    exitSelectionMode();
  }

  /// 合并转发已选消息：封装成一张「聊天记录」卡片发给目标会话（对齐 lucky-client）。
  Future<void> forwardSelectedMergedMessages(List<Chats> targets) async {
    if (selectedMessages.isEmpty || targets.isEmpty) return;
    final msgs = List<IMessage>.from(selectedMessages);
    for (final target in targets) {
      await message.forwardMergedMessages(msgs, target);
    }
    exitSelectionMode();
  }

  /// WS 1005：群组操作
  ///
  /// 两件事：①就地更新群成员/权限状态；②把该操作作为系统灰条插入聊天流（与 lucky-client 的
  /// `insertGroupOperationMessage` 对齐）——渲染层已支持（isGroupOperationType → 系统气泡），
  /// 此前缺的就是这一步插入，导致「设为管理员」等提示移动端不显示。
  Future<void> handleGroupOperation(dynamic data) async {
    GroupOperationHandler.apply(data);

    await _insertGroupOperationMessage(data);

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
