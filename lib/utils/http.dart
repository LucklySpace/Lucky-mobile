import 'dart:io';

import 'package:dio/dio.dart' as dio;
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_im/constants/app_constant.dart';
import 'package:flutter_im/exceptions/app_exception.dart';

import '../../config/app_config.dart';

/// 统一解析 HTTP 响应体
Result<T> normalizeResponse<T>(
    dynamic responseData, T Function(dynamic)? fromJson) {
  final timestamp = DateTime.now().millisecondsSinceEpoch;

  if (responseData is Map<String, dynamic>) {
    final hasResultEnvelope = responseData.containsKey('code') &&
        (responseData.containsKey('data') ||
            responseData.containsKey('message'));

    if (hasResultEnvelope) {
      final result = Result<T>.fromJson(responseData, fromJson);
      if (result.code != AppConstants.httpStatusSuccess) {
        // 预留：401 等全局业务拦截
      }
      return result;
    }

    // im-message 等：直接返回 VO（如 { items: [...] }）
    try {
      final parsed =
          fromJson != null ? fromJson(responseData) : responseData as T?;
      return Result<T>(
        code: AppConstants.httpStatusSuccess,
        message: 'success',
        data: parsed,
        timestamp: timestamp,
      );
    } catch (e) {
      return Result<T>(
        code: -1,
        message: '响应解析失败: $e',
        timestamp: timestamp,
      );
    }
  }

  if (fromJson != null && responseData != null) {
    try {
      return Result<T>(
        code: AppConstants.httpStatusSuccess,
        message: 'success',
        data: fromJson(responseData),
        timestamp: timestamp,
      );
    } catch (e) {
      return Result<T>(
        code: -1,
        message: '响应解析失败: $e',
        timestamp: timestamp,
      );
    }
  }

  return Result<T>(
    code: AppConstants.httpStatusSuccess,
    message: 'success',
    data: responseData is T ? responseData : null,
    timestamp: timestamp,
  );
}

class HttpConfig {
  final String baseUrl;
  final Map<String, String>? serviceBaseUrls;
  final Map<String, String>? staticHeaders;
  final Future<Map<String, String>> Function()? dynamicHeaderBuilder;
  final Function(String message)? onGlobalError;
  final bool enableLogging;

  /// 收到 401 时用 refreshToken 换新令牌。返回 true 表示刷新成功、可以重放原请求。
  ///
  /// 由 [Http] 保证**单飞**：并发的 401 只会触发一次刷新，其余请求等这一次的结果。
  final Future<bool> Function()? onUnauthorized;

  /// 刷新失败（refreshToken 也过期/无效）时回调，通常是跳登录页。
  final void Function()? onAuthExpired;

  HttpConfig({
    required this.baseUrl,
    this.serviceBaseUrls,
    this.staticHeaders,
    this.dynamicHeaderBuilder,
    this.onGlobalError,
    this.onUnauthorized,
    this.onAuthExpired,
    this.enableLogging = true,
  });
}

// 拦截器类型定义（参考 Axios 拦截器）
typedef RequestInterceptor = Future<dio.RequestOptions> Function(
    dio.RequestOptions options);
typedef ResponseInterceptor = Future<dio.Response> Function(
    dio.Response response);
typedef ErrorInterceptor = Future<dio.DioException> Function(
    dio.DioException error);

// HTTP 工具类（单例模式，简单易用，支持扩展）
class Http {
  static final Http _instance = Http._internal();

  factory Http() => _instance;

  Http._internal();

  /// 暴露唯一的 Dio 实例给 Retrofit 生成客户端。
  ///
  /// Retrofit 只负责声明 endpoint；鉴权、签名、401 单飞刷新、超时和日志仍全部由
  /// 本类的拦截器负责，避免出现两套网络行为。
  dio.Dio get dioClient => _dio;

  late final dio.Dio _dio;
  HttpConfig? _config;

  // 拦截器列表（允许外部添加多个）
  final List<RequestInterceptor> _requestInterceptors = [];
  final List<ResponseInterceptor> _responseInterceptors = [];
  final List<ErrorInterceptor> _errorInterceptors = [];

  // 初始化方法（必须调用一次设置配置）
  void init(HttpConfig config) {
    _config = config;
    _dio = dio.Dio(dio.BaseOptions(
      baseUrl: config.baseUrl,
      connectTimeout: const Duration(seconds: AppConfig.connectTimeout),
      receiveTimeout: const Duration(seconds: AppConfig.receiveTimeout),
      sendTimeout: const Duration(seconds: AppConfig.sendTimeout),
      headers: config.staticHeaders,
    ));

    _setupSSL();
    _setupInterceptors();
  }

  void _setupSSL() {
    if (kDebugMode) {
      (_dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final client = HttpClient();
        client.badCertificateCallback =
            (X509Certificate cert, String host, int port) => true;
        return client;
      };
    }
  }

  // 设置内置拦截器（动态 header、默认 content-type、日志等）
  void _setupInterceptors() {
    _dio.interceptors.add(dio.InterceptorsWrapper(
      onRequest: (options, handler) async {
        // 应用所有请求拦截器
        for (var interceptor in _requestInterceptors) {
          options = await interceptor(options);
        }

        // 内置：动态 header（可通过 extra.skipAuth 跳过，如 refresh token）
        if (_config?.dynamicHeaderBuilder != null &&
            options.extra['skipAuth'] != true) {
          final dynamicHeaders = await _config!.dynamicHeaderBuilder!();
          options.headers.addAll(dynamicHeaders);
        }

        // 内置：默认 Content-Type
        options.headers['Content-Type'] ??= 'application/json';

        // 内置：日志
        if (_config?.enableLogging ?? false) {
          debugPrint('📡 请求: ${options.method} ${options.uri}');
        }

        return handler.next(options);
      },
      onResponse: (response, handler) async {
        // 应用所有响应拦截器
        for (var interceptor in _responseInterceptors) {
          response = await interceptor(response);
        }

        // 内置：日志
        if (_config?.enableLogging ?? false) {
          debugPrint(
              '✅ 响应: ${response.statusCode} ${response.requestOptions.uri}');
        }

        return handler.next(response);
      },
      onError: (dio.DioException e, handler) async {
        // 应用所有错误拦截器
        for (var interceptor in _errorInterceptors) {
          e = await interceptor(e);
        }

        // 内置：401 自动刷新令牌并重放原请求
        if (await _shouldRetryAfterRefresh(e)) {
          try {
            final response = await _replay(e.requestOptions);
            return handler.resolve(response);
          } catch (retryError) {
            if (retryError is dio.DioException) {
              return handler.next(retryError);
            }
            return handler.next(e);
          }
        }

        // 内置：日志和全局错误回调
        final message = e.message ?? 'Unknown error';
        if (_config?.enableLogging ?? false) {
          debugPrint('❌ 错误: $message [${e.requestOptions.uri}]');
        }
        _config?.onGlobalError?.call(message);

        return handler.next(e);
      },
    ));
  }

  /// 进行中的刷新任务。
  ///
  /// **单飞**：令牌过期时往往是一批请求同时 401，如果每个都各自去刷新，会打出 N 个
  /// refresh 请求；而 refreshToken 通常是一次性的（用掉即轮换），后到的刷新会拿着已作废的
  /// refreshToken 失败，把用户直接踹到登录页。所以并发的 401 必须共享同一个刷新 Future。
  Future<bool>? _refreshing;

  Future<bool> _shouldRetryAfterRefresh(dio.DioException e) async {
    if (e.response?.statusCode != 401) return false;

    final options = e.requestOptions;
    // refresh 接口自己 401（refreshToken 也废了）→ 不能再套娃刷新
    if (options.extra['skipAuth'] == true) return false;
    // 每个请求只重试一次，避免刷新成功但服务端仍返回 401 时无限循环
    if (options.extra[_retriedKey] == true) return false;
    if (_config?.onUnauthorized == null) return false;

    final refreshed = await (_refreshing ??= _runRefresh());
    if (!refreshed) return false;

    options.extra[_retriedKey] = true;
    return true;
  }

  Future<bool> _runRefresh() async {
    try {
      final ok = await _config!.onUnauthorized!();
      if (!ok) {
        _config?.onAuthExpired?.call();
      }
      return ok;
    } catch (e) {
      debugPrint('❌ 刷新令牌异常: $e');
      _config?.onAuthExpired?.call();
      return false;
    } finally {
      _refreshing = null;
    }
  }

  /// 用刷新后的令牌重放原请求（onRequest 拦截器会重新注入 Authorization 头）
  Future<dio.Response<dynamic>> _replay(dio.RequestOptions options) {
    return _dio.request<dynamic>(
      options.path,
      data: options.data,
      queryParameters: options.queryParameters,
      cancelToken: options.cancelToken,
      options: dio.Options(
        method: options.method,
        headers: options.headers,
        responseType: options.responseType,
        contentType: options.contentType,
        extra: options.extra,
      ),
    );
  }

  static const String _retriedKey = '__retriedAfterRefresh';

  // 添加拦截器方法（外部可扩展，参考 Axios）
  void addRequestInterceptor(RequestInterceptor interceptor) {
    _requestInterceptors.add(interceptor);
  }

  void addResponseInterceptor(ResponseInterceptor interceptor) {
    _responseInterceptors.add(interceptor);
  }

  void addErrorInterceptor(ErrorInterceptor interceptor) {
    _errorInterceptors.add(interceptor);
  }

  // 核心请求方法（支持 service 切换 baseUrl）
  Future<Result<T>> request<T>(
    String path, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic)? fromJson,
    String? service,
    dio.Options? options,
  }) async {
    try {
      dio.Options requestOptions =
          (options ?? dio.Options()).copyWith(method: method);
      String requestPath = path;

      // 支持多种服务：如果指定 service，切换 baseUrl
      if (service != null &&
          _config?.serviceBaseUrls?.containsKey(service) == true) {
        final serviceBaseUrl = _config!.serviceBaseUrls![service]!;
        if (!path.startsWith('http')) {
          requestPath =
              serviceBaseUrl + (path.startsWith('/') ? path : '/$path');
        }
      } else {}

      final response = await _dio.request(
        requestPath,
        data: data,
        queryParameters: queryParameters,
        options: requestOptions,
      );

      return normalizeResponse<T>(response.data, fromJson);
    } on dio.DioException catch (e) {
      final appEx = NetworkException.fromDioError(e);
      return Result<T>(
        code: appEx.code ?? -1,
        message: appEx.message,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (e) {
      return Result<T>(
        code: -1,
        message: e.toString(),
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  // 快捷方法：GET
  Future<Result<T>> get<T>(
    String path, {
    Map<String, dynamic>? params,
    T Function(dynamic)? fromJson,
    String? service,
    dio.Options? options,
  }) {
    return request<T>(path,
        method: 'GET',
        queryParameters: params,
        fromJson: fromJson,
        service: service,
        options: options);
  }

  // 快捷方法：POST
  Future<Result<T>> post<T>(
    String path, {
    dynamic data,
    T Function(dynamic)? fromJson,
    String? service,
    dio.Options? options,
  }) {
    return request<T>(path,
        method: 'POST',
        data: data,
        fromJson: fromJson,
        service: service,
        options: options);
  }

  // 可以添加更多方法如 put, delete 等，类似 Axios
  Future<Result<T>> put<T>(
    String path, {
    dynamic data,
    T Function(dynamic)? fromJson,
    String? service,
    dio.Options? options,
  }) {
    return request<T>(path,
        method: 'PUT',
        data: data,
        fromJson: fromJson,
        service: service,
        options: options);
  }

  Future<Result<T>> delete<T>(
    String path, {
    dynamic data,
    T Function(dynamic)? fromJson,
    String? service,
    dio.Options? options,
  }) {
    return request<T>(path,
        method: 'DELETE',
        data: data,
        fromJson: fromJson,
        service: service,
        options: options);
  }
}

// 链式调用扩展（参考 Promise 链式，增强可读性）
extension HttpResultExt<T> on Future<Result<T>> {
  /// 成功时执行
  Future<Result<T>> onSuccess(Function(T? data) action) async {
    final result = await this;
    if (result.isSuccess) {
      action(result.data);
    }
    return result;
  }

  /// 失败时执行
  Future<Result<T>> onError(Function(int code, String message) action) async {
    final result = await this;
    if (!result.isSuccess) {
      action(result.code, result.message);
    }
    return result;
  }

  /// 无论成功失败都会在最后执行
  Future<Result<T>> onFinish(Function() action) async {
    try {
      return await this;
    } finally {
      action();
    }
  }
}

class Result<T> {
  final int code;
  final String message;
  final T? data;
  final int timestamp;

  Result({
    required this.code,
    required this.message,
    this.data,
    required this.timestamp,
  });

  /// 是否成功
  bool get isSuccess => code == 200 || code == 0;

  /// 连接层失败（超时、拒绝连接等），非业务错误。
  bool get isConnectionFailure =>
      code == -1001 || code == -1006 || code == -1000;

  /// 从 JSON 转换，支持泛型转换函数
  /// 稳健地把响应里的整型字段解析成 int。
  ///
  /// 后端 `JacksonLongIdConfig` 用 `ToStringSerializer` 把所有 Long/BigInteger 序列化成
  /// **字符串**（防雪花 ID 在 JS/JSON 里丢精度）。信封里的 `timestamp` 就是 Long，
  /// 因此收到的是 `"1784087947203"` 而非数字。直接把它塞进 `int timestamp` 字段会抛
  /// TypeError，异常被 request() 外层 catch 吞掉后，**每个成功响应都会被误判为失败**
  /// （getPublicKey 就是这样"失败"导致登录拿不到公钥）。这里统一按 String/num 兜住。
  static int _toInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  factory Result.fromJson(Map<String, dynamic> json,
      [T Function(dynamic)? fromJsonT]) {
    final dataJson = json['data'];
    final timestamp = _toInt(
      json['timestamp'],
      DateTime.now().millisecondsSinceEpoch,
    );
    T? parsedData;

    if (dataJson != null && fromJsonT != null) {
      try {
        parsedData = fromJsonT(dataJson);
      } catch (e) {
        return Result<T>(
          code: -1,
          message: '响应解析失败: $e',
          timestamp: timestamp,
        );
      }
    } else if (dataJson is T) {
      parsedData = dataJson;
    }

    return Result<T>(
      code: _toInt(json['code'], -1),
      message: json['message']?.toString() ?? '',
      data: parsedData ?? dataJson,
      timestamp: timestamp,
    );
  }

  /// 转换数据类型
  Result<R> map<R>(R Function(T? data) mapper) {
    return Result<R>(
      code: code,
      message: message,
      data: mapper(data),
      timestamp: timestamp,
    );
  }

  @override
  String toString() => 'Result(code: $code, message: $message, data: $data)';

  void operator [](String other) {}
}
