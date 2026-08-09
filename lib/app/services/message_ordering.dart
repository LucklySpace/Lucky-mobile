import '../models/message_receive.dart';

/// 会话内消息排序的**唯一口径**。
///
/// ## 顺序的真相是 sequence，不是 messageTime
///
/// 服务端按会话分配单调递增的 `sequence`（Redis `im:message:session:sequence:{sessionId}`，
/// 见 `MessageServiceImpl.nextSequence`），它是会话内先后顺序的**唯一权威**。
/// `messageTime` 不是：本端乐观消息打的是**设备时钟**（`DateTime.now()`），服务端消息打的是
/// **服务端时钟**（`System.currentTimeMillis()`）——两个时钟混排，设备快慢几秒就会让自己的消息
/// 和对方的消息交叉错位；同毫秒还会因 Dart `List.sort` 不稳定而每次重建都跳动。
/// 故 `messageTime` 只用于**展示**和**跨会话**排序。
///
/// ## 两条铁律
///
/// 1. **sequence 只在同一会话内可比。** 它是每会话独立的计数器，跨会话比较毫无意义。
///    跨会话的列表（搜索结果、会话列表、待发队列）必须继续用 `messageTime`。
/// 2. **本端乐观消息恒排在最后。** 它还没有服务端 sequence，但它就是用户刚发的、最新的那条，
///    必须显示在底部；服务端回包后换成真实 sequence 归位。
///
/// ## 为什么用「哨兵」而不是 0
///
/// 移动端**会把乐观占位落库**（失败的消息必须留在库里，否则重启后连哪条没发出去都看不到）。
/// 若占位用 `sequence = 0`，SQL 就得写成
/// `ORDER BY (sequence <= 0) DESC, sequence DESC, ...` 把它捞到最新一端 —— 而这个**表达式让
/// SQLite 无法用索引服务排序**，即便索引完美命中也必然退回临时 B 树（实测如此）。
///
/// 改用 [pendingSequenceBase] + 本地时间作哨兵后，占位天然大于任何服务端序号，
/// `ORDER BY sequence DESC` 单列即可，`(peerId, sequence)` / `(ownerId, groupId, sequence)`
/// 索引可直接出序，零排序。哨兵内部按本地时间递增，多条待发消息保持发出顺序。
///
/// 注意 lucky-client（桌面端）**不需要**这个约定：它的乐观占位只进内存、不落库
/// （见 `insertOptimisticMessage`），故其内存侧 `upsertOrderedWindowed` 仍以 `sequence===0`
/// 表示占位。两端**观察到的顺序一致**，只是占位的表示不同——差异源自「是否落库」这个真实分歧。
class MessageOrdering {
  const MessageOrdering._();

  /// 本端乐观消息的 sequence 哨兵基数：`哨兵 = pendingSequenceBase + 本地毫秒时间戳`。
  ///
  /// 取 `1 << 62`：服务端 sequence 是**每会话**的计数器（现实中远不及 1e9），永远碰不到这里；
  /// 而 `base + 毫秒时间戳(约 1.7e12)` 也远不会溢出 int64（上限约 9.2e18）。
  static const int pendingSequenceBase = 1 << 62;

  /// 本端乐观消息的哨兵 sequence：恒大于任何服务端序号，故按 sequence 排序时天然在最后；
  /// 内部按本地时间递增，多条待发消息保持发出顺序。
  static int pendingSequenceFor(int messageTime) =>
      pendingSequenceBase + messageTime;

  /// 是否为「尚未拿到服务端 sequence」的本端乐观消息。
  static bool isPending(IMessage m) => m.sequence >= pendingSequenceBase;

  /// 会话内**升序**（旧 → 新）比较器：单看 sequence。
  ///
  /// 「乐观消息排最后、且彼此按发出时间」不需要特判——哨兵（base + 本地时间）已经内含这两条性质。
  /// 与 SQL 侧的 `ORDER BY sequence DESC` 是**同一个**排序键，内存与 DB 因此不会错位。
  ///
  /// 末尾用 messageId 兜底，使排序**稳定**：Dart 的 `List.sort` 不保证稳定，
  /// 等价键会让列表每次重建都跳动。
  static int ascending(IMessage a, IMessage b) {
    final primary = a.sequence.compareTo(b.sequence);
    return primary != 0 ? primary : a.messageId.compareTo(b.messageId);
  }

  /// 会话内**降序**（新 → 旧）比较器：内存 `messageList` 即以此序维护（队首为最新）。
  static int descending(IMessage a, IMessage b) => ascending(b, a);
}
