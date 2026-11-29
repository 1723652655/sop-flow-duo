import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/models/category.dart';
import 'package:sop_flow/models/execution_record.dart';
import 'package:sop_flow/models/issue.dart';
import 'package:sop_flow/models/review_note.dart';
import 'package:sop_flow/models/session.dart';
import 'package:sop_flow/providers/pomodoro_store.dart';
import 'package:sop_flow/providers/sop_store.dart';
import 'package:sop_flow/providers/timer_controller.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
  });

  group('未分类兜底分类', () {
    test('打开数据库自动补齐且重复打开保持幂等', () async {
      final dir = await Directory.systemTemp.createTemp('sop_flow_uncat');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      final path = p.join(dir.path, 'uncat.db');

      DatabaseHelper.instance.pathOverride = path;
      await DatabaseHelper.instance.close();

      var cats = await DatabaseHelper.instance.getCategories();
      expect(
        cats
            .where((c) => c.name == DatabaseHelper.uncategorizedCategoryName)
            .length,
        1,
      );
      expect(
        cats.any((c) => c.id == DatabaseHelper.uncategorizedCategoryId),
        isTrue,
      );

      // 再次打开同一文件，不应产生第二条「未分类」。
      await DatabaseHelper.instance.close();
      cats = await DatabaseHelper.instance.getCategories();
      expect(
        cats
            .where((c) => c.name == DatabaseHelper.uncategorizedCategoryName)
            .length,
        1,
      );
    });

    test('deleteCategory 归入未分类且筛选胶囊可见', () async {
      DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
      await DatabaseHelper.instance.close();

      final store = SopStore();
      addTearDown(store.dispose);
      await store.init();
      expect(
        store.categories,
        contains(DatabaseHelper.uncategorizedCategoryName),
      );

      final operation =
          store.categoryModels.firstWhere((c) => c.name == '运营');
      await store.deleteCategory(operation.id);

      expect(
        store.categories,
        contains(DatabaseHelper.uncategorizedCategoryName),
      );
      expect(
        store.categoryModels
            .where((c) => c.name == DatabaseHelper.uncategorizedCategoryName)
            .length,
        1,
      );
      expect(
        store.sops.where(
            (s) => s.category == DatabaseHelper.uncategorizedCategoryName),
        isNotEmpty,
      );
    });
  });

  group('执行打卡事务', () {
    test('中途失败整体回滚，不留下半截执行记录', () async {
      DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
      await DatabaseHelper.instance.close();
      await DatabaseHelper.instance.database;

      final existingIssue = (await DatabaseHelper.instance.getIssues()).first;
      final record = ExecutionRecord(
        id: 'exe-tx-rollback',
        sopId: 'sop-srv-patrol',
        versionNumber: 'v2.1',
        score: 3.0,
        executedAt: DateTime(2026, 11, 18, 10, 0),
      );
      // 复用已存在的问题 id，让第二条 insert 失败，触发事务回滚。
      final duplicateIssue = Issue(
        id: existingIssue.id,
        sopId: 'sop-srv-patrol',
        executionId: record.id,
        description: '重复 id，应触发回滚',
        createdAt: DateTime(2026, 11, 18, 10, 0),
      );

      await expectLater(
        DatabaseHelper.instance.recordExecutionWithArtifacts(
          record: record,
          issue: duplicateIssue,
        ),
        throwsA(isA<DatabaseException>()),
      );

      final records = await DatabaseHelper.instance.getRecords();
      expect(records.any((r) => r.id == record.id), isFalse);
    });

    test('成功时在同一事务写入执行记录/问题/复盘', () async {
      DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
      await DatabaseHelper.instance.close();
      await DatabaseHelper.instance.database;

      final now = DateTime(2026, 11, 18, 11, 0);
      final record = ExecutionRecord(
        id: 'exe-tx-ok',
        sopId: 'sop-srv-patrol',
        versionNumber: 'v2.1',
        score: 4.0,
        executedAt: now,
        qualityLabel: '优秀',
        energyScore: 5,
        comfortScore: 3,
        tagsSnapshot: const [
          TagSnapshot(name: '心流', polarity: 'pos'),
          TagSnapshot(name: '肩颈紧', polarity: 'neg'),
        ],
      );
      await DatabaseHelper.instance.recordExecutionWithArtifacts(
        record: record,
        issue: Issue(
          id: 'iss-tx-ok',
          sopId: 'sop-srv-patrol',
          executionId: record.id,
          description: '事务内问题',
          createdAt: now,
        ),
        note: ReviewNote(
          id: 'note-tx-ok',
          sopId: 'sop-srv-patrol',
          executionId: record.id,
          content: '事务内复盘',
          createdAt: now,
        ),
      );

      final saved = (await DatabaseHelper.instance.getRecords())
          .firstWhere((r) => r.id == record.id);
      expect(saved.qualityLabel, '优秀');
      expect(saved.energyScore, 5);
      expect(saved.comfortScore, 3);
      expect(saved.tagsSnapshot.map((t) => t.name),
          containsAll(['心流', '肩颈紧']));
      expect(saved.tagsSnapshot.first.polarity, 'pos');
      expect(
        (await DatabaseHelper.instance.getIssues())
            .any((i) => i.id == 'iss-tx-ok'),
        isTrue,
      );
      expect(
        (await DatabaseHelper.instance.getNotes())
            .any((n) => n.id == 'note-tx-ok'),
        isTrue,
      );
    });
  });

  group('并发初始化', () {
    test('并发访问 database 返回同一个连接实例', () async {
      DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
      await DatabaseHelper.instance.close();

      final dbs = await Future.wait(
        List.generate(6, (_) => DatabaseHelper.instance.database),
      );
      expect(dbs.every((db) => identical(db, dbs.first)), isTrue);
    });

    test('SopStore / PomodoroStore 并发 init 共享同一连接', () async {
      DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
      await DatabaseHelper.instance.close();

      final sop = SopStore();
      final pomo = PomodoroStore();
      addTearDown(sop.dispose);
      addTearDown(pomo.dispose);
      await Future.wait([sop.init(), pomo.init()]);

      final a = await DatabaseHelper.instance.database;
      final b = await DatabaseHelper.instance.database;
      expect(identical(a, b), isTrue);
      expect(sop.initialized, isTrue);
      expect(pomo.initialized, isTrue);
    });
  });

  group('TimerController 自动落库', () {
    testWidgets('自然到点触发 autoSettle，无需页面回调', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final timer = TimerController();
      addTearDown(timer.dispose);

      FocusCompletion? captured;
      timer.autoSettle = (completion) async {
        captured = completion;
        return 'sess-auto';
      };

      timer.start(
        const Category(
          id: 'cat-test',
          name: '运营',
          colorHex: '#3B82F6',
          defaultDurationMin: 1,
        ),
        0,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      expect(captured, isNotNull);
      expect(captured!.categoryName, '运营');
      expect(timer.phase, TimerPhase.idle);
    });
  });
}
