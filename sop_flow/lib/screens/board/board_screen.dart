// 模块用途: 双维看板「精力·番茄」维度：日期切换 + 当日概览 + 双图 + 极简卡片流（任务序列 + 手风琴 + 记录级编辑）。
// 输入: PomodoroStore 的当日/全量会话与标签；SopStore 的 SOP 索引、执行记录（recordsBySessionId）。
// 输出: 看板 UI；卡片极简展示聚合信息，展开后逐条编辑执行记录（SettleSheet 记录级回写），无记录卡片走整卡编辑。
// 状态文件: 无（读写经 PomodoroStore / SopStore）。
// 调用方: DashboardScreen。
// 已知坑: 记录级编辑必须重建完整 ExecutionRecord（copyWith 无法把 note 置 null）；标签筛选入口已移除；updateRecord 已负责 Session 聚合重算与广播，不要再调 updateSession。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/execution_record.dart';
import '../../models/session.dart';
import '../../providers/pomodoro_store.dart';
import '../../providers/sop_store.dart';
import '../../utils/format_utils.dart';
import '../focus_timer/settle_sheet.dart';
import 'daily_trend_chart.dart';
import 'energy_chart.dart';
import 'session_card.dart';

/// 双维看板 · 精力与番茄维度：日期切换 + 当日概览 + 双图（当日走势 / 按日趋势）+ 番茄卡片流。
class BoardScreen extends StatelessWidget {
  const BoardScreen({super.key});

  Future<void> _pickDate(BuildContext context, PomodoroStore app) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: app.selectedDate,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) {
      await app.setSelectedDate(picked);
    }
  }

  Future<void> _onEditCard(BuildContext context, Session session) async {
    final app = context.read<PomodoroStore>();
    final sopStore = context.read<SopStore>();
    final sop =
        session.sopId == null ? null : sopStore.sopById(session.sopId!);
    final record =
        session.sopId == null ? null : sopStore.recordBySessionId(session.id);

    final draft = SettleDraft(
      startTime: session.startTime,
      endTime: session.endTime,
      plannedDurationMin: session.plannedDurationMin,
      actualDurationSec: session.actualDurationSec,
      status: session.status,
      sopId: session.sopId,
      sopTitle: sop?.title,
      categoryName: session.categoryName,
      categoryColor: session.categoryColor,
    );

    final result = await showModalBottomSheet<SettleResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettleSheet(
        draft: draft,
        initialEnergy: session.energyScore,
        initialComfort: session.comfortScore,
        initialQuality:
            record?.qualityLabel ?? qualityFromScore(record?.score),
        initialReview: session.note,
        initialTags: session.tags,
        availableTags: app.tags,
        onCreateTag: (name, polarity) => app.addTag(name, polarity),
        title: '编辑卡片',
        submitLabel: '保存修改',
        onDelete: () => _onDeleteCard(context, session),
      ),
    );
    if (result == null) return;

    final updated = session.copyWith(
      energyScore: result.energyScore,
      comfortScore: result.comfortScore,
      tags: result.tags,
      note: result.reviewContent,
    );
    await app.updateSession(updated);

    if (record != null) {
      await sopStore.updateRecord(record.copyWith(
        score: scoreFromQuality(result.qualityLabel),
        note: result.reviewContent.trim().isEmpty
            ? null
            : result.reviewContent.trim(),
        qualityLabel: result.qualityLabel,
        energyScore: result.energyScore,
        comfortScore: result.comfortScore,
        tagsSnapshot: result.tags,
      ));
    }

    if (result.problemDesc.trim().isNotEmpty && session.sopId != null) {
      await sopStore.addIssue(
        sopId: session.sopId!,
        description: result.problemDesc,
        executionId: record?.id,
      );
    }
  }

  Future<void> _onDeleteCard(BuildContext context, Session session) async {
    final app = context.read<PomodoroStore>();
    await app.deleteSession(session.id);
  }

  Future<void> _onRecordEdit(
    BuildContext context,
    Session session,
    ExecutionRecord record,
  ) async {
    final app = context.read<PomodoroStore>();
    final sopStore = context.read<SopStore>();
    final sopTitle = sopStore.sopById(record.sopId)?.title ?? '未知 SOP';

    final draft = SettleDraft(
      startTime: record.executedAt,
      endTime: record.executedAt.add(Duration(seconds: record.durationSec)),
      plannedDurationMin: record.durationSec > 0
          ? (record.durationSec / 60).round().clamp(1, 1 << 30)
          : session.plannedDurationMin,
      actualDurationSec:
          record.durationSec > 0 ? record.durationSec : session.actualDurationSec,
      status: session.status,
      sopId: record.sopId,
      sopTitle: sopTitle,
      categoryName: session.categoryName,
      categoryColor: session.categoryColor,
    );

    final result = await showModalBottomSheet<SettleResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettleSheet(
        draft: draft,
        initialEnergy: record.energyScore ?? session.energyScore,
        initialComfort: record.comfortScore ?? session.comfortScore,
        initialQuality: record.qualityLabel ?? qualityFromScore(record.score),
        initialReview: record.note ?? '',
        initialTags: record.tagsSnapshot,
        availableTags: app.tags,
        onCreateTag: (name, polarity) => app.addTag(name, polarity),
        title: '编辑执行记录',
        submitLabel: '保存修改',
      ),
    );
    if (result == null) return;

    // 必须重建完整实体：copyWith 无法把 note 显式置回 null（清空备注会失效）。
    final trimmed = result.reviewContent.trim();
    final updated = ExecutionRecord(
      id: record.id,
      sopId: record.sopId,
      versionNumber: record.versionNumber,
      score: scoreFromQuality(result.qualityLabel),
      executedAt: record.executedAt,
      note: trimmed.isEmpty ? null : trimmed,
      sessionId: record.sessionId,
      durationSec: record.durationSec,
      qualityLabel: result.qualityLabel,
      energyScore: result.energyScore,
      comfortScore: result.comfortScore,
      tagsSnapshot: result.tags,
    );
    await sopStore.updateRecord(updated);

    if (result.problemDesc.trim().isNotEmpty) {
      await sopStore.addIssue(
        sopId: record.sopId,
        description: result.problemDesc.trim(),
        executionId: record.id,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<PomodoroStore>();
    final sopStore = context.watch<SopStore>();
    final sopById = {for (final s in sopStore.sops) s.id: s};

    return SafeArea(
      child: Column(
        children: [
          _buildDateBar(context, app),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                _buildOverview(context, app),
                const SizedBox(height: 12),
                _buildTodayChartCard(context, app),
                const SizedBox(height: 12),
                _buildTrendChartCard(context, app),
                const SizedBox(height: 20),
                Text('番茄钟卡片流',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (app.sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        '当日暂无卡片，去开始第一个番茄吧',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  ...app.sessions.map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SessionCard(
                        session: s,
                        records: sopStore.recordsBySessionId(s.id),
                        sopTitleOf: (id) => sopById[id]?.title ?? '未知 SOP',
                        onRecordTap: (r) => _onRecordEdit(context, s, r),
                        onFreeEdit: () => _onEditCard(context, s),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateBar(BuildContext context, PomodoroStore app) {
    final selected = app.selectedDate;
    final isToday = dateToStr(selected) == dateToStr(DateTime.now());
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => app.shiftDate(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => _pickDate(context, app),
              child: Column(
                children: [
                  Text(dateToCn(selected),
                      style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    isToday ? '今天' : '点按切换日期',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: () => app.shiftDate(1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            onPressed: () => _pickDate(context, app),
            icon: const Icon(Icons.calendar_month_outlined),
          ),
        ],
      ),
    );
  }

  Widget _buildOverview(BuildContext context, PomodoroStore app) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            _Stat(
              value: formatDurationSec(app.totalFocusSec),
              label: '总专注时长',
            ),
            _Stat(
              value: '${app.completedCount} / ${app.abandonedCount}',
              label: '完成 / 中止',
            ),
            _Stat(
              value: app.avgEnergy.toStringAsFixed(1),
              label: '平均精力',
            ),
            _Stat(
              value:
                  app.avgComfort > 0 ? app.avgComfort.toStringAsFixed(1) : '—',
              label: '平均舒适度',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayChartCard(BuildContext context, PomodoroStore app) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 12),
              child: Text('当日 24h 专注度 & 舒适度',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            EnergyChart(sessions: app.sessions),
          ],
        ),
      ),
    );
  }

  Widget _buildTrendChartCard(BuildContext context, PomodoroStore app) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 12),
              child: Text('按日平均专注度 & 舒适度',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            DailyTrendChart(allSessions: app.allSessionsCache),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;

  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
