import 'package:get_storage/get_storage.dart';

/// 缓存 chatId → sessionId，供消息历史拉取使用
class SessionIdCache {
  SessionIdCache._();

  static final _storage = GetStorage();
  static const _prefix = 'im:session:';

  static String? get(String chatId) {
    if (chatId.isEmpty) return null;
    return _storage.read('$_prefix$chatId')?.toString();
  }

  static void set(String chatId, String sessionId) {
    if (chatId.isEmpty || sessionId.isEmpty) return;
    _storage.write('$_prefix$chatId', sessionId);
  }

  static void remove(String chatId) {
    if (chatId.isEmpty) return;
    _storage.remove('$_prefix$chatId');
  }
}
