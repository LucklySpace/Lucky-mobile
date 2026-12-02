import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../constants/app_message.dart';
import 'message_tokenizer.dart';

/// 一条命中关键词的消息。
class MessageHit {
  final String messageId;
  final String messageBody;
  final int messageContentType;
  final int messageTime;

  /// 发送者 id（群聊里用于显示"谁说的"）。
  final String fromId;

  const MessageHit({
    required this.messageId,
    required this.messageBody,
    required this.messageContentType,
    required this.messageTime,
    required this.fromId,
  });

  /// 命中消息的纯文本（用于摘要与高亮）。解析失败时退化为空串，不抛。
  String get previewText =>
      MessageSearchIndex.plainTextOf(messageBody, messageContentType) ?? '';

  factory MessageHit._fromRow(Map<String, Object?> r) => MessageHit(
        messageId: r['messageId']?.toString() ?? '',
        messageBody: r['messageBody']?.toString() ?? '',
        messageContentType: (r['messageContentType'] as int?) ?? 0,
        messageTime: (r['messageTime'] as int?) ?? 0,
        fromId: r['fromId']?.toString() ?? '',
      );
}

/// 一个会话的聊天记录命中（对齐微信：会话 + 命中条数 + 最新一条命中消息）。
class ConversationHit {
  /// 会话身份：单聊为对端 id（`single_message.peerId`），群聊为 groupId。
  final String conversationId;

  /// 该会话内命中的**总条数**（用于「共 N 条相关聊天记录」）。
  ///
  /// 来自 SQL 的 `COUNT(*)`，**不是**已加载条数——命中上万条时不该为了显示一个数字
  /// 把上万行读进内存。
  final int matchCount;

  /// 最新一条命中消息：只命中 1 条时直接展示它的摘要。
  final MessageHit latest;

  const ConversationHit({
    required this.conversationId,
    required this.matchCount,
    required this.latest,
  });
}

/// 聊天记录全文检索索引（FTS4）。
///
/// 与 lucky-client 的 `single_message_virtual` / `group_message_virtual` 同构：
/// **写入侧先分词**（见 [MessageTokenizer]），FTS 只做 token 匹配与位置索引。
///
/// ## 为什么单独建表而不用 floor 的 @Fts4 实体
///
/// floor 生成 FTS 建表语句时会把字段的 `NOT NULL`、乃至 `PRIMARY KEY (...)` 一起塞进
/// `CREATE VIRTUAL TABLE ... USING fts4(...)`，而虚拟表的参数列表里这些是不合法/会被曲解的；
/// 且它不暴露 `notindexed=` 这类 FTS 选项。故这里手工建表（与 lucky-client 的 `ensure_fts` 同构），
/// 用 [FloorDatabase.database] 直接执行原始 SQL。
///
/// ## 只索引「有文本的消息」
///
/// 图片/文件/语音等消息体里是 URL、路径、文件名，把它们塞进索引会让搜 "http"/"png" 命中一堆图片
/// （现有实现搜的是 messageBody 的 JSON 原文，正是这个毛病）。这里只索引
/// text/markdown/richText 的正文纯文本。
class MessageSearchIndex {
  const MessageSearchIndex._();

  static const singleTable = 'single_message_index';
  static const groupTable = 'group_message_index';

  /// 有正文可供检索的消息类型（其消息体均为 `TextMessageBody`，见 `MessageBody.fromJson` 的分派）。
  static const Set<int> _textContentTypes = {
    1, // MessageContentType.text
    2, // markdown
    3, // richText
  };

  /// 幂等建表。新装与升级都调用这里（`CREATE VIRTUAL TABLE IF NOT EXISTS`）。
  ///
  /// ## FTS5 优先、FTS4 回退
  ///
  /// 带哪个 FTS 模块由**运行环境的 SQLite 构建**决定，钉死任何一个都会在某处崩：
  /// - **Android**：系统 SQLite 保证有 FTS4（Google 自家 Room 的 `@Fts4` 全 API 级别可用），
  ///   FTS5 不保证；
  /// - **iOS/macOS**：系统 SQLite 三者都有（`ENABLE_FTS3/FTS4/FTS5`）；
  /// - **Dart VM 测试环境**：`sqlite3` 包用 native assets 自编译，**只有 FTS5**——
  ///   钉死 FTS4 会让这套逻辑连自动化测试都跑不起来。
  ///
  /// 只有**建表语法**有差异（`UNINDEXED` vs `notindexed=`）；查询层完全共用——
  /// [MessageTokenizer.buildMatch] 产出的表达式在两个引擎上语义一致（已实测）。
  ///
  /// 免索引列（messageId/ownerId）既省体积，也使**不限定列**的 MATCH 天然只搜 tokens——
  /// 这是必需的：FTS3/4 的 `列名:` 前缀只能限定单 token、**不能限定短语**
  /// （`tokens:"你 好"` 查不出东西），而我们的查询正是短语。
  static Future<void> ensureTables(DatabaseExecutor db) async {
    for (final table in [singleTable, groupTable]) {
      try {
        await db.execute(
          'CREATE VIRTUAL TABLE IF NOT EXISTS `$table` USING fts5('
          'messageId UNINDEXED, ownerId UNINDEXED, tokens, '
          'tokenize=unicode61)',
        );
      } catch (_) {
        // 没有 fts5 模块（典型：Android 系统 SQLite）。回退 fts4；它若再失败就是真问题，让它抛。
        // 表已存在时 `IF NOT EXISTS` 直接跳过、不校验模块——这没关系：两种模块的读写语法
        // 在本设计里完全相同，老库建成什么就继续用什么。
        await db.execute(
          'CREATE VIRTUAL TABLE IF NOT EXISTS `$table` USING fts4('
          'messageId, ownerId, tokens, '
          'notindexed=messageId, notindexed=ownerId, '
          'tokenize=unicode61)',
        );
      }
    }
  }

  static String _tableOf(int messageType) =>
      messageType == MessageType.groupMessage.code ? groupTable : singleTable;

  /// 取消息正文纯文本；非文本类消息返回 null（不进索引）。
  ///
  /// text/markdown/richText 的消息体都是 `TextMessageBody`（见 `MessageBody.fromJson` 的分派），
  /// 其 `toJson` 恒为 `{'text': ...}`，故直接取该字段。
  /// 脏数据（非法 JSON / 结构不符）一律当作「无正文」返回 null —— 索引与搜索不该被一条坏数据带崩。
  static String? plainTextOf(String? rawBody, int contentType) {
    if (!_textContentTypes.contains(contentType)) return null;
    if (rawBody == null || rawBody.isEmpty) return null;
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map) return null;
      final text = decoded['text']?.toString();
      return (text == null || text.isEmpty) ? null : text;
    } catch (_) {
      return null;
    }
  }

  /// 写入/更新一条消息的索引（幂等：FTS 无主键，先删后插）。
  ///
  /// 非文本消息只删不插——消息可能被编辑/撤回成非文本，旧索引必须清掉。
  static Future<void> upsert(
    DatabaseExecutor db, {
    required String messageId,
    required String ownerId,
    required int messageType,
    required String? rawBody,
    required int contentType,
  }) async {
    if (messageId.isEmpty) return;
    final table = _tableOf(messageType);
    await db.delete(table, where: 'messageId = ?', whereArgs: [messageId]);

    final text = plainTextOf(rawBody, contentType);
    if (text == null) return;
    final tokens = MessageTokenizer.tokenize(text);
    if (tokens.isEmpty) return; // 纯标点/emoji：无可检索 token
    await db.insert(table, {
      'messageId': messageId,
      'ownerId': ownerId,
      'tokens': tokens,
    });
  }

  /// FTS 表名（公开给 [MessageStore.putAll] 批量入队用）。
  static String tableForType(int messageType) => _tableOf(messageType);

  /// 纯函数：批量把「原始消息体」算成「可直接写入 FTS 的行」（plainText 提取 + 分词）。
  ///
  /// **无 IO、无 Flutter/GetX 依赖**，可作为 [compute] 的入口移出主 isolate——历史同步整页
  /// 分词是 CPU 密集，放主线程会顿挫。输入/输出均为可跨 isolate 传递的 `List<Map>`。
  /// 输入项：`{messageId, ownerId, messageType, rawBody, contentType}`；
  /// 输出项：`{messageId, ownerId, messageType, tokens}`（仅含有可检索 token 的消息，
  /// 非文本/纯标点消息被过滤——它们只需删旧索引、不需插新，删除侧由调用方按全量处理）。
  static List<Map<String, Object?>> computeIndexRows(
    List<Map<String, Object?>> inputs,
  ) {
    final rows = <Map<String, Object?>>[];
    for (final input in inputs) {
      final text = plainTextOf(
        input['rawBody'] as String?,
        (input['contentType'] as int?) ?? 0,
      );
      if (text == null) continue;
      final tokens = MessageTokenizer.tokenize(text);
      if (tokens.isEmpty) continue; // 纯标点/emoji：无可检索 token
      rows.add({
        'messageId': input['messageId'],
        'ownerId': input['ownerId'],
        'messageType': input['messageType'],
        'tokens': tokens,
      });
    }
    return rows;
  }

  /// 删除单条消息的索引（消息删除/撤回时调用）。
  static Future<void> removeByMessageId(
    DatabaseExecutor db,
    String messageId,
    int messageType,
  ) async {
    if (messageId.isEmpty) return;
    await db.delete(
      _tableOf(messageType),
      where: 'messageId = ?',
      whereArgs: [messageId],
    );
  }

  /// 清空某会话的索引（清空聊天记录时调用）。
  ///
  /// FTS 表里没有会话列（会话身份在基表上），故用基表的 messageId 子查询定位——
  /// 必须在**基表行删除之前**调用，否则子查询捞不到、索引变成孤儿。
  static Future<void> removeConversation(
    DatabaseExecutor db, {
    required String ownerId,
    required String conversationId,
    required int messageType,
  }) async {
    final isGroup = messageType == MessageType.groupMessage.code;
    final baseTable = isGroup ? 'group_message' : 'single_message';
    final conversationColumn = isGroup ? 'groupId' : 'peerId';
    await db.execute(
      'DELETE FROM `${_tableOf(messageType)}` WHERE messageId IN ('
      '  SELECT messageId FROM `$baseTable` WHERE ownerId = ? AND `$conversationColumn` = ?'
      ')',
      [ownerId, conversationId],
    );
  }

  // ==================== 检索 ====================

  /// 按会话聚合的聊天记录检索。
  ///
  /// **一条查询**同时拿到「会话 + 命中总数 + 最新一条命中消息」，不做 N+1、不加载全量命中：
  /// 利用 SQLite 的明文行为——聚合查询中**恰有一个 `MAX()`** 时，裸列取自最大值所在的那一行
  /// （见 https://sqlite.org/lang_select.html#bareagg）。
  ///
  /// 跨会话排序用 `messageTime`：`sequence` 是每会话独立的计数器，跨会话不可比。
  static Future<List<ConversationHit>> search(
    DatabaseExecutor db, {
    required String ownerId,
    required String keyword,
    required int messageType,
    required int limit,
  }) async {
    final match = MessageTokenizer.buildMatch(keyword);
    if (match == null) return const [];

    final isGroup = messageType == MessageType.groupMessage.code;
    final indexTable = _tableOf(messageType);
    final baseTable = isGroup ? 'group_message' : 'single_message';
    final conversationColumn = isGroup ? 'groupId' : 'peerId';

    final rows = await db.rawQuery(
      'SELECT m.`$conversationColumn` AS conversationId, COUNT(*) AS matchCount, '
      '       MAX(m.messageTime) AS messageTime, '
      '       m.messageId, m.messageBody, m.messageContentType, m.fromId '
      'FROM `$indexTable` i JOIN `$baseTable` m ON m.messageId = i.messageId '
      'WHERE `$indexTable` MATCH ? AND i.ownerId = ? '
      'GROUP BY m.`$conversationColumn` '
      'ORDER BY messageTime DESC '
      'LIMIT ?',
      [match, ownerId, limit],
    );

    return rows
        .map((r) => ConversationHit(
              conversationId: r['conversationId']?.toString() ?? '',
              matchCount: (r['matchCount'] as int?) ?? 0,
              latest: MessageHit._fromRow(r),
            ))
        .where((h) => h.conversationId.isNotEmpty)
        .toList();
  }

  /// 某会话内的命中消息，**新 → 旧**（点进「共 N 条相关聊天记录」时用）。
  ///
  /// 直接返回消息本体而不是 messageId 列表：只给 id 会逼调用方再查一遍基表，
  /// 那是白白多一次往返（早先的写法就是这样，本就是个 N+1 的坑）。
  ///
  /// 会话**内**排序用 `sequence`（服务端按会话发的权威顺序，是会话内先后的唯一真相），
  /// 与聊天页同口径；跨会话才用 messageTime。
  static Future<List<MessageHit>> searchInConversation(
    DatabaseExecutor db, {
    required String ownerId,
    required String keyword,
    required String conversationId,
    required int messageType,
    required int limit,
  }) async {
    final match = MessageTokenizer.buildMatch(keyword);
    if (match == null) return const [];

    final isGroup = messageType == MessageType.groupMessage.code;
    final indexTable = _tableOf(messageType);
    final baseTable = isGroup ? 'group_message' : 'single_message';
    final conversationColumn = isGroup ? 'groupId' : 'peerId';

    final rows = await db.rawQuery(
      'SELECT m.messageId, m.messageBody, m.messageContentType, m.messageTime, m.fromId '
      'FROM `$indexTable` i JOIN `$baseTable` m ON m.messageId = i.messageId '
      'WHERE `$indexTable` MATCH ? AND i.ownerId = ? AND m.`$conversationColumn` = ? '
      'ORDER BY m.sequence DESC '
      'LIMIT ?',
      [match, ownerId, conversationId, limit],
    );
    return rows.map(MessageHit._fromRow).toList();
  }
}
