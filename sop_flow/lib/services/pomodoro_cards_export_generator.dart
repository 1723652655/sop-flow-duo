// 模块用途: 全量番茄精力卡片 Markdown 导出拼装（纯函数，供设置页一键导出）。
// 输入: 全量 sessions、按 sessionId 分组的 execution_records、sopId -> title 映射。
// 输出: 严格字段白名单的 Markdown 文本（卡片 6 字段 + 每条记录完整字段）。
// 状态文件: 无（不直接读写数据库，由调用方注入数据）。
// 调用方: SettingsScreen。
// 已知坑: 记录必须按 executed_at ASC, id ASC 升序；多行备注用引用块避免破坏 Markdown 列表；缺失 SOP 标题回退 [已删除 SOP]。
import '../models/execution_record.dart';
import '../models/session.dart';
import '../utils/format_utils.dart';

/// 把全量番茄精力卡片及关联执行记录拼装为面向 AI 分析与机器归档的 Markdown。
class PomodoroCardsExportGenerator {
  PomodoroCardsExportGenerator._();

  static const String deletedSopPlaceholder = '[已删除 SOP]';

  static String generate({
    required List<Session> sessions,
    required Map<String, List<ExecutionRecord>> recordsBySessionId,
    required Map<String, String> sopTitles,
    DateTime? exportedAt,
  }) {
    final sortedSessions = List<Session>.from(sessions)
      ..sort((a, b) {
        final byDate = a.dateStr.compareTo(b.dateStr);
        if (byDate != 0) return byDate;
        final byStart = a.startTime.compareTo(b.startTime);
        if (byStart != 0) return byStart;
        return a.id.compareTo(b.id);
      });

    final sessionIds = sortedSessions.map((s) => s.id).toSet();
    final totalRecords = recordsBySessionId.entries
        .where((e) => sessionIds.contains(e.key))
        .fold<int>(0, (sum, e) => sum + e.value.length);

    final b = StringBuffer()
      ..writeln('# 番茄精力卡片全量导出')
      ..writeln()
      ..writeln(
          '- **导出时间**: ${_formatDateTimeSec(exportedAt ?? DateTime.now())}')
      ..writeln('- **番茄卡片总数**: ${sortedSessions.length}')
      ..writeln('- **关联执行记录总数**: $totalRecords')
      ..writeln()
      ..writeln('---');

    if (sortedSessions.isEmpty) {
      b
        ..writeln()
        ..writeln('（暂无番茄精力卡片）');
      return b.toString();
    }

    for (var i = 0; i < sortedSessions.length; i++) {
      final s = sortedSessions[i];
      b
        ..writeln()
        ..writeln('## 卡片 ${i + 1}')
        ..writeln()
        ..writeln('- **sessionId**: `${s.id}`')
        ..writeln('- **日期**: ${s.dateStr}')
        ..writeln(
            '- **起止时间**: ${_formatDateTimeSec(s.startTime)} ~ ${_formatDateTimeSec(s.endTime)}')
        ..writeln('- **专注度**: ${s.energyScore}')
        ..writeln('- **舒适度**: ${s.comfortScore ?? 'null'}');
      _writeNote(b, '备注', s.note);

      final records = List<ExecutionRecord>.from(
        recordsBySessionId[s.id] ?? const <ExecutionRecord>[],
      )..sort((a, b) {
          final byTime = a.executedAt.compareTo(b.executedAt);
          return byTime != 0 ? byTime : a.id.compareTo(b.id);
        });

      b.writeln();
      if (records.isEmpty) {
        b
          ..writeln('### 执行记录')
          ..writeln()
          ..writeln('*（无关联执行记录）*');
        continue;
      }

      b
        ..writeln('### 执行记录（${records.length} 条）')
        ..writeln();
      for (var j = 0; j < records.length; j++) {
        _writeRecord(b, j + 1, records[j], sopTitles[records[j].sopId]);
      }
    }

    return b.toString();
  }

  static void _writeRecord(
    StringBuffer b,
    int index,
    ExecutionRecord r,
    String? sopTitle,
  ) {
    b
      ..writeln('#### 记录 $index')
      ..writeln()
      ..writeln('- **executionId**: `${r.id}`')
      ..writeln('- **sopId**: `${r.sopId}`')
      ..writeln('- **SOP 标题**: ${sopTitle ?? deletedSopPlaceholder}')
      ..writeln('- **版本号**: ${r.versionNumber}')
      ..writeln('- **执行时间**: ${_formatDateTimeSec(r.executedAt)}')
      ..writeln(
          '- **分段时长**: ${formatDurationSec(r.durationSec)} (${r.durationSec}s)')
      ..writeln('- **评分**: ${r.score.toStringAsFixed(1)}')
      ..writeln('- **完成质量**: ${r.qualityLabel ?? 'null'}')
      ..writeln('- **分段专注度**: ${r.energyScore ?? 'null'}')
      ..writeln('- **分段舒适度**: ${r.comfortScore ?? 'null'}')
      ..writeln('- **体感标签**: ${_formatTags(r.tagsSnapshot)}');
    _writeNote(b, '分段复盘备注', r.note);
    b.writeln();
  }

  /// 空值统一输出 `null`；多行备注用 `  > ` 引用块，避免破坏 Markdown 列表。
  static void _writeNote(StringBuffer b, String label, String? raw) {
    final text = (raw ?? '').trimRight();
    if (text.trim().isEmpty) {
      b.writeln('- **$label**: null');
      return;
    }
    final lines = text.split('\n');
    if (lines.length == 1) {
      b.writeln('- **$label**: ${lines.first}');
      return;
    }
    b.writeln('- **$label**:');
    for (final line in lines) {
      b.writeln('  > ${line.trimRight()}');
    }
  }

  static String _formatTags(List<TagSnapshot> tags) {
    if (tags.isEmpty) return '（无）';
    return tags.map((t) => '${t.name} (${t.polarity})').join('、');
  }

  static String _formatDateTimeSec(DateTime d) =>
      '${dateToStr(d)} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';

  static String _two(int n) => n.toString().padLeft(2, '0');
}
