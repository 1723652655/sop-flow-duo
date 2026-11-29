/// SOP 历史版本快照。
class SopVersion {
  final String id;
  final String sopId;
  final String versionNumber;
  final String content;
  final String changeLog;
  final DateTime createdAt;

  const SopVersion({
    required this.id,
    required this.sopId,
    required this.versionNumber,
    required this.content,
    required this.changeLog,
    required this.createdAt,
  });

  factory SopVersion.fromMap(Map<String, dynamic> map) => SopVersion(
        id: map['id'] as String,
        sopId: map['sop_id'] as String,
        versionNumber: map['version_number'] as String,
        content: map['content'] as String,
        changeLog: (map['change_log'] as String?) ?? '',
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'sop_id': sopId,
        'version_number': versionNumber,
        'content': content,
        'change_log': changeLog,
        'created_at': createdAt.toIso8601String(),
      };
}

/// 版本号递增：`v1.2 -> v1.3`，`v2.9 -> v2.10`，`v3 -> v4`。
String bumpVersion(String version) {
  final m = RegExp(r'^v?(\d+)\.(\d+)$').firstMatch(version.trim());
  if (m == null) {
    final n = int.tryParse(version.trim().replaceFirst('v', ''));
    return 'v${(n ?? 1) + 1}';
  }
  final major = int.parse(m.group(1)!);
  final minor = int.parse(m.group(2)!);
  return 'v$major.${minor + 1}';
}
