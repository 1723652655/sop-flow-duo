import 'package:flutter/material.dart';

/// SOP Flow OLED 设计令牌：黑曜石纯黑底 + 科技蓝主色 + 语义化警示/成功色。
class AppColors {
  AppColors._();

  // 基础（OLED 纯黑护眼暗色）
  static const Color background = Color(0xFF090A0F); // 画布底，黑曜石
  static const Color surface = Color(0xFF12151E); // 一级卡片表面
  static const Color surfaceElevated = Color(0xFF1A1F2C); // 二级抽屉/弹窗
  static const Color border = Color(0xFF1E2433); // 微光边框

  // 文本
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textBody = Color(0xFFCBD5E1); // SOP 正文舒适阅读色
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textMuted = Color(0xFF475569);

  // 主色
  static const Color primary = Color(0xFF3B82F6);
  static const Color primarySoft = Color(0xFF1E2A44); // 深蓝软底

  // 语义
  static const Color amber = Color(0xFFF59E0B);
  static const Color amberSoft = Color(0xFF33240A);
  static const Color red = Color(0xFFEF4444);
  static const Color redSoft = Color(0xFF331A1A);
  static const Color green = Color(0xFF10B981);
  static const Color greenSoft = Color(0xFF0A2A1E);

  /// 分类标签 → 稳定配色（深底可读的高亮 accent）。
  static Color categoryColor(String category) {
    switch (category) {
      case '运营':
        return const Color(0xFF60A5FA); // 蓝
      case '研发':
        return const Color(0xFFA78BFA); // 紫
      case '硬件测试':
        return const Color(0xFFFB923C); // 橙
      case '日常':
        return const Color(0xFF2DD4BF); // 青
      default:
        return const Color(0xFF94A3B8); // 灰蓝
    }
  }

  /// 评分 1~5 → 语义色（低分红、高分绿、中间琥珀）。
  static Color scoreColor(double score) {
    if (score <= 3.0) return red;
    if (score < 4.0) return amber;
    return green;
  }

  /// 完成质量标签 → 语义色：劣质红 / 平庸琥珀 / 优秀绿。
  static Color qualityColor(String label) {
    switch (label) {
      case '劣质':
        return red;
      case '优秀':
        return green;
      default:
        return amber;
    }
  }
}
