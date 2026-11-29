/// 日期/分数格式化工具（避免依赖平台 locale）。
library;

const List<String> _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _two(int n) => n.toString().padLeft(2, '0');

/// 2026-11-03
String dateToStr(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

/// 仅保留年月日。
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// HH:mm
String timeToHHMM(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// 2026年11月3日 周一
String dateToCn(DateTime d) =>
    '${d.year}年${d.month}月${d.day}日 ${_weekdays[d.weekday - 1]}';

/// MM-dd
String dateToShort(DateTime d) => '${_two(d.month)}-${_two(d.day)}';

/// 相对日期：今天 / 昨天 / MM-dd。
String relativeDate(DateTime d) {
  final today = dateOnly(DateTime.now());
  final target = dateOnly(d);
  final diff = today.difference(target).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  return dateToShort(d);
}

/// 完整时间戳：MM-dd HH:mm。
String dateTimeToShort(DateTime d) =>
    '${dateToShort(d)} ${timeToHHMM(d)}';

/// 分数：4.0 -> "4.0"（保留一位小数）。
String formatScore(double score) => score.toStringAsFixed(1);

/// 执行次数计数：12 -> "12"。
String formatCount(int n) => '$n';

/// YYYYMMDD_HHMMSS —— 卡片主键建议格式。
String sessionIdFrom(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}${_two(t.month)}${_two(t.day)}'
    '_${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';

/// 秒 → "1h 20m" / "40m" / "30s"。
String formatDurationSec(int sec) {
  if (sec <= 0) return '0s';
  final h = sec ~/ 3600;
  final m = (sec % 3600) ~/ 60;
  final s = sec % 60;
  if (h > 0) return m > 0 ? '${h}h ${m}m' : '${h}h';
  if (m > 0) return s > 0 ? '${m}m ${s}s' : '${m}m';
  return '${s}s';
}

/// 分钟 → "40m" / "1h 40m"。
String formatMinutes(int min) {
  final h = min ~/ 60;
  final m = min % 60;
  if (h > 0) return m > 0 ? '${h}h ${m}m' : '${h}h';
  return '${m}m';
}

/// 精力星级字符串：3 → "⭐⭐⭐"。
String stars(int score) => '⭐' * score;

/// 完成质量标签 → 分数：劣质=1.0 / 平庸=3.0 / 优秀=5.0。
double scoreFromQuality(String label) {
  switch (label) {
    case '劣质':
      return 1.0;
    case '优秀':
      return 5.0;
    default:
      return 3.0; // 平庸
  }
}

/// 旧分数 → 完成质量标签：score<=2→劣质，score>=4.5→优秀，其余→平庸。
String qualityFromScore(double? score) {
  if (score == null) return '平庸';
  if (score <= 2.0) return '劣质';
  if (score >= 4.5) return '优秀';
  return '平庸';
}
