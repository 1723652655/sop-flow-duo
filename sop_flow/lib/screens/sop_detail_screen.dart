// 模块用途: SOP 独立看板页：四宫格指标、执行分数曲线、待闭环问题区、标准内容 + 底部快捷打卡。
// 输入: sopId；SopStore 的 sopById / recordsOf / openIssuesOf / isExecutedToday。
// 输出: SOP 详情 UI；问题卡片提供「去闭环」与次要「忽略」入口；「每日执行」开关直接调用 SopStore.setDailyExecution（不升版本）。
// 状态文件: 无（只读 Provider 内存状态，写操作经 SopStore / Sheet 落库）。
// 调用方: LibraryScreen、TodayScreen、ReviewDetailScreen（跳转）。
// 已知坑: 待闭环列表来自 openIssuesOf（已排除 ignored）；忽略按钮保持次要权重，别挤压「去闭环」；每日执行开关是偏好设置，不要混进 EditUpgradeSheet 导致无谓升版。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/issue.dart';
import '../models/sop.dart';
import '../providers/sop_store.dart';
import '../sheets/history_sheets.dart';
import '../sheets/issue_close_sheet.dart';
import '../sheets/quick_execute_sheet.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';
import '../utils/sheets.dart';
import '../widgets/common.dart';
import 'score_chart.dart';

/// SOP 独立看板页：四宫格 / 分数曲线 / 待闭环引擎 / 标准内容 + 底部打卡。
class SopDetailScreen extends StatelessWidget {
  final String sopId;
  const SopDetailScreen({super.key, required this.sopId});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final sop = store.sopById(sopId);
    if (sop == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('SOP')),
        body: const Center(child: Text('SOP 不存在')),
      );
    }

    final allRecords = store.recordsOf(sop.id); // 新 → 旧
    final chartRecords =
        allRecords.take(12).toList().reversed.toList(); // 近 12 次，旧 → 新
    final openIssues = store.openIssuesOf(sop.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(sop.title),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(child: CategoryChip(sop.category)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openSheet(context, QuickExecuteSheet(sop: sop)),
        icon: const Icon(Icons.bolt_rounded),
        label: const Text('快捷记录本次执行'),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: [
          // 模块 A：顶部关键数据四宫格
          _ModuleA(sop: sop),
          const SizedBox(height: 12),
          _DailyExecutionCard(sop: sop),
          const SizedBox(height: 20),

          // 模块 B：执行记录分数曲线
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(title: '执行记录分数曲线'),
                  const SizedBox(height: 8),
                  Text(
                    'Y 轴 1~5 分 · 红点代表 ≤3.0 的异常执行 · 点击数据点查看详情',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  ScoreChart(records: chartRecords),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // 模块 C：待闭环问题区
          _ModuleC(sop: sop, issues: openIssues),
          const SizedBox(height: 20),

          // 模块 D：当前 SOP 标准内容
          _ModuleD(sop: sop),
        ],
      ),
    );
  }
}

/// 模块 A：四宫格（当前版本 / 累计执行 / 关联复盘 / 平均得分）。
class _ModuleA extends StatelessWidget {
  final Sop sop;
  const _ModuleA({required this.sop});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final recordCount = store.recordsOf(sop.id).length;
    final noteCount = store.notesOf(sop.id).length;

    Widget row(List<Widget> children) => Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              Expanded(child: children[i]),
              if (i < children.length - 1) const SizedBox(width: 12),
            ],
          ],
        );

    return Column(
      children: [
        row([
          StatTile(
            label: '当前版本',
            value: sop.currentVersion,
            icon: Icons.history,
            color: AppColors.primary,
            onTap: () => openSheet(context, VersionSheet(sop: sop)),
          ),
          StatTile(
            label: '累计执行',
            value: '$recordCount 次',
            icon: Icons.playlist_add_check,
            color: AppColors.green,
            onTap: () => openSheet(context, RecordsSheet(sop: sop)),
          ),
        ]),
        const SizedBox(height: 12),
        row([
          StatTile(
            label: '关联复盘',
            value: '$noteCount 篇',
            icon: Icons.edit_note,
            color: AppColors.amber,
            onTap: () => openSheet(context, NotesSheet(sop: sop)),
          ),
          StatTile(
            label: '完成质量',
            value: sop.avgScore > 0 ? qualityFromScore(sop.avgScore) : '—',
            icon: Icons.star_rounded,
            color: sop.avgScore > 0
                ? AppColors.qualityColor(qualityFromScore(sop.avgScore))
                : AppColors.textMuted,
          ),
        ]),
      ],
    );
  }
}

/// 模块 A2：「每日执行」开关（直接改 SOP 偏好，不产生新版本）。
class _DailyExecutionCard extends StatelessWidget {
  final Sop sop;
  const _DailyExecutionCard({required this.sop});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final doneToday = sop.isDaily && store.isExecutedToday(sop.id);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(
            doneToday ? Icons.check_circle_outline : Icons.today_outlined,
            size: 18,
            color: doneToday ? AppColors.green : AppColors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('每日执行',
                    style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  doneToday
                      ? '今日已完成，执行舱已隐藏，明天自动恢复'
                      : '当天完成打卡后从执行舱隐藏，次日自动恢复',
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          Switch(
            value: sop.isDaily,
            activeTrackColor: AppColors.primary,
            onChanged: (v) =>
                store.setDailyExecution(sopId: sop.id, isDaily: v),
          ),
        ],
      ),
    );
  }
}

/// 模块 C：待闭环问题区（核心闭环引擎）。
class _ModuleC extends StatelessWidget {
  final Sop sop;
  final List<Issue> issues;
  const _ModuleC({required this.sop, required this.issues});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '待闭环问题 (${issues.length})',
          trailing: OutlinedButton.icon(
            onPressed: () => openSheet(context, AddIssueSheet(sop: sop)),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('记问题'),
          ),
        ),
        const SizedBox(height: 10),
        if (issues.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.greenSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_circle, color: AppColors.green, size: 20),
                SizedBox(width: 8),
                Text(
                  '当前无待闭环问题',
                  style: TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          )
        else
          ...issues.map((issue) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                color: AppColors.amber, size: 18),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                issue.description,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textPrimary,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '发现于 ${dateTimeToShort(issue.createdAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton.icon(
                                onPressed: () =>
                                    _ignoreIssue(context, issue.id),
                                icon: const Icon(
                                    Icons.visibility_off_outlined,
                                    size: 16),
                                label: const Text('忽略'),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.textSecondary,
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                              const SizedBox(width: 4),
                              FilledButton.icon(
                                onPressed: () => openSheet(
                                  context,
                                  IssueCloseSheet(issue: issue, sop: sop),
                                ),
                                icon: const Icon(Icons.task_alt, size: 18),
                                label: const Text('去闭环'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )),
      ],
    );
  }

  /// 轻量二次确认后忽略问题；失败时向用户提示并保留原状态。
  Future<void> _ignoreIssue(BuildContext context, String issueId) async {
    final store = context.read<SopStore>();
    final confirmed = await confirmIgnoreIssue(context);
    if (!confirmed || !context.mounted) return;
    try {
      await store.ignoreIssue(issueId: issueId);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('忽略失败：$e')),
        );
      }
    }
  }
}

/// 模块 D：当前 SOP 标准内容区。
class _ModuleD extends StatelessWidget {
  final Sop sop;
  const _ModuleD({required this.sop});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '标准内容 · ${sop.currentVersion}',
          trailing: OutlinedButton.icon(
            onPressed: () =>
                openSheet(context, EditUpgradeSheet(sop: sop)),
            icon: const Icon(Icons.edit, size: 16),
            label: const Text('编辑/升级版本'),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _StepContent(content: sop.content),
          ),
        ),
      ],
    );
  }
}

/// 步骤列表渲染：识别「N. xxx」行并编号高亮。
class _StepContent extends StatelessWidget {
  final String content;
  const _StepContent({required this.content});

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final stepRe = RegExp(r'^(\d+)[.、]\s*(.*)$');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == lines.length - 1 ? 0 : 10),
            child: _renderLine(context, lines[i], stepRe),
          ),
      ],
    );
  }

  Widget _renderLine(BuildContext context, String line, RegExp stepRe) {
    final m = stepRe.firstMatch(line);
    if (m == null) {
      if (line.trim().isEmpty) return const SizedBox.shrink();
      return Text(
        line,
        style: const TextStyle(
          fontSize: 14,
          color: AppColors.textBody,
          height: 1.6,
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            m.group(1)!,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            m.group(2)!,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textBody,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
