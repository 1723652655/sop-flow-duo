// 模块用途: 覆盖 TimerController 的倒计时/正计时双模式、暂停冻结、热切换与段落结算能力。
// 输入: 注入的假时钟（DateTime 闭包）+ SharedPreferences mock 空初始值。
// 输出: 走表秒数、暂停不累计、段落重置、丢弃扣减、自然到点待结算等断言结果。
// 状态文件: SharedPreferences mock 的 pomodoro.running.state，不触碰真实磁盘与 sop_flow.db。
// 调用方: flutter test。
// 已知坑: 必须先推进注入时钟再 pump 1 秒才会触发校准；testWidgets 在用例体结束时就校验 pending Timer（早于 addTearDown），所以每个用例结尾都要显式 dispose，teardown 只作幂等兜底。

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sop_flow/models/category.dart';
import 'package:sop_flow/models/sop.dart';
import 'package:sop_flow/providers/timer_controller.dart';

const Category _cat = Category(
  id: 'cat-test',
  name: '测试分类',
  colorHex: '#3B82F6',
  defaultDurationMin: 40,
);

Sop _sop(String id, String title) => Sop(
      id: id,
      title: title,
      category: '测试分类',
      isPeriodic: false,
      isDueToday: false,
      currentVersion: 'v1.0',
      content: '1. 步骤',
    );

void main() {
  late DateTime now;
  final disposedTimers = <TimerController>{};

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    now = DateTime(2026, 11, 19, 9, 0, 0);
  });

  // 幂等 dispose：用例体结尾主动调用一次；addTearDown 再调用时直接跳过。
  void disposeTimer(TimerController timer) {
    if (disposedTimers.add(timer)) timer.dispose();
  }

  TimerController newTimer(WidgetTester tester) {
    final timer = TimerController(clock: () => now);
    addTearDown(() => disposeTimer(timer));
    return timer;
  }

  Future<void> tick(WidgetTester tester, int seconds) async {
    now = now.add(Duration(seconds: seconds));
    await tester.pump(const Duration(seconds: 1));
  }

  group('用例组 1：倒计时走表', () {
    testWidgets('40 分钟倒计时按累计秒数递减', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 40);

      expect(timer.phase, TimerPhase.focusing);
      expect(timer.plannedDurationMin, 40);
      expect(timer.remainingSec, 2400);
      expect(timer.totalElapsedSec, 0);
      expect(timer.segmentElapsedSec, 0);

      await tick(tester, 12);
      expect(timer.totalElapsedSec, 12);
      expect(timer.segmentElapsedSec, 12);
      expect(timer.elapsedSec, 12);
      expect(timer.remainingSec, 2388);
      expect(timer.isFocusing, isTrue);

      disposeTimer(timer);
    });
  });

  group('用例组 2：正计时走表', () {
    testWidgets('正计时从 0 累加且永不自动结束', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 0, mode: TimerMode.countUp);

      expect(timer.mode, TimerMode.countUp);
      expect(timer.isCountUp, isTrue);
      expect(timer.remainingSec, 0);

      await tick(tester, 7);
      expect(timer.totalElapsedSec, 7);
      expect(timer.segmentElapsedSec, 7);
      expect(timer.remainingSec, 0);

      await tick(tester, 3600);
      expect(timer.totalElapsedSec, 3607);
      expect(timer.isFocusing, isTrue);
      expect(timer.pendingSettlement, isNull);

      disposeTimer(timer);
    });
  });

  group('用例组 3：暂停等待期间不增加有效时长', () {
    testWidgets('pauseForSwitch 冻结总时长与段落时长', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 40);

      await tick(tester, 10);
      expect(timer.totalElapsedSec, 10);
      expect(timer.segmentElapsedSec, 10);
      expect(timer.remainingSec, 2390);

      timer.pauseForSwitch();
      expect(timer.phase, TimerPhase.paused);
      expect(timer.isPaused, isTrue);

      // 暂停期间推进 100 秒并仍 pump，ticker 已取消，不得累计。
      await tick(tester, 100);
      expect(timer.totalElapsedSec, 10);
      expect(timer.segmentElapsedSec, 10);
      expect(timer.remainingSec, 2390);

      timer.resumeAfterSwitch(null);
      expect(timer.phase, TimerPhase.focusing);
      expect(timer.segmentElapsedSec, 0);
      expect(timer.currentSopId, isNull);

      await tick(tester, 5);
      expect(timer.totalElapsedSec, 15);
      expect(timer.segmentElapsedSec, 5);
      expect(timer.remainingSec, 2385);

      disposeTimer(timer);
    });
  });

  group('用例组 4：热切换重置段落计时', () {
    testWidgets('resumeAfterSwitch 切换当前 SOP 并清零段落', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 40, sopId: 'sop-a', sopTitle: 'A 任务');

      await tick(tester, 10);
      expect(timer.segmentElapsedSec, 10);

      timer.pauseForSwitch();
      final sopB = _sop('sop-b', 'B 任务');
      timer.resumeAfterSwitch(sopB);

      expect(timer.currentSopId, 'sop-b');
      expect(timer.currentSopTitle, 'B 任务');
      expect(timer.totalElapsedSec, 10);
      expect(timer.segmentElapsedSec, 0);

      await tick(tester, 5);
      expect(timer.totalElapsedSec, 15);
      expect(timer.segmentElapsedSec, 5);

      // 切到自由专注：SOP 字段全部清空。
      timer.pauseForSwitch();
      timer.resumeAfterSwitch(null);
      expect(timer.currentSopId, isNull);
      expect(timer.currentSopTitle, isNull);
      expect(timer.totalElapsedSec, 15);
      expect(timer.segmentElapsedSec, 0);

      disposeTimer(timer);
    });
  });

  group('用例组 5：丢弃当前段落', () {
    testWidgets('discardCurrentSegment 只扣减未完成段落', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 40);

      await tick(tester, 10);
      timer.pauseForSwitch();
      timer.resumeAfterSwitch(_sop('sop-b', 'B 任务'));

      await tick(tester, 8);
      expect(timer.totalElapsedSec, 18);
      expect(timer.segmentElapsedSec, 8);

      timer.discardCurrentSegment();
      expect(timer.totalElapsedSec, 10);
      expect(timer.segmentElapsedSec, 0);
      expect(timer.elapsedSec, 10);
      expect(timer.remainingSec, 2390);

      await tick(tester, 2);
      expect(timer.totalElapsedSec, 12);
      expect(timer.segmentElapsedSec, 2);
      expect(timer.remainingSec, 2388);

      disposeTimer(timer);
    });
  });

  group('用例组 6：会话 id 与已结算段落跟踪', () {
    testWidgets('activeSessionId 预生成，markSegmentSettled 去重累计', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 40);

      expect(timer.activeSessionId, isNotNull);
      expect(timer.activeSessionId!.isNotEmpty, isTrue);

      await tick(tester, 10);
      timer.markSegmentSettled('exe-1');
      expect(timer.settledRecordIds, ['exe-1']);
      expect(timer.settledSegmentsSec, 10);

      // 重复记录 id 不得重复累计。
      timer.markSegmentSettled('exe-1');
      expect(timer.settledRecordIds, ['exe-1']);
      expect(timer.settledSegmentsSec, 10);

      // 空 id 直接忽略。
      timer.markSegmentSettled('');
      expect(timer.settledRecordIds, ['exe-1']);

      timer.markSegmentSettled('exe-2');
      expect(timer.settledRecordIds, ['exe-1', 'exe-2']);
      expect(timer.settledSegmentsSec, 20);

      disposeTimer(timer);
    });
  });

  group('用例组 7：自然归零进入待结算', () {
    testWidgets('倒计时归零冻结计时并触发 onNaturalFocusComplete', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();

      FocusCompletion? captured;
      var autoSettleCalled = false;
      timer.onNaturalFocusComplete = (c) => captured = c;
      timer.autoSettle = (c) async {
        autoSettleCalled = true;
        return 'sess-natural';
      };

      timer.start(_cat, 1);
      expect(timer.totalElapsedSec, 0);

      await tick(tester, 61);
      expect(timer.phase, TimerPhase.idle);
      expect(timer.remainingSec, 0);
      expect(timer.totalElapsedSec, 60);
      expect(timer.pendingSettlement, isNotNull);
      expect(captured, isNotNull);
      expect(captured!.plannedDurationMin, 1);
      expect(captured!.actualDurationSec, 60);
      expect(captured!.categoryName, '测试分类');
      expect(autoSettleCalled, isTrue);
      expect(await timer.autoSettleFuture, 'sess-natural');

      timer.resetFocus();
      expect(timer.pendingSettlement, isNull);
      expect(timer.activeSessionId, isNull);
      expect(timer.mode, TimerMode.countdown);
      expect(timer.phase, TimerPhase.idle);

      disposeTimer(timer);
    });

    testWidgets('回调后绑定也能补触发已缓存的自然到点事件', (tester) async {
      final timer = newTimer(tester);
      await tester.pump();
      timer.start(_cat, 1);

      await tick(tester, 61);
      expect(timer.pendingSettlement, isNotNull);

      FocusCompletion? captured;
      timer.onNaturalFocusComplete = (c) => captured = c;
      expect(captured, isNotNull);
      expect(captured!.actualDurationSec, 60);

      disposeTimer(timer);
    });
  });
}
