import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/category.dart';
import '../models/sop.dart';
import '../services/notification_service.dart';
import '../utils/format_utils.dart';

enum TimerMode { countdown, countUp }

enum TimerPhase { idle, focusing, resting, paused }

/// 自然到点专注的不可变快照。
///
/// 仅承载落库所需字段，避免 [TimerController] 反向依赖 UI 层的结算草稿。
class FocusCompletion {
  final DateTime startTime;
  final DateTime endTime;
  final int plannedDurationMin;
  final int actualDurationSec;
  final String? sopId;
  final String? sopTitle;
  final String categoryName;
  final String categoryColor;

  const FocusCompletion({
    required this.startTime,
    required this.endTime,
    required this.plannedDurationMin,
    required this.actualDurationSec,
    this.sopId,
    this.sopTitle,
    required this.categoryName,
    required this.categoryColor,
  });
}

/// 自然到点自动落库回调：由应用装配层绑定到 Store，返回最终 session id。
typedef FocusAutoSettle = Future<String?> Function(FocusCompletion completion);

/// 自然到点事件回调：由 App 壳 / 专注页接管结算（按情况 A/B/C 分流）。
typedef FocusNaturalComplete = void Function(FocusCompletion completion);

/// 专注计时与休息倒计时控制器。
///
/// v1.1 起改用“绝对时间戳（Wall-Clock Time）”计时：切后台 / 锁屏导致 Dart VM
/// 被冻结时，不再依赖 [Timer.periodic] 自减，而是通过目标结束时刻反算剩余秒数，
/// 并在 App 恢复前台（resumed）时校准，彻底解决掉秒 / 被挂起问题。
///
/// 当前支持倒计时 / 正计时双模式，以及任务切换时的暂停冻结（暂停期间不计入
/// 有效专注时长）。运行态实时写入 [SharedPreferences]，App 在后台被系统回收后，
/// 重开能恢复当前计时（而非重置）。到点会调度系统通知 + 强震动（见 [NotificationService]）。
class TimerController extends ChangeNotifier with WidgetsBindingObserver {
  TimerPhase _phase = TimerPhase.idle;
  Category? currentCategory;

  int plannedDurationMin = 40;
  int remainingSec = 0;
  int elapsedSec = 0;
  int interruptionCount = 0;
  /// 当前专注关联的 SOP（v4 新增，用于结算双写 execution_records）。
  String? currentSopId;
  String? currentSopTitle;
  String? currentSopCategory;
  DateTime? focusStartTime;

  int restTotalSec = 0;
  int restRemainingSec = 0;

  /// 倒计时 / 正计时模式。
  TimerMode mode = TimerMode.countdown;

  /// 总有效专注秒数（不含暂停等待与被丢弃段落）。
  int totalElapsedSec = 0;

  /// 当前任务段有效专注秒数。
  int segmentElapsedSec = 0;

  /// 启动时预生成，供中途分段落库。
  String? activeSessionId;

  /// 已结算段落的累计秒数。
  int settledSegmentsSec = 0;

  final List<String> _settledRecordIds = [];

  /// 已结算段落的记录 id（防止重复结算）。
  List<String> get settledRecordIds => List.unmodifiable(_settledRecordIds);

  int _totalAccumulatedSec = 0; // 当前运行段开始前累计的总有效秒
  int _segmentAccumulatedSec = 0; // 当前运行段开始前累计的段落秒
  DateTime? _runStart; // 当前总计时运行起点（暂停/切换时为 null）
  DateTime? _segmentRunStart; // 当前段落运行起点
  DateTime? _pausedAt; // 冻结时刻

  final DateTime Function() _clock;

  DateTime _now() => _clock();

  late final Future<void> _restoreFuture;

  /// 启动时运行态恢复完成信号（测试可等待）。
  Future<void> get restoreFuture => _restoreFuture;

  DateTime? _targetEndTime;
  DateTime? _restTargetEndTime;

  Timer? _ticker;

  static const _prefsKey = 'pomodoro.running.state';

  VoidCallback? _onFocusComplete;
  VoidCallback? _onRestComplete;
  bool _pendingFocusComplete = false;
  bool _pendingRestComplete = false;

  /// 自然到点自动落库回调（不依赖页面存活）；页面回调只负责弹结算面板。
  FocusAutoSettle? _autoSettle;
  Future<String?>? _autoSettleFuture;
  FocusCompletion? _pendingCompletion;

  /// 自然到点待结算事件：Controller 冻结计时后由 App 壳 / 专注页消费。
  FocusCompletion? _pendingSettlement;
  FocusCompletion? get pendingSettlement => _pendingSettlement;

  FocusNaturalComplete? _onNaturalFocusComplete;
  FocusCompletion? _pendingNaturalCompletion;
  bool _pendingNaturalFocusComplete = false;

  FocusNaturalComplete? get onNaturalFocusComplete => _onNaturalFocusComplete;
  set onNaturalFocusComplete(FocusNaturalComplete? cb) {
    _onNaturalFocusComplete = cb;
    final pending = _pendingNaturalCompletion;
    if (_pendingNaturalFocusComplete && cb != null && pending != null) {
      _pendingNaturalFocusComplete = false;
      _pendingNaturalCompletion = null;
      cb(pending);
    }
  }

  /// 专注倒计时归零时触发。
  VoidCallback? get onFocusComplete => _onFocusComplete;
  set onFocusComplete(VoidCallback? cb) {
    _onFocusComplete = cb;
    if (_pendingFocusComplete && cb != null) {
      _pendingFocusComplete = false;
      cb();
    }
  }

  /// 休息倒计时归零时触发。
  VoidCallback? get onRestComplete => _onRestComplete;
  set onRestComplete(VoidCallback? cb) {
    _onRestComplete = cb;
    if (_pendingRestComplete && cb != null) {
      _pendingRestComplete = false;
      cb();
    }
  }

  /// 绑定自然到点自动落库回调（应用启动时装配一次，页面不可清空）。
  ///
  /// 若绑定前已经到点（例如 App 冷启动恢复运行态），补触发一次落库。
  FocusAutoSettle? get autoSettle => _autoSettle;
  set autoSettle(FocusAutoSettle? handler) {
    _autoSettle = handler;
    final pending = _pendingCompletion;
    if (pending != null && handler != null) {
      _pendingCompletion = null;
      _autoSettleFuture = _startAutoSettle(pending);
    }
  }

  /// 最近一次自然到点的自动落库结果（最终 session id）。
  ///
  /// 结算面板可 await 它，继而对已落库的 session / execution_record 做补录更新，
  /// 避免重复插入。
  Future<String?>? get autoSettleFuture => _autoSettleFuture;

  TimerController({DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    WidgetsBinding.instance.addObserver(this);
    _restoreFuture = _restore();
  }

  TimerPhase get phase => _phase;
  bool get isFocusing => _phase == TimerPhase.focusing;
  bool get isResting => _phase == TimerPhase.resting;
  bool get isIdle => _phase == TimerPhase.idle;
  bool get isPaused => _phase == TimerPhase.paused;
  bool get isCountUp => mode == TimerMode.countUp;

  /// 休息进度 0~1。
  double get restProgress =>
      restTotalSec == 0 ? 0 : restRemainingSec / restTotalSec;

  // ------------------------------------------------------------- 生命周期

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从后台切回前台 / 解锁屏幕：立即按绝对时间校准，到点则触发结算。
    if (state == AppLifecycleState.resumed) {
      _recalibrate();
    }
  }

  // ------------------------------------------------------------- 启动/停止

  void start(
    Category category,
    int durationMin, {
    String? sopId,
    String? sopTitle,
    String? sopCategory,
    TimerMode mode = TimerMode.countdown,
  }) {
    currentCategory = category;
    plannedDurationMin = durationMin;
    currentSopId = sopId;
    currentSopTitle = sopTitle;
    currentSopCategory = sopCategory;
    this.mode = mode;
    final now = _now();
    focusStartTime = now;

    // 新会话：清空累计与分段结算状态。
    _totalAccumulatedSec = 0;
    _segmentAccumulatedSec = 0;
    totalElapsedSec = 0;
    segmentElapsedSec = 0;
    elapsedSec = 0;
    _runStart = now;
    _segmentRunStart = now;
    _pausedAt = null;
    activeSessionId = sessionIdFrom(now);
    _settledRecordIds.clear();
    settledSegmentsSec = 0;
    _pendingSettlement = null;
    _pendingNaturalCompletion = null;
    _pendingNaturalFocusComplete = false;
    interruptionCount = 0;

    if (mode == TimerMode.countdown) {
      _targetEndTime = now.add(Duration(seconds: durationMin * 60));
      remainingSec = durationMin * 60;
    } else {
      // 正计时：没有目标结束时刻，也不调度到点通知。
      _targetEndTime = null;
      remainingSec = 0;
    }

    _phase = TimerPhase.focusing;
    _startTicker();
    if (mode == TimerMode.countdown) {
      unawaited(NotificationService.instance.scheduleFocusComplete(
        targetEndTime: _targetEndTime!,
        categoryName: category.name,
        durationMin: durationMin,
      ));
    } else {
      unawaited(NotificationService.instance.cancelAll());
    }
    _persist();
    notifyListeners();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() => _recalibrate();

  /// 按绝对时间同步总有效时长与当前段落时长（防掉秒核心）。
  void _syncClock(DateTime now) {
    if (_phase != TimerPhase.focusing) return;
    final runStart = _runStart;
    final segmentStart = _segmentRunStart;
    if (runStart == null || segmentStart == null) return;

    totalElapsedSec = (_totalAccumulatedSec +
            now.difference(runStart).inSeconds)
        .clamp(0, 1 << 30);
    segmentElapsedSec = (_segmentAccumulatedSec +
            now.difference(segmentStart).inSeconds)
        .clamp(0, 1 << 30);
    elapsedSec = totalElapsedSec;

    if (mode == TimerMode.countdown) {
      final planned = plannedDurationMin * 60;
      remainingSec = (planned - totalElapsedSec).clamp(0, planned);
    }
  }

  /// 按绝对时间反算剩余 / 已用秒数，到点则结算。这是“不掉秒”的核心。
  void _recalibrate() {
    final now = _now();
    if (_phase == TimerPhase.focusing) {
      _syncClock(now);
      // 正计时永远不会自动归零。
      if (mode == TimerMode.countdown && remainingSec <= 0) {
        _completeFocus();
      } else {
        notifyListeners();
      }
    } else if (_phase == TimerPhase.resting && _restTargetEndTime != null) {
      if (!now.isBefore(_restTargetEndTime!)) {
        _completeRest();
      } else {
        restRemainingSec = _restTargetEndTime!.difference(now).inSeconds;
        notifyListeners();
      }
    }
  }

  /// 触发自动落库；未绑定处理器时暂存快照，待装配层绑定后补触发。
  Future<String?>? _startAutoSettle(FocusCompletion completion) {
    final handler = _autoSettle;
    if (handler == null) {
      _pendingCompletion = completion;
      return null;
    }
    final future = handler(completion);
    // 页面已退出时无人 await，也要消费异常，避免未处理 Future 错误。
    unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    return future;
  }

  void _completeFocus() {
    if (_phase != TimerPhase.focusing) return;

    final now = _now();
    _syncClock(now);
    if (mode == TimerMode.countdown) {
      // 自然到点保证总有效时长等于计划时长（校准误差归入本轮）。
      totalElapsedSec = plannedDurationMin * 60;
      elapsedSec = totalElapsedSec;
      remainingSec = 0;
    }

    // 先快照本次专注，再清理计时态；落库不等待、不依赖页面是否存活。
    final completion = FocusCompletion(
      startTime: focusStartTime ??
          now.subtract(Duration(seconds: plannedDurationMin * 60)),
      endTime: now,
      plannedDurationMin: plannedDurationMin,
      actualDurationSec: totalElapsedSec,
      sopId: currentSopId,
      sopTitle: currentSopTitle,
      categoryName: currentCategory?.name ?? '',
      categoryColor: currentCategory?.colorHex ?? '#3B82F6',
    );

    _ticker?.cancel();
    _ticker = null;
    _phase = TimerPhase.idle;
    _targetEndTime = null;
    _runStart = null;
    _segmentRunStart = null;
    _pausedAt = null;
    // App 在前台自然归零：取消系统通知，直接触发强震动 + 结算弹窗。
    unawaited(NotificationService.instance.cancelAll());
    unawaited(NotificationService.instance.vibrate());
    _clearPersisted();
    _pendingSettlement = completion;
    notifyListeners();

    // 兼容旧测试 / 旧装配：保留 autoSettle 自动落库（App 壳将不再绑定）。
    _autoSettleFuture = _startAutoSettle(completion);

    // 新的待结算事件：App 壳 / 专注页通过 pendingSettlement 分流处理。
    final naturalCb = _onNaturalFocusComplete;
    if (naturalCb != null) {
      naturalCb(completion);
    } else {
      _pendingNaturalFocusComplete = true;
      _pendingNaturalCompletion = completion;
    }

    final cb = _onFocusComplete;
    if (cb != null) {
      cb();
    } else {
      _pendingFocusComplete = true;
    }
  }

  void _completeRest() {
    if (_phase != TimerPhase.resting) return;
    _ticker?.cancel();
    _ticker = null;
    _phase = TimerPhase.idle;
    restRemainingSec = 0;
    _restTargetEndTime = null;
    _clearPersisted();
    notifyListeners();

    final cb = _onRestComplete;
    if (cb != null) {
      cb();
    } else {
      _pendingRestComplete = true;
    }
  }

  /// 任务切换前冻结计时：保留总有效时长，但暂停本次运行段。
  void pauseForSwitch() {
    if (_phase != TimerPhase.focusing) return;
    final now = _now();
    _syncClock(now);
    _totalAccumulatedSec = totalElapsedSec;
    _segmentAccumulatedSec = segmentElapsedSec;
    _runStart = null;
    _segmentRunStart = null;
    _pausedAt = now;
    _ticker?.cancel();
    _ticker = null;
    _phase = TimerPhase.paused;
    unawaited(NotificationService.instance.cancelAll());
    _persist();
    notifyListeners();
  }

  /// 任务切换后恢复计时：重置当前段落，保留总有效时长。
  void resumeAfterSwitch(Sop? nextSop) {
    if (_phase != TimerPhase.paused) return;
    currentSopId = nextSop?.id;
    currentSopTitle = nextSop?.title;
    currentSopCategory = nextSop?.category;
    final now = _now();
    // 重置当前段落，但保留总有效时长。
    segmentElapsedSec = 0;
    _segmentAccumulatedSec = 0;
    _segmentRunStart = now;
    _runStart = now;
    _pausedAt = null;
    _phase = TimerPhase.focusing;
    if (mode == TimerMode.countdown) {
      final planned = plannedDurationMin * 60;
      remainingSec = (planned - totalElapsedSec).clamp(0, planned);
      _targetEndTime = now.add(Duration(seconds: remainingSec));
      if (remainingSec > 0) {
        unawaited(NotificationService.instance.scheduleFocusComplete(
          targetEndTime: _targetEndTime!,
          categoryName: currentCategory?.name ?? '',
          durationMin: (remainingSec / 60).ceil().clamp(1, 1 << 30),
        ));
      } else {
        unawaited(NotificationService.instance.cancelAll());
      }
    }
    _startTicker();
    _persist();
    notifyListeners();
    if (mode == TimerMode.countdown && remainingSec <= 0) _completeFocus();
  }

  /// 标记某段落已结算，累计其有效时长与记录 id。
  void markSegmentSettled(String recordId) {
    if (recordId.isEmpty || _settledRecordIds.contains(recordId)) return;
    _settledRecordIds.add(recordId);
    settledSegmentsSec += segmentElapsedSec;
    _persist();
    notifyListeners();
  }

  /// 丢弃当前段落：扣减其有效时长并重算倒计时目标。
  void discardCurrentSegment() {
    final now = _now();
    if (_phase == TimerPhase.focusing) _syncClock(now);
    final dropped = segmentElapsedSec;
    totalElapsedSec = (totalElapsedSec - dropped).clamp(0, 1 << 30);
    _totalAccumulatedSec = totalElapsedSec;
    segmentElapsedSec = 0;
    _segmentAccumulatedSec = 0;
    elapsedSec = totalElapsedSec;
    if (_phase == TimerPhase.focusing) {
      _runStart = now;
      _segmentRunStart = now;
      if (mode == TimerMode.countdown) {
        final planned = plannedDurationMin * 60;
        remainingSec = (planned - totalElapsedSec).clamp(0, planned);
        _targetEndTime = now.add(Duration(seconds: remainingSec));
        if (remainingSec > 0) {
          unawaited(NotificationService.instance.scheduleFocusComplete(
            targetEndTime: _targetEndTime!,
            categoryName: currentCategory?.name ?? '',
            durationMin: (remainingSec / 60).ceil().clamp(1, 1 << 30),
          ));
        } else {
          unawaited(NotificationService.instance.cancelAll());
        }
      }
    }
    _persist();
    notifyListeners();
  }

  /// 提前中止：暂停计时，保留已用时长供结算（由界面读取后决定保存或丢弃）。
  void pauseForAbandon() {
    if (_phase == TimerPhase.focusing) {
      final now = _now();
      _syncClock(now);
      _totalAccumulatedSec = totalElapsedSec;
      _segmentAccumulatedSec = segmentElapsedSec;
    }
    _ticker?.cancel();
    _ticker = null;
    _phase = TimerPhase.idle;
    _targetEndTime = null;
    _runStart = null;
    _segmentRunStart = null;
    _pausedAt = null;
    unawaited(NotificationService.instance.cancelAll());
    _clearPersisted();
    notifyListeners();
  }

  /// 结算完成/丢弃后重置专注态。
  void resetFocus() {
    _ticker?.cancel();
    _ticker = null;
    _phase = TimerPhase.idle;
    remainingSec = 0;
    elapsedSec = 0;
    totalElapsedSec = 0;
    segmentElapsedSec = 0;
    _totalAccumulatedSec = 0;
    _segmentAccumulatedSec = 0;
    _runStart = null;
    _segmentRunStart = null;
    _pausedAt = null;
    mode = TimerMode.countdown;
    activeSessionId = null;
    settledSegmentsSec = 0;
    _settledRecordIds.clear();
    interruptionCount = 0;
    currentCategory = null;
    currentSopId = null;
    currentSopTitle = null;
    currentSopCategory = null;
    focusStartTime = null;
    _targetEndTime = null;
    _autoSettleFuture = null;
    _pendingCompletion = null;
    _pendingSettlement = null;
    _pendingNaturalCompletion = null;
    _pendingNaturalFocusComplete = false;
    _clearPersisted();
    notifyListeners();
  }

  void startRest(int minutes) {
    restTotalSec = minutes * 60;
    restRemainingSec = restTotalSec;
    _restTargetEndTime = _now().add(Duration(seconds: restTotalSec));
    _phase = TimerPhase.resting;
    _startTicker();
    _persist();
    notifyListeners();
  }

  void skipRest() {
    _ticker?.cancel();
    _ticker = null;
    _phase = TimerPhase.idle;
    restRemainingSec = 0;
    _restTargetEndTime = null;
    _clearPersisted();
    notifyListeners();
  }

  // ------------------------------------------------------------- 运行态持久化

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic>? data;
    if ((_phase == TimerPhase.focusing || _phase == TimerPhase.paused) &&
        currentCategory != null &&
        focusStartTime != null) {
      // 不在这里调用 _syncClock：运行中恢复靠 runStartMs 反算，避免重复计数。
      data = {
        'phase': _phase == TimerPhase.paused ? 'paused' : 'focusing',
        'mode': mode.name,
        'categoryId': currentCategory!.id,
        'categoryName': currentCategory!.name,
        'categoryColor': currentCategory!.colorHex,
        'categoryDurationMin': currentCategory!.defaultDurationMin,
        'plannedMin': plannedDurationMin,
        'startMs': focusStartTime!.millisecondsSinceEpoch,
        'activeSessionId': activeSessionId,
        'sopId': currentSopId,
        'sopTitle': currentSopTitle,
        'sopCategory': currentSopCategory,
        'baseTotalSec': _totalAccumulatedSec,
        'runStartMs': _runStart?.millisecondsSinceEpoch,
        'segmentBaseSec': _segmentAccumulatedSec,
        'segmentStartMs': _segmentRunStart?.millisecondsSinceEpoch,
        'pausedAtMs': _pausedAt?.millisecondsSinceEpoch,
        'settledRecordIds': _settledRecordIds,
        'settledSegmentsSec': settledSegmentsSec,
        'targetMs': _targetEndTime?.millisecondsSinceEpoch,
      };
    } else if (_phase == TimerPhase.resting && _restTargetEndTime != null) {
      data = {
        'phase': 'resting',
        'restTotalSec': restTotalSec,
        'restTargetMs': _restTargetEndTime!.millisecondsSinceEpoch,
      };
    }
    if (data == null) {
      await _clearPersisted();
    } else {
      await prefs.setString(_prefsKey, jsonEncode(data));
    }
  }

  Future<void> _clearPersisted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }

  /// 启动时恢复被后台回收前的运行态（若已到点则立即触发结算）。
  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return;
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      await _clearPersisted();
      return;
    }

    final savedPhase = data['phase'] as String?;
    switch (savedPhase) {
      case 'focusing':
      case 'paused':
        final rawMode = data['mode'] as String?;
        mode = TimerMode.values.firstWhere(
          (m) => m.name == rawMode,
          orElse: () => TimerMode.countdown,
        );
        currentCategory = Category(
          id: (data['categoryId'] as String?) ?? '',
          name: (data['categoryName'] as String?) ?? '未知分类',
          colorHex: (data['categoryColor'] as String?) ?? '#4A90E2',
          defaultDurationMin: (data['categoryDurationMin'] as int?) ?? 40,
        );
        plannedDurationMin = (data['plannedMin'] as int?) ?? 40;
        interruptionCount = (data['interruptions'] as int?) ?? 0;
        currentSopId = data['sopId'] as String?;
        currentSopTitle = data['sopTitle'] as String?;
        currentSopCategory = data['sopCategory'] as String?;

        final startMs = data['startMs'] as int?;
        if (startMs != null) {
          focusStartTime = DateTime.fromMillisecondsSinceEpoch(startMs);
        }
        final sessionId = data['activeSessionId'] as String?;
        if (sessionId != null && sessionId.isNotEmpty) {
          activeSessionId = sessionId;
        } else if (focusStartTime != null) {
          activeSessionId = sessionIdFrom(focusStartTime!);
        }

        _settledRecordIds
          ..clear()
          ..addAll(
            (data['settledRecordIds'] as List?)?.whereType<String>() ??
                const <String>[],
          );
        settledSegmentsSec = (data['settledSegmentsSec'] as int?) ?? 0;

        final baseTotal = data['baseTotalSec'] as int?;
        final runStartMs = data['runStartMs'] as int?;
        final segmentBase = data['segmentBaseSec'] as int?;
        final segmentStartMs = data['segmentStartMs'] as int?;
        if (baseTotal == null || runStartMs == null) {
          // 旧版本数据：缺少累计字段，按 startMs 起算。
          _totalAccumulatedSec = 0;
          _runStart = focusStartTime;
          _segmentAccumulatedSec = 0;
          _segmentRunStart = focusStartTime;
        } else {
          _totalAccumulatedSec = baseTotal;
          _runStart = DateTime.fromMillisecondsSinceEpoch(runStartMs);
          _segmentAccumulatedSec = segmentBase ?? 0;
          _segmentRunStart = segmentStartMs != null
              ? DateTime.fromMillisecondsSinceEpoch(segmentStartMs)
              : _runStart;
        }
        final pausedAtMs = data['pausedAtMs'] as int?;
        _pausedAt = pausedAtMs != null
            ? DateTime.fromMillisecondsSinceEpoch(pausedAtMs)
            : null;

        final targetMs = data['targetMs'] as int?;
        _targetEndTime = targetMs != null
            ? DateTime.fromMillisecondsSinceEpoch(targetMs)
            : null;

        if (savedPhase == 'paused') {
          _phase = TimerPhase.paused;
          _runStart = null;
          _segmentRunStart = null;
          _pausedAt ??= _now();
          totalElapsedSec = _totalAccumulatedSec.clamp(0, 1 << 30);
          elapsedSec = totalElapsedSec;
          segmentElapsedSec = _segmentAccumulatedSec.clamp(0, 1 << 30);
          if (mode == TimerMode.countdown) {
            final planned = plannedDurationMin * 60;
            remainingSec = (planned - totalElapsedSec).clamp(0, planned);
          } else {
            remainingSec = 0;
          }
          // 暂停态不启动 ticker，等待任务切换后再恢复。
          notifyListeners();
        } else {
          _phase = TimerPhase.focusing;
          _startTicker();
          notifyListeners();
          _recalibrate();
        }
      case 'resting':
        final restTargetMs = data['restTargetMs'] as int?;
        if (restTargetMs == null) return;
        restTotalSec = (data['restTotalSec'] as int?) ?? 0;
        _restTargetEndTime = DateTime.fromMillisecondsSinceEpoch(restTargetMs);
        _phase = TimerPhase.resting;
        _startTicker();
        notifyListeners();
        _recalibrate();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }
}
