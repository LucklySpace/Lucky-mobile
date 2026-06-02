import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../icon/icon_font.dart';

/// 与好友资料页一致的资料/设置区块组件
class ProfileSectionWidgets {
  ProfileSectionWidgets._();

  static const double avatarSize = 100;
  static const double avatarRadius = AppSizes.radius12;

  static Widget surfaceSection({required List<Widget> children}) {
    return Container(
      color: AppColors.themed.cardSurface,
      child: Column(children: children),
    );
  }

  static Widget sectionGap() => SizedBox(height: AppSizes.spacing12);

  static Widget profileHeader({
    required String imageUrl,
    required String title,
    String? subtitle,
    String? meta,
    VoidCallback? onAvatarTap,
    Widget? trailing,
    String? heroTag,
  }) {
    Widget avatar = ClipRRect(
      borderRadius: BorderRadius.circular(avatarRadius),
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        width: avatarSize,
        height: avatarSize,
        fit: BoxFit.cover,
        placeholder: (_, __) => _avatarPlaceholder(),
        errorWidget: (_, __, ___) => _avatarPlaceholder(),
      ),
    );

    if (heroTag != null) {
      avatar = Hero(tag: heroTag, child: avatar);
    }

    if (onAvatarTap != null) {
      avatar = GestureDetector(onTap: onAvatarTap, child: avatar);
    }

    return Container(
      color: AppColors.themed.cardSurface,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing20,
        vertical: AppSizes.spacing24,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          avatar,
          SizedBox(width: AppSizes.spacing20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: AppSizes.font22,
                          fontWeight: FontWeight.bold,
                          color: AppColors.themed.textPrimary,
                        ),
                      ),
                    ),
                    if (trailing != null) trailing,
                  ],
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  SizedBox(height: AppSizes.spacing4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: AppSizes.font13,
                      color: AppColors.themed.textSecondary,
                    ),
                  ),
                ],
                if (meta != null && meta.isNotEmpty) ...[
                  SizedBox(height: AppSizes.spacing8),
                  Text(
                    meta,
                    style: TextStyle(
                      fontSize: AppSizes.font14,
                      color: AppColors.themed.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _avatarPlaceholder() {
    return Container(
      width: avatarSize,
      height: avatarSize,
      color: AppColors.themed.pageBackground,
      child: Icon(Iconfont.person,
          size: AppSizes.spacing40, color: AppColors.themed.textHint),
    );
  }

  static Widget infoTile({
    required String label,
    required String value,
    IconData? trailingIcon,
    VoidCallback? onTap,
    bool showDivider = true,
  }) {
    final tile = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing20,
        vertical: AppSizes.spacing16,
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: AppSizes.font16,
              color: AppColors.themed.textPrimary,
            ),
          ),
          SizedBox(width: AppSizes.spacing24),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: AppSizes.font16,
                color: AppColors.themed.textSecondary,
              ),
            ),
          ),
          if (trailingIcon != null)
            Icon(trailingIcon, size: AppSizes.iconSmall, color: AppColors.themed.textHint),
        ],
      ),
    );

    final content = onTap == null ? tile : InkWell(onTap: onTap, child: tile);
    if (!showDivider) return content;
    return Column(
      children: [
        content,
        Divider(height: 1, indent: 20, color: AppColors.themed.divider),
      ],
    );
  }

  static Widget switchTile({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool showDivider = true,
  }) {
    final tile = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing20,
        vertical: AppSizes.spacing8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: AppSizes.font16,
                color: AppColors.themed.textPrimary,
              ),
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeColor: AppColors.primary,
          ),
        ],
      ),
    );
    if (!showDivider) return tile;
    return Column(
      children: [
        tile,
        Divider(height: 1, indent: 20, color: AppColors.themed.divider),
      ],
    );
  }

  static Widget settingTile({
    required String title,
    VoidCallback? onTap,
    IconData? icon,
    bool showArrow = true,
    Color? textColor,
    bool showDivider = true,
  }) {
    final resolvedTextColor = textColor ?? AppColors.themed.textPrimary;
    final tile = InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing20,
          vertical: AppSizes.spacing16,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: AppColors.themed.textSecondary),
              SizedBox(width: AppSizes.spacing16),
            ],
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                    fontSize: AppSizes.font16, color: resolvedTextColor),
              ),
            ),
            if (showArrow)
              Icon(Iconfont.fromName('right'),
                  size: 14, color: AppColors.themed.textHint),
          ],
        ),
      ),
    );
    if (!showDivider) return tile;
    return Column(
      children: [
        tile,
        Divider(height: 1, indent: 20, color: AppColors.themed.divider),
      ],
    );
  }

  static Widget actionButton({
    required String text,
    required IconData icon,
    required VoidCallback onPressed,
    Color color = AppColors.primary,
    bool showDivider = true,
  }) {
    final button = InkWell(
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSizes.spacing16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: AppSizes.iconMedium, color: color),
            SizedBox(width: AppSizes.spacing12),
            Text(
              text,
              style: TextStyle(
                fontSize: AppSizes.font16,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
    if (!showDivider) return button;
    return Column(
      children: [
        button,
        Divider(height: 1, indent: 60, color: AppColors.themed.divider),
      ],
    );
  }

  static Widget sectionTitle(String title, {String? actionLabel, VoidCallback? onAction}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: AppSizes.font16,
                fontWeight: FontWeight.w600,
                color: AppColors.themed.textPrimary,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}
