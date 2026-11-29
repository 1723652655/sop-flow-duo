// 模块用途: SOP 主表实体：周期规则 / 每日执行标记 / 聚合字段与序列化。
// 输入: sops 表行；SopStore 新建与 copyWith 参数。
// 输出: Sop 实体；toMap 写回 sops（含 v6 新增 is_daily），fromMap 对旧行缺列默认 false。
// 状态文件: sop_flow.db（sops，Schema v6）。
// 调用方: DatabaseHelper、SopStore、SopPickerSheet、LibraryScreen、SopDetailScreen、TodayScreen、history / quick_execute sheets。
// 已知坑: is_daily 是 v6 增量列，历史行缺字段必须按 false 兜底；「每日执行」与 is_due_today 相互独立，不能互相推算。

/// SOP 主表实体。
///
/// 状态联动约定：
/// - [openIssuesCount] 表示关联 `status == 'open'` 的待闭环问题数量，
///   由仓储层在问题增删/闭环时同步维护；
/// - [avgScore] 为历史执行记录的平均分，由仓储层在新增执行记录后重算。
class Sop {
  final String id;
  final String title;
  final String category;
  final bool isPeriodic;
  final String? periodicRule;

  /// 是否「每日执行」：为 true 时每天自动出现在执行舱，当天打卡后隐藏。
  final bool isDaily;
  final bool isDueToday;
  final String currentVersion;
  final String content;
  final int openIssuesCount;
  final double avgScore;

  const Sop({
    required this.id,
    required this.title,
    required this.category,
    required this.isPeriodic,
    this.periodicRule,
    this.isDaily = false,
    required this.isDueToday,
    required this.currentVersion,
    required this.content,
    this.openIssuesCount = 0,
    this.avgScore = 0,
  });

  /// 周期标签（如「每日」「每周五」）；非定期返回「触发执行」。
  ///
  /// 每日执行优先展示：有自定义规则时保留（如「每日 09:00」），否则显示「每日」。
  String get periodLabel {
    if (isDaily) {
      final rule = periodicRule?.trim() ?? '';
      return rule.isEmpty ? '每日' : rule;
    }
    return isPeriodic ? (periodicRule ?? '定期') : '触发执行';
  }

  factory Sop.fromMap(Map<String, dynamic> map) => Sop(
        id: map['id'] as String,
        title: map['title'] as String,
        category: map['category'] as String,
        isPeriodic: (map['is_periodic'] as int) == 1,
        periodicRule: map['periodic_rule'] as String?,
        // v6 新增列：历史行 / 旧导出缺字段时默认 false。
        isDaily: (map['is_daily'] as int?) == 1,
        isDueToday: (map['is_due_today'] as int) == 1,
        currentVersion: map['current_version'] as String,
        content: map['content'] as String,
        openIssuesCount: (map['open_issues_count'] as int?) ?? 0,
        avgScore: (map['avg_score'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'category': category,
        'is_periodic': isPeriodic ? 1 : 0,
        'periodic_rule': periodicRule,
        'is_daily': isDaily ? 1 : 0,
        'is_due_today': isDueToday ? 1 : 0,
        'current_version': currentVersion,
        'content': content,
        'open_issues_count': openIssuesCount,
        'avg_score': avgScore,
      };

  Sop copyWith({
    String? title,
    String? category,
    bool? isPeriodic,
    String? periodicRule,
    bool? isDaily,
    bool? isDueToday,
    String? currentVersion,
    String? content,
    int? openIssuesCount,
    double? avgScore,
  }) =>
      Sop(
        id: id,
        title: title ?? this.title,
        category: category ?? this.category,
        isPeriodic: isPeriodic ?? this.isPeriodic,
        periodicRule: periodicRule ?? this.periodicRule,
        isDaily: isDaily ?? this.isDaily,
        isDueToday: isDueToday ?? this.isDueToday,
        currentVersion: currentVersion ?? this.currentVersion,
        content: content ?? this.content,
        openIssuesCount: openIssuesCount ?? this.openIssuesCount,
        avgScore: avgScore ?? this.avgScore,
      );
}
