// 模块用途: 专注计时页（待机双模式 → SOP/自由专注 → 多任务热切换 → A/B/C 结束路由 → 休息）。
// 输入: TimerController 计时状态、SopStore 的 SOP/分类、PomodoroStore 的标签池。
// 输出: 专注/休息 UI；分段落库经 SopStore，整卡归档经 PomodoroStore.finalizeSessionWithRecords。
// 状态文件: 无（计时运行态由 TimerController 持久化；数据经两个 Store 落库）。
// 调用方: TodayScreen（push）。
// 已知坑: SopPickResult 区分「取消」(null) 与「自由专注」(isFree)；情况 A 直接关闭结算窗等同跳过并 discardCurrentSegment；_ending 防重入；所有 await 后使用 context 前必须 mounted；暂停态（pauseForSwitch 或冷启动恢复 paused）必须渲染专注页并提供「继续专注」，不能回落到待机态覆盖会话。休息提示语来自 RestPromptsService.loadForDisplay()，空列表回退默认；列表区域限高 220 并可滚动。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../db/database_helper.dart';
import '../../models/category.dart';
import '../../models/execution_record.dart';
import '../../models/session.dart';
import '../../models/sop.dart';
import '../../providers/pomodoro_store.dart';
import '../../providers/sop_store.dart';
import '../../providers/timer_controller.dart';
import '../../services/rest_prompts_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/color_utils.dart';
import '../../utils/format_utils.dart';
import 'settle_sheet.dart';
import 'sop_picker_sheet.dart';

/// 专注计时页（由「执行舱」推入）。
///
/// 三态：待机（调时长 + 选 SOP 开始）→ 专注（PageView 双模式倒计时）→ 休息。
class FocusTimerScreen extends StatefulWidget {
  const FocusTimerScreen({super.key});

  @override
  State<FocusTimerScreen> createState() => _FocusTimerScreenState();
}

class _FocusTimerScreenState extends State<FocusTimerScreen> {
  int _durationMin = 40;
  int _pageIndex = 0;
  final PageController _pageCtrl = PageController();
  final Set<int> _checkedSteps = {};
  TimerController? _timer;
  TimerMode _focusMode = TimerMode.countdown;
  bool _ending = false;
  List<String> _restPrompts = RestPromptsService.defaultPrompts;

  @override
  void initState() {
    super.initState();
    _loadRestPrompts();
    final timer = context.read<TimerController>();
    _timer = timer;
    // 只负责 UI：自然到点后统一走 _endFocus 的情况 A/B/C 路由。
    timer.onFocusComplete = () {
      // 兼容 initState 阶段补触发 pending 回调，避免在 build 前弹窗。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _endFocus(completed: true);
      });
    };
    timer.onRestComplete = () => _showSnack('休息结束，开始新一轮专注吧');
  }

  Future<void> _loadRestPrompts() async {
    final list = await RestPromptsService.loadForDisplay();
    if (!mounted) return;
    setState(() => _restPrompts = list);
  }

  @override
  void dispose() {
    // 页面退出时解除 UI 回调，避免悬挂引用；自动落库回调仍在 App 壳上。
    _timer?.onFocusComplete = null;
    _timer?.onRestComplete = null;
    _timer = null;
    _pageCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------------------------------------------------------- 结束路由

  Future<void> _endFocus({required bool completed}) async {
    if (_ending) return;
    final timer = _timer;
    if (timer == null) return;
    final sessionId = timer.activeSessionId;
    if (sessionId == null) {
      timer.resetFocus();
      return;
    }
    _ending = true;
    try {
      if (timer.isFocusing) timer.pauseForAbandon();
      final sopStore = context.read<SopStore>();
      final status =
          completed ? SessionStatus.completed : SessionStatus.abandoned;
      final records = await sopStore.fetchRecordsBySessionId(sessionId);
      if (!mounted) return;

      if (timer.currentSopId != null) {
        // 情况 A：结束时绑定着 SOP。
        final decision = await _showSettleSheet(
          actualSec: timer.segmentElapsedSec,
          title: '结算本轮专注',
          submitLabel: '确认结算',
          secondaryLabel: '跳过 / 不记录此段',
        );
        if (!mounted) return;
        if (decision is SettleResult) {
          await _writeSegmentRecord(decision, timer, sessionId);
        } else {
          // 次要出口或直接关闭：作废当前未完成段落。
          timer.discardCurrentSegment();
        }
        if (!mounted) return;
        final all = await sopStore.fetchRecordsBySessionId(sessionId);
        if (!mounted) return;
        if (all.isNotEmpty) {
          await _finalizeCard(
            records: all,
            actualSec: timer.totalElapsedSec,
            status: status,
          );
          if (!mounted) return;
          _finishFocus(completed: completed);
        } else {
          timer.resetFocus();
          _showSnack('本轮未生成番茄卡片');
        }
        return;
      }

      // 情况 B：自由态收尾，但本轮前面结算过 SOP。
      if (records.isNotEmpty) {
        await _finalizeCard(
          records: records,
          actualSec: timer.totalElapsedSec,
          status: status,
        );
        if (!mounted) return;
        _finishFocus(completed: completed);
        return;
      }

      // 情况 C：全程自由专注、0 条记录。
      final decision = await _showSettleSheet(
        actualSec: timer.totalElapsedSec,
        title: '结算本次专注',
        submitLabel: '生成卡片',
        simpleMode: true,
      );
      if (!mounted) return;
      if (decision is SettleResult) {
        await _finalizeCard(
          records: const [],
          actualSec: timer.totalElapsedSec,
          status: status,
          energyScore: decision.energyScore,
          comfortScore: decision.comfortScore,
          note: decision.reviewContent,
        );
        if (!mounted) return;
        _finishFocus(completed: completed);
      } else {
        timer.resetFocus();
        _showSnack('已跳过本次结算');
      }
    } finally {
      _ending = false;
    }
  }

  Future<void> _writeSegmentRecord(
    SettleResult result,
    TimerController timer,
    String sessionId,
  ) async {
    final sopId = timer.currentSopId;
    if (sopId == null) return;
    final sopStore = context.read<SopStore>();
    if (sopStore.sopById(sopId) == null) return;
    final record = await sopStore.recordExecution(
      sopId: sopId,
      score: scoreFromQuality(result.qualityLabel),
      note: result.reviewContent.trim().isEmpty ? null : result.reviewContent,
      problemDesc: result.problemDesc,
      reviewContent: result.reviewContent,
      qualityLabel: result.qualityLabel,
      energyScore: result.energyScore,
      comfortScore: result.comfortScore,
      tagsSnapshot: result.tags,
      sessionId: sessionId,
      durationSec: timer.segmentElapsedSec,
      executedAt: DateTime.now(),
    );
    timer.markSegmentSettled(record.id);
  }

  Future<Object?> _showSettleSheet({
    required int actualSec,
    required String title,
    required String submitLabel,
    String? secondaryLabel,
    bool simpleMode = false,
  }) {
    final timer = _timer!;
    final pomo = context.read<PomodoroStore>();
    final now = DateTime.now();
    final draft = SettleDraft(
      startTime: now.subtract(Duration(seconds: actualSec)),
      endTime: now,
      plannedDurationMin: timer.plannedDurationMin,
      actualDurationSec: actualSec,
      status: SessionStatus.completed,
      sopId: timer.currentSopId,
      sopTitle: timer.currentSopTitle,
      categoryName: timer.currentCategory?.name ??
          DatabaseHelper.uncategorizedCategoryName,
      categoryColor: timer.currentCategory?.colorHex ??
          DatabaseHelper.uncategorizedCategoryColor,
    );
    return showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettleSheet(
        draft: draft,
        title: title,
        submitLabel: submitLabel,
        secondaryLabel: secondaryLabel,
        simpleMode: simpleMode,
        availableTags: pomo.tags,
        onCreateTag: (name, polarity) => pomo.addTag(name, polarity),
      ),
    );
  }

  Future<void> _finalizeCard({
    required List<ExecutionRecord> records,
    required int actualSec,
    required SessionStatus status,
    int? energyScore,
    int? comfortScore,
    String? note,
  }) async {
    if (!mounted) return;
    final timer = _timer!;
    final sessionId = timer.activeSessionId;
    if (sessionId == null) return;
    final pomo = context.read<PomodoroStore>();
    final start = timer.focusStartTime ??
        DateTime.now().subtract(Duration(seconds: actualSec));
    final planned = timer.plannedDurationMin > 0
        ? timer.plannedDurationMin
        : (actualSec / 60).round().clamp(0, 1 << 30);
    await pomo.finalizeSessionWithRecords(
      sessionId: sessionId,
      startTime: start,
      endTime: DateTime.now(),
      actualDurationSec: actualSec,
      records: records,
      plannedDurationMin: planned,
      categoryName: timer.currentCategory?.name ??
          DatabaseHelper.uncategorizedCategoryName,
      categoryColor: timer.currentCategory?.colorHex ??
          DatabaseHelper.uncategorizedCategoryColor,
      energyScore: energyScore,
      comfortScore: comfortScore,
      note: note,
      status: status,
    );
  }

  void _finishFocus({required bool completed}) {
    final timer = _timer!;
    timer.resetFocus();
    _checkedSteps.clear();
    _pageIndex = 0;
    if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(0);
    timer.startRest(10);
    _showSnack(completed ? '已生成番茄卡片，休息 10 分钟' : '已结束并归档');
  }

  Future<void> _start() async {
    final sopStore = context.read<SopStore>();
    final picked = await showModalBottomSheet<SopPickResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SopPickerSheet(),
    );
    if (!mounted || picked == null) return;

    final sop = picked.sop;
    final Category category;
    final int durationMin;
    if (sop != null) {
      Category? cat;
      for (final c in sopStore.categoryModels) {
        if (c.name == sop.category) {
          cat = c;
          break;
        }
      }
      // 倒计时始终使用待机页手选的时长；正计时为 0。分类默认时长不再覆盖用户选择。
      durationMin = _focusMode == TimerMode.countdown ? _durationMin : 0;
      category = Category(
        id: cat?.id ?? '',
        name: sop.category,
        colorHex: cat?.colorHex ?? '#3B82F6',
        defaultDurationMin: cat?.defaultDurationMin ?? _durationMin,
      );
    } else {
      durationMin = _focusMode == TimerMode.countdown ? _durationMin : 0;
      category = Category(
        id: '',
        name: DatabaseHelper.uncategorizedCategoryName,
        colorHex: DatabaseHelper.uncategorizedCategoryColor,
        defaultDurationMin: _durationMin,
      );
    }

    setState(() {
      _checkedSteps.clear();
      _pageIndex = 0;
    });
    if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(0);
    context.read<TimerController>().start(
          category,
          durationMin,
          sopId: sop?.id,
          sopTitle: sop?.title,
          sopCategory: sop?.category,
          mode: _focusMode,
        );
  }

  // ---------------------------------------------------------------- 热切换

  Future<void> _onSwitch() async {
    final timer = _timer;
    if (timer == null || !timer.isFocusing) return;
    final sopStore = context.read<SopStore>();
    final prevSopId = timer.currentSopId;
    final prevSop = prevSopId == null ? null : sopStore.sopById(prevSopId);
    final sessionId = timer.activeSessionId;

    timer.pauseForSwitch();

    if (prevSopId != null) {
      final decision = await _showSettleSheet(
        actualSec: timer.segmentElapsedSec,
        title: '结算当前任务',
        submitLabel: '记录本段并切换',
      );
      if (!mounted) return;
      if (decision is! SettleResult) {
        // 取消结算：恢复原任务继续走表。
        timer.resumeAfterSwitch(prevSop);
        return;
      }
      if (sessionId != null) {
        await _writeSegmentRecord(decision, timer, sessionId);
      }
      if (!mounted) return;
    }

    final picked = await showModalBottomSheet<SopPickResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SopPickerSheet(title: '选择下一阶段任务'),
    );
    if (!mounted) return;
    if (picked == null) {
      // 取消选择：恢复原任务走表。
      timer.resumeAfterSwitch(prevSop);
      return;
    }
    // picked.isFree 时 sop == null，表示切换到自由专注。
    timer.resumeAfterSwitch(picked.sop);
    setState(() {
      _checkedSteps.clear();
      _pageIndex = 0;
    });
    if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(0);
  }

  /// 从暂停态恢复：沿用当前 SOP（若仍存在），自由态则继续自由专注。
  void _resumePaused() {
    final timer = _timer;
    if (timer == null || !timer.isPaused) return;
    final sopStore = context.read<SopStore>();
    final sopId = timer.currentSopId;
    final prevSop = sopId == null ? null : sopStore.sopById(sopId);
    timer.resumeAfterSwitch(prevSop);
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final timer = context.watch<TimerController>();
    final String title = timer.isResting
        ? '休息'
        : (timer.isFocusing || timer.isPaused ? '专注中' : '专注计时');
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: timer.isResting
          ? _buildRest(context, timer)
          : (timer.isFocusing || timer.isPaused)
              ? _buildFocusing(context, timer)
              : _buildIdle(context),
    );
  }

  Widget _buildIdle(BuildContext context) {
    final isCountUp = _focusMode == TimerMode.countUp;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            SegmentedButton<TimerMode>(
              segments: const [
                ButtonSegment(
                  value: TimerMode.countdown,
                  label: Text('倒计时'),
                  icon: Icon(Icons.timer_outlined),
                ),
                ButtonSegment(
                  value: TimerMode.countUp,
                  label: Text('正计时'),
                  icon: Icon(Icons.all_inclusive),
                ),
              ],
              selected: {_focusMode},
              onSelectionChanged: (selection) =>
                  setState(() => _focusMode = selection.first),
            ),
            if (!isCountUp) ...[
              const SizedBox(height: 8),
              _durationAdjuster(context),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: Center(
                child: _TimerDial(
                  remainingSec: isCountUp ? 0 : _durationMin * 60,
                  totalSec: isCountUp ? 0 : _durationMin * 60,
                  color: const Color(0xFF3B82F6),
                  running: false,
                  subtitle: isCountUp ? '正计时' : '计划时长',
                ),
              ),
            ),
            FilledButton(
              onPressed: _start,
              child: const Text('开始专注'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _durationAdjuster(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton.filledTonal(
          onPressed: () =>
              setState(() => _durationMin = (_durationMin - 5).clamp(5, 240)),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 120,
          child: Text(
            '$_durationMin 分钟',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton.filledTonal(
          onPressed: () =>
              setState(() => _durationMin = (_durationMin + 5).clamp(5, 240)),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  Widget _buildFocusing(BuildContext context, TimerController timer) {
    final sopStore = context.watch<SopStore>();
    final bound = timer.currentSopId != null;
    final sop = bound ? sopStore.sopById(timer.currentSopId!) : null;
    final title = sop?.title ?? timer.currentSopTitle ?? '';
    final category = sop?.category ??
        timer.currentSopCategory ??
        timer.currentCategory?.name ??
        '';
    final color = parseHex(timer.currentCategory?.colorHex ?? '#3B82F6');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Column(
            children: [
              if (timer.isPaused) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '已暂停',
                    style: TextStyle(
                      color: AppColors.amber,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              ...(bound
                  ? [
                      if (title.isNotEmpty)
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      if (category.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '$category · 已专注 ${formatDurationSec(timer.elapsedSec)}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                        ),
                      ],
                    ]
                  : [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '自由专注中',
                          style: TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '已专注 ${formatDurationSec(timer.elapsedSec)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant),
                      ),
                    ]),
            ],
          ),
        ),
        Expanded(
          child: bound
              ? PageView(
                  controller: _pageCtrl,
                  onPageChanged: (i) => setState(() => _pageIndex = i),
                  children: [
                    _buildMode1(timer, color),
                    _buildMode2(timer, sop, color),
                  ],
                )
              : Center(child: _buildMode1(timer, color)),
        ),
        if (bound)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(2, (i) => _dot(i == _pageIndex)),
          ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: timer.isPaused ? _resumePaused : _onSwitch,
                child: Text(
                  timer.isPaused
                      ? '继续专注'
                      : (bound ? '完成当前任务 / 切换' : '绑定新任务'),
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => _endFocus(completed: false),
                child: const Text('提前结算 / 结束'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMode1(TimerController timer, Color color) {
    final countUp = timer.isCountUp;
    return Center(
      child: _TimerDial(
        remainingSec: countUp ? timer.elapsedSec : timer.remainingSec,
        totalSec: countUp ? 0 : timer.plannedDurationMin * 60,
        color: color,
        running: true,
        subtitle: countUp ? '已专注' : '剩余时间',
      ),
    );
  }

  Widget _buildMode2(TimerController timer, Sop? sop, Color color) {
    final countUp = timer.isCountUp;
    final total = timer.plannedDurationMin * 60;
    final progress = countUp || total == 0 ? 0.0 : timer.remainingSec / total;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                formatDurationSec(
                    countUp ? timer.elapsedSec : timer.remainingSec),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LinearProgressIndicator(
                  value: progress,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              child: _StepChecklist(
                content: sop?.content ?? '',
                checked: _checkedSteps,
                onToggle: (i) => setState(() {
                  if (!_checkedSteps.add(i)) _checkedSteps.remove(i);
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dot(bool active) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(horizontal: 4),
      width: active ? 18 : 7,
      height: 7,
      decoration: BoxDecoration(
        color: active ? AppColors.primary : AppColors.border,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }

  Widget _buildRest(BuildContext context, TimerController timer) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              '休息一下',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              formatDurationSec(timer.restRemainingSec),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                    color: Colors.teal,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: timer.restProgress,
              color: Colors.teal,
              backgroundColor: Colors.teal.withValues(alpha: 0.15),
            ),
            const SizedBox(height: 28),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('放松建议',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _restPrompts
                              .map(
                                (s) => Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.spa_outlined,
                                          size: 16, color: Colors.teal),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(s)),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: timer.skipRest,
              child: const Text('跳过休息'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 大号圆形倒计时表盘。
class _TimerDial extends StatelessWidget {
  final int remainingSec;
  final int totalSec;
  final Color color;
  final bool running;
  final String subtitle;

  const _TimerDial({
    required this.remainingSec,
    required this.totalSec,
    required this.color,
    required this.running,
    required this.subtitle,
  });

  String _clock(int sec) {
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        totalSec == 0 ? 0.0 : (1 - remainingSec / totalSec).clamp(0.0, 1.0);
    return SizedBox(
      width: 240,
      height: 240,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 240,
            height: 240,
            child: CircularProgressIndicator(
              value: running ? progress : 0,
              strokeWidth: 10,
              strokeCap: StrokeCap.round,
              backgroundColor: color.withValues(alpha: 0.12),
              color: color,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _clock(remainingSec),
                style: TextStyle(
                  fontSize: 46,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// SOP 执行步骤清单：识别「N. xxx」行，带本地临时勾选框（纯 UI 状态）。
class _StepChecklist extends StatelessWidget {
  final String content;
  final Set<int> checked;
  final ValueChanged<int> onToggle;

  const _StepChecklist({
    required this.content,
    required this.checked,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final stepRe = RegExp(r'^(\d+)[.、]\s*(.*)$');
    var stepIndex = 0;
    final widgets = <Widget>[];

    for (final line in lines) {
      final m = stepRe.firstMatch(line);
      if (m == null) {
        if (line.trim().isEmpty) continue;
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            line,
            style: const TextStyle(
                fontSize: 14, height: 1.6, color: AppColors.textBody),
          ),
        ));
      } else {
        final idx = stepIndex++;
        final title = m.group(2)!;
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => onToggle(idx),
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: checked.contains(idx)
                        ? AppColors.primary
                        : AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                        color: checked.contains(idx)
                            ? AppColors.primary
                            : AppColors.border),
                  ),
                  child: checked.contains(idx)
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : Text(
                          m.group(1)!,
                          style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w700),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: checked.contains(idx)
                        ? AppColors.textMuted
                        : AppColors.textBody,
                    decoration: checked.contains(idx)
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ));
      }
    }

    if (widgets.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Text('该 SOP 暂无步骤内容',
            style: TextStyle(color: AppColors.textSecondary)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets);
  }
}
