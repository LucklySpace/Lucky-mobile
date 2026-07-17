import 'user_scoped_storage.dart';

/// 缓存 chatId → sessionId，供消息历史拉取使用。
///
/// 按当前登录用户分桶（见 [UserScopedStorage]）：chatId 本身是按用户生成的，理论上不会撞，
/// 但缓存若全局存放、既不分用户也不登出清，切号后会残留上一个账号的条目、无限增长。
/// 分桶后 B 只读 B 桶，且登出可整桶清掉。
class SessionIdCache {
  SessionIdCache._();

  static const _prefix = 'im:session:';

  static String? get(String chatId) {
    if (chatId.isEmpty) return null;
    return UserScopedStorage.read<dynamic>('$_prefix$chatId')?.toString();
  }

  static void set(String chatId, String sessionId) {
    if (chatId.isEmpty || sessionId.isEmpty) return;
    UserScopedStorage.write('$_prefix$chatId', sessionId);
  }

  static void remove(String chatId) {
    if (chatId.isEmpty) return;
    UserScopedStorage.remove('$_prefix$chatId');
  }
}
