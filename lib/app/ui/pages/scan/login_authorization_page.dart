import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_im/app/models/models.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../../routes/app_routes.dart';
import '../../../controller/home_controller.dart';
import '../../../controller/user_controller.dart';

/// 登录授权页面：确认通过二维码扫描在其它设备登录。
///
/// 设计与登录页保持一致：干净的居中布局、圆形头像 + 设备角标、
/// 全宽堆叠按钮（主操作在上）。所有主题相关颜色在 build 期读取，
/// 保证深色模式切换即时生效（不使用 static final 缓存 themed 颜色）。
class AuthorizationPage extends StatelessWidget {
  /// 头像直径。
  static const double _avatarSize = 96;

  /// 二维码数据。
  final String code;

  const AuthorizationPage({super.key, required this.code});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.themed;
    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: Text('scan_auth.title'.tr),
        centerTitle: true,
        backgroundColor: colors.appBarBackground,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              size: AppSizes.font20, color: colors.textPrimary),
          onPressed: Get.back,
        ),
      ),
      body: SafeArea(
        child: GetBuilder<UserController>(
          builder: (controller) => Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.spacing32, vertical: AppSizes.spacing24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildAvatar(controller.userInfo.value as User),
                const SizedBox(height: AppSizes.spacing32),
                Text(
                  'scan_auth.confirm_title'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppSizes.font22,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSizes.spacing12),
                Text(
                  'scan_auth.confirm_msg'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppSizes.font15,
                    height: 1.5,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSizes.spacing40),
                _buildActions(controller),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 圆形头像 + 右下角设备角标，缺省与加载失败均回退占位图标。
  Widget _buildAvatar(User userInfo) {
    final colors = AppColors.themed;
    final avatarUrl = userInfo.avatar;

    Widget placeholder() => Container(
          color: AppColors.primary.withValues(alpha: 0.12),
          alignment: Alignment.center,
          child: const Icon(Icons.person,
              size: _avatarSize * 0.5, color: AppColors.primary),
        );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: _avatarSize,
          height: _avatarSize,
          padding: const EdgeInsets.all(AppSizes.spacing3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.cardSurface,
            border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.25), width: 2),
          ),
          child: ClipOval(
            child: avatarUrl.isEmpty
                ? placeholder()
                : CachedNetworkImage(
                    imageUrl: avatarUrl,
                    fit: BoxFit.cover,
                    placeholder: (_, __) => Container(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      alignment: Alignment.center,
                      child: const SizedBox(
                        width: AppSizes.spacing24,
                        height: AppSizes.spacing24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    errorWidget: (_, __, error) {
                      debugPrint('加载头像失败: $error');
                      return placeholder();
                    },
                  ),
          ),
        ),

        /// 设备角标：直观传达“在其它设备登录”。
        Positioned(
          right: -2,
          bottom: -2,
          child: Container(
            padding: const EdgeInsets.all(AppSizes.spacing6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary,
              border: Border.all(color: colors.pageBackground, width: 2),
            ),
            child: const Icon(Icons.devices,
                size: AppSizes.font16, color: AppColors.textWhite),
          ),
        ),
      ],
    );
  }

  /// 全宽堆叠按钮：主操作「确认登录」在上，「取消」在下。
  Widget _buildActions(UserController controller) {
    final colors = AppColors.themed;
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: AppSizes.spacing50,
          child: ElevatedButton(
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
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.textWhite,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSizes.radius12)),
            ),
            child: Text(
              'scan_auth.confirm_login'.tr,
              style: const TextStyle(
                  fontSize: AppSizes.font16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: AppSizes.spacing12),
        SizedBox(
          width: double.infinity,
          height: AppSizes.spacing50,
          child: OutlinedButton(
            onPressed: Get.back,
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: colors.divider),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSizes.radius12)),
            ),
            child: Text(
              'cancel'.tr,
              style: TextStyle(
                  fontSize: AppSizes.font16, color: colors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }
}
