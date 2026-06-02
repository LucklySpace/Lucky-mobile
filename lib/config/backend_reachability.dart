import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_config.dart';

/// 探测网关是否可达，避免后端未启动时对每个会话重复请求。
class BackendReachability {
  BackendReachability._();

  static const _cacheTtl = Duration(seconds: 15);
  static const _probeTimeout = Duration(seconds: 2);

  static bool? _cached;
  static DateTime? _cachedAt;

  static void invalidate() {
    _cached = null;
    _cachedAt = null;
  }

  /// 返回 true 表示网关 health 可访问。
  static Future<bool> isReachable({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cached != null &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < _cacheTtl) {
      return _cached!;
    }

    final uri = Uri.parse('${AppConfig.apiServer}/actuator/health');
    try {
      final client = HttpClient()..connectionTimeout = _probeTimeout;
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(_probeTimeout);
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      await response.drain();
      client.close(force: true);
      _cached = ok;
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('⚠️ 后端探测失败: $uri → $e');
      }
      _cached = false;
      if (kDebugMode) {
        debugPrint('$st');
      }
    }
    _cachedAt = DateTime.now();
    return _cached ?? false;
  }

  /// 不可达时返回面向用户的提示文案。
  static Future<String?> unreachableMessage() async {
    if (await isReachable()) return null;
    return AppConfig.backendUnreachableHint;
  }
}
