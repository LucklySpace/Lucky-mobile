import '../models/message_receive.dart';

/// 解析 WS 1006 消息操作 payload
class MessageActionHandler {
  MessageActionHandler._();

  static String? parseRecalledMessageId(dynamic data) {
    if (data is! Map) return null;

    final map = Map<String, dynamic>.from(data);
    final topLevel = map['messageId']?.toString();
    if (topLevel != null && topLevel.isNotEmpty) {
      return topLevel;
    }

    final body = map['messageBody'];
    if (body is Map) {
      return RecallMessageBody.fromJson(
        Map<String, dynamic>.from(body),
      ).messageId;
    }

    return null;
  }

  static EditMessageBody? parseEdit(dynamic data) {
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    final body = map['messageBody'];
    if (body is! Map) return null;
    final edit = EditMessageBody.fromJson(Map<String, dynamic>.from(body));
    return edit.messageId?.isNotEmpty == true ? edit : null;
  }
}
