import 'package:get/get.dart';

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
