import 'package:flutter/material.dart';

/// 解析 "#RRGGBB" / "RRGGBB" 为 [Color]，失败返回 [fallback]。
Color parseHex(String hex, {Color fallback = const Color(0xFF607D8B)}) {
  var s = hex.trim().replaceFirst('#', '');
  if (s.length == 6) s = 'FF$s';
  final v = int.tryParse(s, radix: 16);
  return v == null ? fallback : Color(v);
}

/// 精力分 1~5 → 状态色（红 → 黄 → 绿）。
Color energyColor(int score) => switch (score) {
      1 => const Color(0xFFE74C3C), // 红
      2 => const Color(0xFFE67E22), // 橙
      3 => const Color(0xFFF1C40F), // 黄
      4 => const Color(0xFF8BC34A), // 浅绿
      5 => const Color(0xFF2ECC71), // 绿
      _ => const Color(0xFF95A5A6),
    };

/// 精力分 1~5 → 状态色 Hex（用于导出）。
String energyColorHex(int score) => switch (score) {
      1 => '#E74C3C',
      2 => '#E67E22',
      3 => '#F1C40F',
      4 => '#8BC34A',
      5 => '#2ECC71',
      _ => '#95A5A6',
    };

/// 标签极性 → 颜色。
Color polarityColor(String polarity) => switch (polarity) {
      'pos' => const Color(0xFF2ECC71), // 正向 / 绿
      'neg' => const Color(0xFFE74C3C), // 负向 / 橙红
      'neu' => const Color(0xFF607D8B), // 中性 / 灰蓝
      _ => const Color(0xFF95A5A6),
    };

/// 标签极性 → 颜色 Hex（用于导出）。
String polarityColorHex(String polarity) => switch (polarity) {
      'pos' => '#2ECC71',
      'neg' => '#E74C3C',
      'neu' => '#607D8B',
      _ => '#95A5A6',
    };

/// 根据亮度自动决定前景色（黑/白）。
Color onColor(Color background) =>
    background.computeLuminance() > 0.5 ? Colors.black87 : Colors.white;
