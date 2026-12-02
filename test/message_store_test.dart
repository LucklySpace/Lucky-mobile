import 'package:floor/floor.dart';
import 'package:flutter_im/app/database/app_database.dart';
import 'package:flutter_im/app/models/message_receive.dart';
import 'package:flutter_im/app/services/message_search_index.dart';
import 'package:flutter_im/app/services/message_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// [MessageStore] 是消息落库与全文索引的**唯一写入口**，本测试用**真的 AppDatabase**
/// （floor 在 Dart VM 上走 ffi）跑生产路径。
///
/// 为什么非要真库：此前索引同步散在控制器的各个调用点上，撤回那处漏了——而
/// 「删除消息后索引同步删除」的服务层测试**一直是绿的**，因为它测的是索引服务本身、
/// 没覆盖那条接线。测服务不等于测接线，这里补的正是接线。
void main() {
  late AppDatabase db;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    db = await $FloorAppDatabase
        .inMemoryDatabaseBuilder()
        // 与 main.dart 走**同一条** onOpen（FTS 表 + chats 覆盖索引），避免 test/prod 分叉
        .addCallback(const Callback(onOpen: ensureRuntimeSchema))
        .build();
  });

  tearDown(() async => db.close());

  IMessage singleMsg(String id, String text, {String peer = 'friend'}) => IMessage(
        messageId: id,
        fromId: 'me',
        toId: peer,
        messageType: 1000,
        messageContentType: 1,
        messageBody: TextMessageBody(text: text),
        messageTime: 1000,
        readStatus: 0,
        sequence: 1,
      );

  IMessage groupMsg(String id, String text, {String groupId = 'grp'}) => IMessage(
        messageId: id,
        fromId: 'other',
        groupId: groupId,
        messageType: 1001,
        messageContentType: 1,
        messageBody: TextMessageBody(text: text),
        messageTime: 1000,
        readStatus: 0,
        sequence: 1,
      );

  Future<List<ConversationHit>> search(String kw, {int type = 1000}) =>
      MessageSearchIndex.search(db.database,
          ownerId: 'me', keyword: kw, messageType: type, limit: 20);

  Future<bool> existsInBase(String id, {bool isGroup = false}) async {
    final rows = await db.database.rawQuery(
      'SELECT 1 FROM ${isGroup ? 'group_message' : 'single_message'} WHERE messageId = ?',
      [id],
    );
    return rows.isNotEmpty;
  }

  /// 直接查索引表，**绕过 search()**。
  ///
  /// 必须绕过：`search()` 是 `索引 JOIN 基表` 的内连接，基表行一删，孤儿索引行就被 JOIN
  /// 丢掉了——所以「删完还能不能搜到」这个断言**永远是绿的**，验证不了索引有没有被清。
  /// 索引残留不会让搜索出错，但会永久累积成垃圾，只有直接查索引表才看得见。
  Future<bool> existsInIndex(String id, {bool isGroup = false}) async {
    final rows = await db.database.rawQuery(
      'SELECT 1 FROM ${isGroup ? 'group_message_index' : 'single_message_index'} WHERE messageId = ?',
      [id],
    );
    return rows.isNotEmpty;
  }

  group('put：消息与索引同进', () {
    test('单聊落库后立刻可搜', () async {
      await MessageStore.put(db, singleMsg('m1', '今晚吃什么'), 'me');

      expect(await existsInBase('m1'), isTrue);
      expect((await search('今晚')).single.latest.messageId, 'm1');
    });

    test('群聊落库后立刻可搜', () async {
      await MessageStore.put(db, groupMsg('g1', '周会纪要'), 'me');

      expect(await existsInBase('g1', isGroup: true), isTrue);
      expect((await search('周会', type: 1001)).single.latest.messageId, 'g1');
    });

    test('同一条消息内容改写：旧词搜不到、新词搜得到', () async {
      await MessageStore.put(db, singleMsg('m1', '原始内容'), 'me');
      await MessageStore.put(db, singleMsg('m1', '修改后的内容'), 'me');

      expect(await search('原始'), isEmpty, reason: '旧索引未被覆盖');
      expect((await search('修改')).single.latest.messageId, 'm1');
    });

    test('无 messageId 的消息直接跳过，不写库也不写索引', () async {
      await MessageStore.put(db, singleMsg('', '无效'), 'me');
      expect(await search('无效'), isEmpty);
    });
  });

  group('delete：消息与索引同退', () {
    test('按 id 删除后，基表与索引都不留', () async {
      await MessageStore.put(db, singleMsg('m1', '要删的消息'), 'me');
      await MessageStore.deleteById(db, 'm1', 1000);

      expect(await existsInBase('m1'), isFalse);
      expect(await existsInIndex('m1'), isFalse, reason: '索引残留成孤儿行');
      expect(await search('要删的'), isEmpty);
    });

    /// 撤回信令只带 messageId、不带会话类型，是此前漏掉索引清理的那条路径。
    ///
    /// 注意断言的是**索引表**而不是搜索结果：搜索走内连接，基表一删就查不到了，
    /// 所以「搜不到」这个断言对索引残留完全不敏感——用它来验证等于什么都没验。
    test('撤回（类型未知）：两张表与两份索引都清干净', () async {
      await MessageStore.put(db, singleMsg('s1', '撤回的私聊'), 'me');
      await MessageStore.put(db, groupMsg('g1', '撤回的群聊'), 'me');

      await MessageStore.deleteByIdUnknownType(db, 's1');
      await MessageStore.deleteByIdUnknownType(db, 'g1');

      expect(await existsInBase('s1'), isFalse);
      expect(await existsInBase('g1', isGroup: true), isFalse);
      expect(await existsInIndex('s1'), isFalse, reason: '撤回未清单聊索引，留下孤儿行');
      expect(await existsInIndex('g1', isGroup: true), isFalse,
          reason: '撤回未清群聊索引，留下孤儿行');
    });

    test('撤回不存在的 id 不报错', () async {
      await MessageStore.deleteByIdUnknownType(db, 'nope');
    });

    test('删除只影响目标消息', () async {
      await MessageStore.put(db, singleMsg('m1', '保留 甲'), 'me');
      await MessageStore.put(db, singleMsg('m2', '保留 乙'), 'me');

      await MessageStore.deleteById(db, 'm1', 1000);

      expect(await search('甲'), isEmpty);
      expect((await search('乙')).single.latest.messageId, 'm2');
    });
  });

  group('clearConversation：整会话清干净', () {
    test('清空后该会话既无消息也无索引，其它会话不受影响', () async {
      await MessageStore.put(db, singleMsg('a1', '共同词 甲'), 'me');
      await MessageStore.put(db, singleMsg('b1', '共同词 乙', peer: 'other'), 'me');

      await MessageStore.clearConversation(db,
          ownerId: 'me', conversationId: 'friend', messageType: 1000);

      expect(await existsInBase('a1'), isFalse);
      expect(await existsInBase('b1'), isTrue);
      expect((await search('共同词')).single.conversationId, 'other');
      // 索引清理靠「基表 messageId 子查询」定位，若顺序反成先删基表就永远捞不到 → 全成孤儿
      expect(await existsInIndex('a1'), isFalse,
          reason: '会话索引未清干净（先删基表了？子查询捞不到就清不掉）');
      expect(await existsInIndex('b1'), isTrue, reason: '误清了其它会话的索引');
    });

    test('清空群会话', () async {
      await MessageStore.put(db, groupMsg('g1', '群里的消息'), 'me');

      await MessageStore.clearConversation(db,
          ownerId: 'me', conversationId: 'grp', messageType: 1001);

      expect(await existsInBase('g1', isGroup: true), isFalse);
      expect(await existsInIndex('g1', isGroup: true), isFalse);
    });
  });
}
