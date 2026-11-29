// 模块用途: SOP 线全局状态：SOP / 版本 / 执行记录 / 问题 / 复盘 / 分类的内存镜像与联动写操作。
// 输入: DatabaseHelper 查询结果；UI 传入的新建/打卡（含精力/舒适度/标签快照）/闭环/忽略/复盘/分类/每日执行开关等参数。
// 输出: 供界面 watch 的派生列表与聚合值（含 todaySops / isExecutedToday）；所有写操作完成后触发 notifyListeners。
// 状态文件: sop_flow.db（sops / sop_versions / execution_records / issues / review_notes / categories，Schema v6）。
// 调用方: app.dart 创建；HomeScreen、TodayScreen、LibraryScreen、SopDetailScreen、ReviewScreen、RecordDetailScreen、VersionDetailScreen、BoardScreen、FocusTimerScreen、SopPickerSheet、QuickExecuteSheet。
// 已知坑: openIssuesCount 只在 _reload 中按 isOpen 权威重算，新增状态必须保证 isOpen 语义；recordExecution 的派生问题/复盘必须与执行记录同事务；ignoreIssue 失败需冒泡，不能吞异常；「今日已执行」必须用 dateToStr 本地自然日比对，不能用 UTC 或字符串前缀；一个 Session 可通过 session_id 挂载 0..N 条执行记录（recordsBySessionId / fetchRecordsBySessionId），updateRecord 后需重算并广播 Session 聚合。
import 'package:flutter/foundation.dart' hide Category;

import '../db/database_helper.dart';
import '../models/category.dart';
import '../models/execution_record.dart';
import '../models/issue.dart';
import '../models/session.dart';
import '../models/review_note.dart';
import '../models/sop.dart';
import '../models/sop_version.dart';
import '../utils/format_utils.dart';
import 'category_sync.dart';
import 'session_sync.dart';

/// 全局应用状态：SOP / 版本 / 执行记录 / 问题 / 复盘 的内存镜像 + 联动变更。
///
/// 聚合字段（[Sop.openIssuesCount] / [Sop.avgScore]）在每次 [_reload] 时
/// 从源表权威重算并回写，保证角标与均分永不漂移。
class SopStore extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  /// 共享分类表变更广播：任一侧写分类后自动重载本侧分类缓存。
  final CategorySync _categorySync = CategorySync.instance;
  bool _categorySyncAttached = false;
  bool _disposed = false;

  bool initialized = false;

  List<Sop> _sops = [];
  List<SopVersion> _versions = [];
  List<ExecutionRecord> _records = [];
  List<Issue> _issues = [];
  List<ReviewNote> _notes = [];
  List<Category> _categories = [];

  List<Sop> get sops => _sops;
  List<Issue> get issues => _issues;
  List<ReviewNote> get notes => _notes;

  /// 全量执行记录（供番茄看板按 sessionId 反查完成情况）。
  List<ExecutionRecord> get records => _records;

  // -------------------------------------------------------------- 派生查询

  /// 分类实体（按 sortOrder 排序，供分类管理界面使用）。
  List<Category> get categoryModels => _categories;

  /// 分类名称（按 sortOrder 排序，供筛选胶囊 / 新建表单使用）。
  List<String> get categories =>
      _categories.map((c) => c.name).toList();

  Sop? sopById(String id) {
    for (final s in _sops) {
      if (s.id == id) return s;
    }
    return null;
  }

  SopVersion? versionById(String id) {
    for (final v in _versions) {
      if (v.id == id) return v;
    }
    return null;
  }

  ExecutionRecord? recordById(String id) {
    for (final r in _records) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// 按 sessionId 反查执行记录（番茄结算双写时写入）。
  ExecutionRecord? recordBySessionId(String sessionId) {
    for (final r in _records) {
      if (r.sessionId == sessionId) return r;
    }
    return null;
  }

  /// 一个 Session 挂载的全部执行记录（内存镜像，1:N）。
  ///
  /// 按执行时间升序排序，时间相同用 id 升序兜底，与数据库查询顺序一致。
  List<ExecutionRecord> recordsBySessionId(String sessionId) => _records
      .where((r) => r.sessionId == sessionId)
      .toList()
    ..sort((a, b) {
      final byTime = a.executedAt.compareTo(b.executedAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });

  /// 异步兜底查询：内存镜像尚未刷新时直接读数据库。
  Future<List<ExecutionRecord>> fetchRecordsBySessionId(String sessionId) =>
      _db.getRecordsBySessionId(sessionId);

  List<SopVersion> versionsOf(String sopId) => _versions
      .where((v) => v.sopId == sopId)
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<ExecutionRecord> recordsOf(String sopId) => _records
      .where((r) => r.sopId == sopId)
      .toList()
    ..sort((a, b) => b.executedAt.compareTo(a.executedAt));

  List<Issue> issuesOf(String sopId) => _issues
      .where((i) => i.sopId == sopId)
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<Issue> openIssuesOf(String sopId) =>
      issuesOf(sopId).where((i) => i.isOpen).toList();

  List<ReviewNote> notesOf(String sopId) => _notes
      .where((n) => n.sopId == sopId)
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  // -------------------------------------------------------------- 聚合视图

  /// 首页今日待执行 SOP：
  /// - 原有「定期 + 今日待执行」保持不变；
  /// - 「每日执行」SOP 每天自动进入，当天任意一次打卡后移除，次日自动回归。
  ///
  /// 执行记录来自 [_records]（[_reload] 全量刷新），因此快捷打卡与番茄自动落库
  /// 都会立刻反映到该集合。
  List<Sop> get todaySops {
    final today = dateToStr(DateTime.now());
    return _sops.where((s) {
      final scheduled = (s.isPeriodic && s.isDueToday) || s.isDaily;
      if (!scheduled) return false;
      if (s.isDaily && _executedOn(s.id, today)) return false;
      return true;
    }).toList();
  }

  /// 兼容旧命名；语义已扩展为 [todaySops]。
  List<Sop> get todayPeriodicSops => todaySops;

  /// 首页概览的「今日待执行」数量，与 [todaySops] 同源，避免列表与概览口径不一致。
  int get dueTodayCount => todaySops.length;

  /// 某 SOP 今日是否已执行（本地自然日，依据 execution_records.executed_at）。
  bool isExecutedToday(String sopId) =>
      _executedOn(sopId, dateToStr(DateTime.now()));

  bool _executedOn(String sopId, String dateStr) => _records.any(
        (r) =>
            r.sopId == sopId &&
            dateToStr(r.executedAt.toLocal()) == dateStr,
      );

  int get globalOpenIssuesCount => _issues.where((i) => i.isOpen).length;

  List<Issue> get allOpenIssues =>
      _issues.where((i) => i.isOpen).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<ReviewNote> get allNotes =>
      _notes.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  // -------------------------------------------------------------- 生命周期

  Future<void> init() async {
    _attachCategorySync();
    await _reload();
    initialized = true;
    notifyListeners();
  }

  void _attachCategorySync() {
    if (_categorySyncAttached) return;
    _categorySync.addListener(_handleCategorySync);
    _categorySyncAttached = true;
  }

  /// 收到共享分类表广播后重载分类与 SOP 引用缓存，不再次触发广播。
  ///
  /// 删除 / 改名会级联改写 `sops.category`，因此不能只刷新分类列表，
  /// 必须连同 SOP 全量缓存一起重载，避免卡片继续显示旧分类。
  Future<void> _handleCategorySync() async {
    if (!_categorySyncAttached || _disposed) return;
    await _reload();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_categorySyncAttached) {
      _categorySync.removeListener(_handleCategorySync);
      _categorySyncAttached = false;
    }
    super.dispose();
  }

  /// 供番茄结算双写后刷新 SOP 聚合字段（avg_score / open_issues_count）。
  Future<void> reload() => _reload();

  /// 从数据库全量重载，并重算聚合字段。
  Future<void> _reload() async {
    _sops = await _db.getSops();
    _versions = await _db.getVersions();
    _records = await _db.getRecords();
    _issues = await _db.getIssues();
    _notes = await _db.getNotes();
    _categories = await _db.getCategories();

    for (var i = 0; i < _sops.length; i++) {
      final s = _sops[i];
      final rs = _records.where((r) => r.sopId == s.id).toList();
      final avg = rs.isEmpty
          ? 0.0
          : rs.map((r) => r.score).reduce((a, b) => a + b) / rs.length;
      final open = _issues.where((x) => x.sopId == s.id && x.isOpen).length;
      if ((avg - s.avgScore).abs() > 1e-9 || open != s.openIssuesCount) {
        final updated = s.copyWith(avgScore: avg, openIssuesCount: open);
        _sops[i] = updated;
        await _db.updateSop(updated);
      }
    }
    notifyListeners();
  }

  String _genId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  // ------------------------------------------------------------ 新建 SOP

  /// 新建 SOP：写入主表 + 生成 v1.0 初始版本快照。
  Future<Sop> createSop({
    required String title,
    required String category,
    required bool isPeriodic,
    String? periodicRule,
    bool isDaily = false,
    required bool isDueToday,
    required String content,
  }) async {
    final id = _genId('sop');
    final now = DateTime.now();
    final sop = Sop(
      id: id,
      title: title.trim(),
      category: category.trim().isEmpty ? '日常' : category.trim(),
      isPeriodic: isPeriodic,
      periodicRule: isPeriodic ? periodicRule : null,
      isDaily: isDaily,
      isDueToday: isDueToday,
      currentVersion: 'v1.0',
      content: content.trim(),
      openIssuesCount: 0,
      avgScore: 0,
    );
    await _db.insertSop(sop);
    await _db.ensureCategory(sop.category);
    await _db.insertVersion(SopVersion(
      id: _genId('ver'),
      sopId: id,
      versionNumber: 'v1.0',
      content: sop.content,
      changeLog: '初始版本',
      createdAt: now,
    ));
    await _reload();
    // createSop 可能通过 ensureCategory 新建了分类，提交后广播给番茄侧。
    await CategorySync.instance.notifyChanged();
    return sop;
  }

  /// 切换「每日执行」开关（详情页直接编辑，不产生新版本）。
  ///
  /// 只改 `sops.is_daily`，不动周期规则与版本号；写入后 [_reload] 让执行舱立即刷新。
  Future<void> setDailyExecution({
    required String sopId,
    required bool isDaily,
  }) async {
    final sop = sopById(sopId);
    if (sop == null) {
      throw StateError('SOP 不存在：$sopId');
    }
    if (sop.isDaily == isDaily) return;
    await _db.updateSop(sop.copyWith(isDaily: isDaily));
    await _reload();
  }

  // ------------------------------------------------------------ 快捷执行打卡

  /// 核心闭环入口：一次执行打卡可同时派生问题与复盘。
  ///
  /// - [score] 1~5 分；
  /// - [qualityLabel] 完成质量（劣质/平庸/优秀，可空）；
  /// - [energyScore] / [comfortScore] 精力与舒适度（1~5，可空）；
  /// - [tagsSnapshot] 体感标签快照（与 Session 一致的 JSON 形式）；
  /// - [problemDesc] 非空时自动创建一条 `open` 待闭环问题；
  /// - [reviewContent] 非空时自动生成一条关联本次执行的复盘；
  /// - [sessionId] 可把本次执行挂到某张番茄 Session（1:N 软关联）；
  /// - [durationSec] 执行耗时（秒），番茄自动落库时写入；
  /// - [executedAt] 执行时间，为空时取当前时间。
  Future<ExecutionRecord> recordExecution({
    required String sopId,
    required double score,
    String? note,
    String? problemDesc,
    String? reviewContent,
    String? qualityLabel,
    int? energyScore,
    int? comfortScore,
    List<TagSnapshot> tagsSnapshot = const [],
    String? sessionId,
    int durationSec = 0,
    DateTime? executedAt,
  }) async {
    final sop = sopById(sopId);
    if (sop == null) {
      throw StateError('SOP 不存在：$sopId');
    }
    final now = DateTime.now();
    final record = ExecutionRecord(
      id: _genId('exe'),
      sopId: sopId,
      versionNumber: sop.currentVersion,
      score: score,
      executedAt: executedAt ?? now,
      note: (note == null || note.trim().isEmpty) ? null : note.trim(),
      sessionId: sessionId,
      durationSec: durationSec,
      qualityLabel: qualityLabel,
      energyScore: energyScore,
      comfortScore: comfortScore,
      tagsSnapshot: tagsSnapshot,
    );

    final hasProblem = problemDesc != null && problemDesc.trim().isNotEmpty;
    final hasReview = reviewContent != null && reviewContent.trim().isNotEmpty;
    final issue = hasProblem
        ? Issue(
            id: _genId('iss'),
            sopId: sopId,
            executionId: record.id,
            description: problemDesc.trim(),
            status: IssueStatus.open,
            createdAt: now,
          )
        : null;
    final review = hasReview
        ? ReviewNote(
            id: _genId('note'),
            sopId: sopId,
            executionId: record.id,
            content: reviewContent.trim(),
            createdAt: now,
          )
        : null;

    // 执行记录 + 派生问题 + 派生复盘在同一事务内落盘，任一失败整体回滚。
    await _db.recordExecutionWithArtifacts(
      record: record,
      issue: issue,
      note: review,
    );

    await _reload();
    return record;
  }

  /// 更新单条执行记录（看板卡片编辑时同步完成情况/评分/备注）。
  ///
  /// 若记录挂载了 sessionId，则同时写回外层 Session 聚合，并广播给
  /// PomodoroStore 刷新内存缓存；即使番茄侧尚未初始化也保证 DB 一致。
  Future<void> updateRecord(ExecutionRecord r) async {
    await _db.updateRecord(r);
    await _reload();
    final sessionId = r.sessionId;
    if (sessionId == null || sessionId.isEmpty) return;
    // 写回外层 Session 聚合（即使番茄侧未初始化也保证 DB 一致）。
    await _db.recalculateSessionAggregate(sessionId);
    // 广播给 PomodoroStore 刷新内存缓存。
    await SessionSync.instance.notifyChanged(sessionId);
  }

  // ------------------------------------------------------------ 记问题

  Future<void> addIssue({
    required String sopId,
    required String description,
    String? executionId,
  }) async {
    await _db.insertIssue(Issue(
      id: _genId('iss'),
      sopId: sopId,
      executionId: executionId,
      description: description.trim(),
      status: IssueStatus.open,
      createdAt: DateTime.now(),
    ));
    await _reload();
  }

  // ------------------------------------------------------------ 问题闭环

  /// 问题闭环（可联动升级 SOP 版本）。
  ///
  /// 当 [upgradeVersion] 为 true 时，原子完成：
  /// 版本号递增 + 创建新版本快照 + 更新 SOP 正文 + 问题置为 resolved。
  /// 无论是否升级版本，均扣减待闭环计数（由 [_reload] 重算保证）。
  Future<void> resolveIssue({
    required String issueId,
    required String resolution,
    bool upgradeVersion = false,
    String? newContent,
    String? changeLog,
  }) async {
    final issue = _issues.firstWhere((i) => i.id == issueId);
    final sop = sopById(issue.sopId);
    if (sop == null) {
      throw StateError('SOP 不存在：${issue.sopId}');
    }

    String? resolvedByVersion;
    if (upgradeVersion) {
      final next = bumpVersion(sop.currentVersion);
      final newC = (newContent == null || newContent.trim().isEmpty)
          ? sop.content
          : newContent.trim();
      final log = (changeLog == null || changeLog.trim().isEmpty)
          ? resolution.trim()
          : changeLog.trim();
      await _db.insertVersion(SopVersion(
        id: _genId('ver'),
        sopId: sop.id,
        versionNumber: next,
        content: newC,
        changeLog: log,
        createdAt: DateTime.now(),
      ));
      await _db.updateSop(
        sop.copyWith(currentVersion: next, content: newC),
      );
      resolvedByVersion = next;
    }

    await _db.updateIssue(Issue(
      id: issue.id,
      sopId: issue.sopId,
      executionId: issue.executionId,
      description: issue.description,
      status: IssueStatus.resolved,
      resolution: resolution.trim(),
      resolvedByVersion: resolvedByVersion,
      createdAt: issue.createdAt,
      resolvedAt: DateTime.now(),
    ));

    await _reload();
  }

  // ------------------------------------------------------------ 忽略问题

  /// 忽略问题：状态置为 [IssueStatus.ignored]。
  ///
  /// 仅让问题退出「待闭环」列表与计数，不生成版本、不写解决方案；
  /// 更新后由 [_reload] 权威重算 [Sop.openIssuesCount]。数据库异常直接冒泡。
  Future<void> ignoreIssue({required String issueId}) async {
    final issue = _issues.firstWhere((i) => i.id == issueId);
    await _db.updateIssue(Issue(
      id: issue.id,
      sopId: issue.sopId,
      executionId: issue.executionId,
      description: issue.description,
      status: IssueStatus.ignored,
      resolution: issue.resolution,
      resolvedByVersion: issue.resolvedByVersion,
      createdAt: issue.createdAt,
      resolvedAt: issue.resolvedAt,
    ));
    await _reload();
  }

  // ------------------------------------------------------------ 写复盘

  Future<void> addReviewNote({
    required String sopId,
    required String content,
    String? executionId,
  }) async {
    await _db.insertNote(ReviewNote(
      id: _genId('note'),
      sopId: sopId,
      executionId: executionId,
      content: content.trim(),
      createdAt: DateTime.now(),
    ));
    await _reload();
  }

  // ------------------------------------------------------------ 编辑/升级版本

  /// 独立升级 SOP：递增版本 + 生成快照 + 更新正文（不涉及问题闭环）。
  Future<void> upgradeSop({
    required String sopId,
    required String newContent,
    required String changeLog,
  }) async {
    final sop = sopById(sopId);
    if (sop == null) {
      throw StateError('SOP 不存在：$sopId');
    }
    final next = bumpVersion(sop.currentVersion);
    final newC = newContent.trim().isEmpty ? sop.content : newContent.trim();
    await _db.insertVersion(SopVersion(
      id: _genId('ver'),
      sopId: sopId,
      versionNumber: next,
      content: newC,
      changeLog: changeLog.trim().isEmpty ? '常规修订' : changeLog.trim(),
      createdAt: DateTime.now(),
    ));
    await _db.updateSop(sop.copyWith(currentVersion: next, content: newC));
    await _reload();
  }

  // ------------------------------------------------------------ 分类增删改

  /// 新增分类（排到末尾）。
  Future<void> addCategory(
    String name, {
    String colorHex = '#3B82F6',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _db.ensureCategory(trimmed, colorHex: colorHex);
    await _reload();
    // 写操作提交后再广播，供番茄侧自动刷新分类缓存。
    await CategorySync.instance.notifyChanged();
  }

  /// 重命名分类：事务内级联同步该分类下所有 SOP 的分类显示。
  Future<void> renameCategory(String id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final cat = _categories.firstWhere((c) => c.id == id);
    if (cat.name == trimmed) return;
    await _db.renameCategoryCascade(id, trimmed);
    await _reload();
    await CategorySync.instance.notifyChanged();
  }

  /// 修改分类颜色（两侧共享同一 categories 行）。
  Future<void> updateCategoryColor(String id, String colorHex) async {
    final cat = _categories.firstWhere((c) => c.id == id);
    if (cat.colorHex.toUpperCase() == colorHex.toUpperCase()) return;
    await _db.updateCategory(cat.copyWith(colorHex: colorHex));
    await _reload();
    await CategorySync.instance.notifyChanged();
  }

  /// 删除分类：该分类下的 SOP 与番茄 sessions 引用统一归入「未分类」。
  ///
  /// 事务内由数据库层 ensure 兜底分类后再 reassign；提交后广播刷新两侧缓存。
  Future<void> deleteCategory(String id) async {
    await _db.deleteCategoryAndReassign(id);
    await _reload();
    await CategorySync.instance.notifyChanged();
  }

  // ------------------------------------------------------------ 级联删除 SOP

  /// 长按批量删除：级联清理所选 SOP 及其全部关联数据。
  Future<void> deleteSops(List<String> ids) async {
    if (ids.isEmpty) return;
    await _db.deleteSops(ids);
    await _reload();
  }

  // ------------------------------------------------------------ 版本快照恢复

  /// 以某个历史版本快照的内容恢复为最新版（保留历史，生成新版本号）。
  Future<void> restoreVersion(String versionId) async {
    final v = _versions.firstWhere((x) => x.id == versionId);
    final sop = sopById(v.sopId);
    if (sop == null) return;
    final next = bumpVersion(sop.currentVersion);
    await _db.insertVersion(SopVersion(
      id: _genId('ver'),
      sopId: sop.id,
      versionNumber: next,
      content: v.content,
      changeLog: '恢复自 ${v.versionNumber}',
      createdAt: DateTime.now(),
    ));
    await _db.updateSop(
      sop.copyWith(currentVersion: next, content: v.content),
    );
    await _reload();
  }

  // ------------------------------------------------------------ 复盘编辑/删除

  Future<void> updateReviewNote({
    required String id,
    required String content,
    String? title,
  }) async {
    final n = _notes.firstWhere((x) => x.id == id);
    await _db.updateNote(n.copyWith(
      title: title,
      content: content.trim(),
    ));
    await _reload();
  }

  Future<void> deleteReviewNote(String id) async {
    await _db.deleteNote(id);
    await _reload();
  }
}
