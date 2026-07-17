import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../icon/icon_font.dart';

/// 与好友资料页一致的资料/设置区块组件
class ProfileSectionWidgets {
  ProfileSectionWidgets._();

  /// 大头像：用于用户资料页这类以头像为主视觉的页面
  static const double avatarSize = 100;

  /// 紧凑头像：用于会话详情这类「一行条目」式的头卡，避免占掉半屏
  static const double compactAvatarSize = 56;

  static const double avatarRadius = AppSizes.radius12;

  static Widget surfaceSection({required List<Widget> children}) {
    return Container(
      color: AppColors.themed.cardSurface,
      child: Column(children: children),
    );
  }

  static Widget sectionGap() => const SizedBox(height: AppSizes.spacing12);

  /// 资料头卡片。
  ///
  /// [onTap] 传入时**整卡可点**（而非只有头像），并自动显示右侧箭头——会话详情页点它跳到用户资料页。
  /// [size] 控制头像边长：会话详情用紧凑尺寸（[compactAvatarSize]），资料页可传更大值。
  static Widget profileHeader({
    required String imageUrl,
    required String title,
    String? subtitle,
    String? meta,
    VoidCallback? onTap,
    Widget? trailing,
    String? heroTag,
    double size = compactAvatarSize,
  }) {
    Widget avatar = ClipRRect(
      borderRadius: BorderRadius.circular(avatarRadius),
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, __) => _avatarPlaceholder(size: size),
        errorWidget: (_, __, ___) => _avatarPlaceholder(size: size),
      ),
    );

    if (heroTag != null) {
      avatar = Hero(tag: heroTag, child: avatar);
    }

    final content = Container(
      color: AppColors.themed.cardSurface,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacing16,
        vertical: AppSizes.spacing12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          avatar,
          const SizedBox(width: AppSizes.spacing12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppSizes.font16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.themed.textPrimary,
                        ),
                      ),
                    ),
                    if (trailing != null) trailing,
                  ],
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: AppSizes.spacing4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: AppSizes.font13,
                      color: AppColors.themed.textSecondary,
                    ),
                  ),
                ],
                if (meta != null && meta.isNotEmpty) ...[
                  const SizedBox(height: AppSizes.spacing4),
                  Text(
                    meta,
                    style: TextStyle(
                      fontSize: AppSizes.font13,
                      color: AppColors.themed.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          // 可点时给出箭头，明示这张卡片能进下一页
          if (onTap != null) ...[
            const SizedBox(width: AppSizes.spacing4),
            Icon(Icons.chevron_right, color: AppColors.themed.textHint),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: content),
    );
  }

  static Widget _avatarPlaceholder({double size = compactAvatarSize}) {
    return Container(
      width: size,
      height: size,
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
          const SizedBox(width: AppSizes.spacing24),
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
            activeThumbColor: AppColors.primary,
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
              const SizedBox(width: AppSizes.spacing16),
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
            const SizedBox(width: AppSizes.spacing12),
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
