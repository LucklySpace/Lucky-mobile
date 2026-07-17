import 'package:floor/floor.dart';

import '../../models/chats.dart';

@dao
abstract class ChatsDao {
  @Query('SELECT * FROM Chats WHERE ownerId = :ownerId')
  Future<List<Chats>?> getAllChats(String ownerId);

  @Query('SELECT * FROM Chats WHERE id = :id')
  Future<Chats?> getChatById(int id);

  // @Query('SELECT * FROM Chats WHERE id = :id')
  // Stream<Chats> getChatByIdStream(int id);
  @Query(
      'SELECT * FROM Chats WHERE ownerId = :ownerId AND toId = :toId')
  Future<List<Chats>?> getChatByOwnerIdAndToId(String ownerId, String toId);


  @insert
  Future<void> insertChat(Chats chat);

  @update
  Future<void> updateChat(Chats chat);

  @Query('DELETE FROM chats WHERE id = :id')
  Future<void> deleteChat(String id);

  @Query(
      'SELECT * FROM Chats WHERE ownerId =:ownerId ORDER BY messageTime DESC LIMIT 1')
  Future<Chats?> getLastChat(String ownerId);

  /// 历史拉取推进游标：拉取本身**证明**了 `(旧游标, :syncedUpTo]` 区间已完整交付
  /// （服务端按 `sequence > minSequence ORDER BY sequence ASC LIMIT n` 返回，页内无遗漏）。
  ///
  /// 条件 `syncedUpTo < :syncedUpTo` 保证游标只进不退，并发同步不会互相回拨。
  @Query('''
    UPDATE chats SET syncedUpTo = :syncedUpTo
    WHERE chatId = :chatId AND syncedUpTo < :syncedUpTo
  ''')
  Future<void> advanceSyncedUpTo(String chatId, int syncedUpTo);

  /// 实时消息推进游标：**仅当**这条消息与游标严格相邻（`游标 + 1 = sequence`）时才推进。
  ///
  /// 相邻即证明本地持有从 0 起的连续前缀，没有空洞，可以安全把游标记为已完整同步到此。
  /// 不相邻（说明中间有洞或有更早的消息没拉到）就原地不动，留给下一次历史拉取补齐——
  /// 这正是「实时消息顶高游标 → 中间消息被永久跳过」的根因所在，必须挡住。
  ///
  /// 用条件更新而非「读-改-写」：并发到达的多条消息不会竞态越过空洞。
  @Query('''
    UPDATE chats SET syncedUpTo = :sequence
    WHERE chatId = :chatId AND syncedUpTo + 1 = :sequence
  ''')
  Future<void> advanceSyncedUpToIfContiguous(String chatId, int sequence);

  Future<void> insertOrUpdate(Chats chat) async {
    if (chat.chatId.isEmpty) return;
    final existing =
        await getChatByOwnerIdAndToId(chat.ownerId, chat.toId);
    if (existing == null || existing.isEmpty) {
      await insertChat(chat);
    } else {
      chat.chatId = existing.first.chatId;
      // syncedUpTo 是**纯本地**状态（服务端不下发，Chats.fromJson 恒为 0），而 @update 是整行替换：
      // 不显式带上就会被服务端来的会话快照冲成 0，游标形同虚设、每次都从头全量拉。
      chat.syncedUpTo = existing.first.syncedUpTo;
      await updateChat(chat);
    }
  }
}
