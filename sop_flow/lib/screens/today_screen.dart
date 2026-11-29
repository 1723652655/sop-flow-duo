// 模块用途: 执行舱（底部 Tab 1）：番茄钟入口卡、概览胶囊与今日待执行 SOP 紧凑卡片列表。
// 输入: SopStore.todaySops / dueTodayCount / globalOpenIssuesCount，PomodoroStore 与 TimerController 的实时状态。
// 输出: 今日 SOP 卡片 UI；「每日执行」SOP 当天打卡后自动隐藏，次日回归；点击卡片进入 SopDetailScreen，快捷「去执行」打开 QuickExecuteSheet。
// 状态文件: 无（只读 Provider 内存状态，不直接读写数据库）。
// 调用方: sop_flow/lib/screens/home_screen.dart（IndexedStack 第 1 个 Tab）。
// 已知坑: 列表与概览必须共用 todaySops 口径；卡片为紧凑两行布局，第二行用 Wrap 防窄屏溢出；快捷按钮保留 36 高触控热区，勿再压缩。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sop.dart';
import '../providers/pomodoro_store.dart';
import '../providers/sop_store.dart';
import '../providers/timer_controller.dart';
import '../sheets/quick_execute_sheet.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';
import '../utils/sheets.dart';
import '../widgets/common.dart';
import 'focus_timer/focus_timer_screen.dart';
import 'sop_detail_screen.dart';

/// 执行舱（底部导航第 1 个 Tab）：概览胶囊 + 今日待执行的定期 SOP 列表。
class TodayScreen extends StatelessWidget {
  final VoidCallback onOpenReview;
  const TodayScreen({super.key, required this.onOpenReview});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final dueSops = store.todaySops;

    return Scaffold(
      appBar: AppBar(title: const Text('执行舱')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const _FocusLaunchCard(),
          const SizedBox(height: 20),
          _OverviewBar(
            dueCount: store.dueTodayCount,
            openIssues: store.globalOpenIssuesCount,
            onOpenIssues: onOpenReview,
          ),
          const SizedBox(height: 20),
          if (dueSops.isEmpty)
            const EmptyHint(
              icon: Icons.event_available,
              text: '今天没有待执行的 SOP',
            )
          else
            ...dueSops.map((s) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _TodaySopCard(sop: s),
                )),
        ],
      ),
    );
  }
}

/// 顶部概览胶囊栏：左侧今日待定期执行 / 右侧全局待闭环问题。
class _OverviewBar extends StatelessWidget {
  final int dueCount;
  final int openIssues;
  final VoidCallback onOpenIssues;
  const _OverviewBar({
    required this.dueCount,
    required this.openIssues,
    required this.onOpenIssues,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _OverviewCard(
            icon: Icons.event_available,
            color: AppColors.primary,
            value: '$dueCount',
            label: '今日待执行',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _OverviewCard(
            icon: Icons.warning_amber_rounded,
            color: openIssues > 0 ? AppColors.amber : AppColors.green,
            value: '$openIssues',
            label: '全局待闭环问题',
            onTap: onOpenIssues,
          ),
        ),
      ],
    );
  }
}

class _OverviewCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final VoidCallback? onTap;
  const _OverviewCard({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            if (onTap != null) ...[
              const Spacer(),
              const Icon(Icons.chevron_right,
                  color: AppColors.textMuted, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}

/// 今日待办 SOP 卡片：主体进看板，右侧「去执行」拉起快捷打卡。
class _TodaySopCard extends StatelessWidget {
  final Sop sop;
  const _TodaySopCard({required this.sop});

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => SopDetailScreen(sopId: sop.id)),
        ),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      sop.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      sop.currentVersion,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  CategoryChip(sop.category),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        PeriodTag(label: '⏰ ${sop.periodLabel}'),
                        ScoreStar(score: sop.avgScore),
                        if (sop.openIssuesCount > 0)
                          OpenIssueBadge(count: sop.openIssuesCount),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => openSheet(
                      context,
                      QuickExecuteSheet(sop: sop),
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 16),
                    label: const Text('去执行',
                        style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 执行舱顶部「深度专注番茄钟」入口卡：展示实时状态，点击进入专注页。
class _FocusLaunchCard extends StatelessWidget {
  const _FocusLaunchCard();

  @override
  Widget build(BuildContext context) {
    final timer = context.watch<TimerController>();
    final pomo = context.watch<PomodoroStore>();

    final String statusText;
    if (timer.isFocusing) {
      statusText = '专注中 · 剩余 ${formatDurationSec(timer.remainingSec)}';
    } else if (timer.isResting) {
      statusText = '休息中 · 剩余 ${formatDurationSec(timer.restRemainingSec)}';
    } else {
      final c = pomo.lastCategory;
      statusText =
          c == null ? '点击开始深度专注' : '${c.name} · ${c.defaultDurationMin} 分钟';
    }

    return Card(
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const FocusTimerScreen()),
        ),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.timer_outlined,
                    color: AppColors.primary, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '深度专注番茄钟',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusText,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
