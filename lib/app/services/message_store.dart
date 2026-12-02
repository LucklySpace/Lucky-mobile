import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:sqflite/sqflite.dart';

import '../../constants/app_message.dart';
import '../database/app_database.dart';
import '../models/message_receive.dart';
import 'message_search_index.dart';

/// 消息本地存储的**唯一写入口**：基表与全文索引必须同进同退。
///
/// ## 为什么要有这层
///
/// 索引同步原本散在控制器的四个调用点上，靠「每处都记得也调一下 [MessageSearchIndex]」维持。
/// 撤回那处就忘了——被撤回的消息仍然搜得到，点进去却已经不存在。
///
/// 这类 bug 不该靠测试逐个去抓：漏掉的调用点，测试往往也一起漏掉（撤回那次正是如此——
/// 「删除消息后索引同步删除」的测试一直是绿的，因为它测的是索引服务本身，没覆盖撤回这条接线）。
/// 把「写消息」和「写索引」绑进同一个门面，「忘记」就不再是一个选项。
///
/// **控制器不要再直接调 `db.singleMessageDao.upsertMessage` / `deleteByMessageId`。**
///
/// ## 索引失败的处理
///
/// 一律记日志、不外抛：搜不到某条消息是可以容忍的降级，消息本身没落库/没删掉不是。
class MessageStore {
  const MessageStore._();

  /// 落一条消息并同步索引。
  static Future<void> put(
    AppDatabase db,
    IMessage message,
    String ownerId,
  ) async {
    if (message.messageId.isEmpty) return;

    if (message.isSingleMessage) {
      final entity = IMessage.toSingleMessage(message, ownerId);
      await db.singleMessageDao.upsertMessage(entity);
      await _index(
          db,
          entity.messageId,
          ownerId,
          MessageType.singleMessage.code,
          entity.messageBody,
          entity.messageContentType);
    } else if (message.isGroupMessage) {
      final entity = IMessage.toGroupMessage(message, ownerId);
      await db.groupMessageDao.upsertMessage(entity);
      await _index(db, entity.messageId, ownerId, MessageType.groupMessage.code,
          entity.messageBody, entity.messageContentType);
    }
  }

  /// 批量落库并同步索引（历史同步专用）。
  ///
  /// 基表 upsert 与 FTS 索引合并进**同一个 sqflite Batch**，`commit` 时在一次事务内完成——
  /// 替代逐条 [put] 的 N×(基表+FTS删+FTS插) 次平台通道往返（弱设备首屏同步的顿挫源）。
  /// 一次提交即原子：整页要么全落、要么全不落，不会出现基表有、索引无的中间态。
  ///
  /// **不处理撤回/占位等特殊语义**（那些由调用方走逐条 [put] 路径）；仅接普通消息（服务端历史）。
  /// 基表用实体 `toJson()` 直接入库：其键与表列一一对应（见 SingleMessage/GroupMessage.toJson），
  /// 与 floor `@Insert(replace)` 等价，但可与 FTS 合批、免逐条 DAO 往返。
  /// 批量分词达到此规模才移到独立 isolate（compute）：小批量下 isolate 派生+序列化开销
  /// 不划算，直接主线程算。历史同步每页 ~100 条，稳稳走 isolate。
  static const int _tokenizeIsolateThreshold = 16;

  static Future<void> putAll(
    AppDatabase db,
    List<IMessage> messages,
    String ownerId,
  ) async {
    if (messages.isEmpty) return;

    // 1. 主线程：构建基表实体 + 收集 FTS 输入（原始体，分词延后到 isolate）。
    final batch = db.database.batch();
    final ftsInputs = <Map<String, Object?>>[]; // 待分词（computeIndexRows 的入参）
    var queued = 0;
    for (final message in messages) {
      if (message.messageId.isEmpty) continue;
      final int messageType;
      final String messageBody;
      final int contentType;
      if (message.isSingleMessage) {
        final entity = IMessage.toSingleMessage(message, ownerId);
        batch.insert('single_message', entity.toJson(),
            conflictAlgorithm: ConflictAlgorithm.replace);
        messageType = MessageType.singleMessage.code;
        messageBody = entity.messageBody;
        contentType = entity.messageContentType;
      } else if (message.isGroupMessage) {
        final entity = IMessage.toGroupMessage(message, ownerId);
        batch.insert('group_message', entity.toJson(),
            conflictAlgorithm: ConflictAlgorithm.replace);
        messageType = MessageType.groupMessage.code;
        messageBody = entity.messageBody;
        contentType = entity.messageContentType;
      } else {
        continue;
      }
      queued++;
      // upsert 语义：先删旧索引（幂等，覆盖「重新同步/曾被编辑成非文本」），插入侧稍后按分词结果补
      batch.delete(MessageSearchIndex.tableForType(messageType),
          where: 'messageId = ?', whereArgs: [message.messageId]);
      ftsInputs.add({
        'messageId': message.messageId,
        'ownerId': ownerId,
        'messageType': messageType,
        'rawBody': messageBody,
        'contentType': contentType,
      });
    }
    if (queued == 0) return;

    // 2. 分词 + 正文提取（CPU 密集）移出主 isolate；小批量直接主线程算，免 isolate 开销。
    final rows = ftsInputs.length >= _tokenizeIsolateThreshold
        ? await compute(MessageSearchIndex.computeIndexRows, ftsInputs)
        : MessageSearchIndex.computeIndexRows(ftsInputs);

    // 3. 主线程：把预分词好的 FTS 行入队，与基表写入合并进同一次事务提交。
    for (final row in rows) {
      batch.insert(
        MessageSearchIndex.tableForType(row['messageType'] as int),
        {
          'messageId': row['messageId'],
          'ownerId': row['ownerId'],
          'tokens': row['tokens'],
        },
      );
    }
    await batch.commit(noResult: true);
  }

  /// 按 id 删一条消息并同步索引（已知会话类型）。
  static Future<void> deleteById(
    AppDatabase db,
    String messageId,
    int messageType,
  ) async {
    if (messageId.isEmpty) return;

    if (messageType == MessageType.singleMessage.code) {
      await db.singleMessageDao.deleteByMessageId(messageId);
    } else if (messageType == MessageType.groupMessage.code) {
      await db.groupMessageDao.deleteByMessageId(messageId);
    } else {
      return;
    }
    await _unindex(db, messageId, messageType);
  }

  /// 撤回场景：只拿得到 messageId、拿不到会话类型，故两张表与两份索引都删。
  static Future<void> deleteByIdUnknownType(
    AppDatabase db,
    String messageId,
  ) async {
    if (messageId.isEmpty) return;
    await db.singleMessageDao.deleteByMessageId(messageId);
    await db.groupMessageDao.deleteByMessageId(messageId);
    await _unindex(db, messageId, MessageType.singleMessage.code);
    await _unindex(db, messageId, MessageType.groupMessage.code);
  }

  /// 清空一个会话的消息与索引。
  ///
  /// **索引先删、基表后删**：索引表里没有会话列，只能靠基表的 messageId 子查询定位；
  /// 顺序反过来就捞不到了，索引会残留成搜得到、点进去却没有的幽灵。
  static Future<void> clearConversation(
    AppDatabase db, {
    required String ownerId,
    required String conversationId,
    required int messageType,
  }) async {
    try {
      await MessageSearchIndex.removeConversation(
        db.database,
        ownerId: ownerId,
        conversationId: conversationId,
        messageType: messageType,
      );
    } catch (e) {
      Get.log('⚠️ 会话索引清理失败($conversationId): $e');
    }

    if (messageType == MessageType.singleMessage.code) {
      await db.singleMessageDao.deleteMessagesByChat(ownerId, conversationId);
    } else if (messageType == MessageType.groupMessage.code) {
      await db.groupMessageDao.deleteMessagesByGroup(ownerId, conversationId);
    }
  }

  static Future<void> _index(
    AppDatabase db,
    String messageId,
    String ownerId,
    int messageType,
    String? rawBody,
    int contentType,
  ) async {
    try {
      await MessageSearchIndex.upsert(
        db.database,
        messageId: messageId,
        ownerId: ownerId,
        messageType: messageType,
        rawBody: rawBody,
        contentType: contentType,
      );
    } catch (e) {
      Get.log('⚠️ 消息索引写入失败($messageId): $e');
    }
  }

  static Future<void> _unindex(
    AppDatabase db,
    String messageId,
    int messageType,
  ) async {
    try {
      await MessageSearchIndex.removeByMessageId(
          db.database, messageId, messageType);
    } catch (e) {
      Get.log('⚠️ 消息索引删除失败($messageId): $e');
    }
  }
}
