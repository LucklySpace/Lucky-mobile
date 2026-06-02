import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../theme/app_semantic_colors.dart';
import '../theme/context_theme.dart';

export '../theme/context_theme.dart';

class AppColors {
  AppColors._();

  /// Theme-aware semantic colors (light / dark / system via GetMaterialApp).
  static AppSemanticColors get themed {
    final ctx = Get.context;
    if (ctx != null) {
      return Theme.of(ctx).extension<AppSemanticColors>() ??
          AppSemanticColors.light;
    }
    return Get.isDarkMode ? AppSemanticColors.dark : AppSemanticColors.light;
  }

  // Brand Colors
  static const Color primary = Color(0xFF409EFF);
  static const Color secondary = Color(0xFF998AED);

  // Text Colors
  static const Color textPrimary = Color(0xFF333333);
  static const Color textSecondary = Color(0xFF666666);
  static const Color textHint = Color(0xFF999999);
  static const Color textDisabled = Color(0xFFCCCCCC);
  static const Color textWhite = Colors.white;
  static const Color textDarkSecondary = Color(0xFFCCCCCE);
  static const Color textDarkHint = Color(0xFF545456);

  // Background Colors (prefer [BuildContext.appColors] for theme-aware UI)
  static const Color background = Color(0xFFF5F7FA);
  static const Color surface = Colors.white;
  static const Color darkPageBackground = Color(0xFF0F0F0F);
  static const Color darkCardSurface = Color(0xFF1C1C1E);
  static const Color inputBackground = Color(0xFFF5F7FA);
  static const Color darkInputFill = Color(0xFF2C2C2E);
  static const Color darkOverlay = Color(0xCC000000);

  // Status Colors
  static const Color success = Color(0xFF67C23A);
  static const Color warning = Color(0xFFE6A23C);
  static const Color error = Color(0xFFF56C6C);
  static const Color info = Color(0xFF909399);

  // Border & Divider
  static const Color border = Color(0xFFDCDFE6);
  static const Color divider = Color(0xFFEBEEF5);

  // Other
  static const Color mask = Color(0x99000000);
  static const Color shadow = Color(0x1A000000);
  static const Color toastBackground = Color(0x99000000);
  static const Color wechat = Color(0xFF24CF5F);
  static const Color female = Color(0xFFE91E63);
  static const Color inverseSurface = Color(0xFF333333);
  static const Color onInverseSurface = Colors.white;

  static const Color black = Colors.black;
  static const Color white = Colors.white;
  static const Color transparent = Colors.transparent;
  static const Color golden = Color(0xFFD3BB6E);
  static const Color purple = Color(0xFF998AED);
  static const Color green = Color(0xFF7DFBB3);
  static const Color red = Color(0xFFFF0000);
  static const Color pink = Color(0xFFFF6A83);
}
