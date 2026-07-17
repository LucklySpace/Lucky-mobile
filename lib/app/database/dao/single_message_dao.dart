import 'package:floor/floor.dart';

import '../../models/single_message.dart';
import '../../services/message_ordering.dart';

@dao
abstract class SingleMessageDao {
  @insert
  Future<void> insertMessage(SingleMessage message);

  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> upsertMessage(SingleMessage message);

  @Query('DELETE FROM single_message WHERE messageId = :messageId')
  Future<void> deleteByMessageId(String messageId);

  /// 更新发送状态（乐观发送成功/失败后回写）
  @Query(
      'UPDATE single_message SET sendStatus = :sendStatus WHERE messageId = :messageId')
  Future<void> updateSendStatus(String messageId, int sendStatus);

  /// 冷启动兜底：进程被杀时留下的「发送中」是永远不会再有结果的。
  ///
  /// 标成 **3（排队中）**而不是失败——那些消息的请求随进程一起没了，跟服务端拒绝没有关系，
  /// 应该在下次有网时自动重试，而不是让用户一条条点重发。
  @Query(
      'UPDATE single_message SET sendStatus = 3 WHERE ownerId = :ownerId AND sendStatus = 0')
  Future<void> requeueStaleSending(String ownerId);

  /// 待重发的排队消息（**跨会话**）。
  ///
  /// 这里用 messageTime 是对的：排队消息都还没有服务端 sequence，且本查询跨会话，
  /// 而 sequence 只在同一会话内可比（见 [MessageOrdering]）。
  @Query('''
    SELECT * FROM single_message
    WHERE ownerId = :ownerId AND sendStatus = 3
    ORDER BY messageTime ASC
  ''')
  Future<List<SingleMessage>?> findQueued(String ownerId);

  /// 会话内分页（新 → 旧）。
  ///
  /// **按 sequence 排**：它是服务端按会话发的权威顺序，是会话内先后的唯一真相；
  /// messageTime 混用了设备时钟（本端乐观消息）与服务端时钟，会让双方消息交叉错位。
  /// 本端乐观消息用哨兵 sequence（恒大于服务端序号），天然排在最新一端，无需 CASE 特判——
  /// 与内存侧 [MessageOrdering] 是同一个排序键。
  ///
  /// 会话身份用 `peerId` 单列（不是双向 OR），配合 `(peerId, sequence)` 索引可直接出序、零排序。
  @Query('''
    SELECT * FROM single_message
    WHERE peerId = :peerId AND ownerId = :ownerId
    ORDER BY sequence DESC
    LIMIT :limit OFFSET :offset
  ''')
  Future<List<SingleMessage>?> getMessagesByPage(
      String ownerId, String peerId, int limit, int offset);

  /// 该用户最近一条单聊消息（**跨会话**）——sequence 跨会话不可比，故按 messageTime。
  @Query('''
    SELECT * FROM single_message
    WHERE ownerId = :ownerId
    ORDER BY messageTime DESC
    LIMIT 1
  ''')
  Future<SingleMessage?> getLastMessage(String ownerId);

  /// 清空某个会话的本地消息（会话身份用 peerId 单列，见 [SingleMessage.peerId]）。
  @Query('''
    DELETE FROM single_message
    WHERE peerId = :peerId AND ownerId = :ownerId
  ''')
  Future<void> deleteMessagesByChat(String ownerId, String peerId);
}

// @Insert(onConflict: OnConflictStrategy.replace)
// Future<List<int>> insertMessages(List<SingleMessage> messages);
//
// @Query(
//     'SELECT * FROM single_messages WHERE chatId = :chatId ORDER BY createdAt DESC LIMIT :limit OFFSET :offset')

// Future<List<SingleMessage>> getMessagesByChatId(int chatId,
//     {int limit = 20, int offset = 0});
//
// @Query(
//     'SELECT * FROM single_messages WHERE content LIKE :keyword ORDER BY createdAt DESC')
// Future<List<SingleMessage>> searchMessages(String keyword);
//
// @Query('SELECT COUNT(*) FROM single_messages WHERE chatId = :chatId')
// Future<int> getMessageCount(int chatId);
