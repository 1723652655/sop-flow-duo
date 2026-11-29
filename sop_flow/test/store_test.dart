import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/models/issue.dart';
import 'package:sop_flow/models/sop.dart';
import 'package:sop_flow/models/sop_version.dart';
import 'package:sop_flow/providers/sop_store.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
  });

  Future<SopStore> newStore() async {
    DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
    final store = SopStore();
    // 订阅共享分类广播的 Store 必须释放，避免跨测试残留监听。
    addTearDown(store.dispose);
    await store.init();
    return store;
  }

  test('注入丰富的 Mock 数据并权威重算聚合字段', () async {
    final store = await newStore();

    expect(store.sops.length, 6);
    expect(
      store.categories.toSet(),
      containsAll(['运营', '研发', '硬件测试', '日常']),
    );

    // 今日待办：定期且 isDueToday
    expect(store.todaySops.length, 3);
    expect(store.globalOpenIssuesCount, 10);

    final srv = store.sopById('sop-srv-patrol')!;
    expect(srv.openIssuesCount, 2);
    expect(srv.avgScore, closeTo(4.3125, 1e-4));
    expect(store.recordsOf('sop-srv-patrol').length, 8);

    final hw = store.sopById('sop-hw-burnin')!;
    expect(hw.openIssuesCount, 3);
    expect(hw.avgScore, closeTo(32.5 / 9, 1e-4));

    // 每个 SOP 均带历史版本快照
    expect(store.versionsOf('sop-srv-patrol').length, greaterThanOrEqualTo(3));
  });

  test('recordExecution 联动创建问题与复盘', () async {
    final store = await newStore();
    final before = store.sopById('sop-srv-patrol')!;

    await store.recordExecution(
      sopId: 'sop-srv-patrol',
      score: 2.0,
      problemDesc: '测试：巡检脚本超时',
      reviewContent: '测试：流程整体顺畅',
    );

    final after = store.sopById('sop-srv-patrol')!;
    expect(after.openIssuesCount, before.openIssuesCount + 1);
    expect(
      store.openIssuesOf('sop-srv-patrol')
          .any((i) => i.description == '测试：巡检脚本超时'),
      isTrue,
    );
    expect(
      store.notesOf('sop-srv-patrol')
          .any((n) => n.content == '测试：流程整体顺畅'),
      isTrue,
    );
    expect(store.recordsOf('sop-srv-patrol').length, 9);
  });

  test('resolveIssue 联动升级版本并扣减待闭环计数', () async {
    final store = await newStore();
    final srv = store.sopById('sop-srv-patrol')!;
    final issue = store.openIssuesOf('sop-srv-patrol').first;
    final beforeCount = srv.openIssuesCount;
    final beforeVersion = srv.currentVersion;

    await store.resolveIssue(
      issueId: issue.id,
      resolution: '已完成磁盘扩容',
      upgradeVersion: true,
      newContent: '${srv.content}\n6. 新增容量巡检步骤',
    );

    final after = store.sopById('sop-srv-patrol')!;
    expect(after.currentVersion, bumpVersion(beforeVersion));
    expect(after.openIssuesCount, beforeCount - 1);
    expect(
      store.versionsOf('sop-srv-patrol').first.versionNumber,
      after.currentVersion,
    );
    final resolved = store.issuesOf('sop-srv-patrol')
        .firstWhere((i) => i.id == issue.id);
    expect(resolved.isOpen, false);
    expect(resolved.resolvedByVersion, after.currentVersion);
  });

  test('resolveIssue 不升级版本时仅闭环问题', () async {
    final store = await newStore();
    final srv = store.sopById('sop-srv-patrol')!;
    final issue = store.openIssuesOf('sop-srv-patrol').first;
    final beforeVersion = srv.currentVersion;

    await store.resolveIssue(
      issueId: issue.id,
      resolution: '已知晓，无需改版',
      upgradeVersion: false,
    );

    final after = store.sopById('sop-srv-patrol')!;
    expect(after.currentVersion, beforeVersion);
    expect(
      store.issuesOf('sop-srv-patrol')
          .firstWhere((i) => i.id == issue.id)
          .isOpen,
      false,
    );
  });

  test('ignoreIssue 权威重算计数并移出待闭环列表', () async {
    final store = await newStore();
    final before = store.openIssuesOf('sop-srv-patrol');
    expect(before.length, 2);
    final target = before.first;

    await store.ignoreIssue(issueId: target.id);

    final sop = store.sopById('sop-srv-patrol')!;
    expect(sop.openIssuesCount, 1);
    expect(store.openIssuesOf('sop-srv-patrol').length, 1);
    expect(store.globalOpenIssuesCount, 9);
    expect(store.allOpenIssues.any((i) => i.id == target.id), isFalse);

    final ignored = store
        .issuesOf('sop-srv-patrol')
        .firstWhere((i) => i.id == target.id);
    expect(ignored.status, IssueStatus.ignored);
    expect(ignored.isOpen, isFalse);
  });

  test('createSop 生成 v1.0 初始版本', () async {
    final store = await newStore();
    final sop = await store.createSop(
      title: '测试 SOP',
      category: '研发',
      isPeriodic: true,
      periodicRule: '每日 08:00',
      isDueToday: true,
      content: '1. 第一步\n2. 第二步',
    );
    expect(sop.currentVersion, 'v1.0');
    expect(store.sopById(sop.id)!.openIssuesCount, 0);
    expect(store.versionsOf(sop.id).single.versionNumber, 'v1.0');
    expect(store.sops.length, 7);
  });

  test('每日执行 SOP 今日未执行时出现在今日待执行集合', () async {
    final store = await newStore();
    final sop = await store.createSop(
      title: '每日巡检',
      category: '运营',
      isPeriodic: false,
      isDaily: true,
      isDueToday: false,
      content: '1. 巡检',
    );

    expect(store.sopById(sop.id)!.isDaily, true);
    expect(store.isExecutedToday(sop.id), false);
    expect(store.todaySops.any((s) => s.id == sop.id), isTrue);
    expect(store.dueTodayCount, store.todaySops.length);
  });

  test('每日执行 SOP 今日打卡后从待执行集合隐藏', () async {
    final store = await newStore();
    final sop = await store.createSop(
      title: '每日巡检',
      category: '运营',
      isPeriodic: false,
      isDaily: true,
      isDueToday: false,
      content: '1. 巡检',
    );
    final beforeCount = store.dueTodayCount;
    expect(store.todaySops.any((s) => s.id == sop.id), isTrue);

    await store.recordExecution(sopId: sop.id, score: 4.0);

    expect(store.isExecutedToday(sop.id), isTrue);
    expect(store.todaySops.any((s) => s.id == sop.id), isFalse);
    // 概览与列表同源：隐藏后计数同步减少。
    expect(store.dueTodayCount, beforeCount - 1);
    expect(store.dueTodayCount, store.todaySops.length);
  });

  test('每日执行 SOP 昨日打卡、今日未打卡时今日仍显示', () async {
    final store = await newStore();
    final sop = await store.createSop(
      title: '每日巡检',
      category: '运营',
      isPeriodic: false,
      isDaily: true,
      isDueToday: false,
      content: '1. 巡检',
    );

    // 直接写入一条「昨天」的执行记录，绕过 recordExecution 的当前时间。
    final db = await DatabaseHelper.instance.database;
    await db.insert('execution_records', {
      'id': 'exe-yesterday',
      'sop_id': sop.id,
      'version_number': 'v1.0',
      'score': 4.0,
      'executed_at':
          DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
      'note': null,
      'session_id': null,
      'duration_sec': 0,
      'quality_label': null,
      'energy_score': null,
      'comfort_score': null,
      'tags_snapshot': null,
    });
    await store.reload();

    expect(store.isExecutedToday(sop.id), isFalse);
    expect(store.todaySops.any((s) => s.id == sop.id), isTrue);
  });

  test('isDaily 序列化往返与旧数据缺字段默认 false', () {
    final legacyMap = <String, dynamic>{
      'id': 'sop-legacy',
      'title': '旧 SOP',
      'category': '日常',
      'is_periodic': 1,
      'periodic_rule': '每日 09:00',
      'is_due_today': 0,
      'current_version': 'v1.0',
      'content': '1. 步骤',
      'open_issues_count': 0,
      'avg_score': 0.0,
    };
    final legacy = Sop.fromMap(legacyMap);
    expect(legacy.isDaily, isFalse);
    expect(legacy.periodLabel, '每日 09:00');

    final daily = legacy.copyWith(isDaily: true);
    final map = daily.toMap();
    expect(map['is_daily'], 1);
    final round = Sop.fromMap(Map<String, dynamic>.from(map));
    expect(round.isDaily, isTrue);
    expect(round.copyWith(isDaily: false).isDaily, isFalse);
  });
}
