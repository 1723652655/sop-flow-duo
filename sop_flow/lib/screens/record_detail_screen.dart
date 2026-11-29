// 模块用途: 单次执行记录详情：时间 / 版本 / 质量 / 精力舒适度 / 标签 / 时长 / 备注 / 衍生问题 / 关联复盘。
// 输入: recordId；SopStore 的 recordById / sopById / issuesOf / notesOf。
// 输出: 执行记录详情 UI；衍生问题按 open / resolved / ignored 分别渲染，缺失的新字段区块自动隐藏。
// 状态文件: 无（只读 Provider 内存状态）。
// 调用方: sop_flow/lib/sheets/history_sheets.dart（RecordsSheet）。
// 已知坑: 不能用 !isOpen 判定「已闭环」，ignored 必须显示为「已忽略」；历史记录 energy/comfort/tags 可能为空，不能显示 null。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/issue.dart';
import '../models/review_note.dart';
import '../models/session.dart';
import '../providers/sop_store.dart';
import '../theme/app_colors.dart';
import '../utils/color_utils.dart';
import '../utils/format_utils.dart';
import '../widgets/common.dart';
import 'review_detail_screen.dart';

/// 单次执行记录详情：精确时间 / 版本 / 评分 / 备注 / 衍生问题 / 关联复盘。
class RecordDetailScreen extends StatelessWidget {
  final String recordId;
  const RecordDetailScreen({super.key, required this.recordId});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final record = store.recordById(recordId);
    if (record == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('执行记录')),
        body: const Center(
          child: Text('记录不存在', style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }

    final sop = store.sopById(record.sopId);
    final label = record.qualityLabel ?? qualityFromScore(record.score);
    final color = AppColors.qualityColor(label);
    final derivedIssues =
        store.issuesOf(record.sopId).where((i) => i.executionId == record.id).toList();
    ReviewNote? linkedNote;
    for (final n in store.notesOf(record.sopId)) {
      if (n.executionId == record.id) {
        linkedNote = n;
        break;
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('执行记录详情')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (sop != null)
                              Text(
                                sop.title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            const SizedBox(height: 2),
                            Text(
                              '${dateTimeToShort(record.executedAt)} · ${record.versionNumber}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _InfoRow(label: '执行精确时间', value: dateTimeToShort(record.executedAt)),
                  _InfoRow(label: '使用的 SOP 版本', value: record.versionNumber),
                  _InfoRow(label: '完成情况', value: label),
                  if (record.energyScore != null || record.comfortScore != null)
                    _InfoRow(
                      label: '精力 / 舒适度',
                      value:
                          '${record.energyScore ?? '-'} / ${record.comfortScore ?? '-'}',
                    ),
                  if (record.durationSec > 0)
                    _InfoRow(
                        label: '执行时长',
                        value: formatDurationSec(record.durationSec)),
                  if (record.note != null && record.note!.isNotEmpty)
                    _InfoRow(label: '本次执行备注', value: record.note!),
                  if (record.tagsSnapshot.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(
                          width: 110,
                          child: Text(
                            '体感标签',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: record.tagsSnapshot
                                .map((t) => _TagChip(tag: t))
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          SectionHeader(title: '本次执行衍生问题 (${derivedIssues.length})'),
          const SizedBox(height: 10),
          if (derivedIssues.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('本次执行未衍生问题',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
            )
          else
            ...derivedIssues.map((issue) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _IssueRow(issue: issue),
                )),
          const SizedBox(height: 20),

          SectionHeader(title: '关联复盘'),
          const SizedBox(height: 10),
          if (linkedNote == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('本次执行未关联复盘',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
            )
          else
            Card(
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ReviewDetailScreen(noteId: linkedNote!.id),
                  ),
                ),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.edit_note, color: AppColors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          linkedNote.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right,
                          color: AppColors.textMuted, size: 20),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final TagSnapshot tag;
  const _TagChip({required this.tag});

  @override
  Widget build(BuildContext context) {
    final color = polarityColor(tag.polarity);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        tag.name,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IssueRow extends StatelessWidget {
  final Issue issue;
  const _IssueRow({required this.issue});

  @override
  Widget build(BuildContext context) {
    final isOpen = issue.isOpen;
    final isIgnored = issue.status == IssueStatus.ignored;
    final accent = isOpen
        ? AppColors.amber
        : isIgnored
            ? AppColors.textSecondary
            : AppColors.green;
    final background = isOpen
        ? AppColors.amberSoft
        : isIgnored
            ? AppColors.surface
            : AppColors.greenSoft;
    final icon = isOpen
        ? Icons.warning_amber_rounded
        : isIgnored
            ? Icons.visibility_off_outlined
            : Icons.check_circle;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  issue.description,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  issue.status.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
