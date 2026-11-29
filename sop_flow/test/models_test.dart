import 'package:flutter_test/flutter_test.dart';

import 'package:sop_flow/models/execution_record.dart';
import 'package:sop_flow/models/issue.dart';
import 'package:sop_flow/models/review_note.dart';
import 'package:sop_flow/models/sop.dart';
import 'package:sop_flow/models/sop_version.dart';
import 'package:sop_flow/utils/format_utils.dart';

void main() {
  group('bumpVersion 版本递增', () {
    test('minor 递增', () {
      expect(bumpVersion('v1.2'), 'v1.3');
      expect(bumpVersion('v2.9'), 'v2.10');
      expect(bumpVersion('v1.0'), 'v1.1');
    });

    test('无小版本号', () {
      expect(bumpVersion('v3'), 'v4');
      expect(bumpVersion('1'), 'v2');
    });
  });

  group('IssueStatus', () {
    test('fromValue 容错与 ignored 往返', () {
      expect(IssueStatus.fromValue('open'), IssueStatus.open);
      expect(IssueStatus.fromValue('resolved'), IssueStatus.resolved);
      expect(IssueStatus.fromValue('ignored'), IssueStatus.ignored);
      expect(IssueStatus.fromValue('unknown'), IssueStatus.open);
      expect(IssueStatus.ignored.value, 'ignored');
      expect(IssueStatus.ignored.label, '已忽略');
    });
  });

  group('模型序列化往返', () {
    test('Sop', () {
      final s = Sop(
        id: 's1',
        title: '服务器巡检',
        category: '运营',
        isPeriodic: true,
        periodicRule: '每日 09:00',
        isDueToday: true,
        currentVersion: 'v1.2',
        content: '1. a\n2. b',
        openIssuesCount: 2,
        avgScore: 4.5,
      );
      final r = Sop.fromMap(s.toMap());
      expect(r.id, s.id);
      expect(r.title, s.title);
      expect(r.isPeriodic, true);
      expect(r.isDueToday, true);
      expect(r.openIssuesCount, 2);
      expect(r.avgScore, 4.5);
      expect(r.periodLabel, '每日 09:00');
    });

    test('非定期 Sop 的 periodLabel', () {
      const s = Sop(
        id: 's2',
        title: 't',
        category: '研发',
        isPeriodic: false,
        isDueToday: false,
        currentVersion: 'v1.0',
        content: '',
      );
      expect(s.periodLabel, '触发执行');
    });

    test('ExecutionRecord', () {
      final r = ExecutionRecord(
        id: 'e1',
        sopId: 's1',
        versionNumber: 'v1.2',
        score: 3.0,
        executedAt: DateTime(2026, 11, 3, 9, 0),
        note: 'n',
      );
      final r2 = ExecutionRecord.fromMap(r.toMap());
      expect(r2.score, 3.0);
      expect(r2.versionNumber, 'v1.2');
      expect(r2.note, 'n');
    });

    test('Issue 闭环字段往返', () {
      final i = Issue(
        id: 'i1',
        sopId: 's1',
        description: 'd',
        status: IssueStatus.resolved,
        resolution: 'r',
        resolvedByVersion: 'v1.3',
        createdAt: DateTime(2026, 1, 1),
        resolvedAt: DateTime(2026, 1, 2),
      );
      final i2 = Issue.fromMap(i.toMap());
      expect(i2.isOpen, false);
      expect(i2.resolution, 'r');
      expect(i2.resolvedByVersion, 'v1.3');
      expect(i2.resolvedAt, DateTime(2026, 1, 2));
    });

    test('Issue 忽略状态序列化往返', () {
      final i = Issue(
        id: 'i2',
        sopId: 's1',
        description: '已知可接受风险',
        status: IssueStatus.ignored,
        createdAt: DateTime(2026, 11, 18),
      );
      final map = i.toMap();
      expect(map['status'], 'ignored');

      final i2 = Issue.fromMap(map);
      expect(i2.status, IssueStatus.ignored);
      expect(i2.isOpen, false);
      expect(i2.description, '已知可接受风险');
    });

    test('ReviewNote 往返', () {
      final n = ReviewNote(
        id: 'n1',
        sopId: 's1',
        executionId: 'e1',
        content: 'c',
        createdAt: DateTime(2026, 1, 1),
      );
      final n2 = ReviewNote.fromMap(n.toMap());
      expect(n2.content, 'c');
      expect(n2.executionId, 'e1');
    });
  });

  group('format_utils', () {
    test('formatScore 保留一位小数', () {
      expect(formatScore(4.5), '4.5');
      expect(formatScore(4.0), '4.0');
    });

    test('dateToStr', () {
      expect(dateToStr(DateTime(2026, 11, 3)), '2026-11-03');
    });

    test('relativeDate', () {
      final today = DateTime.now();
      expect(relativeDate(today), '今天');
      expect(relativeDate(today.subtract(const Duration(days: 1))), '昨天');
    });
  });
}
