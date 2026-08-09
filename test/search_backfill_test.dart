import 'package:flutter_im/app/services/message_search_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/search_db.dart';

/// v6→v7 迁移里「为存量消息回填 FTS 索引」的验证。
///
/// 回填只跑一次、且发生在用户升级的那一刻——出错的话表现是「老消息永远搜不到」，
/// 而且没有任何报错。故这里复刻迁移的回填循环，用真库跑一遍。
///
/// 复刻而非直接调用 `migration6to7`：那个 Migration 绑在 floor 的升级流程上，
/// 需要真实建库 + 版本跳变才能触发；这里要验的是**回填逻辑本身**（分批、只捞文本类、
/// 用生产的 upsert 写索引），它是那个 Migration 的全部实质内容。
Future<int> backfill(Database db, {int batchSize = 500}) async {
  var indexed = 0;
  for (final spec in [
    (table: 'single_message', messageType: 1000),
    (table: 'group_message', messageType: 1001),
  ]) {
    var offset = 0;
    while (true) {
      final rows = await db.rawQuery(
        'SELECT messageId, ownerId, messageBody, messageContentType '
        'FROM `${spec.table}` WHERE messageContentType IN (1, 2, 3) '
        'ORDER BY messageId LIMIT ? OFFSET ?',
        [batchSize, offset],
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        await MessageSearchIndex.upsert(
          db,
          messageId: row['messageId']?.toString() ?? '',
          ownerId: row['ownerId']?.toString() ?? '',
          messageType: spec.messageType,
          rawBody: row['messageBody']?.toString(),
          contentType: (row['messageContentType'] as int?) ?? 0,
        );
        indexed++;
      }
      if (rows.length < batchSize) break;
      offset += batchSize;
    }
  }
  return indexed;
}

/// 只写基表、**不写索引**——模拟升级前就存在的老消息。
Future<void> seedLegacy(
  Database db, {
  required String messageId,
  required String peerId,
  required String body,
  int contentType = 1,
  int messageTime = 1000,
}) async {
  await db.insert('single_message', {
    'messageId': messageId,
    'fromId': 'me',
    'toId': peerId,
    'peerId': peerId,
    'ownerId': 'me',
    'messageBody': body,
    'messageContentType': contentType,
    'messageTime': messageTime,
    'messageType': 1000,
    'readStatus': 0,
    'sequence': messageTime,
    'sendStatus': 1,
  });
}

void main() {
  late Database db;

  setUp(() async => db = await SearchDb.open());
  tearDown(() async => db.close());

  Future<List<ConversationHit>> search(String kw) => MessageSearchIndex.search(
      db, ownerId: 'me', keyword: kw, messageType: 1000, limit: 20);

  test('回填前老消息搜不到，回填后搜得到', () async {
    await seedLegacy(db,
        messageId: 'old', peerId: 'a', body: SearchDb.text('升级前的老消息'));

    expect(await search('老消息'), isEmpty, reason: '回填前索引里没有它');
    await backfill(db);
    expect((await search('老消息')).single.latest.messageId, 'old');
  });

  test('只回填文本类消息：图片/文件不进索引', () async {
    await seedLegacy(db,
        messageId: 't', peerId: 'a', body: SearchDb.text('文本'), contentType: 1);
    await seedLegacy(db,
        messageId: 'i',
        peerId: 'a',
        body: '{"path":"http://cdn/x.png"}',
        contentType: 100);

    final indexed = await backfill(db);
    expect(indexed, 1, reason: '只该捞文本类，图片捞出来也是白解析');
    expect(await search('http'), isEmpty);
  });

  test('分批边界：条数正好等于批大小时不漏、不死循环', () async {
    // batchSize=2、共 4 条：第 3 批返回空才停止；边界写错会漏最后一批或空转
    for (var i = 0; i < 4; i++) {
      await seedLegacy(db,
          messageId: 'm$i', peerId: 'a', body: SearchDb.text('批次$i'), messageTime: 1000 + i);
    }
    final indexed = await backfill(db, batchSize: 2);
    expect(indexed, 4);
    for (var i = 0; i < 4; i++) {
      expect(await search('批次$i'), isNotEmpty, reason: 'm$i 没被回填');
    }
  });

  test('回填幂等：重复跑不产生重复命中', () async {
    await seedLegacy(db,
        messageId: 'm1', peerId: 'a', body: SearchDb.text('幂等'));
    await backfill(db);
    await backfill(db);

    final hits = await search('幂等');
    expect(hits.single.matchCount, 1, reason: 'FTS 无主键，重复插入会让命中数翻倍');
  });

  test('脏数据不中断回填：坏消息跳过，好消息照常入索引', () async {
    await seedLegacy(db, messageId: 'bad', peerId: 'a', body: 'not a json');
    await seedLegacy(db,
        messageId: 'good', peerId: 'a', body: SearchDb.text('正常消息'));

    await backfill(db); // 不抛
    expect((await search('正常消息')).single.latest.messageId, 'good');
  });

  test('空库回填不炸', () async {
    expect(await backfill(db), 0);
  });
}
