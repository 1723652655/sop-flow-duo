// 模块用途: 覆盖 PomodoroCardsExportGenerator 的字段白名单、排序、回退、可空/多行输出与内存库全量聚合导出。
// 输入: 手工构造的 Session / ExecutionRecord 集合；DatabaseHelper 内存库（sqflite_common_ffi）。
// 输出: 8 个用例的 Markdown 结构断言结果。
// 状态文件: 测试使用 inMemoryDatabasePath，不触碰真实 sop_flow.db。
// 调用方: flutter test。
// 已知坑: 数据库打开会自动注入种子 SOP/执行记录，测试内必须跳过 sessionId 为 null 的种子记录，才不会被计入卡片聚合。

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/models/execution_record.dart';
import 'package:sop_flow/models/session.dart';
import 'package:sop_flow/models/sop.dart';
import 'package:sop_flow/services/pomodoro_cards_export_generator.dart';

Session _session({
  required String id,
  required String dateStr,
  required DateTime start,
  required DateTime end,
  int energyScore = 4,
  int? comfortScore,
  String note = '',
}) {
  return Session(
    id: id,
    dateStr: dateStr,
    startTime: start,
    endTime: end,
    plannedDurationMin: 40,
    actualDurationSec: end.difference(start).inSeconds,
    status: SessionStatus.completed,
    categoryName: '研发',
    categoryColor: '#3B82F6',
    interruptionCount: 2,
    energyScore: energyScore,
    comfortScore: comfortScore,
    tags: const [],
    note: note,
  );
}

ExecutionRecord _record({
  required String id,
  required DateTime executedAt,
  String sopId = 'sop-a',
  String versionNumber = 'v1.0',
  double score = 4.0,
  String? note,
  String? sessionId,
  int durationSec = 1500,
  String? qualityLabel = '优秀',
  int? energyScore = 4,
  int? comfortScore = 3,
  List<TagSnapshot> tagsSnapshot = const [],
}) {
  return ExecutionRecord(
    id: id,
    sopId: sopId,
    versionNumber: versionNumber,
    score: score,
    executedAt: executedAt,
    note: note,
    sessionId: sessionId,
    durationSec: durationSec,
    qualityLabel: qualityLabel,
    energyScore: energyScore,
    comfortScore: comfortScore,
    tagsSnapshot: tagsSnapshot,
  );
}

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

  test('空数据生成合法 Markdown', () {
    final md = PomodoroCardsExportGenerator.generate(
      sessions: const [],
      recordsBySessionId: const {},
      sopTitles: const {},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md, contains('番茄卡片总数**: 0'));
    expect(md, contains('关联执行记录总数**: 0'));
    expect(md, contains('暂无番茄精力卡片'));
  });

  test('纯自由专注卡片无记录且仅输出 6 个白名单字段', () {
    final session = _session(
      id: 'sess-free',
      dateStr: '2026-11-18',
      start: DateTime(2026, 11, 18, 9, 0),
      end: DateTime(2026, 11, 18, 9, 40),
      energyScore: 4,
      comfortScore: 3,
      note: '自由专注',
    );
    final md = PomodoroCardsExportGenerator.generate(
      sessions: [session],
      recordsBySessionId: const {},
      sopTitles: const {},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md, contains('**sessionId**: `sess-free`'));
    expect(md, contains('**日期**: 2026-11-18'));
    expect(
      md,
      contains('2026-11-18 09:00:00 ~ 2026-11-18 09:40:00'),
    );
    expect(md, contains('**专注度**: 4'));
    expect(md, contains('**舒适度**: 3'));
    expect(md, contains('**备注**: 自由专注'));
    expect(md, contains('无关联执行记录'));

    const forbidden = [
      'plannedDurationMin',
      'actualDurationSec',
      '计划时长',
      '中断',
      'interruptionCount',
      'categoryName',
      'categoryColor',
      'status',
      'sopId',
      '体感标签',
    ];
    for (final token in forbidden) {
      expect(md.contains(token), isFalse, reason: '不应包含 $token');
    }
  });

  test('多记录按 executedAt 升序且同一时间按 id 升序', () {
    final session = _session(
      id: 'sess-multi',
      dateStr: '2026-11-18',
      start: DateTime(2026, 11, 18, 9, 0),
      end: DateTime(2026, 11, 18, 10, 40),
    );
    // 故意乱序放入 map：10:00、09:00(b)、09:00(a)。
    final records = <ExecutionRecord>[
      _record(id: 'exe-late', executedAt: DateTime(2026, 11, 18, 10, 0)),
      _record(id: 'exe-b', executedAt: DateTime(2026, 11, 18, 9, 0)),
      _record(id: 'exe-a', executedAt: DateTime(2026, 11, 18, 9, 0)),
    ];
    final md = PomodoroCardsExportGenerator.generate(
      sessions: [session],
      recordsBySessionId: {'sess-multi': records},
      sopTitles: const {},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md.indexOf('`exe-a`') < md.indexOf('`exe-b`'), isTrue);
    expect(md.indexOf('`exe-b`') < md.indexOf('`exe-late`'), isTrue);
  });

  test('已删除 SOP 标题回退', () {
    final session = _session(
      id: 'sess-sop',
      dateStr: '2026-11-18',
      start: DateTime(2026, 11, 18, 9, 0),
      end: DateTime(2026, 11, 18, 9, 40),
    );
    final records = <ExecutionRecord>[
      _record(
        id: 'exe-alive',
        sopId: 'sop-alive',
        executedAt: DateTime(2026, 11, 18, 9, 10),
      ),
      _record(
        id: 'exe-gone',
        sopId: 'sop-gone',
        executedAt: DateTime(2026, 11, 18, 9, 20),
      ),
    ];
    final md = PomodoroCardsExportGenerator.generate(
      sessions: [session],
      recordsBySessionId: {'sess-sop': records},
      sopTitles: const {'sop-alive': '有效 SOP'},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md, contains('**SOP 标题**: 有效 SOP'));
    expect(md, contains('**SOP 标题**: [已删除 SOP]'));
  });

  test('执行记录输出全部字段与标签极性', () {
    final session = _session(
      id: 'sess-full',
      dateStr: '2026-11-18',
      start: DateTime(2026, 11, 18, 9, 0),
      end: DateTime(2026, 11, 18, 9, 40),
    );
    final record = _record(
      id: 'exe-full',
      sopId: 'sop-a',
      executedAt: DateTime(2026, 11, 18, 9, 30, 5),
      note: '记录备注',
      tagsSnapshot: const [
        TagSnapshot(name: '清醒', polarity: 'pos'),
        TagSnapshot(name: '疲劳', polarity: 'neg'),
      ],
    );
    final md = PomodoroCardsExportGenerator.generate(
      sessions: [session],
      recordsBySessionId: {'sess-full': [record]},
      sopTitles: const {'sop-a': '演示 SOP'},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md, contains('**executionId**: `exe-full`'));
    expect(md, contains('**sopId**: `sop-a`'));
    expect(md, contains('**SOP 标题**: 演示 SOP'));
    expect(md, contains('**版本号**: v1.0'));
    expect(md, contains('**执行时间**: 2026-11-18 09:30:05'));
    expect(md, contains('1500s'));
    expect(md, contains('**评分**: 4.0'));
    expect(md, contains('**完成质量**: 优秀'));
    expect(md, contains('**分段专注度**: 4'));
    expect(md, contains('**分段舒适度**: 3'));
    expect(md, contains('清醒 (pos)'));
    expect(md, contains('疲劳 (neg)'));
    expect(md, contains('**分段复盘备注**: 记录备注'));
  });

  test('可空字段与空标签安全输出', () {
    final session = _session(
      id: 'sess-null',
      dateStr: '2026-11-18',
      start: DateTime(2026, 11, 18, 9, 0),
      end: DateTime(2026, 11, 18, 9, 40),
    );
    final record = _record(
      id: 'exe-null',
      executedAt: DateTime(2026, 11, 18, 9, 30, 0),
      durationSec: 0,
      qualityLabel: null,
      energyScore: null,
      comfortScore: null,
      note: null,
    );
    final md = PomodoroCardsExportGenerator.generate(
      sessions: [session],
      recordsBySessionId: {'sess-null': [record]},
      sopTitles: const {},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md, contains('**完成质量**: null'));
    expect(md, contains('**分段专注度**: null'));
    expect(md, contains('**分段舒适度**: null'));
    expect(md, contains('**体感标签**: （无）'));
    expect(md, contains('**分段复盘备注**: null'));
    expect(md, contains('0s (0s)'));
  });

  test('多行备注用引用块保持 Markdown 结构', () {
    final session = _session(
      id: 'sess-note',
      dateStr: '2026-11-18',
      start: DateTime(2026, 11, 18, 9, 0),
      end: DateTime(2026, 11, 18, 9, 40),
      note: '第一行\n第二行',
    );
    final record = _record(
      id: 'exe-note',
      executedAt: DateTime(2026, 11, 18, 9, 30, 0),
      note: '第一行\n第二行',
    );
    final md = PomodoroCardsExportGenerator.generate(
      sessions: [session],
      recordsBySessionId: {'sess-note': [record]},
      sopTitles: const {},
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );
    expect(md, contains('- **备注**:\n  > 第一行\n  > 第二行'));
    expect(md, contains('- **分段复盘备注**:\n  > 第一行\n  > 第二行'));
  });

  test('内存库全量读取聚合并导出（Schema v6）', () async {
    final db = DatabaseHelper.instance;
    expect(DatabaseHelper.currentDbVersion, 6);

    await db.insertSop(
      const Sop(
        id: 'sop-keep',
        title: '保留 SOP',
        category: '研发',
        isPeriodic: false,
        isDueToday: false,
        currentVersion: 'v1.0',
        content: '1. 步骤',
      ),
    );

    await db.upsertSession(
      _session(
        id: 'sess-b',
        dateStr: '2026-11-19',
        start: DateTime(2026, 11, 19, 10, 0),
        end: DateTime(2026, 11, 19, 10, 40),
        comfortScore: 3,
        note: '第二张',
      ),
    );
    await db.upsertSession(
      _session(
        id: 'sess-a',
        dateStr: '2026-11-18',
        start: DateTime(2026, 11, 18, 9, 0),
        end: DateTime(2026, 11, 18, 9, 40),
        comfortScore: null,
        note: '第一张',
      ),
    );

    await db.recordExecutionWithArtifacts(
      record: _record(
        id: 'exe-2',
        sopId: 'sop-gone',
        executedAt: DateTime(2026, 11, 18, 9, 30),
        sessionId: 'sess-a',
      ),
    );
    await db.recordExecutionWithArtifacts(
      record: _record(
        id: 'exe-1',
        sopId: 'sop-keep',
        executedAt: DateTime(2026, 11, 18, 9, 10),
        sessionId: 'sess-a',
      ),
    );

    final sessions = await db.getAllSessions();
    final records = await db.getRecords();
    final sops = await db.getSops();

    final recordsBySessionId = <String, List<ExecutionRecord>>{};
    for (final r in records) {
      final sid = r.sessionId;
      if (sid == null) continue;
      recordsBySessionId.putIfAbsent(sid, () => <ExecutionRecord>[]).add(r);
    }
    final sopTitles = <String, String>{for (final s in sops) s.id: s.title};

    final md = PomodoroCardsExportGenerator.generate(
      sessions: sessions,
      recordsBySessionId: recordsBySessionId,
      sopTitles: sopTitles,
      exportedAt: DateTime(2026, 11, 29, 12, 0, 0),
    );

    expect(sessions.length, 2);
    expect(md, contains('**番茄卡片总数**: 2'));
    expect(md, contains('**关联执行记录总数**: 2'));
    expect(md.indexOf('sess-a') < md.indexOf('sess-b'), isTrue);
    expect(md.indexOf('exe-1') < md.indexOf('exe-2'), isTrue);
    expect(md, contains('**SOP 标题**: 保留 SOP'));
    expect(md, contains('**SOP 标题**: [已删除 SOP]'));
  });
}
