import 'dart:async';
import 'dart:io';

import 'package:flutter_im/exceptions/app_exception.dart';
import 'package:get/get.dart';

import '../../../constants/app_constant.dart';
import '../../../config/backend_reachability.dart';
import '../../../constants/app_message.dart';
import '../../../routes/app_routes.dart';
import '../../../utils/api_response.dart';
import '../../../utils/validator.dart';
import '../../core/handlers/error_handler.dart';
import '../../models/chats.dart';
import '../../models/message_receive.dart';
import '../../models/message_status.dart';
import '../../models/sticker.dart';
import '../user_controller.dart';
import '../../services/message_normalizer.dart';
import '../../services/message_ordering.dart';
import '../../services/message_store.dart';
import '../../services/network_service.dart';
import '../../services/message_recall.dart';
import '../../services/session_id_resolver.dart';
import '../../services/upload_service.dart';
import '../../services/websocket_service.dart';
import '../../services/ws_request_registry.dart';
import 'chat_base_controller.dart';

/// 聊天消息控制器
///
/// 职责：
/// - 管理消息列表（加载、分页）
/// - 发送消息（文本、图片、视频等）
/// - 接收和同步消息
/// - 撤回消息
/// - 消息预览
class ChatMessageController extends ChatBaseController {
  final RxList<IMessage> messageList = <IMessage>[].obs;
  final RxBool isLoadingMore = false.obs;
  final RxBool hasMoreMessages = true.obs;
  final RxBool isSyncing = false.obs;
  final Rxn<IMessage> replyingTo = Rxn<IMessage>();
  final RxnString reeditDraft = RxnString();

  final int pageSize = AppConstants.defaultPageSize;

  UploadService get _upload => Get.find<UploadService>();

  NetworkService get _network => Get.find<NetworkService>();

  WebSocketService get _ws => Get.find<WebSocketService>();

  /// 离线队列冲刷中（防止网络抖动导致并发冲刷、把同一条消息发两遍）
  bool _flushing = false;

  /// 已 ACK 的 messageId（实时与离线补发可能投递同一条，去重避免重复确认）
  final Set<String> _ackedMessageIds = <String>{};
  static const int _maxTrackedAcks = 2000;

  void clear() {
    messageList.clear();
    replyingTo.value = null;
    reeditDraft.value = null;
    _ackedMessageIds.clear();
  }

  /// 清空当前会话聊天记录后重置列表状态（不重新拉取历史）
  void resetOpenChatAfterClear(Chats chat) {
    final current = getCurrentChat?.call();
    if (!MessageNormalizer.isSameChat(current, chat)) return;

    messageList.clear();
    hasMoreMessages.value = false;
    isLoadingMore.value = false;
  }

  /// 分页加载历史消息（向上翻）。
  ///
  /// offset 直接取当前列表长度，而不是维护一个页码游标——两者必须自洽：内存列表做了窗口化裁剪
  /// （见 [_maxInMemoryMessages]）后，页码游标会指向一个"已经被裁掉但游标以为还在"的位置，
  /// 被裁掉的那批消息就再也翻不回来了。用列表长度推导则天然对齐：裁多少，就会从库里重新读回多少。
  Future<void> loadMessages(Chats chat, {bool loadMore = false}) async {
    if (!loadMore) {
      if (isLoadingMore.value) return;
      messageList.clear();
      hasMoreMessages.value = true;
    } else if (isLoadingMore.value || !hasMoreMessages.value) {
      return;
    }

    try {
      isLoadingMore.value = true;
      final messageType = MessageType.fromCode(chat.chatType);
      final offset = loadMore ? messageList.length : 0;
      List<IMessage> newMessages = [];

      if (messageType == MessageType.singleMessage) {
        final owner = userId.value.isNotEmpty ? userId.value : chat.ownerId;
        final messages = await db.singleMessageDao.getMessagesByPage(
          owner,
          chat.toId,
          pageSize,
          offset,
        );
        newMessages = messages?.map(IMessage.fromSingleMessage).toList() ?? [];
      } else if (messageType == MessageType.groupMessage) {
        final messages = await db.groupMessageDao.getMessagesByPage(
          userId.value,
          chat.toId,
          pageSize,
          offset,
        );
        newMessages = messages?.map(IMessage.fromGroupMessage).toList() ?? [];
      }

      hasMoreMessages.value = newMessages.length >= pageSize;

      // 去重：realtime 插入与分页读取可能拿到同一条（offset 分页在有新消息插入时会错位）
      final existing = messageList.map((m) => m.messageId).toSet();
      messageList.addAll(
        newMessages.where((m) => !existing.contains(m.messageId)),
      );
    } catch (e) {
      ErrorHandler.handle(AppException('加载消息列表失败', details: e));
    } finally {
      isLoadingMore.value = false;
    }
  }

  /// 发送文本消息（群聊里可携带 @ 提及）
  Future<void> sendTextMessage(
    String text, {
    Chats? chat,
    List<String>? mentionedUserIds,
    bool mentionAll = false,
    IMessage? replyTo,
  }) async {
    final trimmedText = text.trim();
    final validationError = Validator.validateMessageLength(trimmedText);
    if (validationError != null) {
      showError(ValidationException(validationError));
      return;
    }

    await _sendMessage(
      body: TextMessageBody(text: trimmedText),
      contentType: MessageContentType.text.code,
      chatOverride: chat,
      mentionedUserIds: mentionedUserIds,
      mentionAll: mentionAll,
      replyMessage: replyTo == null ? null : _replyInfo(replyTo),
    );
  }

  void beginReply(IMessage message) {
    // 消息操作和系统通知不属于可回复的用户内容。
    if (message.messageType == MessageType.messageOperation.code ||
        message.messageContentType == MessageContentType.tip.code) {
      return;
    }
    replyingTo.value = message;
  }

  void cancelReply() => replyingTo.value = null;

  void beginReedit(IMessage recalledMessage) {
    final text = recalledMessage.extra?['recalledOriginalText']?.toString();
    if (text == null || text.trim().isEmpty) return;
    reeditDraft.value = text;
  }

  static ReplyMessageInfo _replyInfo(IMessage message) {
    var preview = message.getMessageBodyText().trim();
    if (preview.length > 80) preview = '${preview.substring(0, 80)}…';
    return ReplyMessageInfo(
      messageId: message.messageId,
      fromId: message.fromId,
      previewText: preview,
      messageContentType: message.messageContentType,
    );
  }

  /// 发送图片消息（先上传再发送）
  Future<void> sendImageMessage(File file, [Chats? chat]) async {
    final targetChat = _resolveChat(chat);
    if (targetChat == null) return;

    try {
      final uploaded = await _upload.upload(file, scene: UploadScene.image);
      await _sendMessage(
        body: ImageMessageBody(
          path: uploaded.path,
          name: uploaded.name,
          size: uploaded.size ?? await file.length(),
        ),
        contentType: MessageContentType.image.code,
        chatOverride: targetChat,
      );
    } catch (e) {
      showError(e);
    }
  }

  /// 发送视频消息
  Future<void> sendVideoFileMessage(
    File file, {
    Chats? chat,
    int? durationSec,
  }) async {
    final targetChat = _resolveChat(chat);
    if (targetChat == null) return;

    try {
      final uploaded = await _upload.upload(file, scene: UploadScene.file);
      await _sendMessage(
        body: VideoMessageBody(
          path: uploaded.path,
          name: uploaded.name,
          size: uploaded.size ?? await file.length(),
          duration: durationSec,
        ),
        contentType: MessageContentType.video.code,
        chatOverride: targetChat,
      );
    } catch (e) {
      showError(e);
    }
  }

  /// 发送语音消息（[durationSec] 为录音时长，用于气泡展示）
  ///
  /// 录音是**原地操作**（不像选图会跳系统相册、回来时列表顺带重载）：若沿用「先 await 上传、
  /// 上传完再上屏」，一旦上屏那步没赶上，就会表现为「发完当前列表看不到、退出重进才有」。
  /// 这里改为**先用本地文件乐观上屏（sending 态），再上传、投递**，和文本消息一样即时可见。
  Future<void> sendAudioMessage(
    File file, {
    Chats? chat,
    required int durationSec,
  }) async {
    final targetChat = _resolveChat(chat);
    if (targetChat == null) return;
    if (!ensureUserId()) return;

    final size = await file.length();
    final tempId = IMessage.newTempId(userId.value);

    // 1) 本地文件先造一条 sending 消息立即上屏 + 落库
    final pending = _buildPendingMessage(
      chat: targetChat,
      body:
          AudioMessageBody(path: file.path, duration: durationSec, size: size),
      contentType: MessageContentType.audio.code,
      tempId: tempId,
    );
    await _dispatchIngest(pending, chatHint: targetChat);
    await _ensureOpenChatShowsMessage(pending, targetChat);

    // 2) 上传拿到远端地址后再真正投递（接收端要用远端地址播放）
    try {
      final uploaded = await _upload.upload(file, scene: UploadScene.audio);
      final ready = pending.copyWith(
        messageBody: AudioMessageBody(
          path: uploaded.path,
          size: uploaded.size ?? size,
          duration: durationSec,
        ),
      );
      await _deliver(ready, targetChat);
    } catch (e) {
      // 上传失败：置为失败态留在原地，可点重发
      await _patchLocalMessage(
        pending.copyWith(sendStatus: MessageSendStatus.failed),
        targetChat,
      );
      showError(e);
    }
  }

  /// 发送文件消息
  Future<void> sendFileMessage(File file, [Chats? chat]) async {
    final targetChat = _resolveChat(chat);
    if (targetChat == null) return;

    try {
      final uploaded = await _upload.upload(file, scene: UploadScene.file);
      final name = uploaded.name ?? file.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');

      await _sendMessage(
        body: FileMessageBody(
          path: uploaded.path,
          name: name,
          suffix: dot >= 0 ? name.substring(dot + 1) : null,
          size: uploaded.size ?? await file.length(),
        ),
        contentType: MessageContentType.file.code,
        chatOverride: targetChat,
      );
    } catch (e) {
      showError(e);
    }
  }

  /// 发送表情包消息。
  ///
  /// 图片地址直接内嵌进消息体（服务端不回查），接收端零 RPC 渲染。
  Future<void> sendStickerMessage(Sticker sticker, [Chats? chat]) async {
    if (!sticker.isValid) {
      showError(BusinessException('表情不可用'));
      return;
    }

    await _sendMessage(
      body: StickerMessageBody(
        id: sticker.stickerId,
        url: sticker.url,
        name: sticker.name,
      ),
      contentType: MessageContentType.sticker.code,
      chatOverride: chat,
    );
  }

  /// 发送位置消息(300)：坐标+名称+地址随体，接收端静态图按坐标即取即渲染。
  Future<void> sendLocationMessage({
    required String title,
    required String address,
    required double latitude,
    required double longitude,
    Chats? chat,
  }) async {
    await _sendMessage(
      body: LocationMessageBody(
        title: title,
        address: address,
        latitude: latitude,
        longitude: longitude,
      ),
      contentType: MessageContentType.location.code,
      chatOverride: chat,
    );
  }

  /// 实时位置共享信令(301)：会话内「发起/结束了位置共享」卡片。
  Future<void> sendLocationShareSignal({
    required String sessionId,
    required String status,
    Chats? chat,
  }) async {
    await _sendMessage(
      body: LocationShareMessageBody(
        sessionId: sessionId,
        status: status,
        operatorId: UserController.to.userId.value,
      ),
      contentType: MessageContentType.locationShare.code,
      chatOverride: chat,
    );
  }

  // ==================== 发送核心 ====================

  /// 通用消息发送：**乐观上屏 → 请求在途 → 成功替换 / 失败置红**。
  ///
  /// 此前是「先 await 网络、成功了才上屏」，两个后果：
  /// 1. 弱网下点了发送要干等一个 RTT 才看到自己的消息；
  /// 2. **失败就彻底丢了**——只弹一个 toast，消息不入库也不进列表，
  ///    用户既不知道哪条没发出去，也没法重发。
  ///
  /// 现在先用客户端临时 ID 造一条 `sending` 的本地消息立刻上屏并落库；
  /// 服务端回包后把临时行换成带正式 messageId 的正式行；失败则置为 `failed` 留在原地，
  /// 由用户点击重发（见 [resendMessage]）。
  Future<void> _sendMessage({
    required MessageBody body,
    required int contentType,
    Chats? chatOverride,
    List<String>? mentionedUserIds,
    bool mentionAll = false,
    ReplyMessageInfo? replyMessage,
  }) async {
    if (!ensureUserId()) return;

    final chat = _resolveChat(chatOverride);
    if (chat == null) return;

    final tempId = IMessage.newTempId(userId.value);
    final pending = _buildPendingMessage(
      chat: chat,
      body: body,
      contentType: contentType,
      tempId: tempId,
      mentionedUserIds: mentionedUserIds,
      mentionAll: mentionAll,
      replyMessage: replyMessage,
    );

    // 立刻上屏 + 落库（messageId 暂时用 tempId 占位）：先推进会话摘要，
    // 再兜底保证当前打开的会话里能看到（ingest 可能因路由字段缺失而跳过）
    await _dispatchIngest(pending, chatHint: chat);
    await _ensureOpenChatShowsMessage(pending, chat);

    await _deliver(pending, chat);
  }

  /// 重发一条失败的消息（原地重试，不新建一条）
  Future<void> resendMessage(IMessage message) async {
    // 排队中的消息也允许手动立即重试（用户不想干等网络自动恢复）
    if (message.sendStatus.isSent || message.sendStatus.isSending) return;
    if (!ensureUserId()) return;

    final chat = await _resolveChatForMessage(message);
    if (chat == null) {
      showError(BusinessException('会话不存在，无法重发'));
      return;
    }

    // 手动重试前先复核一次网络，避免离线时直接把它又丢回队列、看起来像没反应
    if (!_network.isOnline.value) {
      await _network.refresh(force: true);
    }

    final retrying = message.copyWith(sendStatus: MessageSendStatus.sending);
    await _patchLocalMessage(retrying, chat);

    await _deliver(retrying, chat);
  }

  /// 通过 **WebSocket 上行**发出去，并按回执推进 [pending] 的发送状态（对齐 lucky-client）。
  ///
  /// 上行封装为 `IMConnectMessage` 信封 `{code, requestId, deviceType, data}`，
  /// requestId 复用 messageTempId。发后 await ACK_RESP(301)：
  /// - 收到 ACK → [MessageSendStatus.sent]（正式消息随后由下行广播按 messageTempId 认领替换）；
  /// - 收到 SEND_FAILED(304) → [MessageSendStatus.failed]，**不自动重试**，由用户手动重发；
  /// - 超时未收回执 / WS 未连接 → [MessageSendStatus.queued]，等重连后由 [flushOutbox] 自动重发。
  Future<void> _deliver(IMessage pending, Chats chat) async {
    final body = pending.messageBody;
    if (body == null) return;

    final requestId = pending.messageTempId;
    // WS 未连接（或缺 requestId 无法关联回执）：直接排队，等重连补发
    if (requestId == null || requestId.isEmpty || !_ws.isConnected) {
      await _patchLocalMessage(
        pending.copyWith(sendStatus: MessageSendStatus.queued),
        chat,
      );
      if (!_network.isOnline.value) _network.refresh(force: true);
      return;
    }

    final data = IMessage.buildRequest(
      fromId: pending.fromId,
      targetId: chat.toId,
      messageType: chat.chatType,
      body: body,
      contentType: pending.messageContentType,
      messageTempId: requestId,
      messageTime: pending.messageTime,
      mentionedUserIds: pending.mentionedUserIds,
      mentionAll: pending.mentionAll ?? false,
      replyMessage: pending.replyMessage,
    );

    // 先登记回执关联，再上行——避免 ACK 早于 track 到达而丢失
    final ack = WsRequestRegistry.instance.track(requestId);
    _ws.sendEnvelope(code: chat.chatType, requestId: requestId, data: data);

    try {
      await ack;
      await _settlePending(requestId, MessageSendStatus.sent, chat);
      Get.log('✅ WS 消息已受理: requestId=$requestId');
    } on TimeoutException {
      await _settlePending(requestId, MessageSendStatus.queued, chat);
      if (!_network.isOnline.value) _network.refresh(force: true);
      Get.log('⏱️ WS 回执超时，已排队: requestId=$requestId');
    } catch (e) {
      await _settlePending(requestId, MessageSendStatus.failed, chat);
      Get.log('❌ WS 发送失败: requestId=$requestId, $e');
    }
  }

  /// 按 requestId(=messageTempId) 落定发送状态。
  ///
  /// 用 messageId / messageTempId 双键定位：若下行广播已抢先把 pending 认领替换成正式消息
  /// （已是 sent），则不再回退状态、也不重复持久化，避免与下行去重逻辑打架。
  Future<void> _settlePending(
    String requestId,
    MessageSendStatus status,
    Chats chat,
  ) async {
    final idx = messageList.indexWhere(
      (m) => m.messageId == requestId || m.messageTempId == requestId,
    );
    if (idx == -1) return;
    final current = messageList[idx];
    if (current.sendStatus.isSent) return;
    await _patchLocalMessage(current.copyWith(sendStatus: status), chat);
  }

  /// 业务 SEND_FAILED(304)：按 requestId 把占位消息置为失败。
  ///
  /// 覆盖「connect 已回 ACK_RESP(301)→sent，之后 im-message 才因敏感词/禁言/拉黑拒绝」的场景：
  /// 此时发送 Completer 已完成、[WsRequestRegistry.reject] 已空操作、[_deliver] 的失败分支不再触发，
  /// 必须由此直接落失败态，否则被拦截的消息会静默停在「已发送」。原因文案已由调用方 toast 提示。
  ///
  /// 仅处理仍在当前会话且**未被真实下行认领**（messageId 仍等于本地 requestId）的占位——
  /// 已认领即确已送达，不回退；已是失败态则去重。
  Future<void> markUpstreamFailed(String requestId) async {
    final idx = messageList.indexWhere((m) => m.messageTempId == requestId);
    if (idx == -1) return;
    final current = messageList[idx];
    if (current.messageId != requestId) return;
    if (current.sendStatus.isFailed) return;
    final failed = current.copyWith(sendStatus: MessageSendStatus.failed);
    messageList[idx] = failed;
    await _persistMessage(failed);
  }

  /// 冲刷离线队列：把所有排队中的消息按原始顺序重发一遍。
  ///
  /// 由 [NetworkService.onOnlineRestored] 在「离线 → 在线」的边沿触发。
  /// 串行发送而不是并发——消息的先后顺序对用户是有意义的，并发会打乱它。
  Future<void> flushOutbox() async {
    if (_flushing || userId.isEmpty) return;
    if (!_network.isOnline.value) return;

    _flushing = true;
    try {
      final queued = await _loadQueuedMessages();
      if (queued.isEmpty) return;

      Get.log('📤 冲刷离线队列: ${queued.length} 条');
      for (final message in queued) {
        // 冲刷途中又断网了：剩下的留在队列里，下次恢复继续
        if (!_network.isOnline.value) {
          Get.log('📴 冲刷中断（网络再次断开），剩余留队');
          break;
        }

        final chat = await _resolveChatForMessage(message);
        if (chat == null) {
          Get.log('⚠️ 排队消息找不到会话，跳过: ${message.messageId}');
          continue;
        }

        await _deliver(
          message.copyWith(sendStatus: MessageSendStatus.sending),
          chat,
        );
      }
    } finally {
      _flushing = false;
    }
  }

  /// 读取所有排队中的消息（跨会话，按时间正序——重发后仍保持原来的先后顺序）
  Future<List<IMessage>> _loadQueuedMessages() async {
    final owner = userId.value;
    final singles = await db.singleMessageDao.findQueued(owner) ?? const [];
    final groups = await db.groupMessageDao.findQueued(owner) ?? const [];

    final messages = <IMessage>[
      ...singles.map(IMessage.fromSingleMessage),
      ...groups.map(IMessage.fromGroupMessage),
    ];
    messages.sort((a, b) => a.messageTime.compareTo(b.messageTime));
    return messages;
  }

  /// 构造一条待发送的本地消息（messageId 先用 tempId 占位）
  IMessage _buildPendingMessage({
    required Chats chat,
    required MessageBody body,
    required int contentType,
    required String tempId,
    List<String>? mentionedUserIds,
    bool mentionAll = false,
    ReplyMessageInfo? replyMessage,
  }) {
    final isGroup = chat.chatType == MessageType.groupMessage.code;
    final now = DateTime.now().millisecondsSinceEpoch;
    return IMessage(
      fromId: userId.value,
      messageId: tempId,
      messageTempId: tempId,
      messageContentType: contentType,
      messageBody: body,
      messageTime: now,
      readStatus: IMessageReadStatus.ALREADY_READ.code,
      // 本地消息还没有服务端 sequence，用哨兵（恒大于任何服务端序号）：它天然排在会话最后
      // ——它就是最新的那条。服务端回包后换成真实 sequence 归位。详见 [MessageOrdering]。
      sequence: MessageOrdering.pendingSequenceFor(now),
      toId: isGroup ? null : chat.toId,
      groupId: isGroup ? chat.toId : null,
      messageType: chat.chatType,
      mentionedUserIds: mentionedUserIds,
      mentionAll: mentionAll ? true : null,
      replyMessage: replyMessage,
      sendStatus: MessageSendStatus.sending,
    );
  }

  /// 就地更新一条消息（列表 + 本地库），用于推进发送状态
  Future<void> _patchLocalMessage(IMessage message, Chats chat) async {
    final index = messageList.indexWhere(
      (m) => m.messageId == message.messageId,
    );
    if (index != -1) {
      messageList[index] = message;
    }
    await _persistMessage(message);
  }

  /// 按消息定位所属会话（重发时消息可能来自已关闭的会话）
  Future<Chats?> _resolveChatForMessage(IMessage message) async {
    final current = getCurrentChat?.call();
    final targetId = message.groupId ?? message.toId;
    if (targetId == null || targetId.isEmpty) return current;

    if (current != null && current.toId == targetId) return current;
    return findChatByTargetId?.call(targetId, message.messageType);
  }

  /// 解析目标会话并做安全校验
  Chats? _resolveChat([Chats? override]) {
    final chat = override ?? getCurrentChat?.call();
    if (chat == null) {
      showError(BusinessException('请先选择会话'));
      return null;
    }
    if (chat.chatType == MessageType.singleMessage.code &&
        MessageNormalizer.isSameUser(chat.toId, userId.value)) {
      showError(BusinessException('不能向自己发送消息'));
      return null;
    }
    return chat;
  }

  Future<void> recallMessage(IMessage message) async {
    final messageId = message.messageId;
    if (messageId.isEmpty) {
      showError(BusinessException('消息尚未发送成功，无法撤回'));
      return;
    }

    final Map<String, dynamic> action;
    try {
      action = MessageRecall.buildActionPayload(
        message: message,
        operatorId: userId.value,
        chat: getCurrentChat?.call(),
      );
    } on ArgumentError catch (e) {
      showError(BusinessException('撤回消息参数不完整: ${e.message}'));
      return;
    }

    try {
      final res = await apiService.recallMessage({'action': action});

      if (res.isSuccess) {
        showSuccess('消息已撤回');
        final placeholder =
            _recalledPlaceholder(message, operatorId: userId.value);
        await _persistMessage(placeholder);
        final index = messageList.indexWhere((m) => m.messageId == messageId);
        if (index != -1) messageList[index] = placeholder;
      } else {
        throw BusinessException(res.message);
      }
    } catch (e) {
      showError('撤回消息失败: $e');
    }
  }

  /// 批量本地删除（微信语义：仅删本端，不影响对端 / 服务端）。
  /// 已发出的消息按 messageId 删本地库；未发出的（仅 tempId）只从列表移除。
  Future<void> deleteMessagesLocal(List<IMessage> messages) async {
    if (messages.isEmpty) return;
    final ids = <String>{};
    final tempIds = <String>{};
    for (final m in messages) {
      if (m.messageId.isNotEmpty) {
        ids.add(m.messageId);
        await _deleteMessageById(m.messageId, m.messageType);
      } else if (m.messageTempId != null && m.messageTempId!.isNotEmpty) {
        tempIds.add(m.messageTempId!);
      }
    }
    messageList.removeWhere((m) =>
        (m.messageId.isNotEmpty && ids.contains(m.messageId)) ||
        (m.messageTempId != null && tempIds.contains(m.messageTempId)));
  }

  /// 转发一条消息到目标会话：以原消息体+内容类型，向 [target] 重新发送一条新消息。
  Future<void> forwardMessage(IMessage src, Chats target) async {
    final body = src.messageBody;
    if (body == null) return;
    await _sendMessage(
      body: body,
      contentType: src.messageContentType,
      chatOverride: target,
    );
  }

  /// 合并转发：把多条消息封装成一张「聊天记录」卡片（[MessageContentType.forward]=340），
  /// 与 lucky-client 的 `FORWARD` + `{title, records}` 跨端对齐。
  Future<void> forwardMergedMessages(
    List<IMessage> srcs,
    Chats target, {
    String? title,
  }) async {
    if (srcs.isEmpty) return;
    // 选中的消息来自同一会话，按会话内权威顺序（sequence）正序，保证卡片里的记录不错位
    final ordered = List<IMessage>.from(srcs)..sort(MessageOrdering.ascending);
    final records = ordered
        .map((m) => ForwardRecord(
              fromId: m.fromId,
              name: m.extra?['name']?.toString(),
              messageContentType: m.messageContentType,
              messageBody: m.messageBody?.toJson() ?? const {},
              messageTime: m.messageTime,
            ))
        .toList();
    final body = ForwardMessageBody(
      title: title ?? 'chat.chat_history'.tr,
      records: records,
    );
    await _sendMessage(
      body: body,
      contentType: MessageContentType.forward.code,
      chatOverride: target,
    );
  }

  /// 触发离线消息补发（注册成功 / 重连后调用）
  Future<void> replayOfflineMessages() async {
    if (userId.isEmpty) return;
    final res = await apiService.replayOfflineMessages();
    if (!res.isSuccess) {
      Get.log('⚠️ 离线消息补发失败: ${res.message}');
    }
  }

  /// 确认收到的消息（离线补发的消息必须 ACK，否则服务端 outbox 不清理、每次重连重复投递）。
  ///
  /// 只 ACK 别人发给我的消息；按 messageId 去重，避免实时+补发的同一条消息重复确认。
  /// ACK 本身幂等，失败静默即可——下次补发还会再触发。
  void acknowledgeIfNeeded(IMessage message, String selfId) {
    if (selfId.isEmpty) return;

    final messageId = message.messageId;
    if (messageId.isEmpty) return;
    if (MessageNormalizer.isFromUser(message, selfId)) return;

    if (!_ackedMessageIds.add(messageId)) return;
    if (_ackedMessageIds.length > _maxTrackedAcks) {
      _ackedMessageIds.remove(_ackedMessageIds.first);
    }

    apiService.acknowledgeMessage(messageId).then((res) {
      if (!res.isSuccess) {
        // 确认失败不回滚去重集合：服务端会在下次补发时重投，届时消息已在本地去重
        Get.log('⚠️ 消息确认失败: messageId=$messageId, ${res.message}');
      }
    }).catchError((Object e) {
      Get.log('⚠️ 消息确认异常: messageId=$messageId, $e');
    });
  }

  /// 从服务器同步消息：离线补发 + 按会话增量拉取历史
  Future<void> syncMessages() async {
    if (userId.isEmpty) return;
    if (isSyncing.value) {
      Get.log('⏳ 消息同步中，跳过本次同步');
      return;
    }

    isSyncing.value = true;
    try {
      final unreachable = await BackendReachability.unreachableMessage();
      if (unreachable != null) {
        Get.log('⚠️ 消息同步跳过: $unreachable');
        return;
      }

      final replayRes = await apiService.replayOfflineMessages();
      if (!replayRes.isSuccess) {
        Get.log('⚠️ 离线消息补发: ${replayRes.message}');
        if (replayRes.isConnectionFailure) {
          BackendReachability.invalidate();
          return;
        }
      }

      final chats = await db.chatsDao.getAllChats(userId.value) ?? [];
      // 诊断：本轮要历史同步的会话集合——「没同步」的会话先看它在不在这里
      Get.log('📥 历史同步：本地会话 ${chats.length} 个 → '
          '${chats.map((c) => '[chat=${c.chatId} to=${c.toId} type=${c.chatType} syncedUpTo=${c.syncedUpTo}]').join(' ')}');
      for (final chat in chats) {
        try {
          await _syncHistoryForChat(chat);
        } catch (e, stackTrace) {
          Get.log('⚠️ 会话 ${chat.chatId} 历史同步失败: $e');
          Get.log(stackTrace.toString());
        }
      }
    } catch (e) {
      Get.log('❌ 消息同步失败: $e');
    } finally {
      isSyncing.value = false;
    }
  }

  Future<void> addMessageToList(IMessage dto, Chats chat) async {
    try {
      await _persistMessage(dto);
      // 必须先落库、后推游标：反过来则崩在中间会留下一个永远补不回的空洞。
      await _advanceCursorIfContiguous(dto, chat);
    } catch (err) {
      Get.log('❌ 消息持久化失败: $err');
    }
    _mergeIntoOpenList(dto, chat);
  }

  /// 实时消息与游标**严格相邻**时推进游标（`游标 + 1 == sequence`）。
  ///
  /// 没有这一步，游标就只能靠历史拉取推进，长时间在线会让它严重滞后，每次重连都从头重拉一大段。
  /// 相邻是「本地持有连续前缀」的证明，可以安全推进；不相邻就不动，交给历史拉取补齐——
  /// 不推进的代价只是下次多拉几条（upsert 幂等），错误推进的代价是永久丢消息，两者不对称。
  ///
  /// 本端乐观消息用**哨兵 sequence**（`>= pendingSequenceBase`，见 [MessageOrdering]，非 0），
  /// 它不是服务端权威序号，不参与游标推进——否则每条乐观发送都会多打一次永不命中的 no-op
  /// `advanceSyncedUpToIfContiguous`（SQL 条件 `syncedUpTo+1 = 哨兵` 恒不成立）。
  Future<void> _advanceCursorIfContiguous(IMessage dto, Chats chat) async {
    if (chat.chatId.isEmpty ||
        dto.sequence <= 0 ||
        MessageOrdering.isPending(dto)) {
      return;
    }
    await db.chatsDao.advanceSyncedUpToIfContiguous(chat.chatId, dto.sequence);
  }

  /// WS 1006 / 远程撤回
  Future<void> applyRemoteRecall(String recalledMessageId) async {
    if (recalledMessageId.isEmpty) return;
    final index =
        messageList.indexWhere((m) => m.messageId == recalledMessageId);
    if (index == -1) {
      // 当前窗口没有原消息时先清除旧正文；下次历史同步会按服务端 recalled ext 还原占位。
      await _deleteRecalledById(recalledMessageId);
      return;
    }
    final placeholder = _recalledPlaceholder(messageList[index]);
    await _persistMessage(placeholder);
    messageList[index] = placeholder;
  }

  Future<void> applyRemoteEdit(EditMessageBody edit) async {
    final targetId = edit.messageId;
    final contentType = edit.newMessageContentType;
    final newBody = edit.newMessageBody;
    if (targetId == null ||
        targetId.isEmpty ||
        contentType == null ||
        newBody == null) {
      return;
    }

    final index = messageList.indexWhere((m) => m.messageId == targetId);
    if (index == -1) return;
    final original = messageList[index];
    final parsed = IMessage.fromJson({
      'fromId': original.fromId,
      'messageId': original.messageId,
      'messageType': original.messageType,
      'messageContentType': contentType,
      'messageBody': newBody,
      'messageTime': original.messageTime,
      'sequence': original.sequence,
      'toId': original.toId,
      'groupId': original.groupId,
    });
    final updated = original.copyWith(
      messageContentType: contentType,
      messageBody: parsed.messageBody,
      extra: {
        ...?original.extra,
        'edited': true,
        'editorId': edit.editorId,
        'editTime': edit.editTime,
      },
    );
    await _persistMessage(updated);
    messageList[index] = updated;
  }

  IMessage _recalledPlaceholder(IMessage original, {String? operatorId}) {
    final mine = MessageNormalizer.isSameUser(
      operatorId ?? original.fromId,
      userId.value,
    );
    return original.copyWith(
      messageContentType: MessageContentType.tip.code,
      messageBody: SystemMessageBody(
        text: mine ? '你撤回了一条消息' : '对方撤回了一条消息',
      ),
      extra: {
        ...?original.extra,
        'recalled': true,
        'recalledOriginalText': original.messageBody is TextMessageBody
            ? original.getMessageBodyText()
            : null,
        'canReedit': mine && original.messageBody is TextMessageBody,
      },
    );
  }

  /// 发送成功时保证当前打开会话立即展示（ingest 可能因路由字段缺失而跳过）
  Future<void> _ensureOpenChatShowsMessage(IMessage message, Chats chat) async {
    final current = getCurrentChat?.call();
    if (!MessageNormalizer.isSameChat(current, chat)) return;
    await addMessageToList(message, chat);
  }

  Future<void> patchMessage(IMessage message) async {
    final index =
        messageList.indexWhere((m) => m.messageId == message.messageId);
    if (index == -1) return;

    messageList[index] = message;

    try {
      await _persistMessage(message);
    } catch (err) {
      Get.log('❌ 消息更新失败: $err');
    }
  }

  /// 打开图片预览。
  ///
  /// 按 **messageId** 定位当前项而不是按 URL——同一张图发送多次时 URL 会重复，
  /// 按 URL 找会跳到最早的那一张。Hero tag 也一并透传，与气泡侧同源（[IMessage.imageHeroTag]）。
  void previewImage(IMessage current) {
    final images = <String>[];
    final heroTags = <String>[];
    var initialIndex = -1;

    // messageList 是倒序（最新在前），预览按时间正序展示
    for (final message in messageList.reversed) {
      if (message.messageContentType != MessageContentType.image.code) continue;

      final url = ImageMessageBody.fromMessageBody(message.messageBody)?.path;
      if (url == null || url.isEmpty) continue;

      if (message.messageId == current.messageId) {
        initialIndex = images.length;
      }
      images.add(url);
      heroTags.add(message.imageHeroTag);
    }

    if (initialIndex == -1) return;

    Get.toNamed(
      '${Routes.HOME}${Routes.PHOTO_PREVIEW}',
      arguments: {
        'images': images,
        'heroTags': heroTags,
        'index': initialIndex,
      },
    );
  }

  static const _historySyncLimit = 100;

  Future<void> _syncHistoryForChat(Chats chat) async {
    final sessionId = await SessionIdResolver.resolve(chat, userId.value);
    if (sessionId == null || sessionId.isEmpty) {
      Get.log('⚠️ 会话 ${chat.chatId} 缺少 sessionId，跳过历史同步');
      return;
    }

    final parsedSessionId = int.tryParse(sessionId);
    if (parsedSessionId == null) {
      Get.log('⚠️ 无效 sessionId: $sessionId');
      return;
    }

    // 游标语义是「已完整同步到哪」，不是「见过的最大 sequence」——实时消息先落库不会顶高它，
    // 所以这里可以放心走增量，不需要「首轮全量」之类的规避手段（见 [Chats.syncedUpTo]）。
    // lucky-client 侧同口径（Rust `message_sync_cursor` 表）。
    var minSequence = chat.syncedUpTo;
    var syncedForOpenChat = false;

    while (true) {
      // userId 是后端 MessageHistoryQueryDto 的必填字段，用于校验请求者确为会话参与者（防 IDOR）
      final request = {
        'chatType': ApiResponse.toHistoryChatType(chat.chatType),
        'sessionId': parsedSessionId,
        'userId': userId.value,
        'minSequence': minSequence,
        'limit': _historySyncLimit,
      };

      final response = chat.chatType == MessageType.singleMessage.code
          ? await apiService.getSingleMessageList(request)
          : await apiService.getGroupMessageList(request);

      if (!response.isSuccess) {
        Get.log('⚠️ 会话 ${chat.chatId} 历史拉取失败: ${response.message}');
        if (response.isConnectionFailure) {
          BackendReachability.invalidate();
        }
        return;
      }

      final messages = response.data ?? [];
      Get.log(
          '📥 会话 ${chat.chatId} 拉历史: minSequence=$minSequence 返回 ${messages.length} 条 (session=$parsedSessionId)');
      if (messages.isEmpty) break;

      // 整页批量落库：撤回等特殊语义(需改写/清理原消息)仍逐条走 _persistMessage(历史中少见)，
      // 其余普通消息合并进一次 MessageStore.putAll(基表+FTS 一次事务提交)，替代逐条 N 次往返。
      final batchable = <IMessage>[];
      for (final message in messages) {
        final enriched =
            MessageNormalizer.enrichWithChat(message, chat, userId.value);
        if (MessageNormalizer.isRecall(enriched)) {
          await _persistMessage(enriched);
        } else {
          batchable.add(enriched);
        }
      }
      await MessageStore.putAll(db, batchable, userId.value);

      final latest = _latestMessage(messages);
      if (latest != null) {
        await _dispatchIngest(
          MessageNormalizer.enrichWithChat(latest, chat, userId.value),
          chatHint: chat,
          fromHistorySync: true,
        );
      }

      final current = getCurrentChat?.call();
      if (current?.chatId == chat.chatId) {
        syncedForOpenChat = true;
      }

      // 本页消息已全部落库，游标才能推进——顺序不能反：先推游标后落库，中途崩溃就留下永久空洞。
      // 逐页落盘而不是等整轮结束：后续页失败/断网时，已证明完整的区间不必重来。
      final pageMax = messages
          .map((m) => m.sequence)
          .fold<int>(minSequence, (prev, seq) => seq > prev ? seq : prev);
      if (pageMax > minSequence) {
        minSequence = pageMax;
        await db.chatsDao.advanceSyncedUpTo(chat.chatId, minSequence);
        chat.syncedUpTo = minSequence;
      }

      if (messages.length < _historySyncLimit) break;
    }

    // 只在用户还停在最新一屏时才刷新列表；已经向上翻过历史就别把他拽回底部
    if (syncedForOpenChat && messageList.length <= pageSize) {
      await loadMessages(chat, loadMore: false);
    }
  }

  Future<void> _dispatchIngest(
    IMessage message, {
    Chats? chatHint,
    bool fromHistorySync = false,
  }) async {
    if (onIngest != null) {
      await onIngest!(message,
          chatHint: chatHint, fromHistorySync: fromHistorySync);
    }
  }

  IMessage? _latestMessage(List<IMessage> messages) {
    if (messages.isEmpty) return null;
    return messages.reduce(
      (a, b) => a.sequence >= b.sequence ? a : b,
    );
  }

  Chats? Function()? getCurrentChat;

  /// 按对端 ID 查会话（重发时消息可能来自已关闭的会话）
  Future<Chats?> Function(String targetId, int chatType)? findChatByTargetId;

  Future<void> Function(
    IMessage message, {
    Chats? chatHint,
    bool fromHistorySync,
  })? onIngest;

  // ==================== 本地持久化与列表合并 ====================

  Future<void> _persistMessage(IMessage message) async {
    if (MessageNormalizer.isRecall(message)) {
      final recalledId = MessageNormalizer.recalledMessageId(message);
      if (recalledId == null || recalledId.isEmpty) return;
      final index = messageList.indexWhere((m) => m.messageId == recalledId);
      if (index != -1) {
        final operator =
            RecallMessageBody.fromMessageBody(message.messageBody)?.operatorId;
        await MessageStore.put(
          db,
          _recalledPlaceholder(messageList[index], operatorId: operator),
          userId.value,
        );
      } else if (message.messageType != MessageType.messageOperation.code) {
        // 历史接口返回的是已经被改写为 453 的原记录，可直接保留为撤回占位。
        await MessageStore.put(db, message, userId.value);
      } else {
        // WS 操作帧不属于会话记录；当前窗口又没有原消息，只清理可能残留的正文。
        await _deleteRecalledById(recalledId);
      }
      return;
    }

    if (message.messageId.isEmpty) {
      Get.log('⚠️ 跳过无 messageId 的消息持久化');
      return;
    }

    // 一律走 MessageStore：它保证基表与全文索引同进同退（别改回直接调 DAO）
    await MessageStore.put(db, message, userId.value);
  }

  Future<void> _deleteMessageById(String messageId, int messageType) async {
    await MessageStore.deleteById(db, messageId, messageType);
  }

  /// 冷启动兜底：把上次进程被杀时残留的「发送中」放回排队。
  ///
  /// 那些消息的 HTTP 请求随进程一起没了，永远不会再有结果——不处理的话它们会永远
  /// 转着圈。归到「排队中」而不是「失败」：它们跟服务端拒绝没有关系，
  /// 应该在下次有网时自动重试，而不是让用户一条条点重发。
  Future<void> requeueStaleSending() async {
    if (userId.isEmpty) return;
    await db.singleMessageDao.requeueStaleSending(userId.value);
    await db.groupMessageDao.requeueStaleSending(userId.value);
  }

  /// 撤回：把被撤回的那条从本地抹掉（撤回信令只带 messageId、不带会话类型）。
  Future<void> _deleteRecalledById(String recalledId) async {
    await MessageStore.deleteByIdUnknownType(db, recalledId);
  }

  /// 内存中保留的最大消息数。
  ///
  /// 列表按时间倒序（最新在前），超出的是最旧的一批——它们已经落库，向上滚动时会重新分页读回来。
  /// 不设上限的话，长会话里 [messageList] 会无限增长：每条新消息的去重与定位都是 O(n) 扫描，
  /// 越聊越卡，内存也一直涨。
  static const int _maxInMemoryMessages = 300;

  /// 将消息合并进当前打开会话的 [messageList]（同控制器内更新，保证 Obx 刷新）
  void _mergeIntoOpenList(IMessage message, Chats chat) {
    final current = getCurrentChat?.call();
    if (!MessageNormalizer.isSameChat(current, chat)) return;

    if (MessageNormalizer.isRecall(message)) {
      final recalledId = MessageNormalizer.recalledMessageId(message);
      if (recalledId != null && recalledId.isNotEmpty) {
        final index = messageList.indexWhere((m) => m.messageId == recalledId);
        if (index != -1) {
          final operator =
              RecallMessageBody.fromMessageBody(message.messageBody)
                  ?.operatorId;
          messageList[index] =
              _recalledPlaceholder(messageList[index], operatorId: operator);
        } else if (message.messageType != MessageType.messageOperation.code) {
          messageList.add(message);
          messageList.sort(MessageOrdering.descending);
        }
      }
      return;
    }

    if (message.messageId.isNotEmpty &&
        messageList.any((m) => m.messageId == message.messageId)) {
      return;
    }

    // 自己发的消息可能同时经「HTTP 回包」和「WS 广播（多端同步）」两条路回来：
    // 本地 pending 用 tempId，回来的带正式 messageId——只按 messageId 去重对不上，会重复。
    // 用服务端回显的 messageTempId 对齐本地 pending（其 messageTempId / messageId 都是 tempId），
    // 命中则就地替换成正式消息，不新增。别人的消息带的是对方 tempId，匹配不到本地 pending，不受影响。
    final tempId = message.messageTempId;
    if (tempId != null && tempId.isNotEmpty) {
      final pendingIdx = messageList.indexWhere(
        (m) => m.messageTempId == tempId || m.messageId == tempId,
      );
      if (pendingIdx != -1) {
        final old = messageList[pendingIdx];
        messageList[pendingIdx] = message;
        // 旧行若还是 tempId 主键、新行是正式 messageId，清掉库里的 tempId 行，
        // 避免重进会话时 DB 里同时读到临时行 + 正式行（fire-and-forget，不阻塞渲染）。
        if (old.messageId.isNotEmpty && old.messageId != message.messageId) {
          unawaited(_deleteMessageById(old.messageId, old.messageType));
        }
        return;
      }
    }

    // 按 [MessageOrdering] 定位（队首为最新）。绝大多数消息都是最新的，先试队首，不用扫全表。
    if (messageList.isEmpty ||
        MessageOrdering.descending(message, messageList.first) <= 0) {
      messageList.insert(0, message);
    } else {
      var insertAt = messageList.length;
      for (var i = 0; i < messageList.length; i++) {
        if (MessageOrdering.descending(message, messageList[i]) <= 0) {
          insertAt = i;
          break;
        }
      }
      messageList.insert(insertAt, message);
    }

    // 裁掉尾部（最旧）的溢出部分。用 removeRange 一次性删完，
    // 逐个 removeLast 会触发 N 次 Rx 通知。
    if (messageList.length > _maxInMemoryMessages) {
      messageList.removeRange(_maxInMemoryMessages, messageList.length);
    }
  }
}
