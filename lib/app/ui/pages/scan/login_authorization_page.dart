import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_im/app/models/models.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/home_controller.dart';
import '../../../controller/user_controller.dart';

/// 登录授权页面，确认用户通过二维码扫描登录设备
/// 特性：
/// - 显示用户头像和授权确认提示。
/// - 提供“取消”和“确认登录”按钮，执行相应操作。
/// - 支持头像加载和错误处理，提升用户体验。
class AuthorizationPage extends StatelessWidget {
  // 常量定义
  static const _avatarSize = AppSizes.spacing120; // 头像容器尺寸
  static const _avatarBorderRadius = AppSizes.radius6; // 头像圆角
  static final _avatarPlaceholderColor = AppColors.themed.textHint; // 头像占位颜色
  static const _avatarBackgroundOpacity = 0.1; // 头像背景透明度
  static const _padding = EdgeInsets.all(AppSizes.spacing24); // 页面边距
  static final _titleStyle = TextStyle(
      fontSize: AppSizes.font24,
      fontWeight: FontWeight.bold,
      color: AppColors.themed.textPrimary); // 标题样式
  static final _subtitleStyle = TextStyle(
      fontSize: AppSizes.font16, color: AppColors.themed.textSecondary); // 副标题样式
  static const _buttonPadding = EdgeInsets.symmetric(
      horizontal: AppSizes.spacing32, vertical: AppSizes.spacing12); // 按钮内边距
  static const _buttonBorderRadius = AppSizes.radius8; // 按钮圆角
  static const _buttonTextStyle = TextStyle(
      fontSize: AppSizes.font16, fontWeight: FontWeight.w500); // 按钮文本样式

  final String code; // 二维码数据

  const AuthorizationPage({super.key, required this.code});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('scan_auth.title'.tr),
        centerTitle: true,
        backgroundColor: AppColors.themed.cardSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: AppColors.themed.textPrimary),
          onPressed: Get.back, // 使用 Get.back 替代 Navigator.pop
        ),
      ),
      body: GetBuilder<UserController>(
        builder: (controller) => Container(
          padding: _padding,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              /// 用户头像
              _buildAvatar(controller.userInfo.value as User, context),
              const SizedBox(height: AppSizes.spacing32),

              /// 标题
              Text(
                'scan_auth.confirm_title'.tr,
                style: _titleStyle,
              ),
              const SizedBox(height: AppSizes.spacing16),

              /// 副标题
              Text(
                'scan_auth.confirm_msg'.tr,
                style: _subtitleStyle,
              ),
              const SizedBox(height: AppSizes.spacing40),

              /// 按钮区域
              _buildButtons(context, controller),
            ],
          ),
        ),
      ),
    );
  }

  // --- UI 构建方法 ---

  /// 构建用户头像区域
  Widget _buildAvatar(User userInfo, BuildContext context) {
    final avatarUrl = userInfo.avatar;

    return Container(
        width: _avatarSize,
        height: _avatarSize,
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: _avatarBackgroundOpacity),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_avatarBorderRadius),
            child: SizedBox(
              width: AppSizes.spacing36,
              height: AppSizes.spacing36,
              child: avatarUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: avatarUrl,
                      fit: BoxFit.cover,
                      placeholder: (context, url) =>
                          const Center(child: CircularProgressIndicator()),
                      errorWidget: (context, url, error) {
                        debugPrint('加载头像失败: $error');
                        return Container(
                          color: _avatarPlaceholderColor,
                          child: const Icon(Icons.person,
                              size: AppSizes.spacing36,
                              color: AppColors.textWhite),
                        );
                      },
                    )
                  : Container(
                      color: _avatarPlaceholderColor,
                      child: const Icon(Icons.person,
                          size: AppSizes.spacing36, color: AppColors.textWhite),
                    ),
            ),
          ),
        ));
  }

  /// 构建取消和确认按钮
  Widget _buildButtons(BuildContext context, UserController controller) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        /// 取消按钮
        OutlinedButton(
          onPressed: Get.back,
          style: OutlinedButton.styleFrom(
            padding: _buttonPadding,
            side: const BorderSide(color: AppColors.primary),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(_buttonBorderRadius),
            ),
          ),
          child: Text(
            'cancel'.tr,
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: AppSizes.font16,
            ),
          ),
        ),
        const SizedBox(width: AppSizes.spacing20),

        /// 确认登录按钮
        ElevatedButton(
          onPressed: () async {
            final success = await controller.scanQrCode(code);
            if (success) {
              Get.offAllNamed(Routes.HOME);
              Get.find<HomeController>().changeTabIndex(0);
            } else {
              // 用 Get.snackbar 而非 ScaffoldMessenger：后者在 await 之后用 context 会踩
              // use_build_context_synchronously，而扫码授权本就是全局操作，不依赖某个页面的 context
              Get.snackbar('info'.tr, 'scan_auth.failed'.tr,
                  snackPosition: SnackPosition.TOP,
                  duration: const Duration(seconds: 2));
            }
          },
          style: ElevatedButton.styleFrom(
            padding: _buttonPadding,
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(_buttonBorderRadius),
            ),
          ),
          child: Text(
            'scan_auth.confirm_login'.tr,
            style: _buttonTextStyle.copyWith(color: AppColors.textWhite),
          ),
        ),
      ],
    );
  }
}
