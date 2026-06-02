import 'package:flutter/material.dart';

import 'app_semantic_colors.dart';

extension AppThemeContext on BuildContext {
  AppSemanticColors get appColors =>
      Theme.of(this).extension<AppSemanticColors>() ?? AppSemanticColors.light;

  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
}
