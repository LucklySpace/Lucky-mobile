import 'package:floor/floor.dart';

import '../../models/group_message.dart';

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

  @Query('''
    SELECT COALESCE(MAX(sequence), 0) FROM group_message
    WHERE ownerId = :ownerId AND groupId = :groupId
  ''')
  Future<int> getMaxSequence(String ownerId, String groupId);

  @Query('''
    SELECT * FROM group_message 
    WHERE ownerId = :ownerId AND groupId = :groupId
    ORDER BY messageTime DESC 
    LIMIT :limit OFFSET :offset
  ''')
  Future<List<GroupMessage>?> getMessagesByPage(
    String ownerId,
    String groupId,
    int limit,
    int offset,
  );

  @Query('''
    SELECT * FROM group_message 
    WHERE ownerId = :ownerId AND groupId = :groupId
    ORDER BY messageTime DESC 
    LIMIT 1
  ''')
  Future<GroupMessage?> getLastMessage(String ownerId, String groupId);

  @Query('''
    SELECT * FROM group_message 
    WHERE messageBody LIKE '%' || :keyword || '%'
    AND ownerId = :ownerId
    ORDER BY messageTime DESC
  ''')
  Future<List<GroupMessage>> searchMessages(String keyword, String ownerId);

  @Query('''
    DELETE FROM group_message
    WHERE ownerId = :ownerId AND groupId = :groupId
  ''')
  Future<void> deleteMessagesByGroup(String ownerId, String groupId);
}
