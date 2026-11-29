/// 复盘文本。
class ReviewNote {
  final String id;
  final String sopId;
  final String? executionId;
  final String? title;
  final String content;
  final DateTime createdAt;

  const ReviewNote({
    required this.id,
    required this.sopId,
    this.executionId,
    this.title,
    required this.content,
    required this.createdAt,
  });

  /// 展示标题：显式标题优先，否则自动从正文首行生成摘要。
  String get displayTitle {
    final t = title?.trim();
    if (t != null && t.isNotEmpty) return t;
    final firstLine = content.trim().split('\n').first.trim();
    if (firstLine.isEmpty) return '复盘';
    return firstLine.length > 24
        ? '${firstLine.substring(0, 24)}…'
        : firstLine;
  }

  factory ReviewNote.fromMap(Map<String, dynamic> map) => ReviewNote(
        id: map['id'] as String,
        sopId: map['sop_id'] as String,
        executionId: map['execution_id'] as String?,
        title: map['title'] as String?,
        content: map['content'] as String,
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'sop_id': sopId,
        'execution_id': executionId,
        'title': title,
        'content': content,
        'created_at': createdAt.toIso8601String(),
      };

  ReviewNote copyWith({String? title, String? content}) => ReviewNote(
        id: id,
        sopId: sopId,
        executionId: executionId,
        title: title ?? this.title,
        content: content ?? this.content,
        createdAt: createdAt,
      );
}
