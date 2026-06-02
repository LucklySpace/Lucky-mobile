import 'package:get/get.dart';

import '../../../config/app_config.dart';
import '../../../exceptions/app_exception.dart';
import '../../ui/widgets/dialog/app_toast.dart';

/// 全局错误处理器
///
/// 解析异常对象 → 记录日志 → 通过 [AppToast] 展示用户提示。
/// 所有 Toast 样式统一由 [AppToast] 控制，此处不再直接调用 Get.snackbar。
class ErrorHandler {
  ErrorHandler._();

  /// 处理并展示错误
  static void handle(
    dynamic error, {
    StackTrace? stackTrace,
    bool silent = false,
    String? tag,
  }) {
    final errorInfo = _parseError(error);
    _logError(errorInfo, stackTrace, tag);
    if (!silent) AppToast.error(errorInfo.userMessage);
    _handleSpecialError(error);
  }

  // ==================== 便捷方法（代理到 AppToast） ====================

  static void showSuccess(String message) => AppToast.success(message);
  static void showInfo(String message) => AppToast.info(message);
  static void showWarning(String message) => AppToast.warning(message);

  // ==================== 错误解析 ====================

  static ErrorInfo _parseError(dynamic error) {
    if (error is AppException) {
      return ErrorInfo(
        userMessage: error.userMessage,
        detailMessage: error.detailMessage,
        code: error.code,
        type: _getErrorType(error),
      );
    }
    if (error is FormatException) {
      return ErrorInfo(
        userMessage: '数据格式错误',
        detailMessage: error.toString(),
        type: ErrorType.parse,
      );
    }
    if (error is Exception) {
      return ErrorInfo(
        userMessage: AppConfig.isDebug ? error.toString() : '操作失败，请稍后重试',
        detailMessage: error.toString(),
        type: ErrorType.unknown,
      );
    }
    return ErrorInfo(
      userMessage: AppConfig.isDebug ? error.toString() : '发生未知错误',
      detailMessage: error.toString(),
      type: ErrorType.unknown,
    );
  }

  static ErrorType _getErrorType(AppException exception) {
    if (exception is NetworkException) return ErrorType.network;
    if (exception is BusinessException) return ErrorType.business;
    if (exception is ParseException) return ErrorType.parse;
    if (exception is ValidationException) return ErrorType.validation;
    if (exception is StorageException) return ErrorType.storage;
    if (exception is AuthException) return ErrorType.auth;
    if (exception is PermissionException) return ErrorType.permission;
    return ErrorType.unknown;
  }

  // ==================== 日志 ====================

  static void _logError(ErrorInfo info, StackTrace? stackTrace, String? tag) {
    final prefix = tag != null ? '[$tag] ' : '';
    Get.log('❌ ${prefix}ErrorHandler: ${info.detailMessage}');
    if (stackTrace != null && AppConfig.isDebug) {
      Get.log('Stack trace:\n$stackTrace');
    }
  }

  // ==================== 特殊错误处理 ====================

  static void _handleSpecialError(dynamic error) {
    if (error is AuthException) {
      Get.log('🔒 认证失败，准备跳转登录页');
    } else if (error is PermissionException) {
      Get.log('🚫 权限不足');
    }
  }
}

/// 错误类型
enum ErrorType { network, business, parse, validation, storage, auth, permission, unknown }

/// 错误信息封装
class ErrorInfo {
  final String userMessage;
  final String detailMessage;
  final int? code;
  final ErrorType type;

  ErrorInfo({
    required this.userMessage,
    required this.detailMessage,
    this.code,
    required this.type,
  });
}
