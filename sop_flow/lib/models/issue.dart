// 模块用途: 待闭环问题实体与状态枚举（闭环引擎核心数据模型）。
// 输入: issues 表行 Map（status 为 open / resolved / ignored 字符串）。
// 输出: IssueStatus / Issue 实体；toMap 用于写回 SQLite。
// 状态文件: sop_flow.db 的 issues 表（本文件只做映射，不直接访问数据库）。
// 调用方: DatabaseHelper、SopStore、RecordDetailScreen、SopDetailScreen、ReviewScreen、IssueCloseSheet。
// 已知坑: fromValue 对未知值仍回退 open 保持向下兼容；ignored 的 isOpen 为 false，UI 不能把「非 open」一律当作「已闭环」。
/// 待闭环问题状态。
enum IssueStatus {
  open('open', '待闭环'),
  resolved('resolved', '已闭环'),
  ignored('ignored', '已忽略');

  const IssueStatus(this.value, this.label);

  final String value;
  final String label;

  static IssueStatus fromValue(String v) {
    switch (v) {
      case 'resolved':
        return IssueStatus.resolved;
      case 'ignored':
        return IssueStatus.ignored;
      default:
        return IssueStatus.open;
    }
  }
}

/// 待闭环问题（闭环引擎核心实体）。
class Issue {
  final String id;
  final String sopId;
  final String? executionId;
  final String description;
  final IssueStatus status;
  final String? resolution;
  final String? resolvedByVersion;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  const Issue({
    required this.id,
    required this.sopId,
    this.executionId,
    required this.description,
    this.status = IssueStatus.open,
    this.resolution,
    this.resolvedByVersion,
    required this.createdAt,
    this.resolvedAt,
  });

  bool get isOpen => status == IssueStatus.open;

  factory Issue.fromMap(Map<String, dynamic> map) => Issue(
        id: map['id'] as String,
        sopId: map['sop_id'] as String,
        executionId: map['execution_id'] as String?,
        description: map['description'] as String,
        status: IssueStatus.fromValue(map['status'] as String),
        resolution: map['resolution'] as String?,
        resolvedByVersion: map['resolved_by_version'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        resolvedAt: map['resolved_at'] == null
            ? null
            : DateTime.parse(map['resolved_at'] as String),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'sop_id': sopId,
        'execution_id': executionId,
        'description': description,
        'status': status.value,
        'resolution': resolution,
        'resolved_by_version': resolvedByVersion,
        'created_at': createdAt.toIso8601String(),
        'resolved_at': resolvedAt?.toIso8601String(),
      };
}
