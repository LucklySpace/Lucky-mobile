import 'package:flutter/services.dart';

/// 跨端一致的 emoji 图片化（Twemoji 方案）。
///
/// 原生 emoji 依赖系统字体：iOS=Apple Color Emoji、Android=Noto Color Emoji，同一码点在两端字形不同。
/// 为了让 iOS/Android/桌面端看到**完全一致**的 emoji 字形，统一用 Twemoji 的 SVG 图集渲染。
///
/// 与 lucky-client 的 `src/utils/twemoji.ts` **逐字对齐**——只内联「码点 → 文件名」算法，
/// SVG 资源来自同一套 `@twemoji/svg`（全量打包在 `assets/twemoji/`）。
///
/// 「某个字符是不是 emoji」直接等价于「有没有对应的 twemoji 资源」（[has]）——
/// 全量打包后，任意标准 emoji 素簇都能命中；命不中的（罕见新码点/普通文字）回退系统原生渲染。
/// 这样连 emoji 码点范围表都不用维护。
class Twemoji {
  Twemoji._();

  /// SVG 资源目录（pubspec 已注册 assets/twemoji/）
  static const String assetBase = 'assets/twemoji/';

  static const String _zwj = '‍'; // ZWJ 连接符
  static const String _vs16 = '️'; // 变体选择符 VS16

  /// 可用的 iconName 集合（启动时从 AssetManifest 读入，避免在源码里硬编码 3700+ 文件名）
  static Set<String> _available = const {};
  static bool _ready = false;

  static bool get isReady => _ready;

  /// 在 App 启动时调用一次：读 AssetManifest，收集 assets/twemoji/ 下所有 SVG 的 iconName。
  static Future<void> init() async {
    if (_ready) return;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final names = <String>{};
      for (final asset in manifest.listAssets()) {
        if (asset.startsWith(assetBase) && asset.endsWith('.svg')) {
          names.add(asset.substring(assetBase.length, asset.length - 4));
        }
      }
      _available = names;
      _ready = true;
    } catch (_) {
      // 读取失败则全部回退原生渲染（has 恒 false），不影响功能
      _available = const {};
      _ready = true;
    }
  }

  /// 把 emoji 串转成用 `-` 连接的十六进制码点序列（Dart 的 runes 已按 Unicode 标量迭代，
  /// 无需像 JS 那样手工处理代理对）。
  static String _toCodePoints(String text) {
    return text.runes.map((r) => r.toRadixString(16)).join('-');
  }

  /// Twemoji 取图规则：无 ZWJ 时去掉 VS16(FE0F)，有 ZWJ 则保留完整码点。
  static String iconName(String emoji) {
    final src = emoji.contains(_zwj) ? emoji : emoji.replaceAll(_vs16, '');
    return _toCodePoints(src);
  }

  /// 该素簇是否有对应的 Twemoji 资源（即：是否作为 emoji 图片渲染）
  static bool has(String grapheme) => _available.contains(iconName(grapheme));

  /// 单个 emoji 的本地 SVG 资源路径
  static String assetPath(String emoji) => '$assetBase${iconName(emoji)}.svg';
}
