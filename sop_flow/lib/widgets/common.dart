// 模块用途: 通用 UI 组件与轻量交互辅助（胶囊、徽章、分区标题、数据块、空态、忽略确认弹窗）。
// 输入: 分类名 / 周期 / 分数 / 文案等展示参数；确认弹窗仅需 BuildContext。
// 输出: 可复用的 Widget；confirmIgnoreIssue 返回用户是否确认忽略问题。
// 状态文件: 无（纯展示组件，不直接读写数据库）。
// 调用方: LibraryScreen、RecordDetailScreen、ReviewDetailScreen、ReviewScreen、SopDetailScreen、TodayScreen、HistorySheets。
// 已知坑: confirmIgnoreIssue 返回 false 时调用方不得修改问题状态；忽略按钮应保持次要视觉权重。
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/format_utils.dart';

/// 分类胶囊（带分类专属色）。
class CategoryChip extends StatelessWidget {
  final String category;
  const CategoryChip(this.category, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.categoryColor(category);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        category,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 类型标签：定期 / 非定期。
class TypeTag extends StatelessWidget {
  final bool isPeriodic;
  const TypeTag({super.key, required this.isPeriodic});

  @override
  Widget build(BuildContext context) {
    final color = isPeriodic ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        isPeriodic ? '定期' : '非定期',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 待闭环问题角标（高对比度琥珀橙胶囊，数量为 0 时隐藏）。
class OpenIssueBadge extends StatelessWidget {
  final int count;
  final String suffix;
  const OpenIssueBadge({super.key, required this.count, this.suffix = '个待闭环'});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.amber,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.warning_amber_rounded,
              size: 13, color: Colors.white),
          const SizedBox(width: 3),
          Text(
            '$count $suffix',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// 已闭环微标（淡绿）。
class ResolvedBadge extends StatelessWidget {
  const ResolvedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.greenSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle, size: 13, color: AppColors.green),
          SizedBox(width: 3),
          Text(
            '已闭环',
            style: TextStyle(
              color: AppColors.green,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// 周期标签：⏰ 每日 09:00 / 触发执行。
class PeriodTag extends StatelessWidget {
  final String label;
  const PeriodTag({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.schedule, size: 13, color: AppColors.textSecondary),
        const SizedBox(width: 3),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// 历史均分：★ 4.5。
class ScoreStar extends StatelessWidget {
  final double score;
  const ScoreStar({super.key, required this.score});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 15, color: AppColors.amber),
        const SizedBox(width: 2),
        Text(
          formatScore(score),
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// 分区标题（带可选右侧动作）。
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const SectionHeader({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 看板顶部四宫格数据块。
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                if (onTap != null) ...[
                  const Spacer(),
                  const Icon(Icons.chevron_right,
                      size: 16, color: AppColors.textMuted),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 忽略待闭环问题的轻量二次确认；返回 true 表示确认忽略。
///
/// 仅用于防止误触，不承载重型流程：确认后由调用方执行 `SopStore.ignoreIssue`。
Future<bool> confirmIgnoreIssue(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('忽略该问题？'),
      content: const Text('忽略后将从待闭环列表移除，且不计入待闭环数量；不会生成版本或解决方案。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
          child: const Text('忽略'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 无数据占位。
class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyHint({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(icon, size: 40, color: AppColors.textMuted),
          const SizedBox(height: 10),
          Text(
            text,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
