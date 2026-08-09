import 'package:flutter_im/app/services/message_search_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/search_db.dart';

/// 搜索索引的**真库**集成测试：走生产代码路径（分词 → FTS MATCH → 聚合 → 解析），
/// 而不是验证 mock。搜索的逻辑几乎全在 SQL 里，用假对象等于什么都没验。
void main() {
  late Database db;

  setUp(() async => db = await SearchDb.open());
  tearDown(() async => db.close());

  Future<List<ConversationHit>> searchSingle(String kw, {int limit = 20}) =>
      MessageSearchIndex.search(db,
          ownerId: 'me', keyword: kw, messageType: 1000, limit: limit);

  Future<List<ConversationHit>> searchGroup(String kw) =>
      MessageSearchIndex.search(db,
          ownerId: 'me', keyword: kw, messageType: 1001, limit: 20);

  group('按会话聚合（对齐微信）', () {
    test('命中数来自 SQL COUNT，且带回最新一条命中消息', () async {
      // 会话 a：3 条含「你好」，最新的是 t=3000 那条
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('你好世界'), messageTime: 1000);
      await SearchDb.putSingle(db,
          messageId: 'm2', peerId: 'a', body: SearchDb.text('你好呀'), messageTime: 2000);
      await SearchDb.putSingle(db,
          messageId: 'm3', peerId: 'a', body: SearchDb.text('你好啊'), messageTime: 3000);
      await SearchDb.putSingle(db,
          messageId: 'm4', peerId: 'a', body: SearchDb.text('无关'), messageTime: 4000);
      // 会话 b：1 条
      await SearchDb.putSingle(db,
          messageId: 'm5', peerId: 'b', body: SearchDb.text('你好朋友'), messageTime: 1500);

      final hits = await searchSingle('你好');

      expect(hits.length, 2, reason: '两个会话各聚合成一行');
      final a = hits.firstWhere((h) => h.conversationId == 'a');
      expect(a.matchCount, 3, reason: '命中数应由 COUNT(*) 得出，不含未命中的 m4');
      expect(a.latest.messageId, 'm3', reason: '预览应取最新一条命中消息');
      expect(a.latest.previewText, '你好啊');

      final b = hits.firstWhere((h) => h.conversationId == 'b');
      expect(b.matchCount, 1);
      expect(b.latest.previewText, '你好朋友');
    });

    test('跨会话按 messageTime 倒序（sequence 是每会话的，跨会话不可比）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'old', body: SearchDb.text('关键词'), messageTime: 1000);
      await SearchDb.putSingle(db,
          messageId: 'm2', peerId: 'new', body: SearchDb.text('关键词'), messageTime: 9000);

      final hits = await searchSingle('关键词');
      expect(hits.map((h) => h.conversationId), ['new', 'old']);
    });

    test('limit 限制的是会话数，不是命中数', () async {
      for (var i = 0; i < 5; i++) {
        await SearchDb.putSingle(db,
            messageId: 'm$i', peerId: 'p$i', body: SearchDb.text('关键词'), messageTime: 1000 + i);
      }
      expect((await searchSingle('关键词', limit: 2)).length, 2);
    });

    test('私聊与群聊各自独立聚合，互不串台', () async {
      await SearchDb.putSingle(db,
          messageId: 's1', peerId: 'a', body: SearchDb.text('通用词'));
      await SearchDb.putGroup(db,
          messageId: 'g1', groupId: 'grp', body: SearchDb.text('通用词'));

      expect((await searchSingle('通用词')).map((h) => h.conversationId), ['a']);
      expect((await searchGroup('通用词')).map((h) => h.conversationId), ['grp']);
    });

    test('只搜本 owner 的消息', () async {
      await SearchDb.putSingle(db,
          messageId: 'mine', peerId: 'a', body: SearchDb.text('机密'), ownerId: 'me');
      await SearchDb.putSingle(db,
          messageId: 'other', peerId: 'b', body: SearchDb.text('机密'), ownerId: 'someone_else');

      final hits = await searchSingle('机密');
      expect(hits.length, 1);
      expect(hits.single.latest.messageId, 'mine');
    });
  });

  group('旧实现的 bug 不再复现', () {
    test('搜 "text" 不再命中每一条文本消息（旧实现匹配到 JSON 的 key）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('随便什么内容'));
      expect(await searchSingle('text'), isEmpty);
    });

    test('搜 "http"/"png" 不再命中图片（旧实现匹配到消息体里的 URL）', () async {
      // 图片消息体：URL 在 path 字段里；contentType=100 非文本类，根本不该进索引
      await db.insert('single_message', {
        'messageId': 'img',
        'fromId': 'me',
        'toId': 'a',
        'peerId': 'a',
        'ownerId': 'me',
        'messageBody': '{"path":"http://cdn/x.png","name":"x.png"}',
        'messageContentType': 100,
        'messageTime': 1000,
        'messageType': 1000,
        'readStatus': 0,
        'sequence': 1,
        'sendStatus': 1,
      });
      await MessageSearchIndex.upsert(db,
          messageId: 'img',
          ownerId: 'me',
          messageType: 1000,
          rawBody: '{"path":"http://cdn/x.png","name":"x.png"}',
          contentType: 100);

      expect(await searchSingle('http'), isEmpty);
      expect(await searchSingle('png'), isEmpty);
    });

    test('正文带引号的消息能搜到（旧实现里被 JSON 转义成 \\" 而搜不到）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('他说"你好"然后走了'));

      final hits = await searchSingle('你好');
      expect(hits.length, 1);
      expect(hits.single.latest.previewText, '他说"你好"然后走了');
    });

    test('搜通配符不再返回全部（旧实现 LIKE 未转义）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('内容'));
      expect(await searchSingle('%'), isEmpty);
      expect(await searchSingle('_'), isEmpty);
    });
  });

  group('中文检索语义（内置分词器不认中文，故自己分词）', () {
    setUp(() async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('你好世界'));
      await SearchDb.putSingle(db,
          messageId: 'm2', peerId: 'b', body: SearchDb.text('好的世外桃源'));
      await SearchDb.putSingle(db,
          messageId: 'm3', peerId: 'c', body: SearchDb.text('在吗'));
    });

    test('中间子串可搜（内置分词器会把整段当一个 token，搜不到）', () async {
      expect((await searchSingle('世界')).single.conversationId, 'a');
    });

    test('相邻才算命中：「好世」命中「你好世界」，不命中「好的世外」', () async {
      expect((await searchSingle('好世')).map((h) => h.conversationId), ['a']);
    });

    test('顺序敏感：「界世」无结果', () async {
      expect(await searchSingle('界世'), isEmpty);
    });

    test('串尾单字可搜 —— 二元组(bigram)方案在这里会漏', () async {
      expect((await searchSingle('吗')).single.conversationId, 'c');
    });

    test('跨标点可搜（两侧都把标点当分隔符丢弃）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm4', peerId: 'd', body: SearchDb.text('你好，世界！'));
      final ids = (await searchSingle('你好世界')).map((h) => h.conversationId);
      expect(ids, containsAll(['a', 'd']));
    });
  });

  group('索引随消息同步', () {
    test('消息内容改变后，旧关键词搜不到、新关键词搜得到', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('原始内容'));
      expect(await searchSingle('原始'), isNotEmpty);

      await MessageSearchIndex.upsert(db,
          messageId: 'm1',
          ownerId: 'me',
          messageType: 1000,
          rawBody: SearchDb.text('修改后的内容'),
          contentType: 1);

      expect(await searchSingle('原始'), isEmpty, reason: '旧索引必须被覆盖，不能残留');
      expect(await searchSingle('修改'), isNotEmpty);
    });

    test('消息变成非文本（如撤回）后索引被清掉', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('待撤回'));
      expect(await searchSingle('待撤回'), isNotEmpty);

      await MessageSearchIndex.upsert(db,
          messageId: 'm1',
          ownerId: 'me',
          messageType: 1000,
          rawBody: '{"operatorId":"me"}',
          contentType: 0, // tip：非文本
      );
      expect(await searchSingle('待撤回'), isEmpty);
    });

    test('删除消息后索引同步删除（否则会命中已不存在的幽灵）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('要删的'));
      await MessageSearchIndex.removeByMessageId(db, 'm1', 1000);
      expect(await searchSingle('要删的'), isEmpty);
    });

    test('清空会话删掉该会话全部索引，不动其他会话', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('共同词'));
      await SearchDb.putSingle(db,
          messageId: 'm2', peerId: 'b', body: SearchDb.text('共同词'));

      await MessageSearchIndex.removeConversation(db,
          ownerId: 'me', conversationId: 'a', messageType: 1000);

      expect((await searchSingle('共同词')).map((h) => h.conversationId), ['b']);
    });

    test('纯标点/emoji 消息不进索引，也不该让写入炸掉', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('😀🎉'));
      expect(await searchSingle('😀'), isEmpty);
    });

    test('脏消息体不让索引写入崩溃', () async {
      await MessageSearchIndex.upsert(db,
          messageId: 'bad',
          ownerId: 'me',
          messageType: 1000,
          rawBody: 'not a json',
          contentType: 1);
      expect(await searchSingle('not'), isEmpty);
    });
  });

  group('会话内逐条命中', () {
    test('只返回本会话的命中，按 sequence 倒序', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('关键词一'), messageTime: 1000);
      await SearchDb.putSingle(db,
          messageId: 'm2', peerId: 'a', body: SearchDb.text('关键词二'), messageTime: 2000);
      await SearchDb.putSingle(db,
          messageId: 'm3', peerId: 'b', body: SearchDb.text('关键词三'), messageTime: 3000);

      final hits = await MessageSearchIndex.searchInConversation(db,
          ownerId: 'me',
          keyword: '关键词',
          conversationId: 'a',
          messageType: 1000,
          limit: 20);

      expect(hits.map((h) => h.messageId), ['m2', 'm1'],
          reason: '会话内按 sequence 倒序，且不含会话 b 的 m3');
    });

    test('直接返回消息本体，调用方无需再查一遍基表（避免 N+1）', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('会议纪要'));

      final hits = await MessageSearchIndex.searchInConversation(db,
          ownerId: 'me',
          keyword: '会议',
          conversationId: 'a',
          messageType: 1000,
          limit: 20);

      expect(hits.single.previewText, '会议纪要');
      expect(hits.single.messageTime, 1000);
      expect(hits.single.fromId, 'me');
    });

    test('无有效 token 时返回空', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('内容'));
      expect(
          await MessageSearchIndex.searchInConversation(db,
              ownerId: 'me',
              keyword: '！！',
              conversationId: 'a',
              messageType: 1000,
              limit: 20),
          isEmpty);
    });
  });

  group('无有效 token 时不查库', () {
    test('空/纯标点关键词直接返回空', () async {
      await SearchDb.putSingle(db,
          messageId: 'm1', peerId: 'a', body: SearchDb.text('内容'));
      expect(await searchSingle(''), isEmpty);
      expect(await searchSingle('   '), isEmpty);
      expect(await searchSingle('！！'), isEmpty);
    });
  });
}
