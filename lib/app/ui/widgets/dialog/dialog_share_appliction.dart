import 'package:flutter/material.dart';
import 'package:flutter_im/constants/app_colors.dart';
import 'package:flutter_im/constants/app_sizes.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dialog_base.dart';

/// @class : ShareApplicationDialog
/// @description : 分享应用弹窗
class ShareApplicationDialog extends StatelessWidget {
  final String url;

  const ShareApplicationDialog({Key? key, this.url = 'https://www.baidu.com'})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return BaseDialog(
        child: Column(
      mainAxisAlignment: MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        const SizedBox(height: AppSizes.spacing32),
        Text(
          'share.app_title'.tr,
          style: TextStyle(
              fontSize: AppSizes.font16, color: AppColors.themed.textPrimary),
        ),
        const SizedBox(height: AppSizes.spacing6),
        Text(
          'share.scan_download'.tr,
          style:
              TextStyle(fontSize: AppSizes.font14, color: AppColors.themed.textHint),
        ),
        const SizedBox(height: AppSizes.spacing10),
        // Use Icon instead of Image if asset is missing
        Icon(Icons.qr_code,
            size: AppSizes.spacing120, color: AppColors.themed.textPrimary),
        const SizedBox(height: AppSizes.spacing20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            ///浏览器打开
            _buildShareIcon(
                AppColors.wechat, Icons.public, () => _launchUrl(url)),

            ///保存在本地
            _buildShareIcon(AppColors.warning, Icons.download, () {
              Get.snackbar('info'.tr, 'share.save_developing'.tr);
            }),
          ],
        ),
        const SizedBox(height: AppSizes.spacing6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            ///在浏览器打开
            Text(
              'share.open_browser'.tr,
              style: TextStyle(
                  fontSize: AppSizes.font13, color: AppColors.themed.textHint),
            ),

            ///保存在本地
            Text(
              'share.save_local'.tr,
              style: TextStyle(
                  fontSize: AppSizes.font13, color: AppColors.themed.textHint),
            ),
          ],
        ),
        const SizedBox(height: AppSizes.spacing32),
        Divider(height: AppSizes.spacing1, color: AppColors.themed.divider),
        SizedBox(
          width: double.infinity,
          height: AppSizes.spacing60,
          child: TextButton(
            onPressed: Get.back,
            child: Text(
              'cancel'.tr,
              style: TextStyle(
                  fontSize: AppSizes.font16, color: AppColors.themed.textPrimary),
            ),
          ),
        )
      ],
    ));
  }

  Widget _buildShareIcon(Color color, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSizes.spacing10),
        decoration: BoxDecoration(
          color: AppColors.themed.pageBackground,
          borderRadius: BorderRadius.circular(AppSizes.radius30),
        ),
        child: Icon(
          icon,
          color: color,
          size: AppSizes.spacing30,
        ),
      ),
    );
  }

  Future<void> _launchUrl(String url) async {
    if (!await launchUrl(Uri.parse(url),
        mode: LaunchMode.externalApplication)) {
      Get.snackbar('Error', 'Could not launch $url');
    }
  }
}
