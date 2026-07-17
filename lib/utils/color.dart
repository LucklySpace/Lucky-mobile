import 'dart:math';

import 'package:flutter/material.dart';

class ColorUtil {
  // 将十六进制字符串转换为颜色
  static Color hexToColor(String hex) {
    hex = hex.replaceAll('#', '');
    if (hex.length == 6) {
      hex = 'FF$hex'; // 添加透明度
    }
    return Color(int.parse(hex, radix: 16));
  }

  // 将颜色转换为十六进制字符串
  static String colorToHex(Color color) {
    return '#${_argb(color).toRadixString(16).padLeft(8, '0').substring(2)}';
  }

  /// Flutter 3.27 起 Color 的 .value/.red/.green/.blue/.alpha 全部废弃（改用 0~1 的
  /// .a/.r/.g/.b 浮点分量）。这里统一从浮点分量还原 0~255 的 ARGB 整数。
  static int _argb(Color color) {
    int c(double v) => (v * 255).round().clamp(0, 255);
    return (c(color.a) << 24) | (c(color.r) << 16) | (c(color.g) << 8) | c(color.b);
  }

  // 生成随机颜色
  static Color getRandomColor() {
    return Color.fromARGB(
      255,
      Random().nextInt(256),
      Random().nextInt(256),
      Random().nextInt(256),
    );
  }

  // 调整颜色亮度
  static Color adjustBrightness(Color color, double factor) {
    int scale(double component) =>
        (component * 255 * factor).clamp(0, 255).toInt();
    return Color.fromARGB(
      (color.a * 255).round(),
      scale(color.r),
      scale(color.g),
      scale(color.b),
    );
  }
}
