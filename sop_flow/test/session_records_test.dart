// 模块用途: 覆盖「一个 Session 挂载 0..N 条 ExecutionRecord」的数据层与 Store 联动。
// 输入: DatabaseHelper 内存库、SopStore / PomodoroStore 的写操作。
// 输出: 1:N 顺序查询、整卡均分聚合、纯自由专注、二次编辑双向联动四组用例的断言结果。
// 状态文件: 测试使用 inMemoryDatabasePath，不触碰真实 sop_flow.db。
// 调用方: flutter test。
// 已知坑: 每个用例都必须 dispose Store，否则 SessionSync / CategorySync 监听残留会跨用例污染。

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/models/execution_record.dart';
import 'package:sop_flow/models/session.dart';
import 'package:sop_flow/providers/pomodoro_store.dart';
import 'package:sop_flow/providers/sop_store.dart';
import 'package:sop_flow/utils/format_utils.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
    await DatabaseHelper.instance.close();
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
  });

  group('用例组 1：单 Session 多条记录写入与顺序查询', () {
    test('乱序写入 3 条记录后按 executedAt 升序返回', () async {
      final store = SopStore();
      addTearDown(store.dispose);
      await store.init();

      final t1 = DateTime(2026, 11, 18, 9, 0);
      final t2 = DateTime(2026, 11, 18, 10, 0);
      final t3 = DateTime(2026, 11, 18, 11, 0);

      // 故意乱序插入：t2 -> t1 -> t3。
      await store.recordExecution(
        sopId: 'sop-srv-patrol',
        score: 3.0,
        sessionId: 'sess-1',
        executedAt: t2,
        energyScore: 2,
      );
      await store.recordExecution(
        sopId: 'sop-srv-patrol',
        score: 2.0,
        sessionId: 'sess-1',
        executedAt: t1,
        energyScore: 3,
      );
      await store.recordExecution(
        sopId: 'sop-srv-patrol',
        score: 4.0,
        sessionId: 'sess-1',
        executedAt: t3,
        energyScore: 4,
      );

      final memory = store.recordsBySessionId('sess-1');
      expect(memory.length, 3);
      expect(memory.map((r) => r.executedAt).toList(), [t1, t2, t3]);
      expect(memory.every((r) => r.sessionId == 'sess-1'), isTrue);

      final dbRecords =
          await DatabaseHelper.instance.getRecordsBySessionId('sess-1');
      expect(dbRecords.map((r) => r.id).toList(),
          memory.map((r) => r.id).toList());

      final fetched = await store.fetchRecordsBySessionId('sess-1');
      expect(fetched.length, 3);
      expect(fetched.map((r) => r.id).toList(),
          memory.map((r) => r.id).toList());
      expect(fetched.map((r) => r.executedAt).toList(), [t1, t2, t3]);
    });
  });

  group('用例组 2：整卡平均分自动聚合', () {
    test('finalizeSessionWithRecords 用记录均值覆盖手动值', () async {
      final pomo = PomodoroStore();
      addTearDown(pomo.dispose);
      await pomo.init();

      final now = DateTime.now();
      final startTime = now.subtract(const Duration(minutes: 40));
      final r1 = ExecutionRecord(
        id: 'exe-agg-1-1',
        sopId: 'sop-a',
        versionNumber: 'v1.0',
        score: 3.0,
        executedAt: now.subtract(const Duration(minutes: 20)),
        energyScore: 2,
        comfortScore: 2,
      );
      final r2 = ExecutionRecord(
        id: 'exe-agg-1-2',
        sopId: 'sop-a',
        versionNumber: 'v1.0',
        score: 4.0,
        executedAt: now,
        energyScore: 4,
        comfortScore: 4,
      );

      final Session session = await pomo.finalizeSessionWithRecords(
        sessionId: 'sess-agg-1',
        startTime: startTime,
        endTime: now,
        actualDurationSec: 2400,
        records: [r1, r2],
        // 故意传 5/5，验证不会采用手动值。
        energyScore: 5,
        comfortScore: 5,
      );

      expect(session.energyScore, 3);
      expect(session.comfortScore, 3);
      expect(session.dateStr, dateToStr(startTime));
      expect(session.categoryName, DatabaseHelper.uncategorizedCategoryName);
      expect(session.tags, isEmpty);

      final persisted =
          await DatabaseHelper.instance.getSessionById('sess-agg-1');
      expect(persisted, isNotNull);
      expect(persisted!.energyScore, 3);
      expect(persisted.comfortScore, 3);
    });

    test('records 传空但数据库已有记录时回查聚合', () async {
      final sop = SopStore();
      final pomo = PomodoroStore();
      addTearDown(sop.dispose);
      addTearDown(pomo.dispose);
      await sop.init();
      await pomo.init();

      final now = DateTime.now();
      await sop.recordExecution(
        sopId: 'sop-srv-patrol',
        score: 3.0,
        sessionId: 'sess-agg-2',
        executedAt: now.subtract(const Duration(minutes: 20)),
        energyScore: 4,
        comfortScore: 2,
      );
      await sop.recordExecution(
        sopId: 'sop-srv-patrol',
        score: 3.0,
        sessionId: 'sess-agg-2',
        executedAt: now,
        energyScore: 2,
        comfortScore: 4,
      );

      final session = await pomo.finalizeSessionWithRecords(
        sessionId: 'sess-agg-2',
        startTime: now.subtract(const Duration(minutes: 40)),
        endTime: now,
        actualDurationSec: 2400,
        records: const [],
      );

      expect(session.energyScore, 3);
      expect(session.comfortScore, 3);
      final persisted =
          await DatabaseHelper.instance.getSessionById('sess-agg-2');
      expect(persisted!.energyScore, 3);
      expect(persisted.comfortScore, 3);
    });
  });

  group('用例组 3：纯自由专注（0 条记录）', () {
    test('无记录时采用手动精力/舒适度并落库', () async {
      final pomo = PomodoroStore();
      addTearDown(pomo.dispose);
      await pomo.init();

      final now = DateTime.now();
      final session = await pomo.finalizeSessionWithRecords(
        sessionId: 'sess-free',
        startTime: now.subtract(const Duration(minutes: 25)),
        endTime: now,
        actualDurationSec: 1500,
        records: const [],
        energyScore: 5,
        comfortScore: 2,
        note: '自由专注',
      );

      expect(session.energyScore, 5);
      expect(session.comfortScore, 2);
      expect(session.note, '自由专注');
      expect(session.categoryName, DatabaseHelper.uncategorizedCategoryName);

      final persisted =
          await DatabaseHelper.instance.getSessionById('sess-free');
      expect(persisted!.energyScore, 5);
      expect(persisted.comfortScore, 2);
      expect(persisted.note, '自由专注');
      expect(
        persisted.categoryName,
        DatabaseHelper.uncategorizedCategoryName,
      );
    });

    test('无记录且 energyScore 为空时抛 ArgumentError', () async {
      final pomo = PomodoroStore();
      addTearDown(pomo.dispose);
      await pomo.init();

      final now = DateTime.now();
      await expectLater(
        pomo.finalizeSessionWithRecords(
          sessionId: 'sess-free-null',
          startTime: now.subtract(const Duration(minutes: 25)),
          endTime: now,
          actualDurationSec: 1500,
          records: const [],
          energyScore: null,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('用例组 4：二次编辑双向联动', () {
    test('updateRecord 联动重算 SOP 均分与 Session 聚合', () async {
      final sopStore = SopStore();
      final pomo = PomodoroStore();
      addTearDown(sopStore.dispose);
      addTearDown(pomo.dispose);
      await Future.wait([sopStore.init(), pomo.init()]);

      final sop = await sopStore.createSop(
        title: '联动 SOP',
        category: '研发',
        isPeriodic: false,
        isDueToday: false,
        content: '1. 步骤',
      );

      final now = DateTime.now();
      final r1 = await sopStore.recordExecution(
        sopId: sop.id,
        score: 2.0,
        sessionId: 'sess-edit',
        executedAt: now.subtract(const Duration(minutes: 10)),
        energyScore: 2,
        comfortScore: 2,
      );
      final r2 = await sopStore.recordExecution(
        sopId: sop.id,
        score: 4.0,
        sessionId: 'sess-edit',
        executedAt: now,
        energyScore: 2,
        comfortScore: 2,
      );

      expect(sopStore.sopById(sop.id)!.avgScore, closeTo(3.0, 1e-9));

      await pomo.finalizeSessionWithRecords(
        sessionId: 'sess-edit',
        startTime: now.subtract(const Duration(minutes: 30)),
        endTime: now,
        actualDurationSec: 1800,
        records: [r1, r2],
      );

      final before = pomo.allSessionsCache.firstWhere(
        (s) => s.id == 'sess-edit',
      );
      expect(before.energyScore, 2);
      expect(before.comfortScore, 2);

      await sopStore.updateRecord(
        r1.copyWith(score: 5.0, energyScore: 4, comfortScore: 4),
      );

      expect(sopStore.sopById(sop.id)!.avgScore, closeTo(4.5, 1e-9));

      final persisted =
          await DatabaseHelper.instance.getSessionById('sess-edit');
      expect(persisted!.energyScore, 3);
      expect(persisted.comfortScore, 3);

      final cached = pomo.allSessionsCache.firstWhere(
        (s) => s.id == 'sess-edit',
      );
      expect(cached.energyScore, 3);
      expect(cached.comfortScore, 3);

      final updated = sopStore
          .recordsBySessionId('sess-edit')
          .firstWhere((r) => r.id == r1.id);
      expect(updated.energyScore, 4);
    });
  });
}
