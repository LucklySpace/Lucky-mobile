import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';

/// 统一弹窗工具——**全应用唯一的弹窗入口**。
///
/// 提供确认弹窗、输入弹窗、底部操作菜单。不要再用原生 `AlertDialog`，也不要另起一套
/// 自定义弹窗：那正是此前 4 套弹窗并存、样式各异的原因。
///
/// 视觉规范（简洁 / 美观 / 大方）：
/// - 大圆角卡片 + 克制的柔和投影，不用分割线切割版面；
/// - 留白优先：内容区四周 [_padding]，标题与正文、正文与按钮之间层次分明；
/// - 按钮为并排填充式——取消用中性底、确认用主色（危险操作用错误色），
///   而非「分割线 + 等分文字按钮」那种密集老式样式；
/// - 缩放入场动画统一。
class AppDialog {
  AppDialog._();

  /// 卡片圆角
  static const double _radius = AppSizes.radius16;

  /// 内容区统一内边距
  static const double _padding = AppSizes.spacing24;

  /// 按钮高度
  static const double _buttonHeight = 44;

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
        confirmText: confirmText ?? 'dialog.confirm_delete'.tr,
        confirmColor: AppColors.error,
      );

  // ==================== 输入弹窗 ====================

  /// 显示单行输入弹窗，返回用户输入的文本（取消返回 null）。
  ///
  /// [allowEmpty] 为 true 时允许提交空串（如「群昵称」清空即恢复显示原名）；
  /// 默认 false —— 空输入时确认按钮置灰，避免把名称改没。
  static Future<String?> input({
    required String title,
    String? hintText,
    String? initialValue,
    String? cancelText,
    String? confirmText,
    int maxLength = 50,
    int maxLines = 1,
    bool allowEmpty = false,
    bool obscureText = false,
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
        allowEmpty: allowEmpty,
        obscureText: obscureText,
      ),
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 250),
      transitionCurve: Curves.easeOutBack,
    );
  }

  /// 展示可选择、可滚动的长文本；确认返回 true，适合“复制结果”一类操作。
  static Future<bool> viewText({
    required String title,
    required String text,
    String? actionText,
  }) async {
    final result = await Get.dialog<bool>(
      _TextViewerDialog(
        title: title,
        text: text,
        actionText: actionText ?? 'confirm'.tr,
      ),
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 250),
      transitionCurve: Curves.easeOutBack,
    );
    return result ?? false;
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
    return _DialogCard(
      children: [
        _DialogTitle(title),
        const SizedBox(height: AppSizes.spacing10),
        Text(
          content,
          style: TextStyle(
            fontSize: AppSizes.font15,
            color: AppColors.themed.textSecondary,
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSizes.spacing24),
        _DialogActions(
          cancelText: cancelText,
          confirmText: confirmText,
          confirmColor: confirmColor,
          onCancel: () => Get.back(result: false),
          onConfirm: () => Get.back(result: true),
        ),
      ],
    );
  }
}

// ==================== 共用外观：卡片 / 标题 / 按钮组 ====================

/// 统一的弹窗卡片：大圆角、柔和投影、四周等距留白。
class _DialogCard extends StatelessWidget {
  final List<Widget> children;

  const _DialogCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        // 用 padding 而非 margin：保证窄屏上左右留白一致
        padding: const EdgeInsets.symmetric(horizontal: AppSizes.spacing32),
        child: Material(
          color: AppColors.themed.cardSurface,
          borderRadius: BorderRadius.circular(AppDialog._radius),
          clipBehavior: Clip.antiAlias,
          // 投影克制：只做轻微悬浮感，不喧宾夺主
          elevation: 8,
          shadowColor: AppColors.shadow,
          child: Padding(
            padding: const EdgeInsets.all(AppDialog._padding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogTitle extends StatelessWidget {
  final String text;

  const _DialogTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: AppSizes.font18,
        fontWeight: FontWeight.w600,
        color: AppColors.themed.textPrimary,
      ),
    );
  }
}

class _TextViewerDialog extends StatelessWidget {
  final String title;
  final String text;
  final String actionText;

  const _TextViewerDialog({
    required this.title,
    required this.text,
    required this.actionText,
  });

  @override
  Widget build(BuildContext context) {
    return _DialogCard(
      children: [
        _DialogTitle(title),
        const SizedBox(height: AppSizes.spacing16),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.45,
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: TextStyle(
                fontSize: AppSizes.font15,
                height: 1.5,
                color: AppColors.themed.textPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSizes.spacing24),
        _DialogActions(
          cancelText: 'close'.tr,
          confirmText: actionText,
          confirmColor: AppColors.primary,
          onCancel: () => Get.back(result: false),
          onConfirm: () => Get.back(result: true),
        ),
      ],
    );
  }
}

/// 并排填充式按钮组：取消（中性底）+ 确认（主色/错误色）。
class _DialogActions extends StatelessWidget {
  final String cancelText;
  final String confirmText;
  final Color confirmColor;
  final VoidCallback onCancel;

  /// 为 null 时确认按钮禁用（置灰不可点）
  final VoidCallback? onConfirm;

  const _DialogActions({
    required this.cancelText,
    required this.confirmText,
    required this.confirmColor,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;
    final enabled = onConfirm != null;
    return Row(
      children: [
        Expanded(
          child: _FilledButton(
            text: cancelText,
            background: colors.pageBackground,
            foreground: colors.textSecondary,
            onTap: onCancel,
          ),
        ),
        const SizedBox(width: AppSizes.spacing12),
        Expanded(
          child: _FilledButton(
            text: confirmText,
            background: enabled ? confirmColor : colors.pageBackground,
            foreground: enabled ? AppColors.textWhite : colors.textHint,
            onTap: onConfirm,
          ),
        ),
      ],
    );
  }
}

class _FilledButton extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;

  const _FilledButton({
    required this.text,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(AppSizes.radius8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: AppDialog._buttonHeight,
          child: Center(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppSizes.font16,
                fontWeight: FontWeight.w500,
                color: foreground,
              ),
            ),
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
  final bool allowEmpty;
  final bool obscureText;

  const _InputDialog({
    required this.title,
    this.hintText,
    this.initialValue,
    required this.cancelText,
    required this.confirmText,
    required this.maxLength,
    required this.maxLines,
    required this.allowEmpty,
    required this.obscureText,
  });

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  late final TextEditingController _controller;
  late final ValueNotifier<bool> _canSubmit;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialValue ?? '';
    _controller = TextEditingController(text: initial)
      // 进入即全选，方便直接改写而不用先手动清空
      ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
    _canSubmit = ValueNotifier(widget.allowEmpty || initial.trim().isNotEmpty);
    _controller.addListener(() {
      _canSubmit.value =
          widget.allowEmpty || _controller.text.trim().isNotEmpty;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _canSubmit.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_canSubmit.value) return;
    Get.back(result: _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;
    return _DialogCard(
      children: [
        _DialogTitle(widget.title),
        const SizedBox(height: AppSizes.spacing16),
        TextField(
          controller: _controller,
          maxLength: widget.maxLength,
          maxLines: widget.maxLines,
          obscureText: widget.obscureText,
          enableSuggestions: !widget.obscureText,
          autocorrect: !widget.obscureText,
          autofocus: true,
          textInputAction: widget.maxLines > 1
              ? TextInputAction.newline
              : TextInputAction.done,
          onSubmitted: (_) => _submit(),
          cursorColor: AppColors.primary,
          style:
              TextStyle(fontSize: AppSizes.font16, color: colors.textPrimary),
          decoration: InputDecoration(
            hintText: widget.hintText,
            hintStyle:
                TextStyle(fontSize: AppSizes.font15, color: colors.textHint),
            filled: true,
            fillColor: colors.inputFill,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSizes.spacing14,
              vertical: AppSizes.spacing12,
            ),
            counterStyle:
                TextStyle(fontSize: AppSizes.font12, color: colors.textHint),
            // 无边框填充式：聚焦时才用主色描边，安静且有反馈
            border: _inputBorder(Colors.transparent),
            enabledBorder: _inputBorder(Colors.transparent),
            focusedBorder: _inputBorder(AppColors.primary),
          ),
        ),
        const SizedBox(height: AppSizes.spacing12),
        ValueListenableBuilder<bool>(
          valueListenable: _canSubmit,
          builder: (_, enabled, __) => _DialogActions(
            cancelText: widget.cancelText,
            confirmText: widget.confirmText,
            confirmColor: AppColors.primary,
            onCancel: Get.back,
            // 空输入时禁用，而不是让用户点了没反应
            onConfirm: enabled ? _submit : null,
          ),
        ),
      ],
    );
  }

  OutlineInputBorder _inputBorder(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius8),
        borderSide: color == Colors.transparent
            ? BorderSide.none
            : BorderSide(color: color, width: 1.2),
      );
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
                          Divider(height: 1, color: AppColors.themed.divider),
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
                                  const SizedBox(width: AppSizes.spacing8),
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
            const SizedBox(height: AppSizes.spacing8),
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
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSizes.spacing16),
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
