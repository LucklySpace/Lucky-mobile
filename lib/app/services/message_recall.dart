import '../../constants/app_message.dart';
import '../models/chats.dart';
import '../models/message_receive.dart';

/// 撤回消息的请求体构造（对齐后端 `IMessageAction` 与 lucky-client `utils/messageRecall.ts`）。
///
/// 后端 `MessageServiceImpl.validateMessageAction` 有两条硬校验，构造时必须满足：
/// 1. `messageType` 只能是 [MessageType.messageOperation]（1006）——传原消息的 1000/1001 会被直接拒绝；
/// 2. `toId` 与 `groupId` 至少有一个，否则「消息操作目标不能为空」。
///
/// 消息体走 `@JsonTypeInfo(EXTERNAL_PROPERTY = messageContentType)` 多态解析，
/// 内容类型固定为 [MessageContentType.recallMessage]（453）。
class MessageRecall {
  MessageRecall._();

  /// 构造撤回操作载荷。
  ///
  /// [chat] 为当前打开的会话，仅在消息自身缺少路由字段时用于兜底补全。
  /// 无法确定撤回目标时抛 [ArgumentError]（宁可不发，也不发一个必定 400 的请求）。
  static Map<String, dynamic> buildActionPayload({
    required IMessage message,
    required String operatorId,
    Chats? chat,
    String? reason,
    int? recallTime,
    int? now,
  }) {
    final operator = operatorId.trim();
    if (operator.isEmpty) {
      throw ArgumentError('缺少操作人 ID');
    }

    final targetMessageId = message.messageId.trim();
    if (targetMessageId.isEmpty) {
      throw ArgumentError('缺少被撤回的 messageId');
    }

    final timestamp = now ?? DateTime.now().millisecondsSinceEpoch;
    final target = _resolveTarget(message, operator, chat);

    return {
      'fromId': operator,
      if (target.toId != null) 'toId': target.toId,
      if (target.groupId != null) 'groupId': target.groupId,
      'messageTempId': 'recall-$targetMessageId-$timestamp',
      'messageTime': timestamp,
      'messageType': MessageType.messageOperation.code,
      'messageContentType': MessageContentType.recallMessage.code,
      'messageBody': RecallMessageBody(
        messageId: targetMessageId,
        operatorId: operator,
        reason: reason,
        recallTime: recallTime ?? timestamp,
        chatId: target.chatId,
        chatType: target.chatType,
      ).toJson(),
    };
  }

  static bool _isGroupRecall(IMessage message, Chats? chat) {
    if (message.messageType == MessageType.groupMessage.code) return true;
    if (_nonEmpty(message.groupId) != null) return true;
    return chat?.chatType == MessageType.groupMessage.code;
  }

  static _RecallTarget _resolveTarget(
    IMessage message,
    String operatorId,
    Chats? chat,
  ) {
    if (_isGroupRecall(message, chat)) {
      final groupId = _nonEmpty(message.groupId) ?? _nonEmpty(chat?.toId);
      if (groupId == null) {
        throw ArgumentError('撤回群消息缺少 groupId');
      }
      return _RecallTarget(
        groupId: groupId,
        chatId: groupId,
        chatType: MessageType.groupMessage.code,
      );
    }

    // 单聊撤回的 toId 是「会话对端」：自己发的消息取 toId，收到的消息取 fromId，
    // 都拿不到时回退当前单聊会话的对端。
    final candidates = <String?>[
      _nonEmpty(message.toId),
      _nonEmpty(message.fromId),
      chat?.chatType == MessageType.singleMessage.code
          ? _nonEmpty(chat?.toId)
          : null,
    ];
    final toId = candidates.firstWhere(
      (id) => id != null && id != operatorId,
      orElse: () => _nonEmpty(message.toId),
    );
    if (toId == null) {
      throw ArgumentError('撤回单聊消息缺少 toId');
    }

    return _RecallTarget(
      toId: toId,
      chatId: toId,
      chatType: MessageType.singleMessage.code,
    );
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

class _RecallTarget {
  final String? toId;
  final String? groupId;
  final String chatId;
  final int chatType;

  const _RecallTarget({
    this.toId,
    this.groupId,
    required this.chatId,
    required this.chatType,
  });
}
