import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flutter_im/app/services/message_search_index.dart';

/// 搜索相关测试的**真实 SQLite** 夹具。
///
/// 用 `sqflite_common_ffi` 在 Dart VM 里开真库：搜索的逻辑几乎全在 SQL 里（FTS MATCH、
/// GROUP BY 聚合、MAX() 裸列取值），用假对象验证等于什么都没验。
///
/// ## 与真机 SQLite 的差异（必须知情）
///
/// `sqlite3` 包用 native assets 自编译，**只带 FTS5**；Android 的系统 SQLite 保证的是 **FTS4**。
/// 因此本夹具跑的是 [MessageSearchIndex] 的 **FTS5 分支**。这是可接受的，因为：
/// 两个模块在本设计下**查询语法与语义完全一致**（短语相邻性、顺序敏感、前缀、免索引列行为
/// 均已逐条实测比对过），差异只在建表语句，而建表语句的两个分支都在 [MessageSearchIndex] 里
/// 一眼可查。真正只能在真机验的是「Android 的 SQLite 到底有没有 fts5」——那正是回退分支存在的意义。
class SearchDb {
  /// 建一个装好消息基表 + FTS 索引表的内存库。
  static Future<Database> open() async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('''
      CREATE TABLE single_message (
        messageId TEXT PRIMARY KEY, fromId TEXT NOT NULL, toId TEXT NOT NULL,
        peerId TEXT NOT NULL, ownerId TEXT NOT NULL, messageBody TEXT NOT NULL,
        messageContentType INTEGER NOT NULL, messageTime INTEGER NOT NULL,
        messageType INTEGER NOT NULL, readStatus INTEGER NOT NULL,
        sequence INTEGER NOT NULL, extra TEXT,
        sendStatus INTEGER NOT NULL, messageTempId TEXT)
    ''');
    await db.execute('''
      CREATE TABLE group_message (
        messageId TEXT PRIMARY KEY, fromId TEXT NOT NULL, groupId TEXT NOT NULL,
        ownerId TEXT NOT NULL, messageBody TEXT NOT NULL,
        messageContentType INTEGER NOT NULL, messageTime INTEGER NOT NULL,
        messageType INTEGER NOT NULL, readStatus INTEGER NOT NULL,
        sequence INTEGER NOT NULL, extra TEXT,
        sendStatus INTEGER NOT NULL, messageTempId TEXT)
    ''');
    await MessageSearchIndex.ensureTables(db);
    return db;
  }

  /// 落一条单聊消息（基表 + 索引），走的是生产的 [MessageSearchIndex.upsert]。
  static Future<void> putSingle(
    Database db, {
    required String messageId,
    required String peerId,
    required String body,
    int contentType = 1,
    int messageTime = 1000,
    String ownerId = 'me',
    String? fromId,
  }) async {
    await db.insert('single_message', {
      'messageId': messageId,
      'fromId': fromId ?? ownerId,
      'toId': peerId,
      'peerId': peerId,
      'ownerId': ownerId,
      'messageBody': body,
      'messageContentType': contentType,
      'messageTime': messageTime,
      'messageType': 1000,
      'readStatus': 0,
      'sequence': messageTime,
      'sendStatus': 1,
    });
    await MessageSearchIndex.upsert(db,
        messageId: messageId,
        ownerId: ownerId,
        messageType: 1000,
        rawBody: body,
        contentType: contentType);
  }

  /// 落一条群聊消息（基表 + 索引）。
  static Future<void> putGroup(
    Database db, {
    required String messageId,
    required String groupId,
    required String body,
    int contentType = 1,
    int messageTime = 1000,
    String ownerId = 'me',
  }) async {
    await db.insert('group_message', {
      'messageId': messageId,
      'fromId': 'someone',
      'groupId': groupId,
      'ownerId': ownerId,
      'messageBody': body,
      'messageContentType': contentType,
      'messageTime': messageTime,
      'messageType': 1001,
      'readStatus': 0,
      'sequence': messageTime,
      'sendStatus': 1,
    });
    await MessageSearchIndex.upsert(db,
        messageId: messageId,
        ownerId: ownerId,
        messageType: 1001,
        rawBody: body,
        contentType: contentType);
  }

  /// 文本消息体的存储形态（`TextMessageBody.toJson()`）。
  static String text(String s) {
    // 与 jsonEncode 同口径：引号/反斜杠要转义——正是旧实现搜不到带引号正文的原因
    final escaped = s.replaceAll('\\', r'\\').replaceAll('"', r'\"');
    return '{"text":"$escaped"}';
  }
}
