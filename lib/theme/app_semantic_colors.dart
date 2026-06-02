import 'package:flutter/material.dart';

/// Semantic colors that adapt to light / dark mode via [ThemeExtension].
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.pageBackground,
    required this.cardSurface,
    required this.textPrimary,
    required this.textSecondary,
    required this.textHint,
    required this.divider,
    required this.border,
    required this.inputFill,
    required this.bubbleMine,
    required this.bubbleOther,
    required this.appBarBackground,
    required this.bottomNavBackground,
    required this.bottomNavUnselected,
  });

  final Color pageBackground;
  final Color cardSurface;
  final Color textPrimary;
  final Color textSecondary;
  final Color textHint;
  final Color divider;
  final Color border;
  final Color inputFill;
  final Color bubbleMine;
  final Color bubbleOther;
  final Color appBarBackground;
  final Color bottomNavBackground;
  final Color bottomNavUnselected;

  static const light = AppSemanticColors(
    pageBackground: Color(0xFFF5F7FA),
    cardSurface: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF333333),
    textSecondary: Color(0xFF666666),
    textHint: Color(0xFF999999),
    divider: Color(0xFFEBEEF5),
    border: Color(0xFFDCDFE6),
    inputFill: Color(0xFFF5F7FA),
    bubbleMine: Color(0xFF95EC69),
    bubbleOther: Color(0xFFFFFFFF),
    appBarBackground: Color(0xFFFFFFFF),
    bottomNavBackground: Color(0xFFFFFFFF),
    bottomNavUnselected: Color(0xFF999999),
  );

  static const dark = AppSemanticColors(
    pageBackground: Color(0xFF0F0F0F),
    cardSurface: Color(0xFF1C1C1E),
    textPrimary: Color(0xFFE8E8E8),
    textSecondary: Color(0xFFAAAAAA),
    textHint: Color(0xFF707070),
    divider: Color(0xFF2C2C2E),
    border: Color(0xFF3A3A3C),
    inputFill: Color(0xFF2C2C2E),
    bubbleMine: Color(0xFF3EB575),
    bubbleOther: Color(0xFF2C2C2E),
    appBarBackground: Color(0xFF1C1C1E),
    bottomNavBackground: Color(0xFF1C1C1E),
    bottomNavUnselected: Color(0xFF707070),
  );

  @override
  AppSemanticColors copyWith({
    Color? pageBackground,
    Color? cardSurface,
    Color? textPrimary,
    Color? textSecondary,
    Color? textHint,
    Color? divider,
    Color? border,
    Color? inputFill,
    Color? bubbleMine,
    Color? bubbleOther,
    Color? appBarBackground,
    Color? bottomNavBackground,
    Color? bottomNavUnselected,
  }) {
    return AppSemanticColors(
      pageBackground: pageBackground ?? this.pageBackground,
      cardSurface: cardSurface ?? this.cardSurface,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textHint: textHint ?? this.textHint,
      divider: divider ?? this.divider,
      border: border ?? this.border,
      inputFill: inputFill ?? this.inputFill,
      bubbleMine: bubbleMine ?? this.bubbleMine,
      bubbleOther: bubbleOther ?? this.bubbleOther,
      appBarBackground: appBarBackground ?? this.appBarBackground,
      bottomNavBackground: bottomNavBackground ?? this.bottomNavBackground,
      bottomNavUnselected: bottomNavUnselected ?? this.bottomNavUnselected,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    Color lerpColor(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppSemanticColors(
      pageBackground: lerpColor(pageBackground, other.pageBackground),
      cardSurface: lerpColor(cardSurface, other.cardSurface),
      textPrimary: lerpColor(textPrimary, other.textPrimary),
      textSecondary: lerpColor(textSecondary, other.textSecondary),
      textHint: lerpColor(textHint, other.textHint),
      divider: lerpColor(divider, other.divider),
      border: lerpColor(border, other.border),
      inputFill: lerpColor(inputFill, other.inputFill),
      bubbleMine: lerpColor(bubbleMine, other.bubbleMine),
      bubbleOther: lerpColor(bubbleOther, other.bubbleOther),
      appBarBackground: lerpColor(appBarBackground, other.appBarBackground),
      bottomNavBackground:
          lerpColor(bottomNavBackground, other.bottomNavBackground),
      bottomNavUnselected:
          lerpColor(bottomNavUnselected, other.bottomNavUnselected),
    );
  }
}
