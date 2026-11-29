import '../models/custom_tag.dart';
import '../models/session.dart';
import '../utils/format_utils.dart';

/// 将指定日期（或区间）的番茄钟记录拼装为可喂给 AI 的 Markdown 诊断日志。
class AiReportGenerator {
  AiReportGenerator._();

  // ------------------------------------------------------------- 单日报告

  static String generateDay(String dateStr, List<Session> sessions) {
    final buf = StringBuffer()
      ..writeln('# $dateStr 专注与精力采样日志')
      ..writeln();
    _writeOverview(buf, '当日概览', sessions);
    buf.writeln();
    _writeTimeline(buf, sessions);
    buf.writeln();
    buf.writeln('---');
    buf.writeln();
    _writeAiPrompt(buf);
    return buf.toString();
  }

  // ------------------------------------------------------------- 区间报告

  static String generateRange(
    String startDate,
    String endDate,
    List<Session> sessions,
  ) {
    if (startDate == endDate) return generateDay(startDate, sessions);

    final buf = StringBuffer()
      ..writeln('# $startDate ~ $endDate 专注与精力采样日志')
      ..writeln();
    _writeOverview(buf, '区间概览', sessions);

    final byDate = _groupByDate(sessions);
    for (final date in byDate.keys) {
      buf
        ..writeln()
        ..writeln('# $date')
        ..writeln();
      _writeTimeline(buf, byDate[date]!);
    }

    buf
      ..writeln()
      ..writeln('---')
      ..writeln();
    _writeAiPrompt(buf);
    return buf.toString();
  }

  // ------------------------------------------------------------- 内部拼接

  static void _writeOverview(
    StringBuffer b,
    String title,
    List<Session> sessions,
  ) {
    final totalSec = sessions.fold<int>(0, (s, e) => s + e.actualDurationSec);
    final completed = sessions.where((s) => s.isCompleted).length;
    final abandoned = sessions.length - completed;
    final interruptions =
        sessions.fold<int>(0, (s, e) => s + e.interruptionCount);
    final avg = sessions.isEmpty
        ? 0
        : sessions.map((s) => s.energyScore).reduce((a, b) => a + b) /
            sessions.length;

    b.writeln('## 一、 $title');
    b.writeln(
      '- **总专注时长**：${totalSec ~/ 60} 分钟（共 ${sessions.length} 个番茄卡片，'
      '完成 $completed 个，提前中止 $abandoned 个）',
    );
    b.writeln('- **平均精力水位**：${avg.toStringAsFixed(1)} / 5.0');
    b.writeln('- **累计卡点/打断**：$interruptions 次');
    b.writeln('- **高频体感标签**：${_topTags(sessions)}');
  }

  static void _writeTimeline(StringBuffer b, List<Session> sessions) {
    b.writeln('## 二、 番茄钟卡片时间轴');
    if (sessions.isEmpty) {
      b.writeln('（当日无番茄钟记录）');
      return;
    }
    for (var i = 0; i < sessions.length; i++) {
      final s = sessions[i];
      final status = s.isCompleted ? '✅ 完成' : '⏹ 提前中止';
      b.writeln(
        '### [卡片 #${i + 1}] ${timeToHHMM(s.startTime)} - '
        '${timeToHHMM(s.endTime)} (${s.actualDurationMin}min) | $status',
      );
      b.writeln('- **任务分类**：#${s.categoryName}');
      b.writeln(
        '- **精力水位**：${stars(s.energyScore)} (${s.energyScore}/5) | '
        '**中途卡点**：${s.interruptionCount} 次',
      );
      b.writeln('- **体感标签**：${_formatTags(s.tags)}');
      b.writeln('- **复盘备注**：${_noteOrNone(s.note)}');
      b.writeln();
    }
  }

  static void _writeAiPrompt(StringBuffer b) {
    b.writeln('## 三、 AI 诊断指令 (System Prompt)');
    b.writeln('请根据上方我今日的“番茄钟卡片流”数据，帮我进行深度复盘：');
    b.writeln(
      '1. **精力与任务匹配度**：结合时间戳、精力星级与体感标签，分析我今天的精力衰减轨迹，'
      '指出哪个时间段开始出现明显的生理/认知疲劳信号？是否存在“在低精力期强行攻坚高消耗任务”的错配？',
    );
    b.writeln(
      '2. **卡点与中断归因**：重点分析包含“负向标签”较多或“中途卡点”较高的卡片备注，'
      '总结今天消耗我最多精力的具体技术或流程卡点是什么？',
    );
    b.writeln(
      '3. **明日排程建议**：基于今天的体感反馈与疲劳拐点，给出明天的工作块排布与休息间隔调整建议。',
    );
  }

  // ------------------------------------------------------------- 统计辅助

  static Map<String, List<Session>> _groupByDate(List<Session> sessions) {
    final map = <String, List<Session>>{};
    for (final s in sessions) {
      map.putIfAbsent(s.dateStr, () => []).add(s);
    }
    final keys = map.keys.toList()..sort();
    return {for (final k in keys) k: map[k]!};
  }

  static String _topTags(List<Session> sessions) {
    final counts = <String, int>{};
    for (final s in sessions) {
      for (final t in s.tags) {
        counts[t.name] = (counts[t.name] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return '无';
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(5).map((e) => '${e.key}×${e.value}').join('、');
  }

  static String _formatTags(List<TagSnapshot> tags) {
    if (tags.isEmpty) return '无';
    return tags
        .map((t) => '${t.name}(${TagPolarity.label(t.polarity)})')
        .join('、');
  }

  static String _noteOrNone(String note) =>
      note.trim().isEmpty ? '（无）' : note.trim();
}
