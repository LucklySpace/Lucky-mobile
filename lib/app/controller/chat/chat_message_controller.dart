import 'dart:io';

import 'package:dio/dio.dart' as dio;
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
import '../../services/message_normalizer.dart';
import '../../services/session_id_resolver.dart';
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

  final int pageSize = AppConstants.defaultPageSize;
  int _currentPage = 0;

  void clear() {
    messageList.clear();
    _currentPage = 0;
  }

  /// 清空当前会话聊天记录后重置列表状态（不重新拉取历史）
  void resetOpenChatAfterClear(Chats chat) {
    final current = getCurrentChat?.call();
    if (!MessageNormalizer.isSameChat(current, chat)) return;

    messageList.clear();
    _currentPage = 0;
    hasMoreMessages.value = false;
    isLoadingMore.value = false;
  }

  Future<void> loadMessages(Chats chat, {bool loadMore = false}) async {
    if (!loadMore) {
      if (isLoadingMore.value) return;
      messageList.clear();
      _currentPage = 0;
      hasMoreMessages.value = true;
    } else if (isLoadingMore.value || !hasMoreMessages.value) {
      return;
    }

    try {
      isLoadingMore.value = true;
      final messageType = MessageType.fromCode(chat.chatType);
      List<IMessage> newMessages = [];

      if (messageType == MessageType.singleMessage) {
        final owner =
            userId.value.isNotEmpty ? userId.value : chat.ownerId;
        final messages = await db.singleMessageDao.getMessagesByPage(
          owner,
          chat.toId,
          pageSize,
          _currentPage * pageSize,
        );
        newMessages = messages?.map(IMessage.fromSingleMessage).toList() ?? [];
      } else if (messageType == MessageType.groupMessage) {
        final messages = await db.groupMessageDao.getMessagesByPage(
          userId.value,
          chat.toId,
          pageSize,
          _currentPage * pageSize,
        );
        newMessages = messages?.map(IMessage.fromGroupMessage).toList() ?? [];
      }

      hasMoreMessages.value = newMessages.length >= pageSize;
      messageList.addAll(newMessages);
      _currentPage++;
    } catch (e) {
      ErrorHandler.handle(AppException('加载消息列表失败', details: e));
    } finally {
      isLoadingMore.value = false;
    }
  }

  /// 发送文本消息
  Future<void> sendTextMessage(String text, [Chats? chat]) async {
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
    );
  }

  /// 发送图片消息（先上传图片再发送）
  Future<void> sendImageMessage(File file, [Chats? chat]) async {
    final targetChat = _resolveChat(chat);
    if (targetChat == null) return;

    try {
      // 1. 上传图片
      final identifier = file.path.hashCode.abs().toString();
      final fileName = file.path.split('/').last;
      final formData = dio.FormData.fromMap({
        'file': await dio.MultipartFile.fromFile(file.path, filename: fileName),
      });
      final uploadRes = await apiService.uploadImage(identifier, formData);
      if (!uploadRes.isSuccess || uploadRes.data == null) {
        throw BusinessException(uploadRes.message);
      }

      final url = (uploadRes.data!['url'] ?? uploadRes.data!['path'] ?? '').toString();
      if (url.isEmpty) throw BusinessException('图片上传失败');

      // 2. 发送消息
      await _sendMessage(
        body: ImageMessageBody(
          path: url,
          name: fileName,
          size: (await file.length()).toInt(),
        ),
        contentType: MessageContentType.image.code,
        chatOverride: targetChat,
      );
    } catch (e) {
      showError(e);
    }
  }

  // ==================== 发送核心 ====================

  /// 通用消息发送：校验 → 构建请求 → 调用 API → 入库
  Future<void> _sendMessage({
    required dynamic body,
    required int contentType,
    Chats? chatOverride,
  }) async {
    if (!ensureUserId()) return;

    final chat = _resolveChat(chatOverride);
    if (chat == null) return;

    try {
      final params = IMessage.buildRequest(
        fromId: userId.value,
        targetId: chat.toId,
        messageType: chat.chatType,
        body: body,
        contentType: contentType,
      );

      final res = chat.chatType == MessageType.singleMessage.code
          ? await apiService.sendSingleMessage(params)
          : await apiService.sendGroupMessage(params);

      if (!res.isSuccess) {
        throw BusinessException(
            res.message.isNotEmpty ? res.message : '消息发送失败');
      }
      if (res.data != null) {
        final sent = MessageNormalizer.enrichWithChat(
            res.data!, chat, userId.value);
        await _dispatchIngest(sent, chatHint: chat);
        await _ensureOpenChatShowsMessage(sent, chat);
      }
      Get.log('✅ 消息发送成功');
    } catch (e) {
      showError(e);
    }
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

    try {
      final payload = {
        'action': {
          'fromId': userId.value,
          'messageTempId': message.messageTempId ?? '',
          'messageId': messageId,
          'messageTime': DateTime.now().millisecondsSinceEpoch,
          'messageType': message.messageType,
          'messageContentType': MessageContentType.recallMessage.code,
          'messageBody': RecallMessageBody(
            messageId: messageId,
            operatorId: userId.value,
            recallTime: DateTime.now().millisecondsSinceEpoch,
            chatType: message.messageType,
          ).toJson(),
        },
      };

      final res = await apiService.recallMessage(payload);

      if (res.isSuccess) {
        showSuccess('消息已撤回');
        await _deleteMessageFromDb(message);
        messageList.removeWhere((m) => m.messageId == messageId);
        messageList.refresh();
      } else {
        throw BusinessException(res.message);
      }
    } catch (e) {
      showError('撤回消息失败: $e');
    }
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

      final replayRes = await apiService.replayOfflineMessages({
        'userId': userId.value,
      });
      if (!replayRes.isSuccess) {
        Get.log('⚠️ 离线消息补发: ${replayRes.message}');
        if (replayRes.isConnectionFailure) {
          BackendReachability.invalidate();
          return;
        }
      }

      final chats = await db.chatsDao.getAllChats(userId.value) ?? [];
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
    } catch (err) {
      Get.log('❌ 消息持久化失败: $err');
    }
    _mergeIntoOpenList(dto, chat);
  }

  /// WS 1006 / 远程撤回
  Future<void> applyRemoteRecall(String recalledMessageId) async {
    if (recalledMessageId.isEmpty) return;

    await _deleteRecalledById(recalledMessageId);

    messageList.removeWhere((m) => m.messageId == recalledMessageId);
    messageList.refresh();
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
    messageList.refresh();

    try {
      await _persistMessage(message);
    } catch (err) {
      Get.log('❌ 消息更新失败: $err');
    }
  }

  void previewImage(String currentUrl) {
    if (currentUrl.isEmpty) return;

    final imageMessages = messageList
        .where((m) => m.messageContentType == MessageContentType.image.code)
        .toList();

    final imageUrls = imageMessages.reversed
        .map((m) => ImageMessageBody.fromMessageBody(m.messageBody)?.path ?? '')
        .where((url) => url.isNotEmpty)
        .toList();

    final initialIndex = imageUrls.indexOf(currentUrl);

    if (initialIndex != -1) {
      Get.toNamed(
        '${Routes.HOME}${Routes.PHOTO_PREVIEW}',
        arguments: {
          'images': imageUrls,
          'index': initialIndex,
        },
      );
    }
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

    var minSequence = await _getLocalMaxSequence(chat);
    var syncedForOpenChat = false;

    while (true) {
      final request = {
        'chatType': ApiResponse.toHistoryChatType(chat.chatType),
        'sessionId': parsedSessionId,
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
      if (messages.isEmpty) break;

      for (final message in messages) {
        final enriched =
            MessageNormalizer.enrichWithChat(message, chat, userId.value);
        await _persistMessage(enriched);
      }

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

      if (messages.length < _historySyncLimit) break;

      minSequence = messages
          .map((m) => m.sequence)
          .fold<int>(minSequence, (prev, seq) => seq > prev ? seq : prev);
    }

    if (syncedForOpenChat && _currentPage <= 1) {
      await loadMessages(chat, loadMore: false);
    }
  }

  Future<void> _dispatchIngest(
    IMessage message, {
    Chats? chatHint,
    bool fromHistorySync = false,
  }) async {
    if (onIngest != null) {
      await onIngest!(message, chatHint: chatHint, fromHistorySync: fromHistorySync);
    }
  }

  IMessage? _latestMessage(List<IMessage> messages) {
    if (messages.isEmpty) return null;
    return messages.reduce(
      (a, b) => a.sequence >= b.sequence ? a : b,
    );
  }

  Future<int> _getLocalMaxSequence(Chats chat) async {
    if (chat.chatType == MessageType.singleMessage.code) {
      return db.singleMessageDao.getMaxSequence(
        chat.ownerId,
        chat.toId,
      );
    }

    return db.groupMessageDao.getMaxSequence(
      userId.value,
      chat.toId,
    );
  }

  Chats? Function()? getCurrentChat;
  Future<void> Function(
    IMessage message, {
    Chats? chatHint,
    bool fromHistorySync,
  })? onIngest;

  // ==================== 本地持久化与列表合并 ====================

  Future<void> _persistMessage(IMessage message) async {
    if (MessageNormalizer.isRecall(message)) {
      await _deleteRecalledMessage(message);
      return;
    }

    if (message.messageId.isEmpty) {
      Get.log('⚠️ 跳过无 messageId 的消息持久化');
      return;
    }

    if (message.isSingleMessage) {
      await db.singleMessageDao.upsertMessage(
        IMessage.toSingleMessage(message, userId.value),
      );
    } else if (message.isGroupMessage) {
      await db.groupMessageDao.upsertMessage(
        IMessage.toGroupMessage(message, userId.value),
      );
    }
  }

  Future<void> _deleteMessageFromDb(IMessage message) async {
    final messageId = message.messageId;
    if (messageId.isEmpty) return;

    if (message.isSingleMessage) {
      await db.singleMessageDao.deleteByMessageId(messageId);
    } else if (message.isGroupMessage) {
      await db.groupMessageDao.deleteByMessageId(messageId);
    }
  }

  Future<void> _deleteRecalledMessage(IMessage recallMessage) async {
    final recalledId = MessageNormalizer.recalledMessageId(recallMessage);
    if (recalledId == null || recalledId.isEmpty) return;
    await _deleteRecalledById(recalledId);
  }

  Future<void> _deleteRecalledById(String recalledId) async {
    await db.singleMessageDao.deleteByMessageId(recalledId);
    await db.groupMessageDao.deleteByMessageId(recalledId);
  }

  /// 将消息合并进当前打开会话的 [messageList]（同控制器内更新，保证 Obx 刷新）
  void _mergeIntoOpenList(IMessage message, Chats chat) {
    final current = getCurrentChat?.call();
    if (!MessageNormalizer.isSameChat(current, chat)) return;

    if (MessageNormalizer.isRecall(message)) {
      final recalledId = MessageNormalizer.recalledMessageId(message);
      if (recalledId != null && recalledId.isNotEmpty) {
        messageList.removeWhere((m) => m.messageId == recalledId);
        messageList.refresh();
      }
      return;
    }

    if (message.messageId.isNotEmpty &&
        messageList.any((m) => m.messageId == message.messageId)) {
      return;
    }

    final messageTime = message.messageTime;
    if (messageList.isEmpty || messageTime >= messageList.first.messageTime) {
      messageList.insert(0, message);
    } else {
      var insertAt = messageList.length;
      for (var i = 0; i < messageList.length; i++) {
        if (messageTime >= messageList[i].messageTime) {
          insertAt = i;
          break;
        }
      }
      messageList.insert(insertAt, message);
    }
    messageList.refresh();
  }
}
