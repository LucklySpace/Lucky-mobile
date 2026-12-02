import '../../utils/user_scoped_storage.dart';

/// 服务端下发的「客户端可见配置」——对应后端 im_config 中 scope∈{CLIENT,BOTH} 的键值，
/// 随登录响应 LoginResponse.clientConfig 返回（value 均为裸串，按需解析成 bool/int）。
///
/// 对标主流 IM：配置随会话下发、免额外拉取；消息类开关（最大长度 / 撤回 / 图片…）统一由
/// 后端 im_config 单一数据源标 BOTH，平台强校验 + 客户端据此即时反馈，两侧语义一致。
///
/// 与 lucky-client 的 `clientConfig` 同构；持久化走 [UserScopedStorage] 按当前登录用户分桶，
/// 多账号切换不串号。仅登录时变一次，内存镜像同步读取即可（无需响应式订阅）。
class ClientConfigStore {
  ClientConfigStore._();

  static const String _storageKey = 'clientConfig';

  // 已知消息类开关 key（与后端 im_config 种子逐字对齐）。
  static const String kMaxLength = 'im.message.max-length';
  static const String kImageEnabled = 'im.message.image.enabled';
  static const String kVoiceEnabled = 'im.message.voice.enabled';
  static const String kRecallEnabled = 'im.message.recall.enabled';
  static const String kRecallTimeoutSec = 'message.recall.timeout-sec';
  static const String kReadReceiptEnabled = 'im.message.read-receipt.enabled';
  static const String kGroupMaxMembers = 'im.group.max-members';

  static Map<String, String> _current = const <String, String>{};

  static Map<String, String> _sanitize(dynamic raw) {
    if (raw is! Map) return const <String, String>{};
    final out = <String, String>{};
    raw.forEach((key, value) {
      if (value != null) out[key.toString()] = value.toString();
    });
    return out;
  }

  /// 登录成功：从 LoginResponse.clientConfig 水合并按用户持久化。
  static void apply(Map<String, String> config) {
    _current = Map<String, String>.from(config);
    // fire-and-forget：与最近表情/搜索历史等一致，写失败不阻断登录主链路
    UserScopedStorage.write(_storageKey, _current);
  }

  /// App 启动 / 会话恢复：userId 落定后从持久化回填内存镜像。
  ///
  /// 会话恢复发生在 `UserController.onInit` 期间，此时**必须传入已知的 [forUserId]**：否则经
  /// [UserScopedStorage.read]→`Get.find<UserController>()` 会在控制器自身 onInit 里 Get.find
  /// 自身，触发 GetX 重入（onInit 被反复执行）。不传时退回按当前登录用户读（供 onInit 之外调用）。
  static void hydrate([String? forUserId]) {
    _current = _sanitize(
      forUserId != null
          ? UserScopedStorage.readForUser<dynamic>(forUserId, _storageKey)
          : UserScopedStorage.read<dynamic>(_storageKey),
    );
  }

  /// 退出登录：清空内存镜像与持久化。
  static void clear() {
    _current = const <String, String>{};
    UserScopedStorage.remove(_storageKey);
  }

  // ---- typed 取值：缺该键或值非法时回退调用方默认（语义对齐后端 SystemRuntimeConfigReader）----

  static String getString(String key, String def) {
    final v = _current[key];
    return (v == null || v.isEmpty) ? def : v;
  }

  static bool getBool(String key, bool def) {
    final v = _current[key];
    if (v == null || v.isEmpty) return def;
    return v == 'true' || v == '1';
  }

  static int getInt(String key, int def) {
    final v = _current[key];
    if (v == null || v.isEmpty) return def;
    return int.tryParse(v.trim()) ?? def;
  }

  // ---- 具名开关（组件直接用，默认值与后端一致）----

  /// 文本单条最大字符数（默认 500）。
  static int get maxMessageLength => getInt(kMaxLength, 500);

  /// 是否允许发图片（默认 true）。
  static bool get imageEnabled => getBool(kImageEnabled, true);

  /// 是否允许发语音（默认 true）。
  static bool get voiceEnabled => getBool(kVoiceEnabled, true);

  /// 是否允许撤回（默认 true）。
  static bool get recallEnabled => getBool(kRecallEnabled, true);

  /// 撤回时间窗（默认 120s）：后端下发 message.recall.timeout-sec（秒）。
  static Duration get recallWindow => Duration(seconds: getInt(kRecallTimeoutSec, 120));

  /// 是否展示已读回执（默认 true）。
  static bool get readReceiptEnabled => getBool(kReadReceiptEnabled, true);

  /// 群最大人数（默认 500，用于创建/邀请提示）。
  static int get groupMaxMembers => getInt(kGroupMaxMembers, 500);
}
