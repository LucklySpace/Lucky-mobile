import '../../config/app_config.dart';

/// 搜索结果里的一条「会话聊天记录」（对齐微信：一个会话一行，而不是把命中消息平铺）。
///
/// 微信的聊天记录结果是**按会话聚合**的：命中 1 条时直接显示那条消息的摘要，
/// 命中多条时显示「共 N 条相关聊天记录」，点进去才看到会话内的逐条命中。
class MessageSearchResult {
  /// 会话身份：单聊为对端 id，群聊为群 id。
  final String conversationId;

  /// 会话类型（`MessageType.singleMessage.code` / `groupMessage.code`）。
  final int chatType;

  /// 会话展示名（单聊为好友备注/昵称，群聊为群名）。
  final String name;

  /// 会话头像。
  final String? avatar;

  /// 该会话内命中的**总条数**。来自 SQL 的 `COUNT(*)`，不是「已加载条数」——
  /// 12535 条命中不该为了显示一个数字把 12535 行读进内存。
  final int matchCount;

  /// 最新一条命中消息的正文（命中 1 条时直接展示它并高亮）。
  final String previewText;

  /// 最新一条命中消息的时间（用于右上角时间与跨会话排序）。
  final int messageTime;

  const MessageSearchResult({
    required this.conversationId,
    required this.chatType,
    required this.name,
    required this.avatar,
    required this.matchCount,
    required this.previewText,
    required this.messageTime,
  });

  /// 是否只命中一条——决定副标题显示「消息摘要」还是「共 N 条相关聊天记录」。
  bool get isSingleHit => matchCount <= 1;

  String get fullAvatar => AppConfig.getFullUrl(avatar);

  @override
  String toString() =>
      'MessageSearchResult($name, count: $matchCount, type: $chatType)';
}
