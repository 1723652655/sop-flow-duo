import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/models/session.dart';
import 'package:sop_flow/providers/pomodoro_store.dart';
import 'package:sop_flow/providers/sop_store.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
  });

  /// 两个 Store 同时 init，模拟 App 启动时的并发加载。
  Future<(SopStore, PomodoroStore)> newStores() async {
    DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
    await DatabaseHelper.instance.close();

    final sop = SopStore();
    final pomo = PomodoroStore();
    addTearDown(sop.dispose);
    addTearDown(pomo.dispose);
    await Future.wait([sop.init(), pomo.init()]);
    return (sop, pomo);
  }

  group('共享分类表跨 Store 同步', () {
    test('SOP 新增分类后番茄侧缓存自动可见', () async {
      final (sop, pomo) = await newStores();
      expect(pomo.categories.map((c) => c.name), isNot(contains('跨端同步')));

      await sop.addCategory('跨端同步');

      // 未手动 reload / 未重进页面，番茄侧缓存应已刷新。
      expect(pomo.categories.map((c) => c.name), contains('跨端同步'));
      expect(sop.categories, contains('跨端同步'));
    });

    test('番茄删除分类后 SOP 缓存刷新且引用归入未分类', () async {
      final (sop, pomo) = await newStores();

      // 先造一个「临时分类」及其 SOP 引用。
      await sop.createSop(
        title: '临时 SOP',
        category: '临时分类',
        isPeriodic: false,
        isDueToday: false,
        content: '1. 测试步骤',
      );
      expect(pomo.categories.map((c) => c.name), contains('临时分类'));

      // 再造一条引用同名分类的番茄 session。
      final start = DateTime(2026, 11, 18, 9, 0);
      await DatabaseHelper.instance.insertSession(Session(
        id: 'sess-cat-sync',
        dateStr: '2026-11-18',
        startTime: start,
        endTime: start.add(const Duration(minutes: 25)),
        plannedDurationMin: 25,
        actualDurationSec: 1500,
        status: SessionStatus.completed,
        categoryName: '临时分类',
        categoryColor: '#123456',
        interruptionCount: 0,
        energyScore: 4,
        tags: const [],
        note: '',
      ));

      final target = pomo.categories.firstWhere((c) => c.name == '临时分类');
      await pomo.deleteCategory(target.id);

      // SOP 侧未手动 reload，分类与 SOP 引用缓存应已自动刷新。
      expect(sop.categories, isNot(contains('临时分类')));
      expect(
        sop.categories,
        contains(DatabaseHelper.uncategorizedCategoryName),
      );
      expect(
        sop.sops.where((s) => s.title == '临时 SOP').single.category,
        DatabaseHelper.uncategorizedCategoryName,
      );

      // 番茄 session 的引用字段同样被事务改写。
      final session = (await DatabaseHelper.instance.getAllSessions())
          .firstWhere((s) => s.id == 'sess-cat-sync');
      expect(
        session.categoryName,
        DatabaseHelper.uncategorizedCategoryName,
      );
      expect(
        session.categoryColor,
        DatabaseHelper.uncategorizedCategoryColor,
      );

      // 幂等：再次删除同一 id 不抛错，也不影响兜底分类。
      await pomo.deleteCategory(target.id);
      expect(
        sop.categoryModels
            .where((c) => c.id == DatabaseHelper.uncategorizedCategoryId)
            .length,
        1,
      );
    });

    test('SOP 改名 / 改色后番茄侧自动可见，反向改色同样同步', () async {
      final (sop, pomo) = await newStores();
      final cat = sop.categoryModels.firstWhere((c) => c.name == '运营');

      await sop.renameCategory(cat.id, '运营改名');
      expect(pomo.categories.any((c) => c.name == '运营改名'), isTrue);
      expect(pomo.categories.any((c) => c.name == '运营'), isFalse);

      await sop.updateCategoryColor(cat.id, '#ABCDEF');
      expect(
        pomo.categories.firstWhere((c) => c.id == cat.id).colorHex,
        '#ABCDEF',
      );

      // 反向：番茄侧改色，SOP 侧缓存同步。
      final pomoCat = pomo.categories.firstWhere((c) => c.id == cat.id);
      await pomo.updateCategory(pomoCat.copyWith(colorHex: '#111111'));
      expect(
        sop.categoryModels.firstWhere((c) => c.id == cat.id).colorHex,
        '#111111',
      );
    });

    test('未分类自身在两侧都不可删除', () async {
      final (sop, pomo) = await newStores();
      const id = DatabaseHelper.uncategorizedCategoryId;

      await sop.deleteCategory(id);
      await pomo.deleteCategory(id);

      expect(sop.categoryModels.any((c) => c.id == id), isTrue);
      expect(pomo.categories.any((c) => c.id == id), isTrue);
      expect(
        sop.categoryModels
            .where((c) => c.name == DatabaseHelper.uncategorizedCategoryName)
            .length,
        1,
      );
    });
  });
}
