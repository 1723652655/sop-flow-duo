// 模块用途: 番茄线全局状态：分类 / 体感标签 / 当日与全量 sessions / 选中日期。
// 输入: DatabaseHelper 查询结果；UI 传入的会话、标签、分类参数。
// 输出: 供界面 watch 的缓存与聚合值；saveFocusSession 单事务双写 sessions + execution_records。
// 状态文件: sop_flow.db（sessions / custom_tags / categories / execution_records）。
// 调用方: app.dart 创建；BoardScreen、FocusTimerScreen、SettingsScreen、TagManageSheet、TodayScreen。
// 已知坑: 与 SopStore 无相互引用，SOP 聚合字段需调用方随后 reload；标签使用计数在事务提交后单独累加；整卡归档走 finalizeSessionWithRecords（按 session_id 汇总 0..N 条执行记录），SopStore 改记录后经 SessionSync 触发 recalculateSessionAggregate。
import 'package:flutter/foundation.dart' hide Category;

import '../db/database_helper.dart';
import '../models/category.dart';
import '../models/custom_tag.dart';
import '../models/execution_record.dart';
import '../models/session.dart';
import '../utils/format_utils.dart';
import 'category_sync.dart';
import 'session_sync.dart';

/// 番茄能量数据状态：分类（定锚）、体感标签、当日/区间番茄卡片、选中日期。
///
/// 与 [SopStore] 共用同一 SQLite；categories 表为双系统共享，
/// 分类 id 统一为 String（SOP 体系），标签 id 为 int（AUTOINCREMENT）。
class PomodoroStore extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  /// 共享分类表变更广播：任一侧写分类后自动重载本侧分类缓存。
  final CategorySync _categorySync = CategorySync.instance;
  bool _categorySyncAttached = false;

  /// 执行记录变更广播：SopStore 改记录后通知本店重算 Session 聚合。
  final SessionSync _sessionSync = SessionSync.instance;
  bool _sessionSyncAttached = false;

  bool _disposed = false;

  bool initialized = false;

  List<Category> _categories = [];
  List<CustomTag> _tags = [];
  List<Session> _sessions = [];
  List<Session> _allSessions = [];
  DateTime _selectedDate = dateOnly(DateTime.now());
  String? _lastCategoryId;

  List<Category> get categories => _categories;
  List<CustomTag> get tags => _tags;
  List<Session> get sessions => _sessions;

  /// 全量会话缓存（跨日期，供「按日平均趋势图」同步读取）。
  List<Session> get allSessionsCache => _allSessions;
  DateTime get selectedDate => _selectedDate;
  String? get lastCategoryId => _lastCategoryId;

  /// 上次使用的分类（无则取第一个，无任何分类则 null）。
  Category? get lastCategory {
    if (_categories.isEmpty) return null;
    if (_lastCategoryId != null) {
      for (final c in _categories) {
        if (c.id == _lastCategoryId) return c;
      }
    }
    return _categories.first;
  }

  // ------------------------------------------------------------- 汇总指标
  int get totalFocusSec =>
      _sessions.fold(0, (sum, s) => sum + s.actualDurationSec);
  int get completedCount => _sessions.where((s) => s.isCompleted).length;
  int get abandonedCount => _sessions.length - completedCount;
  double get avgEnergy => _sessions.isEmpty
      ? 0
      : _sessions.map((s) => s.energyScore).reduce((a, b) => a + b) /
          _sessions.length;
  double get avgComfort {
    final withComfort =
        _sessions.where((s) => s.comfortScore != null).toList();
    if (withComfort.isEmpty) return 0;
    return withComfort.map((s) => s.comfortScore!).reduce((a, b) => a + b) /
        withComfort.length;
  }
  int get totalInterruptions =>
      _sessions.fold(0, (sum, s) => sum + s.interruptionCount);

  // ----------------------------------------------------------------- 初始化
  Future<void> init() async {
    _attachCategorySync();
    _attachSessionSync();
    _categories = await _db.getCategories();
    _tags = await _db.getTags();
    _sessions = await _db.getSessionsByDate(dateToStr(_selectedDate));
    _allSessions = await _db.getAllSessions();
    initialized = true;
    notifyListeners();
  }

  void _attachCategorySync() {
    if (_categorySyncAttached) return;
    _categorySync.addListener(_handleCategorySync);
    _categorySyncAttached = true;
  }

  /// 收到共享分类表广播后重载分类与 session 引用缓存，不再次触发广播。
  ///
  /// 删除分类会把 `sessions.category_name/category_color` 改写为「未分类」，
  /// 因此需要连同当日 / 全量 session 缓存一起刷新。
  Future<void> _handleCategorySync() async {
    if (!_categorySyncAttached || _disposed) return;
    final categories = await _db.getCategories();
    final sessions = await _db.getSessionsByDate(dateToStr(_selectedDate));
    final allSessions = await _db.getAllSessions();
    if (!_categorySyncAttached || _disposed) return;
    _categories = categories;
    _sessions = sessions;
    _allSessions = allSessions;
    if (_lastCategoryId != null &&
        !_categories.any((c) => c.id == _lastCategoryId)) {
      _lastCategoryId = null;
    }
    notifyListeners();
  }

  void _attachSessionSync() {
    if (_sessionSyncAttached) return;
    _sessionSync.addListener(_handleSessionSync);
    _sessionSyncAttached = true;
  }

  /// 收到执行记录变更广播后重算对应 Session 的聚合字段并刷新缓存。
  Future<void> _handleSessionSync(String sessionId) async {
    if (!_sessionSyncAttached || _disposed) return;
    await recalculateSessionAggregate(sessionId);
  }

  @override
  void dispose() {
    _disposed = true;
    if (_categorySyncAttached) {
      _categorySync.removeListener(_handleCategorySync);
      _categorySyncAttached = false;
    }
    if (_sessionSyncAttached) {
      _sessionSync.removeListener(_handleSessionSync);
      _sessionSyncAttached = false;
    }
    super.dispose();
  }

  Future<void> reloadAll() async {
    _categories = await _db.getCategories();
    _tags = await _db.getTags();
    _sessions = await _db.getSessionsByDate(dateToStr(_selectedDate));
    _allSessions = await _db.getAllSessions();
    notifyListeners();
  }

  Future<void> _reloadSessions() async {
    _sessions = await _db.getSessionsByDate(dateToStr(_selectedDate));
    _allSessions = await _db.getAllSessions();
    notifyListeners();
  }

  Future<void> _reloadTags() async {
    _tags = await _db.getTags();
    notifyListeners();
  }

  Future<void> _reloadCategories() async {
    _categories = await _db.getCategories();
    if (_lastCategoryId != null &&
        !_categories.any((c) => c.id == _lastCategoryId)) {
      _lastCategoryId = null;
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------ 日期
  Future<void> setSelectedDate(DateTime d) async {
    _selectedDate = dateOnly(d);
    await _reloadSessions();
  }

  Future<void> shiftDate(int days) =>
      setSelectedDate(_selectedDate.add(Duration(days: days)));

  Future<void> setLastCategory(String? id) async {
    _lastCategoryId = id;
    notifyListeners();
  }

  // ---------------------------------------------------------------- 卡片
  /// 保存会话并返回最终落盘 id（主键冲突时可能带 `_N` 后缀）。
  Future<String> saveSession(Session s) async {
    final id = await _db.insertSession(s);
    await _db.bumpTagUseCounts(s.tags);
    await _reloadSessions();
    await _reloadTags();
    return id;
  }

  /// 番茄有效结算（≥5 分钟）：单事务双写 sessions + execution_records，
  /// 并按需派生复盘/问题，然后重载本店数据。
  /// SOP 侧聚合字段（avg_score / open_issues_count）由调用方随后调用
  /// [SopStore.reload] 刷新（本店与 SopStore 无相互引用，由界面协调）。
  ///
  /// 返回最终落盘的 session id。
  Future<String> saveFocusSession({
    required Session session,
    required ExecutionRecord record,
    String? reviewContent,
    String? problemDesc,
  }) async {
    final id = await _db.saveFocusExecution(
      session: session,
      record: record,
      reviewContent: reviewContent,
      problemDesc: problemDesc,
    );
    if (session.tags.isNotEmpty) {
      await _db.bumpTagUseCounts(session.tags);
    }
    await reloadAll();
    return id;
  }

  /// 计时自然到点时的自动落库（不依赖任何页面/context）。
  ///
  /// 先用默认体感（专注度/舒适度 4、完成质量「平庸」）把 session 与 SOP 执行记录
  /// 原子写入；若用户仍在结算面板，随后由面板调用 updateSession / updateRecord
  /// 覆盖这些默认值。这样即使页面已退出，也不会丢失专注记录。
  Future<String> autoSettleCompletedFocus({
    required DateTime startTime,
    required DateTime endTime,
    required int plannedDurationMin,
    required int actualDurationSec,
    required String? sopId,
    required String versionNumber,
    required String categoryName,
    required String categoryColor,
  }) async {
    final session = Session(
      id: sessionIdFrom(startTime),
      dateStr: dateToStr(startTime),
      startTime: startTime,
      endTime: endTime,
      plannedDurationMin: plannedDurationMin,
      actualDurationSec: actualDurationSec,
      status: SessionStatus.completed,
      categoryName: categoryName,
      categoryColor: categoryColor,
      interruptionCount: 0,
      energyScore: 4,
      comfortScore: 4,
      sopId: sopId,
      tags: const [],
      note: '',
    );

    if (sopId == null) {
      return saveSession(session);
    }

    final record = ExecutionRecord(
      id: 'exe-${DateTime.now().microsecondsSinceEpoch}',
      sopId: sopId,
      versionNumber: versionNumber,
      score: 3.0, // 默认「平庸」，结算面板可覆盖
      executedAt: endTime,
      note: null,
      sessionId: null, // 由 saveFocusExecution 回写最终 id
      durationSec: actualDurationSec,
      qualityLabel: '平庸',
    );
    return saveFocusSession(session: session, record: record);
  }

  /// 重算单张 Session 的聚合字段并刷新本店缓存。
  ///
  /// 数据库层负责按 session_id 汇总 execution_records；此处只做重载与通知。
  Future<Session?> recalculateSessionAggregate(String sessionId) async {
    final updated = await _db.recalculateSessionAggregate(sessionId);
    await _reloadSessions();
    return updated;
  }

  /// 整卡归档：把一张 Session 与它挂载的 0..N 条执行记录合并落盘。
  ///
  /// - 有效记录非空时，精力/舒适度取各记录非空值的平均（四舍五入），
  ///   全部为空则回退到入参 / 已有卡片值；
  /// - 纯自由专注（无记录）必须显式提供 [energyScore]；
  /// - 分类 / 标签沿用入参或已有卡片，缺省落到「未分类」。
  ///
  /// 返回最终写入的 Session（已重载内存缓存）。
  Future<Session> finalizeSessionWithRecords({
    required String sessionId,
    required DateTime startTime,
    required DateTime endTime,
    required int actualDurationSec,
    List<ExecutionRecord> records = const [],
    int? plannedDurationMin,
    String? categoryName,
    String? categoryColor,
    int? energyScore,
    int? comfortScore,
    String? note,
    List<TagSnapshot>? tags,
    SessionStatus status = SessionStatus.completed,
    int interruptionCount = 0,
  }) async {
    final existing = await _db.getSessionById(sessionId);
    final effectiveRecords = records.isNotEmpty
        ? records
        : await _db.getRecordsBySessionId(sessionId);

    int resolvedEnergy;
    int? resolvedComfort;
    if (effectiveRecords.isNotEmpty) {
      final energies = effectiveRecords
          .map((r) => r.energyScore)
          .whereType<int>()
          .toList();
      final comforts = effectiveRecords
          .map((r) => r.comfortScore)
          .whereType<int>()
          .toList();
      resolvedEnergy = energies.isEmpty
          ? (energyScore ?? existing?.energyScore ?? 4)
          : (energies.reduce((a, b) => a + b) / energies.length).round();
      resolvedComfort = comforts.isEmpty
          ? (comfortScore ?? existing?.comfortScore)
          : (comforts.reduce((a, b) => a + b) / comforts.length).round();
    } else {
      if (energyScore == null) {
        throw ArgumentError('纯自由专注必须提供 energyScore');
      }
      resolvedEnergy = energyScore;
      resolvedComfort = comfortScore;
    }

    // 记录涉及的 SOP 去重：恰好一个 SOP 时才把卡片挂到该 SOP。
    final attached = <ExecutionRecord>[];
    final seenSopIds = <String>{};
    for (final r in effectiveRecords) {
      if (r.sopId.isEmpty) continue;
      if (seenSopIds.add(r.sopId)) attached.add(r);
    }

    final session = Session(
      id: sessionId,
      dateStr: existing?.dateStr ?? dateToStr(startTime),
      startTime: startTime,
      endTime: endTime,
      plannedDurationMin: plannedDurationMin ??
          existing?.plannedDurationMin ??
          (actualDurationSec / 60).round().clamp(0, 1 << 30),
      actualDurationSec: actualDurationSec,
      status: status,
      categoryName: categoryName ??
          existing?.categoryName ??
          DatabaseHelper.uncategorizedCategoryName,
      categoryColor: categoryColor ??
          existing?.categoryColor ??
          DatabaseHelper.uncategorizedCategoryColor,
      interruptionCount: interruptionCount,
      energyScore: resolvedEnergy,
      comfortScore: resolvedComfort,
      sopId: existing?.sopId ??
          (attached.length == 1 ? attached.first.sopId : null),
      tags: tags ?? existing?.tags ?? const <TagSnapshot>[],
      note: note ?? existing?.note ?? '',
    );

    await _db.upsertSession(session);
    await _reloadSessions();
    return session;
  }

  Future<void> updateSession(Session s) async {
    await _db.updateSession(s);
    await _reloadSessions();
  }

  Future<void> deleteSession(String id) async {
    await _db.deleteSession(id);
    await _reloadSessions();
  }

  // ---------------------------------------------------------------- 标签
  Future<CustomTag> addTag(String name, String polarity) async {
    final trimmed = name.trim();
    await _db.insertTag(CustomTag(id: 0, name: trimmed, polarity: polarity));
    await _reloadTags();
    return _tags.firstWhere((t) => t.name == trimmed);
  }

  Future<void> renameTag(CustomTag tag, String newName) async {
    await _db.updateTag(tag.copyWith(name: newName.trim()));
    await _reloadTags();
  }

  Future<void> updateTagInfo(CustomTag tag) async {
    await _db.updateTag(tag);
    await _reloadTags();
  }

  Future<void> archiveTag(int id) async {
    await _db.archiveTag(id);
    await _reloadTags();
  }

  // ---------------------------------------------------------------- 分类
  Future<Category> addCategory(
      String name, String colorHex, int durationMin) async {
    final id = 'cat-${DateTime.now().microsecondsSinceEpoch}';
    await _db.insertCategory(Category(
      id: id,
      name: name.trim(),
      colorHex: colorHex,
      defaultDurationMin: durationMin,
      sortOrder: _categories.length,
    ));
    await _reloadCategories();
    await CategorySync.instance.notifyChanged();
    return _categories.firstWhere((c) => c.id == id);
  }

  Future<void> updateCategory(Category c) async {
    await _db.updateCategory(c);
    await _reloadCategories();
    await CategorySync.instance.notifyChanged();
  }

  Future<void> archiveCategory(String id) async {
    await _db.archiveCategory(id);
    _lastCategoryId = null;
    await _reloadCategories();
    // 归档同样是分类写操作，需让 SOP 侧同步隐藏该分类。
    await CategorySync.instance.notifyChanged();
  }

  /// 删除分类：与 SOP 侧走同一个数据库事务，引用统一归入「未分类」。
  Future<void> deleteCategory(String id) async {
    await _db.deleteCategoryAndReassign(id);
    _lastCategoryId = null;
    await _reloadCategories();
    await CategorySync.instance.notifyChanged();
  }

  // ----------------------------------------------------------------- 导出
  Future<List<Session>> sessionsBetween(String start, String end) =>
      _db.getSessionsBetween(start, end);

  Future<List<Session>> allSessions() => _db.getAllSessions();
}
