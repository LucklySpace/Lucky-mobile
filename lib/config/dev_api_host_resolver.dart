import 'dart:io';

/// 开发环境下解析 API / WebSocket 主机名。
///
/// - `localhost` / `127.0.0.1` / `auto`：按运行平台映射到可访问的宿主机地址
/// - Android 模拟器：`10.0.2.2`
/// - iOS 模拟器 / 桌面：`127.0.0.1`
/// - 真机：需用户在 `.env` 中填写电脑的局域网 IP（如 `192.168.x.x`）
class DevApiHostResolver {
  DevApiHostResolver._();

  static const String autoHost = 'auto';

  static bool isLoopbackHost(String? host) {
    if (host == null || host.trim().isEmpty) return true;
    final normalized = host.trim().toLowerCase();
    return normalized == autoHost ||
        normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '0.0.0.0';
  }

  /// 将配置中的 host 解析为当前平台可连通的地址。
  static String resolve(String? configuredHost) {
    if (!isLoopbackHost(configuredHost)) {
      return configuredHost!.trim();
    }
    if (Platform.isAndroid) {
      return '10.0.2.2';
    }
    return '127.0.0.1';
  }

  static String? loopbackMisconfigurationHint(String configuredHost) {
    if (!isLoopbackHost(configuredHost)) return null;
    final isIosSimulator =
        Platform.environment.containsKey('SIMULATOR_DEVICE_NAME');
    if (Platform.isIOS && !isIosSimulator) {
      return '当前为 iOS 真机，API_HOST 不能使用 localhost，请在 .env 中改为电脑的局域网 IP';
    }
    if (Platform.isAndroid && !isAndroidEmulator()) {
      return '当前为 Android 真机，API_HOST 不能使用 localhost，请在 .env 中改为电脑的局域网 IP';
    }
    return null;
  }

  /// 无官方 API；通过常见模拟器特征做启发式判断。
  static bool isAndroidEmulator() {
    final model = Platform.environment['MODEL']?.toLowerCase() ?? '';
    final product = Platform.environment['PRODUCT']?.toLowerCase() ?? '';
    return model.contains('sdk') ||
        product.contains('sdk') ||
        product.contains('emulator');
  }
}
