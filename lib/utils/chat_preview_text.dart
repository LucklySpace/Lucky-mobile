import 'dart:convert';

import '../constants/app_message.dart';

/// 会话列表最后一条消息摘要：API / WS / 本地库可能为纯文本或 messageBody JSON
class ChatPreviewText {
  ChatPreviewText._();

  /// 写入本地库前规范化（fromJson / 收消息 / 同步均会调用）
  static String? parse(dynamic raw, {int? messageContentType}) {
    if (raw == null) return null;
    final text = format(
      raw is String ? raw : _stringify(raw),
      messageContentType: messageContentType,
    );
    return text.isEmpty ? null : text;
  }

  /// 列表展示（兼容库里仍存 JSON 的旧数据）
  static String format(String? stored, {int? messageContentType}) {
    if (stored == null || stored.isEmpty) return '';

    final trimmed = stored.trim();
    if (_looksLikeJson(trimmed)) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          return _fromBodyMap(decoded, messageContentType);
        }
        if (decoded is Map) {
          return _fromBodyMap(
            Map<String, dynamic>.from(decoded),
            messageContentType,
          );
        }
      } catch (_) {
        // 非合法 JSON，原样返回
      }
    }

    if (messageContentType != null) {
      final label = _labelForContentType(messageContentType);
      if (label != null && trimmed == stored) {
        return label;
      }
    }
    return trimmed;
  }

  static bool _looksLikeJson(String value) {
    return value.startsWith('{') || value.startsWith('[');
  }

  static String _stringify(dynamic raw) {
    if (raw is Map) {
      return jsonEncode(raw);
    }
    return raw.toString();
  }

  static String _fromBodyMap(
    Map<String, dynamic> map, [
    int? messageContentType,
  ]) {
    final text = map['text']?.toString();
    if (text != null && text.isNotEmpty) {
      return text;
    }

    final type = messageContentType != null
        ? MessageContentType.fromCode(messageContentType)
        : null;

    switch (type) {
      case MessageContentType.image:
        return '[图片]';
      case MessageContentType.video:
        return '[视频]';
      case MessageContentType.audio:
        return '[语音]';
      case MessageContentType.sticker:
        return '[表情]';
      case MessageContentType.callRecord:
        return '[通话]';
      case MessageContentType.mergeMessage:
        return '[聊天记录]';
      case MessageContentType.file:
        return '[文件]';
      case MessageContentType.location:
        return '[位置]';
      case MessageContentType.inviteToGroup:
      case MessageContentType.joinApproveGroup:
        return '[群邀请]';
      case MessageContentType.recallMessage:
        return '[撤回消息]';
      case MessageContentType.text:
        return '';
      default:
        break;
    }

    if (map['path'] != null || map['url'] != null || map['thumbPath'] != null) {
      return '[图片]';
    }
    if (map['duration'] != null && map['waveform'] != null) {
      return '[语音]';
    }
    if (map['latitude'] != null || map['longitude'] != null) {
      return '[位置]';
    }
    if (map['fileName'] != null) {
      return '[文件]';
    }
    if (map['groupId'] != null || map['requestId'] != null) {
      return '[群邀请]';
    }

    return _labelForContentType(messageContentType) ?? '[消息]';
  }

  static String? _labelForContentType(int? code) {
    if (code == null) return null;
    switch (MessageContentType.fromCode(code)) {
      case MessageContentType.image:
        return '[图片]';
      case MessageContentType.video:
        return '[视频]';
      case MessageContentType.audio:
        return '[语音]';
      case MessageContentType.sticker:
        return '[表情]';
      case MessageContentType.callRecord:
        return '[通话]';
      case MessageContentType.mergeMessage:
        return '[聊天记录]';
      case MessageContentType.file:
        return '[文件]';
      case MessageContentType.location:
        return '[位置]';
      case MessageContentType.inviteToGroup:
      case MessageContentType.joinApproveGroup:
        return '[群邀请]';
      case MessageContentType.recallMessage:
        return '[撤回消息]';
      case MessageContentType.text:
        return null;
      default:
        return null;
    }
  }
}
