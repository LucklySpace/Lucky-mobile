import 'package:floor/floor.dart';

import '../../models/friend.dart';

@dao
abstract class FriendDao {
  @Query('SELECT * FROM Friend WHERE userId=:userId AND friendId =:friendId')
  Future<Friend?> getFriendById(String userId, String friendId);

  @Query('SELECT * FROM Friend WHERE userId=:userId')
  Future<List<Friend>?> list(String userId);

  @Insert(onConflict: OnConflictStrategy.fail)
  Future<void> insertFriend(Friend friend);

  @update
  Future<void> updateFriend(Friend friend);

  @Query('DELETE FROM Friend WHERE userId =:userId AND friendId =:friendId')
  Future<void> deleteFriend(String userId, String friendId);

  /// 按**昵称 / 备注 / 账号**搜索联系人（对齐微信的联系人搜索口径）。
  ///
  /// [pattern] 必须由 [SqlLike.contains] 构造：不能在 SQL 里直接拼 `'%' || :keyword || '%'`，
  /// 那样用户输入里的 `%` / `_` 会被当成通配符（搜 `%` 返回全部好友）。
  /// `ESCAPE` 子句要与 [SqlLike.escapeChar] 保持一致，否则转义不生效。
  ///
  /// 备注(remark)优先于昵称展示，所以也必须可搜——此前只搜了 name/friendId，
  /// 用户按备注搜自己的好友会搜不到。
  @Query('''
    SELECT * FROM Friend
    WHERE userId = :userId
      AND (name LIKE :pattern ESCAPE '\\'
        OR remark LIKE :pattern ESCAPE '\\'
        OR friendId LIKE :pattern ESCAPE '\\')
    ORDER BY name
    LIMIT :limit
  ''')
  Future<List<Friend>> searchFriends(String userId, String pattern, int limit);

  @Query('SELECT IFNULL(MAX(sequence), 0) FROM Friend WHERE userId = :userId')
  Future<int?> getMaxSequence(String userId);

  Future<void> insertOrUpdate(Friend friend) async {
    final existing = await getFriendById(friend.userId, friend.friendId);
    if (existing == null) {
      await insertFriend(friend);
    } else {
      await updateFriend(friend);
    }
  }
}
