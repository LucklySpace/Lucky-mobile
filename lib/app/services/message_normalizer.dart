import '../../constants/app_message.dart';
import '../models/chats.dart';
import '../models/message_receive.dart';

/// 消息归一化：统一 WS / HTTP / 本地 DB 三种来源的字段与路由 ID
class MessageNormalizer {
  MessageNormalizer._();

  /// 比较用户 ID（兼容 int/string 形式，如 "1" 与 1）
  static bool isSameUser(String? a, String? b) {
    if (a == null || b == null || a.isEmpty || b.isEmpty) return false;
    if (a == b) return true;
    final ia = int.tryParse(a);
    final ib = int.tryParse(b);
    if (ia != null && ib != null) return ia == ib;
    return false;
  }

  /// 归一化用户 ID 为规范形式：数值型统一成十进制字符串（兼容 "01"/"1"、"+1"/"1" 等），
  /// 非数值原样返回。用作成员 map 的键与查询键，保证 [isSameUser] 相等的 ID 走 O(1) 直查、
  /// 不再退化成线性扫描（正常雪花 ID 本就是规范形式，此变换对其为 no-op，零风险）。
  static String canonicalUserId(String id) => int.tryParse(id)?.toString() ?? id;

  /// 单聊返回对方 ID，群聊返回 groupId
  static String? resolveTargetId(IMessage message, String currentUserId) {
    if (message.isSingleMessage) {
      if (isSameUser(message.fromId, currentUserId)) {
        final peer = _nonEmpty(message.toId);
        if (peer != null && !isSameUser(peer, currentUserId)) return peer;
        return _peerFromInviteBody(message, currentUserId);
      }
      final peer = _nonEmpty(message.fromId) ?? _nonEmpty(message.toId);
      if (peer != null && !isSameUser(peer, currentUserId)) return peer;
      return _peerFromInviteBody(message, currentUserId);
    }
    if (message.isGroupMessage) {
      return _nonEmpty(message.groupId);
    }
    return null;
  }

  static bool isFromUser(IMessage message, String currentUserId) =>
      isSameUser(message.fromId, currentUserId);

  /// 是否为同一会话（兼容 chatId 尚未对齐时的本地/服务端对象）
  static bool isSameChat(Chats? a, Chats b) {
    if (a == null) return false;
    if (a.chatId.isNotEmpty &&
        b.chatId.isNotEmpty &&
        a.chatId == b.chatId) {
      return true;
    }
    if (a.toId.isNotEmpty &&
        b.toId.isNotEmpty &&
        a.toId == b.toId &&
        a.chatType == b.chatType) {
      return true;
    }
    return a.ownerId == b.ownerId &&
        a.toId == b.toId &&
        a.chatType == b.chatType;
  }

  static bool isRecall(IMessage message) =>
      message.messageContentType == MessageContentType.recallMessage.code;

  static String? recalledMessageId(IMessage message) {
    if (!isRecall(message)) return null;
    return RecallMessageBody.fromMessageBody(message.messageBody)?.messageId;
  }

  /// 补齐历史 API 缺失的 toId / groupId
  static IMessage enrichWithChat(
    IMessage message,
    Chats chat,
    String currentUserId,
  ) {
    if (message.isSingleMessage &&
        (message.toId == null || message.toId!.isEmpty)) {
      String? peer;
      if (isSameUser(message.fromId, currentUserId)) {
        peer = chat.toId;
      } else if (message.fromId.isNotEmpty &&
          !isSameUser(message.fromId, currentUserId)) {
        peer = message.fromId;
      } else if (chat.toId.isNotEmpty &&
          !isSameUser(chat.toId, currentUserId)) {
        peer = chat.toId;
      }
      if (peer == null || peer.isEmpty || isSameUser(peer, currentUserId)) {
        return message;
      }
      return _copy(message, toId: peer);
    }

    if (message.isGroupMessage &&
        (message.groupId == null || message.groupId!.isEmpty)) {
      return _copy(message, groupId: chat.toId);
    }

    return message;
  }

  static String previewText(IMessage message) => message.getMessageBodyText();

  static String? _nonEmpty(String? value) {
    if (value == null || value.isEmpty) return null;
    return value;
  }

  /// 群邀请/入群审批类消息：toId 缺失时从 messageBody.userId 推断对方
  static String? _peerFromInviteBody(IMessage message, String currentUserId) {
    final body = message.messageBody;
    if (body is! GroupInviteMessageBody) return null;
    final userId = body.userId;
    if (userId == null || userId.isEmpty || isSameUser(userId, currentUserId)) {
      return null;
    }
    final inviterId = body.inviterId;
    if (inviterId != null &&
        inviterId.isNotEmpty &&
        !isSameUser(inviterId, currentUserId)) {
      return inviterId;
    }
    return userId;
  }

  static IMessage _copy(
    IMessage source, {
    String? toId,
    String? groupId,
  }) {
    return IMessage(
      fromId: source.fromId,
      messageTempId: source.messageTempId,
      messageId: source.messageId,
      messageContentType: source.messageContentType,
      messageBody: source.messageBody,
      messageTime: source.messageTime,
      readStatus: source.readStatus,
      sequence: source.sequence,
      extra: source.extra,
      replyMessage: source.replyMessage,
      mentionedUserIds: source.mentionedUserIds,
      mentionAll: source.mentionAll,
      toId: toId ?? source.toId,
      groupId: groupId ?? source.groupId,
      messageType: source.messageType,
    );
  }
}
