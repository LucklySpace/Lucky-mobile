import 'package:flutter_im/app/core/handlers/error_handler.dart';
import 'package:flutter_im/app/ui/widgets/dialog/app_toast.dart';
import 'package:flutter_im/exceptions/app_exception.dart';
import 'package:flutter_im/utils/http.dart';
import 'package:get/get.dart';

import '../../api/api_service.dart';

/// 控制器基类
///
/// 提供统一的 API 响应处理、Toast 提示和验证方法。
/// 所有业务控制器都应继承此类。
class BaseController extends GetxController {
  // ==================== 依赖注入 ====================

  ApiService get apiService => Get.find<ApiService>();

  // ==================== 响应式状态 ====================

  final RxBool isLoading = false.obs;
  final RxString errorMessage = ''.obs;

  // ==================== API 响应处理 ====================

  /// 统一处理 API 响应
  void handleApiResponse<T>(
    Result<T> response, {
    void Function(T data)? onSuccess,
    void Function(int code, String message)? onError,
    bool showError = true,
    bool silent = false,
  }) {
    try {
      if (response.isSuccess) {
        onSuccess?.call(response.data as T);
      } else {
        onError?.call(response.code, response.message);
        if (!silent && showError) this.showError(response.message);
        Get.log('❌ API Error: [${response.code}] ${response.message}');
      }
    } catch (e) {
      final msg = '处理响应异常: $e';
      onError?.call(-1, msg);
      if (!silent && showError) this.showError(msg);
      Get.log('❌ Response Handling Error: $e');
    }
  }

  /// 执行带加载状态的异步操作
  Future<T?> executeAsync<T>({
    required Future<T> Function() operation,
    Function(T data)? onSuccess,
    Function(int code, String message)? onError,
    bool showError = true,
  }) async {
    try {
      isLoading.value = true;
      errorMessage.value = '';
      final result = await operation();
      if (onSuccess != null) await onSuccess(result);
      return result;
    } on AppException catch (e) {
      onError?.call(e.code ?? -1, e.message);
      if (showError) this.showError(e.message);
      Get.log('❌ Error: [${e.code}] ${e.message}');
      return null;
    } on Exception catch (e) {
      final msg = '操作失败: $e';
      onError?.call(-1, msg);
      if (showError) this.showError(msg);
      Get.log('❌ Error: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  // ==================== 统一提示 ====================

  /// 显示错误提示（支持 String 和异常对象）
  void showError(dynamic message) {
    if (message == null) return;
    if (message is! String) {
      ErrorHandler.handle(message);
      return;
    }
    AppToast.error(message);
  }

  /// 显示成功提示
  void showSuccess(String message) => AppToast.success(message);

  /// 显示信息提示
  void showInfo(String message) => AppToast.info(message);

  /// 显示警告提示
  void showWarning(String message) => AppToast.warning(message);

  // ==================== 验证方法 ====================

  bool validateNotEmpty(String? value, {String fieldName = '字段'}) {
    if (value == null || value.isEmpty) {
      showError('$fieldName不能为空');
      return false;
    }
    return true;
  }

  bool validateUserId(String? userId) {
    if (userId == null || userId.isEmpty) {
      showError('用户ID未初始化，请先登录');
      return false;
    }
    return true;
  }

  // ==================== 生命周期 ====================

  @override
  void onClose() {
    isLoading.close();
    errorMessage.close();
    super.onClose();
  }
}
