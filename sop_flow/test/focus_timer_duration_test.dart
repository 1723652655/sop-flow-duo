// 模块用途: 回归测试——待机页手选时长不被 SOP 分类默认时长覆盖。
// 输入: 内存 sqflite 数据库 + 种子 SOP/分类、SharedPreferences mock。
// 输出: TimerController.start 后的 plannedDurationMin / category 元数据断言。
// 状态文件: inMemoryDatabasePath（不触碰真实 sop_flow.db）。
// 调用方: flutter test。
// 已知坑: TimerController 启动后有 periodic ticker，用例结尾必须显式 dispose（不能只靠 addTearDown，testWidgets 在用例体结束时就校验 pending Timer）；启动后不要用 pumpAndSettle（每秒 notifyListeners 导致永不 settle），用定长 pump；testWidgets 处于 fake-async zone，sqflite ffi 的真实异步会死锁，Store 初始化与运行态恢复必须经 tester.runAsync。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/providers/sop_store.dart';
import 'package:sop_flow/providers/timer_controller.dart';
import 'package:sop_flow/screens/focus_timer/focus_timer_screen.dart';

void main() {
  // 幂等 dispose：用例体结尾主动调用一次；addTearDown 兜底时直接跳过，
  // 避免与显式 dispose 重复触发断言。
  final disposedTimers = <TimerController>{};
  void disposeTimer(TimerController timer) {
    if (disposedTimers.add(timer)) timer.dispose();
  }

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    disposedTimers.clear();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
    await DatabaseHelper.instance.close();
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
  });

  // testWidgets 默认运行在 fake-async zone，sqflite ffi 的真实异步会死锁；
  // 用 runAsync 切回真实事件循环后再初始化数据库。
  Future<void> initStore(WidgetTester tester, SopStore store) async {
    await tester.runAsync(store.init);
  }

  Future<TimerController> newTimer(WidgetTester tester) async {
    final timer = TimerController();
    addTearDown(() => disposeTimer(timer));
    // 让构造时的 SharedPreferences 运行态恢复在真实异步中完成。
    await tester.runAsync(() => timer.restoreFuture);
    return timer;
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    SopStore store,
    TimerController timer,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SopStore>.value(value: store),
          // 手动创建的 controller 由测试用例显式 dispose，Provider.value 不接管生命周期。
          ChangeNotifierProvider<TimerController>.value(value: timer),
        ],
        child: const MaterialApp(home: FocusTimerScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> setDurationTo25(WidgetTester tester) async {
    // 默认 40 分钟，点 3 次「-5」到 25。
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
    }
    expect(find.text('25 分钟'), findsOneWidget);
  }

  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.text('开始专注'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // 先卸载页面（解除 Provider 监听），再显式 dispose 计时器，杜绝 ticker 泄漏。
  Future<void> finishFocus(WidgetTester tester, TimerController timer) async {
    await tester.pumpWidget(const SizedBox());
    disposeTimer(timer);
    await tester.pump();
  }

  testWidgets('选择分类默认 40 分钟的 SOP 时仍使用手选的 25 分钟', (tester) async {
    final store = SopStore();
    addTearDown(store.dispose);
    await initStore(tester, store);
    final timer = await newTimer(tester);
    await pumpScreen(tester, store, timer);

    await setDurationTo25(tester);

    final sop = store.sops.firstWhere((s) => s.category == '运营');
    expect(
      store.categoryModels.firstWhere((c) => c.name == '运营').defaultDurationMin,
      40,
    );

    await openPicker(tester);
    await tester.ensureVisible(find.text(sop.title));
    await tester.tap(find.text(sop.title));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(timer.phase, TimerPhase.focusing);
    expect(timer.plannedDurationMin, 25);
    expect(timer.remainingSec, 25 * 60);
    expect(timer.currentSopId, sop.id);
    // 分类元数据仍保留分类原始默认时长，不被用户选择改写。
    expect(timer.currentCategory?.name, '运营');
    expect(timer.currentCategory?.defaultDurationMin, 40);

    await finishFocus(tester, timer);
  });

  testWidgets('自由专注使用手选的 25 分钟', (tester) async {
    final store = SopStore();
    addTearDown(store.dispose);
    await initStore(tester, store);
    final timer = await newTimer(tester);
    await pumpScreen(tester, store, timer);

    await setDurationTo25(tester);
    await openPicker(tester);
    await tester.tap(find.text('不绑定 SOP（自由专注）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(timer.plannedDurationMin, 25);
    expect(timer.currentSopId, isNull);

    await finishFocus(tester, timer);
  });

  testWidgets('正计时模式 durationMin 为 0', (tester) async {
    final store = SopStore();
    addTearDown(store.dispose);
    await initStore(tester, store);
    final timer = await newTimer(tester);
    await pumpScreen(tester, store, timer);

    await tester.tap(find.text('正计时'));
    await tester.pump();

    final sop = store.sops.firstWhere((s) => s.category == '运营');
    await openPicker(tester);
    await tester.ensureVisible(find.text(sop.title));
    await tester.tap(find.text(sop.title));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(timer.mode, TimerMode.countUp);
    expect(timer.plannedDurationMin, 0);

    await finishFocus(tester, timer);
  });
}
