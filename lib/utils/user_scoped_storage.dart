import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../app/controller/user_controller.dart';

/// 按当前登录用户分桶的本地存储。
///
/// 移动端多账号切换时（登出 A → 登录 B，不重启 App），凡是**属于某个用户**的本地内容
/// （最近使用表情、搜索历史、sessionId 缓存…）都必须按 userId 隔离，否则会串号——
/// B 看到 A 的搜索历史/表情。DB 侧靠行级 `ownerId` 过滤天然隔离，但 GetStorage 的
/// 全局键不会，此前 `recent_emojis` / `search_history` / sessionId 缓存都是**全局单键**，
/// 切号即泄露。
///
/// 口径与 lucky-client 的 `storage.getUser/setUser` 一致：实际 key = `u:{uid}:{key}`，
/// uid 取当前 [UserController.userId]，未登录回落 `guest`。
///
/// **注意**：只有「属于用户」的数据走这里。设备级偏好（语言、通知开关）是全局的、
/// **不要**分桶——那些跟着设备而非账号。
class UserScopedStorage {
  UserScopedStorage._();

  static final GetStorage _storage = GetStorage();

  static String get _uid {
    try {
      final id = Get.find<UserController>().userId.value;
      return id.isNotEmpty ? id : 'guest';
    } catch (_) {
      return 'guest';
    }
  }

  static String _scopedKey(String key) => 'u:$_uid:$key';

  static T? read<T>(String key) => _storage.read<T>(_scopedKey(key));

  /// 按**指定 userId** 读分桶数据（不经 [Get.find]）。
  ///
  /// 用于会话恢复等**在 UserController.onInit 期间**的读取：此时若走 [read]→[_uid]→
  /// `Get.find<UserController>()` 会在控制器自身 onInit 里 Get.find 自身，触发 GetX 重入
  /// （onInit 被反复执行）。调用方此时已持有 userId，直接传入即可绕开。
  static T? readForUser<T>(String userId, String key) {
    final uid = userId.isNotEmpty ? userId : 'guest';
    return _storage.read<T>('u:$uid:$key');
  }

  static Future<void> write(String key, dynamic value) =>
      _storage.write(_scopedKey(key), value);

  static Future<void> remove(String key) => _storage.remove(_scopedKey(key));

  /// 清空指定 userId 桶下的一组键（登出时按需清理易失缓存）。
  ///
  /// 分桶本身已保证 B 读不到 A 的数据，通常无需删除；这个方法留给「登出即彻底抹掉本用户
  /// 易失缓存」的场景（如 sessionId 缓存），避免桶无限增长。
  static Future<void> removeForUser(String userId, List<String> keys) async {
    final uid = userId.isNotEmpty ? userId : 'guest';
    for (final key in keys) {
      await _storage.remove('u:$uid:$key');
    }
  }
}
