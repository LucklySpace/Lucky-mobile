import 'package:floor/floor.dart';

import '../../config/app_config.dart';
import '../../utils/api_response.dart';
import '../../utils/chat_preview_text.dart';
import '../../utils/session_id_cache.dart';
import 'base_object.dart';
import 'message_receive.dart';

/// 会话表
@Entity(tableName: 'chats', indices: [
  Index(value: ['chatId', 'name'])
])
class Chats extends BaseObject {
  /// 聊天 ID
  @primaryKey
  String chatId;

  String id;

  /// 聊天类型
  int chatType;

  /// 群/会话拥有者
  String ownerId;

  /// 会话目标 ID
  String toId;

  /// 是否静音（0 否，1 是）
  int isMute;

  /// 是否置顶（0 否，1 是）
  int isTop;

  /// 消息序列号，用于去重/排序
  int sequence;

  /// 本会话历史消息**已完整同步到**的 sequence（增量拉取的游标）。
  ///
  /// 语义是「(0, syncedUpTo] 区间的消息已全部交付到本地」，而**不是**「本地见过的最大 sequence」。
  /// 两者在乱序到达时不等价，这个区别正是丢消息的根因：实时消息 seq=7 先落库会把「最大值」顶到 7，
  /// 于是增量拉取 `sequence > 7` 把 1~6 永久跳过。故本游标**只由历史拉取推进**
  /// （拉取本身证明了区间完整），实时消息落库不推进它——除非它与游标严格相邻（见
  /// `ChatsDao.advanceSyncedUpToIfContiguous`），相邻即证明本地持有连续前缀。
  ///
  /// 服务端发号允许空洞（段式发号的块尾作废），故不能靠「连续性」判断丢失；
  /// 游标停在空洞处会由下一次拉取跨过去并推进，自愈。
  int syncedUpTo;

  /// 会话名称（如群名称或对话人昵称）
  String name;

  /// 会话头像 URL
  String avatar;

  /// 未读消息数
  int unread;

  /// 最后一条消息内容
  String? message;

  /// 最后一条消息内容类型
  int? messageContentType;

  /// 最后一条消息时间戳（毫秒）
  int messageTime;

  /// 消息草稿
  String? draft;

  Chats({
    required this.id,
    required this.chatId,
    required this.chatType,
    required this.ownerId,
    required this.toId,
    required this.isMute,
    required this.isTop,
    required this.sequence,
    this.syncedUpTo = 0,
    required this.name,
    required this.avatar,
    required this.unread,
    this.message,
    this.messageContentType,
    required this.messageTime,
    this.draft,
  });

  String get fullAvatar => AppConfig.getFullUrl(avatar);

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'chatId': chatId,
      'chatType': chatType,
      'ownerId': ownerId,
      'toId': toId,
      'isMute': isMute,
      'isTop': isTop,
      'sequence': sequence,
      'name': name,
      'avatar': avatar,
      'unread': unread,
      'message': message,
      'messageContentType': messageContentType,
      'messageTime': messageTime,
      'draft': draft,
    };
  }

  factory Chats.fromJson(Map<String, dynamic> json) {
    final messageContentType = json['messageContentType'] != null
        ? _parseIntSafely(json['messageContentType'])
        : null;
    final chat = Chats(
      id: json['id']?.toString() ?? '',
      chatId: json['chatId']?.toString() ?? '',
      chatType: _parseIntSafely(json['chatType']),
      ownerId: json['ownerId']?.toString() ?? '',
      toId: json['toId']?.toString() ?? '',
      isMute: _parseIntSafely(json['isMute']),
      isTop: _parseIntSafely(json['isTop']),
      sequence: _parseIntSafely(json['sequence']),
      name: json['name']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      unread: _parseIntSafely(json['unread']),
      message: ChatPreviewText.parse(
        _rawPreviewMessage(json['message']),
        messageContentType: messageContentType,
      ),
      messageContentType: messageContentType,
      messageTime: _parseMessageTime(json['messageTime']),
      draft: json['draft']?.toString(),
    );

    final sessionId = json['sessionId']?.toString();
    if (sessionId != null &&
        sessionId.isNotEmpty &&
        chat.chatId.isNotEmpty) {
      SessionIdCache.set(chat.chatId, sessionId);
    }

    return chat;
  }

  static String? _rawPreviewMessage(dynamic message) {
    if (message == null) return null;
    if (message is String) return message;
    if (message is Map) {
      final text = message['text'];
      if (text != null) return text.toString();
      try {
        return message.toString();
      } catch (_) {
        return null;
      }
    }
    return message.toString();
  }

  /// 列表展示用摘要（兼容本地仍存 JSON 的旧数据）
  String get displayMessage => ChatPreviewText.format(
        message,
        messageContentType: messageContentType,
      );

  /// 解析服务端下发的会话时间。
  ///
  /// 复用 [ApiResponse.parseEpochMillis]：服务端下发的无时区 ISO 串是 **UTC** 值，必须按 UTC 解，
  /// 否则在 UTC+8 的机器上会慢 8 小时。此前这里是一份独立拷贝、没做 UTC 处理，结果就是
  /// 「消息里的时间修好了，会话列表的时间还是错的」——同一个契约只能有一个实现。
  static int _parseMessageTime(dynamic value) =>
      ApiResponse.parseEpochMillis(value);

  // 添加安全的整数解析方法
  static int _parseIntSafely(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  static String? toChatMessage(IMessage dto) => ChatPreviewText.parse(
        dto.getMessageBodyText(),
        messageContentType: dto.messageContentType,
      );
}
