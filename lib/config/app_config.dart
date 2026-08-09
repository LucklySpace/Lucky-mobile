import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'dev_api_host_resolver.dart';

enum Environment {
  dev,
  staging,
  prod,
}

class AppConfig {
  AppConfig._();

  // ==================== 环境配置 ====================

  static late Environment _currentEnv;
  static late String _apiHost;
  static late String _configuredApiHost;
  static late String _wsHost;
  static late int _apiPort;
  static late int _wsPort;
  static late bool _useHttps;

  static bool get isDebug => kDebugMode;

  static bool get useHttps => _useHttps;

  static String get _httpScheme => _useHttps ? 'https' : 'http';

  static String get _wsScheme => _useHttps ? 'wss' : 'ws';

  /// 初始化配置，读取 .env 文件
  static void init() {
    _currentEnv = _parseEnv(dotenv.env['ENVIRONMENT']);
    _configuredApiHost = dotenv.env['API_HOST']?.trim() ?? '';
    _apiHost = DevApiHostResolver.resolve(
      _configuredApiHost.isEmpty
          ? DevApiHostResolver.autoHost
          : _configuredApiHost,
    );
    final configuredWsHost = dotenv.env['WS_HOST']?.trim() ?? '';
    _wsHost = DevApiHostResolver.resolve(
      configuredWsHost.isEmpty ? _configuredApiHost : configuredWsHost,
    );

    final useHttpsEnv = dotenv.env['USE_HTTPS'];
    if (useHttpsEnv != null) {
      _useHttps = useHttpsEnv.toLowerCase() == 'true';
    } else {
      _useHttps = _currentEnv == Environment.prod;
    }

    _apiPort = int.tryParse(dotenv.env['API_PORT'] ?? '') ?? 9191;
    _wsPort = int.tryParse(dotenv.env['WS_PORT'] ?? '') ?? 19000;

    if (isDebug) {
      final misconfig = DevApiHostResolver.loopbackMisconfigurationHint(
        _configuredApiHost.isEmpty
            ? DevApiHostResolver.autoHost
            : _configuredApiHost,
      );
      if (misconfig != null) {
        debugPrint('⚠️ $misconfig');
      }
    }
  }

  /// 配置中的原始 API_HOST（未做平台解析）。
  static String get configuredApiHost => _configuredApiHost.isEmpty
      ? DevApiHostResolver.autoHost
      : _configuredApiHost;

  /// 解析后的 API 主机（用于连接）。
  static String get resolvedApiHost => _apiHost;

  static Environment _parseEnv(String? env) {
    switch (env?.toLowerCase()) {
      case 'staging':
        return Environment.staging;
      case 'prod':
      case 'production':
        return Environment.prod;
      default:
        return Environment.dev;
    }
  }

  // ==================== API 服务配置 ====================

  static String get apiServer => '$_httpScheme://$_apiHost:$_apiPort';

  /// 后端不可达时的用户提示（含当前配置的服务地址）。
  static String get backendUnreachableHint {
    final target = apiServer;
    final loopbackHint =
        DevApiHostResolver.loopbackMisconfigurationHint(configuredApiHost);
    if (loopbackHint != null) {
      return '$loopbackHint\n当前配置: $target';
    }
    return '无法连接服务器 $target，请确认 im-gateway 已启动（端口 $_apiPort）且地址配置正确';
  }

  static Map<String, String> get serviceUrls => {
        'auth': '$apiServer/auth',
        'business': '$apiServer/business',
        'message': '$apiServer/message',
        'oss': '$apiServer/oss',
        'wallet': '$apiServer/wallet',
        'lbs': '$apiServer/lbs',
        'push': '$apiServer/push',
        'ai': '$apiServer/ai',
        'translation': '$apiServer/translation',
        'system': '$apiServer/system',
        // 网关路由名是 /plat/**（不是服务注册名 im-platform）。
        'platform': '$apiServer/plat',
        'webrtc': '$_httpScheme://$_apiHost',
      };

  /// 位置消息气泡的静态地图缩略图 URL（服务端代理，key 不下发；404 时客户端瓦片降级）
  static String lbsStaticMapUrl(double lat, double lng,
          {int zoom = 15, int width = 400, int height = 240}) =>
      '$apiServer/lbs/api/v1/lbs/map/staticmap?lat=$lat&lng=$lng&zoom=$zoom&width=$width&height=$height';

  static const String baseApi = '/api';

  static String get wsServer => '$_wsScheme://$_wsHost:$_wsPort/im';

  /// 通话信令地址：im-live 的 `/live` WebSocket。
  ///
  /// 走网关（`/live/**` 已在网关放行、由 im-live 的握手 handler 自行鉴权），
  /// 因此用网关端口而不是 im-connect 的长连接端口。
  /// 旧值 `:19000/meet` 端口与路径双错——19000 是 im-connect，且 im-live 的路径是 `/live`。
  static String get liveWsServer => '$_wsScheme://$_apiHost:$_apiPort/live';

  /// 长连接协议：json | proto（与 im-connect-netty lucky.im.connect.netty.config.protocol 一致）
  static String get protocolType =>
      dotenv.env['WS_PROTOCOL']?.trim().isNotEmpty == true
          ? dotenv.env['WS_PROTOCOL']!.trim()
          : 'proto';

  static String get webRtcServer => 'webRTC://$_apiHost/live/';

  // ==================== 功能开关 ====================

  /// 钱包功能开关。
  ///
  /// 钱包页依赖 `im-wallet` 服务，但 lucky-cloud 里**没有这个模块**——网关配了 `/wallet/**`
  /// 路由，后面却没有服务在跑。开着的话用户点进去只会一路报错。
  /// 后端补齐 im-wallet 后把这里改成 true（或改成读环境变量），页面与 API 代码都原样保留。
  static const bool walletEnabled = false;

  // ==================== 应用信息 ====================

  static const String appName = 'Lucky IM';
  static const String releaseAppCode = 'lucky-mobile';
  static String get releaseChannel =>
      dotenv.env['RELEASE_CHANNEL']?.trim().isNotEmpty == true
          ? dotenv.env['RELEASE_CHANNEL']!.trim().toLowerCase()
          : 'stable';
  static String? get releaseVariant {
    final value = dotenv.env['RELEASE_VARIANT']?.trim();
    return value == null || value.isEmpty ? null : value.toLowerCase();
  }

  static const String version = '1.0.0';
  static const String appVersion = '1.0.0';
  static const String appDescription = '即时通讯应用';
  static const String appIcon = 'assets/logo.png';
  static const String appIconSmall = 'assets/logo_small.png';
  static const String appCopyright =
      '© 2023-2026 Lucky IM. All rights reserved.';

  static const String companyName = 'Lucky IM';
  static const String website = 'https://github.com/LucklySpace';
  static const String supportEmail = 'support@lucky-im.example.com';
  static const String businessEmail = 'business@lucky-im.example.com';
  static const String techSupportEmail = 'tech@lucky-im.example.com';

  static final String deviceType = Platform.isIOS ? 'ios' : 'android';
  static const String defaultUrl = 'https://luckly-xyz.github.io';

  // ==================== 存储配置 ====================

  static const String storeName = 'im_store';
  static const String databaseName = 'im_db.db';
  static const String databaseIndexName = 'im_index.db';

  // ==================== 业务配置 ====================

  static const int listRefreshTime = 10000;
  static const String audioPath = 'assets/audio/';
  static const String notificationTitle = 'Lucky';
  static const int messageTimeDisplayInterval = 5;
  static const int cropImageTimeout = 30;
  static const String emojiPath = 'assets/data/emoji_pack.json';
  static const String pickerPath = 'picker';

  // ==================== 网络配置 ====================

  static const int connectTimeout = 10;
  static const int receiveTimeout = 10;
  static const int sendTimeout = 10;

  /// 心跳间隔（毫秒）。
  ///
  /// 服务端 im-connect 的 `netty.config.heartBeatTime`（默认 30000ms）同时驱动空闲检测与
  /// Redis 在线 TTL——无上行 30s 即踢连接。心跳间隔必须显著小于该值，留 ≥2× 容错，
  /// 否则一次网络抖动就会被误踢。任一侧调整都要复核这个比值。
  static const int heartbeatInterval = 15000;
  static const int maxReconnectAttempts = 10;
  static const int reconnectBaseDelay = 2;

  // ==================== 分页配置 ====================

  static const int defaultPageSize = 20;
  static const int messagePageSize = 20;

  // ==================== API 签名 ====================

  static String get appId => dotenv.env['APP_ID']?.trim() ?? '';

  static String get appSecret => dotenv.env['APP_SECRET']?.trim() ?? '';

  static bool get apiSigningEnabled => appId.isNotEmpty && appSecret.isNotEmpty;

  // ==================== 工具方法 ====================

  static String getApiUrl(String path) {
    return '$apiServer$baseApi$path';
  }

  static String getFullUrl(String? url) {
    if (url == null || url.isEmpty) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    final baseUrl = apiServer;
    return '$baseUrl${url.startsWith('/') ? '' : '/'}$url';
  }

  static String getAudioPath(String fileName) {
    return '$audioPath$fileName';
  }

  static String getEnvironmentName() {
    return _currentEnv.name.toUpperCase();
  }

  static void printConfig() {
    if (!isDebug) return;

    final config = '''
╔════════════════════════════════════════╗
║      Lucky IM Configuration Info      ║
╠════════════════════════════════════════╣
║ Environment: ${getEnvironmentName().padRight(27)}║
║ Debug Mode:  ${isDebug.toString().padRight(27)}║
║ API Server:  ${apiServer.padRight(27)}║
║ API Host:    ${resolvedApiHost.padRight(27)}║
║ WS Server:   ${wsServer.padRight(27)}║
║ Version:     ${appVersion.padRight(27)}║
╚════════════════════════════════════════╝''';
    debugPrint(config);
  }
}
