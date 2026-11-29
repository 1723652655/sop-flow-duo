import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sop_flow/db/database_helper.dart';
import 'package:sop_flow/models/execution_record.dart';
import 'package:sop_flow/models/session.dart';
import 'package:sop_flow/utils/format_utils.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
  });

  group('v4 增量迁移', () {
    test('3→4 新增 comfort_score / sop_id / quality_label 列', () async {
      final dir = await Directory.systemTemp.createTemp('sop_flow_mig');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      final path = p.join(dir.path, 'test_v3.db');

      final db3 = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE sessions (
                id TEXT PRIMARY KEY,
                date_str TEXT NOT NULL,
                start_time TEXT NOT NULL,
                end_time TEXT NOT NULL,
                planned_duration_min INTEGER NOT NULL,
                actual_duration_sec INTEGER NOT NULL,
                status TEXT NOT NULL,
                category_name TEXT NOT NULL,
                category_color TEXT NOT NULL,
                interruption_count INTEGER NOT NULL DEFAULT 0,
                energy_score INTEGER NOT NULL,
                tags_snapshot TEXT NOT NULL,
                note TEXT DEFAULT ''
              )
            ''');
            await db.execute('''
              CREATE TABLE execution_records (
                id TEXT PRIMARY KEY,
                sop_id TEXT NOT NULL,
                version_number TEXT NOT NULL,
                score REAL NOT NULL,
                executed_at TEXT NOT NULL,
                note TEXT,
                session_id TEXT,
                duration_sec INTEGER NOT NULL DEFAULT 0
              )
            ''');
          },
        ),
      );

      List<String> names(List<Map<String, Object?>> rows) =>
          rows.map((r) => r['name'] as String).toList();

      final preSess = await db3.rawQuery('PRAGMA table_info(sessions)');
      final preExec =
          await db3.rawQuery('PRAGMA table_info(execution_records)');
      expect(names(preSess), isNot(contains('comfort_score')));
      expect(names(preSess), isNot(contains('sop_id')));
      expect(names(preExec), isNot(contains('quality_label')));
      await db3.close();

      DatabaseHelper.instance.pathOverride = path;
      await DatabaseHelper.instance.close();
      final db = await DatabaseHelper.instance.database;

      final sess = await db.rawQuery('PRAGMA table_info(sessions)');
      final exec = await db.rawQuery('PRAGMA table_info(execution_records)');
      expect(names(sess), containsAll(['comfort_score', 'sop_id']));
      expect(names(exec), contains('quality_label'));
    });
  });

  group('v5 增量迁移', () {
    test('4→5 新增 energy_score / comfort_score / tags_snapshot 且旧行保留',
        () async {
      final dir = await Directory.systemTemp.createTemp('sop_flow_mig_v5');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      final path = p.join(dir.path, 'test_v4.db');

      final db4 = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE categories (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                sort_order INTEGER NOT NULL DEFAULT 0,
                color_hex TEXT NOT NULL DEFAULT '#3B82F6',
                default_duration_min INTEGER NOT NULL DEFAULT 40,
                is_archived INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE execution_records (
                id TEXT PRIMARY KEY,
                sop_id TEXT NOT NULL,
                version_number TEXT NOT NULL,
                score REAL NOT NULL,
                executed_at TEXT NOT NULL,
                note TEXT,
                session_id TEXT,
                duration_sec INTEGER NOT NULL DEFAULT 0,
                quality_label TEXT
              )
            ''');
            await db.insert('execution_records', {
              'id': 'exe-v4-old',
              'sop_id': 'sop-srv-patrol',
              'version_number': 'v2.1',
              'score': 3.0,
              'executed_at': '2026-11-17T10:00:00.000',
              'note': 'v4 旧记录',
              'session_id': null,
              'duration_sec': 1800,
              'quality_label': '平庸',
            });
          },
        ),
      );

      List<String> names(List<Map<String, Object?>> rows) =>
          rows.map((r) => r['name'] as String).toList();

      final preExec =
          await db4.rawQuery('PRAGMA table_info(execution_records)');
      expect(names(preExec), isNot(contains('energy_score')));
      expect(names(preExec), isNot(contains('comfort_score')));
      expect(names(preExec), isNot(contains('tags_snapshot')));
      await db4.close();

      DatabaseHelper.instance.pathOverride = path;
      await DatabaseHelper.instance.close();
      final db = await DatabaseHelper.instance.database;

      final exec = await db.rawQuery('PRAGMA table_info(execution_records)');
      expect(
        names(exec),
        containsAll(['energy_score', 'comfort_score', 'tags_snapshot']),
      );
      expect(DatabaseHelper.currentDbVersion, 6);

      // 旧行不丢失，新列以 null / 空标签降级。
      final records = await DatabaseHelper.instance.getRecords();
      final old = records.firstWhere((r) => r.id == 'exe-v4-old');
      expect(old.score, 3.0);
      expect(old.qualityLabel, '平庸');
      expect(old.energyScore, isNull);
      expect(old.comfortScore, isNull);
      expect(old.tagsSnapshot, isEmpty);
    });
  });

  group('v6 增量迁移', () {
    test('5→6 新增 sops.is_daily 且旧行保留、默认 0', () async {
      final dir = await Directory.systemTemp.createTemp('sop_flow_mig_v6');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      final path = p.join(dir.path, 'test_v5.db');

      final db5 = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 5,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE categories (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                sort_order INTEGER NOT NULL DEFAULT 0,
                color_hex TEXT NOT NULL DEFAULT '#3B82F6',
                default_duration_min INTEGER NOT NULL DEFAULT 40,
                is_archived INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE sops (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                category TEXT NOT NULL,
                is_periodic INTEGER NOT NULL,
                periodic_rule TEXT,
                is_due_today INTEGER NOT NULL,
                current_version TEXT NOT NULL,
                content TEXT NOT NULL,
                open_issues_count INTEGER NOT NULL DEFAULT 0,
                avg_score REAL NOT NULL DEFAULT 0
              )
            ''');
            await db.insert('sops', {
              'id': 'sop-v5-old',
              'title': 'v5 旧 SOP',
              'category': '运营',
              'is_periodic': 1,
              'periodic_rule': '每日 09:00',
              'is_due_today': 1,
              'current_version': 'v1.0',
              'content': '1. 旧步骤',
              'open_issues_count': 0,
              'avg_score': 0.0,
            });
          },
        ),
      );

      List<String> names(List<Map<String, Object?>> rows) =>
          rows.map((r) => r['name'] as String).toList();

      final preSops = await db5.rawQuery('PRAGMA table_info(sops)');
      expect(names(preSops), isNot(contains('is_daily')));
      await db5.close();

      DatabaseHelper.instance.pathOverride = path;
      await DatabaseHelper.instance.close();
      final db = await DatabaseHelper.instance.database;

      final sopsCols = await db.rawQuery('PRAGMA table_info(sops)');
      expect(names(sopsCols), contains('is_daily'));

      // 旧行保留，新列按默认值 0 解析为 false。
      final sops = await DatabaseHelper.instance.getSops();
      final old = sops.firstWhere((s) => s.id == 'sop-v5-old');
      expect(old.title, 'v5 旧 SOP');
      expect(old.isDueToday, isTrue);
      expect(old.isDaily, isFalse);
    });
  });

  group('≥5min 单事务双写', () {
    test('saveFocusExecution 原子写入 sessions/records/notes/issues', () async {
      DatabaseHelper.instance.pathOverride = inMemoryDatabasePath;
      await DatabaseHelper.instance.close();
      await DatabaseHelper.instance.database;

      final session = Session(
        id: 'sess-001',
        dateStr: '2026-11-18',
        startTime: DateTime(2026, 11, 18, 14, 0),
        endTime: DateTime(2026, 11, 18, 14, 40),
        plannedDurationMin: 40,
        actualDurationSec: 2400,
        status: SessionStatus.completed,
        categoryName: '运营',
        categoryColor: '#3B82F6',
        interruptionCount: 0,
        energyScore: 4,
        comfortScore: 4,
        sopId: 'sop-srv-patrol',
        tags: const [],
        note: '复盘：流程顺畅',
      );
      final record = ExecutionRecord(
        id: 'exe-001',
        sopId: 'sop-srv-patrol',
        versionNumber: 'v2.1',
        score: 3.0,
        executedAt: DateTime(2026, 11, 18, 14, 40),
        note: '复盘：流程顺畅',
        sessionId: null,
        durationSec: 2400,
        qualityLabel: '平庸',
      );

      final finalId = await DatabaseHelper.instance.saveFocusExecution(
        session: session,
        record: record,
        reviewContent: '复盘：流程顺畅',
        problemDesc: '发现问题：告警未清理',
      );

      final sessions = await DatabaseHelper.instance.getAllSessions();
      final saved = sessions.firstWhere((s) => s.id == finalId);
      expect(saved.energyScore, 4);
      expect(saved.comfortScore, 4);
      expect(saved.sopId, 'sop-srv-patrol');
      expect(saved.isCompleted, true);

      final rec = await DatabaseHelper.instance.getRecordBySessionId(finalId);
      expect(rec, isNotNull);
      expect(rec!.id, 'exe-001');
      expect(rec.sessionId, finalId);
      expect(rec.qualityLabel, '平庸');
      expect(rec.score, 3.0);

      final notes = await DatabaseHelper.instance.getNotes();
      expect(
        notes.any((n) =>
            n.executionId == 'exe-001' && n.content == '复盘：流程顺畅'),
        isTrue,
      );

      final issues = await DatabaseHelper.instance.getIssues();
      expect(
        issues.any((i) =>
            i.executionId == 'exe-001' &&
            i.description == '发现问题：告警未清理' &&
            i.isOpen),
        isTrue,
      );
    });
  });

  group('完成质量标签映射', () {
    test('scoreFromQuality 正向映射', () {
      expect(scoreFromQuality('劣质'), 1.0);
      expect(scoreFromQuality('平庸'), 3.0);
      expect(scoreFromQuality('优秀'), 5.0);
      expect(scoreFromQuality('未知'), 3.0);
    });

    test('qualityFromScore 兼容旧分数', () {
      expect(qualityFromScore(1.0), '劣质');
      expect(qualityFromScore(2.0), '劣质');
      expect(qualityFromScore(3.0), '平庸');
      expect(qualityFromScore(4.4), '平庸');
      expect(qualityFromScore(4.5), '优秀');
      expect(qualityFromScore(5.0), '优秀');
      expect(qualityFromScore(null), '平庸');
    });
  });
}
