import 'package:flutter/material.dart';
import 'package:flutter_im/constants/app_colors.dart';
import 'package:flutter_im/constants/app_sizes.dart';
import 'package:get/get.dart';

import 'dialog_base.dart';

/// @class : DialogCommonStyle
/// @description : 公共确认弹窗
class DialogCommonStyle extends StatelessWidget {
  final String title;
  final String content;
  final String? backText; // Cancel text
  final String? nextText; // Confirm text
  final VoidCallback? backTap;
  final VoidCallback? nextTap;
  final bool backVisible;
  final bool nextVisible;

  DialogCommonStyle({
    Key? key,
    this.title = '',
    this.content = '',
    this.backText,
    this.nextText,
    this.backTap,
    this.nextTap,
    this.backVisible = true,
    this.nextVisible = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return BaseDialog(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(height: AppSizes.spacing16),
          Text(
            title,
            style: TextStyle(
              fontSize: AppSizes.font18,
              fontWeight: FontWeight.w500,
              color: AppColors.themed.textPrimary,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.spacing16, vertical: AppSizes.spacing12),
            child: Text(
              content,
              style: TextStyle(
                fontSize: AppSizes.font16,
                color: AppColors.themed.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          Divider(height: AppSizes.spacing1, color: AppColors.themed.divider),
          SizedBox(
            height: AppSizes.spacing48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (backVisible)
                  Expanded(
                    child: _buildTextButton(
                      context,
                      backTap ?? () => Get.back(),
                      backText ?? '取消',
                      AppColors.themed.textSecondary,
                    ),
                  ),
                if (backVisible && nextVisible)
                  VerticalDivider(
                      width: AppSizes.spacing1, color: AppColors.themed.divider),
                if (nextVisible)
                  Expanded(
                    child: _buildTextButton(
                      context,
                      nextTap,
                      nextText ?? '确定',
                      AppColors.primary,
                    ),
                  ),
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildTextButton(
      BuildContext context, VoidCallback? onTap, String text, Color color) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        padding: EdgeInsets.zero,
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppSizes.font16,
          color: color,
        ),
      ),
    );
  }
}
