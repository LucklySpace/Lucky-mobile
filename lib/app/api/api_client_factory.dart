import 'package:dio/dio.dart';

import '../../config/app_config.dart';
import '../../exceptions/app_exception.dart';
import '../../utils/http.dart';

/// Retrofit 客户端的统一装配入口。
///
/// 所有业务 API 必须从这里取得 [Dio] 和服务地址，确保沿用同一套鉴权、签名、
/// Token 刷新和错误处理策略。
class ImApiFactory {
  ImApiFactory._();

  static Dio get dio => Http().dioClient;

  static String baseUrl(String service) {
    final value = AppConfig.serviceUrls[service];
    if (value == null || value.isEmpty) {
      throw StateError('未配置 API 服务: $service');
    }
    return value;
  }

  /// 把 Retrofit 的抛异常语义适配为项目既有的 [Result] 语义。
  static Future<Result<T>> execute<T>(
    Future<dynamic> Function() request, {
    T Function(dynamic json)? fromJson,
  }) async {
    try {
      final raw = await request();
      return normalizeResponse<T>(raw, fromJson);
    } on DioException catch (error) {
      final exception = NetworkException.fromDioError(error);
      return Result<T>(
        code: exception.code ?? -1,
        message: exception.message,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (error) {
      return Result<T>(
        code: -1,
        message: error.toString(),
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  /// 把强类型模型的 `fromJson(Map)` 适配到统一响应解码器。
  static T Function(dynamic) mapDecoder<T>(
    T Function(Map<String, dynamic> json) decoder,
  ) =>
      (raw) => decoder(Map<String, dynamic>.from(raw as Map));
}
