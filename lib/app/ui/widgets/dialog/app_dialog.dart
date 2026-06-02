import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';

/// 统一弹窗工具
///
/// 提供全局一致的确认弹窗、输入弹窗、底部操作菜单。
/// 所有弹窗均使用圆角卡片 + 品牌主色按钮 + 缩放动画。
class AppDialog {
  AppDialog._();

  // ==================== 确认弹窗 ====================

  /// 显示确认弹窗，返回用户是否点击了确认
  static Future<bool> confirm({
    required String title,
    required String content,
    String? cancelText,
    String? confirmText,
    Color? confirmColor,
    bool barrierDismissible = true,
  }) async {
    final result = await Get.dialog<bool>(
      _ConfirmDialog(
        title: title,
        content: content,
        cancelText: cancelText ?? 'cancel'.tr,
        confirmText: confirmText ?? 'confirm'.tr,
        confirmColor: confirmColor ?? AppColors.primary,
      ),
      barrierDismissible: barrierDismissible,
      transitionDuration: const Duration(milliseconds: 250),
      transitionCurve: Curves.easeOutBack,
    );
    return result ?? false;
  }

  /// 显示危险操作确认弹窗（红色确认按钮）
  static Future<bool> danger({
    required String title,
    required String content,
    String? cancelText,
    String? confirmText,
  }) =>
      confirm(
        title: title,
        content: content,
        cancelText: cancelText,
        confirmText: confirmText ?? '确认删除',
        confirmColor: AppColors.error,
      );

  // ==================== 输入弹窗 ====================

  /// 显示单行输入弹窗，返回用户输入的文本（取消返回 null）
  static Future<String?> input({
    required String title,
    String? hintText,
    String? initialValue,
    String? cancelText,
    String? confirmText,
    int maxLength = 50,
    int maxLines = 1,
  }) {
    return Get.dialog<String>(
      _InputDialog(
        title: title,
        hintText: hintText,
        initialValue: initialValue,
        cancelText: cancelText ?? 'cancel'.tr,
        confirmText: confirmText ?? 'confirm'.tr,
        maxLength: maxLength,
        maxLines: maxLines,
      ),
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 250),
      transitionCurve: Curves.easeOutBack,
    );
  }

  // ==================== 底部操作菜单 ====================

  /// 显示底部操作菜单
  static Future<T?> bottomSheet<T>({
    required List<BottomSheetAction<T>> actions,
    String? title,
  }) {
    return Get.bottomSheet<T>(
      _BottomSheetMenu<T>(actions: actions, title: title),
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
    );
  }
}

// ==================== 底部菜单数据模型 ====================

class BottomSheetAction<T> {
  final String label;
  final T value;
  final IconData? icon;
  final Color? textColor;

  const BottomSheetAction({
    required this.label,
    required this.value,
    this.icon,
    this.textColor,
  });
}

// ==================== 确认弹窗组件 ====================

class _ConfirmDialog extends StatelessWidget {
  final String title;
  final String content;
  final String cancelText;
  final String confirmText;
  final Color confirmColor;

  const _ConfirmDialog({
    required this.title,
    required this.content,
    required this.cancelText,
    required this.confirmText,
    required this.confirmColor,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing40),
        decoration: BoxDecoration(
          color: AppColors.themed.cardSurface,
          borderRadius: BorderRadius.circular(AppSizes.radius16),
          boxShadow: const [
            BoxShadow(
              color: AppColors.shadow,
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: AppSizes.spacing24),
              // 标题
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.spacing20),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: AppSizes.font18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.themed.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              SizedBox(height: AppSizes.spacing12),
              // 内容
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.spacing24),
                child: Text(
                  content,
                  style: TextStyle(
                    fontSize: AppSizes.font14,
                    color: AppColors.themed.textSecondary,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              SizedBox(height: AppSizes.spacing24),
              // 分割线
              Divider(height: 1, color: AppColors.themed.divider),
              // 按钮
              SizedBox(
                height: AppSizes.spacing50,
                child: Row(
                  children: [
                    Expanded(
                      child: _DialogButton(
                        text: cancelText,
                        color: AppColors.themed.textSecondary,
                        onTap: () => Get.back(result: false),
                        borderRadius: const BorderRadius.only(
                          bottomLeft: Radius.circular(AppSizes.radius16),
                        ),
                      ),
                    ),
                    Container(
                      width: 1,
                      color: AppColors.themed.divider,
                    ),
                    Expanded(
                      child: _DialogButton(
                        text: confirmText,
                        color: confirmColor,
                        fontWeight: FontWeight.w600,
                        onTap: () => Get.back(result: true),
                        borderRadius: const BorderRadius.only(
                          bottomRight: Radius.circular(AppSizes.radius16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== 输入弹窗组件 ====================

class _InputDialog extends StatefulWidget {
  final String title;
  final String? hintText;
  final String? initialValue;
  final String cancelText;
  final String confirmText;
  final int maxLength;
  final int maxLines;

  const _InputDialog({
    required this.title,
    this.hintText,
    this.initialValue,
    required this.cancelText,
    required this.confirmText,
    required this.maxLength,
    required this.maxLines,
  });

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: AppSizes.spacing40),
        decoration: BoxDecoration(
          color: AppColors.themed.cardSurface,
          borderRadius: BorderRadius.circular(AppSizes.radius16),
          boxShadow: const [
            BoxShadow(
              color: AppColors.shadow,
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: AppSizes.spacing24),
              // 标题
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.spacing20),
                child: Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: AppSizes.font18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.themed.textPrimary,
                  ),
                ),
              ),
              SizedBox(height: AppSizes.spacing16),
              // 输入框
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.spacing20),
                child: TextField(
                  controller: _controller,
                  maxLength: widget.maxLength,
                  maxLines: widget.maxLines,
                  autofocus: true,
                  style: TextStyle(
                    fontSize: AppSizes.font14,
                    color: AppColors.themed.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hintText,
                    hintStyle: TextStyle(
                      fontSize: AppSizes.font14,
                      color: AppColors.themed.textHint,
                    ),
                    filled: true,
                    fillColor: AppColors.themed.inputFill,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSizes.spacing14,
                      vertical: AppSizes.spacing12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(AppSizes.radius8),
                      borderSide: BorderSide.none,
                    ),
                    counterStyle: TextStyle(
                      fontSize: AppSizes.font12,
                      color: AppColors.themed.textHint,
                    ),
                  ),
                ),
              ),
              SizedBox(height: AppSizes.spacing16),
              // 分割线
              Divider(height: 1, color: AppColors.themed.divider),
              // 按钮
              SizedBox(
                height: AppSizes.spacing50,
                child: Row(
                  children: [
                    Expanded(
                      child: _DialogButton(
                        text: widget.cancelText,
                        color: AppColors.themed.textSecondary,
                        onTap: Get.back,
                        borderRadius: const BorderRadius.only(
                          bottomLeft: Radius.circular(AppSizes.radius16),
                        ),
                      ),
                    ),
                    Container(width: 1, color: AppColors.themed.divider),
                    Expanded(
                      child: _DialogButton(
                        text: widget.confirmText,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                        onTap: () {
                          final text = _controller.text.trim();
                          if (text.isNotEmpty) {
                            Get.back(result: text);
                          }
                        },
                        borderRadius: const BorderRadius.only(
                          bottomRight: Radius.circular(AppSizes.radius16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== 底部菜单组件 ====================

class _BottomSheetMenu<T> extends StatelessWidget {
  final List<BottomSheetAction<T>> actions;
  final String? title;

  const _BottomSheetMenu({required this.actions, this.title});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing12,
          vertical: AppSizes.spacing8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 操作列表
            Container(
              decoration: BoxDecoration(
                color: AppColors.themed.cardSurface,
                borderRadius: BorderRadius.circular(AppSizes.radius16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: AppSizes.spacing14),
                      child: Text(
                        title!,
                        style: TextStyle(
                          fontSize: AppSizes.font13,
                          color: AppColors.themed.textHint,
                        ),
                      ),
                    ),
                    Divider(height: 1, color: AppColors.themed.divider),
                  ],
                  ...List.generate(actions.length, (index) {
                    final action = actions[index];
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (index > 0 && title == null)
                          Divider(
                              height: 1, color: AppColors.themed.divider),
                        InkWell(
                          onTap: () => Get.back<T>(result: action.value),
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(
                              index == 0 && title == null
                                  ? AppSizes.radius16
                                  : 0,
                            ),
                            bottom: Radius.circular(
                              index == actions.length - 1
                                  ? AppSizes.radius16
                                  : 0,
                            ),
                          ),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                vertical: AppSizes.spacing16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (action.icon != null) ...[
                                  Icon(
                                    action.icon,
                                    size: AppSizes.iconMedium,
                                    color: action.textColor ??
                                        AppColors.themed.textPrimary,
                                  ),
                                  SizedBox(
                                      width: AppSizes.spacing8),
                                ],
                                Text(
                                  action.label,
                                  style: TextStyle(
                                    fontSize: AppSizes.font16,
                                    color: action.textColor ??
                                        AppColors.themed.textPrimary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                ],
              ),
            ),
            SizedBox(height: AppSizes.spacing8),
            // 取消按钮
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.themed.cardSurface,
                borderRadius: BorderRadius.circular(AppSizes.radius16),
              ),
              child: InkWell(
                onTap: Get.back,
                borderRadius: BorderRadius.circular(AppSizes.radius16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      vertical: AppSizes.spacing16),
                  child: Text(
                    'cancel'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppSizes.font16,
                      color: AppColors.themed.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== 通用弹窗按钮 ====================

class _DialogButton extends StatelessWidget {
  final String text;
  final Color color;
  final FontWeight? fontWeight;
  final VoidCallback onTap;
  final BorderRadius borderRadius;

  const _DialogButton({
    required this.text,
    required this.color,
    this.fontWeight,
    required this.onTap,
    required this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: borderRadius,
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: AppSizes.font16,
            color: color,
            fontWeight: fontWeight ?? FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
