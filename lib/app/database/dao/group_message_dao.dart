import 'package:floor/floor.dart';

import '../../models/group_message.dart';
import '../../services/message_ordering.dart';

@dao
abstract class GroupMessageDao {
  @Query('SELECT * FROM group_message WHERE ownerId = :ownerId')
  Future<List<GroupMessage>?> getAllMessages(String ownerId);

  @insert
  Future<void> insertMessage(GroupMessage message);

  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> upsertMessage(GroupMessage message);

  @Query('DELETE FROM group_message WHERE messageId = :messageId')
  Future<void> deleteByMessageId(String messageId);

  /// 更新发送状态（乐观发送成功/失败后回写）
  @Query(
      'UPDATE group_message SET sendStatus = :sendStatus WHERE messageId = :messageId')
  Future<void> updateSendStatus(String messageId, int sendStatus);

  /// 冷启动兜底：进程被杀时留下的「发送中」标成 3（排队中），下次有网自动重试
  @Query(
      'UPDATE group_message SET sendStatus = 3 WHERE ownerId = :ownerId AND sendStatus = 0')
  Future<void> requeueStaleSending(String ownerId);

  /// 待重发的排队消息（**跨会话**）。
  ///
  /// 这里用 messageTime 是对的：排队消息都还没有服务端 sequence，且本查询跨会话，
  /// 而 sequence 只在同一会话内可比（见 [MessageOrdering]）。
  @Query('''
    SELECT * FROM group_message
    WHERE ownerId = :ownerId AND sendStatus = 3
    ORDER BY messageTime ASC
  ''')
  Future<List<GroupMessage>?> findQueued(String ownerId);

  /// 群会话内分页（新 → 旧）。
  ///
  /// **按 sequence 排**：它是服务端按会话发的权威顺序，是会话内先后的唯一真相；
  /// messageTime 混用了设备时钟（本端乐观消息）与服务端时钟，会让群成员的消息交叉错位。
  /// 本端乐观消息用哨兵 sequence（恒大于服务端序号），天然排在最新一端，无需 CASE 特判——
  /// 与内存侧 [MessageOrdering] 是同一个排序键，且 `(ownerId, groupId, sequence)` 索引可直接出序。
  @Query('''
    SELECT * FROM group_message
    WHERE ownerId = :ownerId AND groupId = :groupId
    ORDER BY sequence DESC
    LIMIT :limit OFFSET :offset
  ''')
  Future<List<GroupMessage>?> getMessagesByPage(
    String ownerId,
    String groupId,
    int limit,
    int offset,
  );

  /// 该群最近一条消息（**会话内**，用于会话摘要）——与分页同序，按 sequence。
  @Query('''
    SELECT * FROM group_message
    WHERE ownerId = :ownerId AND groupId = :groupId
    ORDER BY sequence DESC
    LIMIT 1
  ''')
  Future<GroupMessage?> getLastMessage(String ownerId, String groupId);

  @Query('''
    DELETE FROM group_message
    WHERE ownerId = :ownerId AND groupId = :groupId
  ''')
  Future<void> deleteMessagesByGroup(String ownerId, String groupId);
}
