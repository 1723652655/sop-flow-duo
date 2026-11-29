// 模块用途: SOP 执行记录实体（一次打卡），对齐番茄结算的体感维度。
// 输入: execution_records 表行（含 v5 新增 energy_score / comfort_score / tags_snapshot）；UI 构造的新记录。
// 输出: ExecutionRecord 实体；toMap 写回 execution_records，tagsSnapshot 以 JSON 字符串落库。
// 状态文件: sop_flow.db（execution_records）。
// 调用方: DatabaseHelper、SopStore、PomodoroStore、FocusTimerScreen、BoardScreen、RecordDetailScreen。
// 已知坑: 历史行没有新列时必须容忍 null（精力/舒适度可空，标签缺省为空列表），不可崩溃；JSON 解析失败需降级为空列表。
import 'dart:convert';

import 'session.dart';

/// SOP 执行记录（一次打卡）。
class ExecutionRecord {
  final String id;
  final String sopId;
  final String versionNumber;
  final double score;
  final DateTime executedAt;
  final String? note;
  final String? sessionId;
  final int durationSec;
  final String? qualityLabel; // 劣质/平庸/优秀（v4 新增，可空）
  final int? energyScore; // 精力/专注度 1~5（v5 新增，可空）
  final int? comfortScore; // 舒适度 1~5（v5 新增，可空）
  final List<TagSnapshot> tagsSnapshot; // 体感标签 JSON 快照（v5 新增）

  const ExecutionRecord({
    required this.id,
    required this.sopId,
    required this.versionNumber,
    required this.score,
    required this.executedAt,
    this.note,
    this.sessionId,
    this.durationSec = 0,
    this.qualityLabel,
    this.energyScore,
    this.comfortScore,
    this.tagsSnapshot = const [],
  });

  /// 解析 tags_snapshot；历史行 / 非法 JSON 一律降级为空列表。
  static List<TagSnapshot> _parseTags(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => TagSnapshot.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  factory ExecutionRecord.fromMap(Map<String, dynamic> map) => ExecutionRecord(
        id: map['id'] as String,
        sopId: map['sop_id'] as String,
        versionNumber: map['version_number'] as String,
        score: (map['score'] as num).toDouble(),
        executedAt: DateTime.parse(map['executed_at'] as String),
        note: map['note'] as String?,
        sessionId: map['session_id'] as String?,
        durationSec: (map['duration_sec'] as int?) ?? 0,
        qualityLabel: map['quality_label'] as String?,
        energyScore: map['energy_score'] as int?,
        comfortScore: map['comfort_score'] as int?,
        tagsSnapshot: _parseTags(map['tags_snapshot']),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'sop_id': sopId,
        'version_number': versionNumber,
        'score': score,
        'executed_at': executedAt.toIso8601String(),
        'note': note,
        'session_id': sessionId,
        'duration_sec': durationSec,
        'quality_label': qualityLabel,
        'energy_score': energyScore,
        'comfort_score': comfortScore,
        'tags_snapshot':
            jsonEncode(tagsSnapshot.map((e) => e.toJson()).toList()),
      };

  ExecutionRecord copyWith({
    String? id,
    String? sopId,
    String? versionNumber,
    double? score,
    DateTime? executedAt,
    String? note,
    String? sessionId,
    int? durationSec,
    String? qualityLabel,
    int? energyScore,
    int? comfortScore,
    List<TagSnapshot>? tagsSnapshot,
  }) =>
      ExecutionRecord(
        id: id ?? this.id,
        sopId: sopId ?? this.sopId,
        versionNumber: versionNumber ?? this.versionNumber,
        score: score ?? this.score,
        executedAt: executedAt ?? this.executedAt,
        note: note ?? this.note,
        sessionId: sessionId ?? this.sessionId,
        durationSec: durationSec ?? this.durationSec,
        qualityLabel: qualityLabel ?? this.qualityLabel,
        energyScore: energyScore ?? this.energyScore,
        comfortScore: comfortScore ?? this.comfortScore,
        tagsSnapshot: tagsSnapshot ?? this.tagsSnapshot,
      );
}
