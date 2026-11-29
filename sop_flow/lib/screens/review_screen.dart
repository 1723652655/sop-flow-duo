// 模块用途: 双维看板「问题·复盘」维度：待闭环问题池与复盘归档流。
// 输入: SopStore.allOpenIssues / allNotes / sopById。
// 输出: 问题卡片（去闭环 / 忽略）与复盘卡片；忽略操作调用 SopStore.ignoreIssue。
// 状态文件: 无（只读 Provider 内存状态，写操作经 SopStore 落库）。
// 调用方: sop_flow/lib/screens/dashboard_screen.dart。
// 已知坑: 问题池只遍历 open；忽略入口须保持低对比度 TextButton，不得抢占「去闭环」主按钮焦点。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/sop_store.dart';
import '../sheets/issue_close_sheet.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';
import '../utils/sheets.dart';
import '../widgets/common.dart';
import 'review_detail_screen.dart';

/// 双维看板 · 问题与复盘维度：待闭环问题池 / 复盘归档流。
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  int _segment = 0;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                label: Text('待闭环问题池'),
                icon: Icon(Icons.warning_amber_rounded, size: 18),
              ),
              ButtonSegment(
                value: 1,
                label: Text('复盘归档流'),
                icon: Icon(Icons.timeline, size: 18),
              ),
            ],
            selected: {_segment},
            onSelectionChanged: (s) => setState(() => _segment = s.first),
          ),
        ),
        Expanded(
          child: _segment == 0
              ? _IssuePool(store: store)
              : _ReviewTimeline(store: store),
        ),
      ],
    );
  }
}

/// 问题池：聚合所有 SOP 的 open 问题，按时间倒序。
class _IssuePool extends StatelessWidget {
  final SopStore store;
  const _IssuePool({required this.store});

  @override
  Widget build(BuildContext context) {
    final issues = store.allOpenIssues;
    if (issues.isEmpty) {
      return const EmptyHint(
        icon: Icons.check_circle_outline,
        text: '所有问题均已闭环',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: issues.length,
      itemBuilder: (context, i) {
        final issue = issues[i];
        final sop = store.sopById(issue.sopId);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (sop != null) ...[
                      CategoryChip(sop.category),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sop.title,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    Text(
                      dateTimeToShort(issue.createdAt),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  issue.description,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.amber,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              size: 13, color: Colors.white),
                          SizedBox(width: 3),
                          Text(
                            '待闭环',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _ignoreIssue(context, issue.id),
                      icon: const Icon(Icons.visibility_off_outlined, size: 16),
                      label: const Text('忽略'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      onPressed: sop == null
                          ? null
                          : () => openSheet(
                                context,
                                IssueCloseSheet(issue: issue, sop: sop),
                              ),
                      icon: const Icon(Icons.task_alt, size: 18),
                      label: const Text('去闭环'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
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

/// 复盘归档流：呼吸感单列卡片流，正文严格 3 行缩略，点击进入沉浸式详情。
class _ReviewTimeline extends StatelessWidget {
  final SopStore store;
  const _ReviewTimeline({required this.store});

  @override
  Widget build(BuildContext context) {
    final notes = store.allNotes;
    if (notes.isEmpty) {
      return const EmptyHint(icon: Icons.edit_note, text: '暂无复盘记录');
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: notes.length,
      itemBuilder: (context, i) {
        final note = notes[i];
        final sop = store.sopById(note.sopId);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ReviewDetailScreen(noteId: note.id),
                ),
              ),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (sop != null) ...[
                          CategoryChip(sop.category),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              sop.title,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ] else
                          const Spacer(),
                        Text(
                          dateTimeToShort(note.createdAt),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      note.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      note.content,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
