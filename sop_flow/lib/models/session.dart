import 'dart:convert';

/// 番茄钟结束状态。
enum SessionStatus { completed, abandoned }

/// 卡片上快照存储的单个体感标签。
class TagSnapshot {
  final String name;
  final String polarity;

  const TagSnapshot({required this.name, required this.polarity});

  Map<String, dynamic> toJson() => {'name': name, 'polarity': polarity};

  factory TagSnapshot.fromJson(Map<String, dynamic> json) => TagSnapshot(
        name: json['name'] as String,
        polarity: json['polarity'] as String,
      );

  @override
  bool operator ==(Object other) =>
      other is TagSnapshot && other.name == name && other.polarity == polarity;

  @override
  int get hashCode => Object.hash(name, polarity);
}

/// 番茄钟专注卡片（sessions 表）。
class Session {
  final String id;
  final String dateStr;
  final DateTime startTime;
  final DateTime endTime;
  final int plannedDurationMin;
  final int actualDurationSec;
  final SessionStatus status;
  final String categoryName;
  final String categoryColor;
  final int interruptionCount;
  final int energyScore; // 专注度 1~5
  final int? comfortScore; // 舒适度 1~5（v4 新增，可空）
  final String? sopId; // 关联 SOP id（v4 新增，可空）
  final List<TagSnapshot> tags;
  final String note;

  const Session({
    required this.id,
    required this.dateStr,
    required this.startTime,
    required this.endTime,
    required this.plannedDurationMin,
    required this.actualDurationSec,
    required this.status,
    required this.categoryName,
    required this.categoryColor,
    required this.interruptionCount,
    required this.energyScore,
    this.comfortScore,
    this.sopId,
    required this.tags,
    this.note = '',
  });

  bool get isCompleted => status == SessionStatus.completed;

  int get actualDurationMin =>
      (actualDurationSec / 60).round().clamp(0, 1 << 30);

  factory Session.fromMap(Map<String, dynamic> map) {
    final tagsRaw = (map['tags_snapshot'] as String?) ?? '[]';
    final List<dynamic> decoded = jsonDecode(tagsRaw) as List<dynamic>;
    return Session(
      id: map['id'] as String,
      dateStr: map['date_str'] as String,
      startTime: DateTime.parse(map['start_time'] as String),
      endTime: DateTime.parse(map['end_time'] as String),
      plannedDurationMin: map['planned_duration_min'] as int,
      actualDurationSec: map['actual_duration_sec'] as int,
      status: (map['status'] as String) == 'completed'
          ? SessionStatus.completed
          : SessionStatus.abandoned,
      categoryName: map['category_name'] as String,
      categoryColor: map['category_color'] as String,
      interruptionCount: (map['interruption_count'] as int?) ?? 0,
      energyScore: map['energy_score'] as int,
      comfortScore: map['comfort_score'] as int?,
      sopId: map['sop_id'] as String?,
      tags: decoded
          .map((e) => TagSnapshot.fromJson(e as Map<String, dynamic>))
          .toList(),
      note: (map['note'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'date_str': dateStr,
        'start_time': startTime.toIso8601String(),
        'end_time': endTime.toIso8601String(),
        'planned_duration_min': plannedDurationMin,
        'actual_duration_sec': actualDurationSec,
        'status': status == SessionStatus.completed ? 'completed' : 'abandoned',
        'category_name': categoryName,
        'category_color': categoryColor,
        'interruption_count': interruptionCount,
        'energy_score': energyScore,
        'comfort_score': comfortScore,
        'sop_id': sopId,
        'tags_snapshot': jsonEncode(tags.map((e) => e.toJson()).toList()),
        'note': note,
      };

  Session copyWith({
    int? energyScore,
    int? comfortScore,
    String? sopId,
    List<TagSnapshot>? tags,
    String? note,
  }) =>
      Session(
        id: id,
        dateStr: dateStr,
        startTime: startTime,
        endTime: endTime,
        plannedDurationMin: plannedDurationMin,
        actualDurationSec: actualDurationSec,
        status: status,
        categoryName: categoryName,
        categoryColor: categoryColor,
        interruptionCount: interruptionCount,
        energyScore: energyScore ?? this.energyScore,
        comfortScore: comfortScore ?? this.comfortScore,
        sopId: sopId ?? this.sopId,
        tags: tags ?? this.tags,
        note: note ?? this.note,
      );
}
