import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';

/// 统一 Toast 提示工具
///
/// 所有页面和控制器的轻量提示（成功、失败、警告、信息）统一由此类发出，
/// 确保全局风格一致：圆角卡片 + 左侧图标 + 渐入动画。
class AppToast {
  AppToast._();

  // ==================== 快捷方法 ====================

  static void success(String message) => _show(
        message: message,
        icon: Icons.check_circle_rounded,
        backgroundColor: AppColors.success,
      );

  static void error(String message) => _show(
        message: message,
        icon: Icons.error_rounded,
        backgroundColor: AppColors.error,
      );

  static void warning(String message) => _show(
        message: message,
        icon: Icons.warning_amber_rounded,
        backgroundColor: AppColors.warning,
      );

  static void info(String message) => _show(
        message: message,
        icon: Icons.info_rounded,
        backgroundColor: AppColors.primary,
      );

  // ==================== 防重复机制 ====================

  static DateTime? _lastTime;
  static String? _lastMessage;
  static const int _deduplicateMs = 800;

  // ==================== 核心实现 ====================

  static void _show({
    required String message,
    required IconData icon,
    required Color backgroundColor,
  }) {
    if (Get.context == null || message.trim().isEmpty) return;

    // 防抖：短时间内相同消息不重复弹出
    final now = DateTime.now();
    if (_lastMessage == message && _lastTime != null) {
      if (now.difference(_lastTime!).inMilliseconds < _deduplicateMs) return;
    }
    _lastMessage = message;
    _lastTime = now;

    if (Get.isSnackbarOpen) {
      Get.closeAllSnackbars();
    }

    Get.rawSnackbar(
      messageText: Row(
        children: [
          Icon(icon, color: Colors.white, size: AppSizes.iconMedium),
          const SizedBox(width: AppSizes.spacing12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppSizes.font14,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      backgroundColor: backgroundColor,
      borderRadius: AppSizes.radius12,
      margin: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing8,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing14,
      ),
      snackPosition: SnackPosition.TOP,
      duration: const Duration(seconds: 2),
      animationDuration: const Duration(milliseconds: 300),
      isDismissible: true,
      dismissDirection: DismissDirection.horizontal,
      snackStyle: SnackStyle.FLOATING,
    );
  }
}
