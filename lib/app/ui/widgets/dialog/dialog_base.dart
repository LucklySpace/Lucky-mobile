import 'package:flutter/material.dart';
import 'package:flutter_im/constants/app_colors.dart';
import 'package:flutter_im/constants/app_sizes.dart';

/// 弹窗容器基类：居中圆角卡片 + 缩放入场动画。
///
/// 仅供**自定义内容**的弹窗复用容器外观（如分享应用/分享文章）。
/// 确认框、输入框、底部菜单请直接用 [AppDialog]，不要在此之上另起一套。
class BaseDialog extends StatefulWidget {
  /// 卡片内容
  final Widget child;

  /// 圆角
  final double shape;

  /// 左右边距
  final double horizontal;

  const BaseDialog({
    super.key,
    this.shape = AppSizes.radius12,
    this.horizontal = AppSizes.spacing24,
    required this.child,
  });

  @override
  State<BaseDialog> createState() => _BaseDialogState();
}

class _BaseDialogState extends State<BaseDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController scaleController;
  late final Animation<double> scaleAnimation;

  @override
  void initState() {
    super.initState();
    scaleController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
    scaleAnimation = Tween(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: scaleController, curve: Curves.easeOutBack));
    scaleController.forward();
  }

  @override
  void dispose() {
    scaleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: ScrollConfiguration(
          // 取消 ListView 滑动阴影
          behavior: const ScrollBehavior(),
          // 用 ListView + shrinkWrap 让卡片高度自适应内容
          child: ScaleTransition(
            alignment: Alignment.center,
            scale: scaleAnimation,
            child: ListView(
              shrinkWrap: true,
              children: [
                Container(
                  width: double.infinity,
                  margin: EdgeInsets.symmetric(horizontal: widget.horizontal),
                  decoration: ShapeDecoration(
                    color: AppColors.themed.cardSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.all(Radius.circular(widget.shape)),
                    ),
                  ),
                  child: widget.child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
