import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/execution_record.dart';
import '../models/review_note.dart';
import '../providers/sop_store.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';
import '../widgets/common.dart';
import 'sop_detail_screen.dart';

/// 复盘全文详情：沉浸式阅读 + 所属 SOP 跳转 + 关联执行评分 + 编辑/删除。
class ReviewDetailScreen extends StatefulWidget {
  final String noteId;
  const ReviewDetailScreen({super.key, required this.noteId});

  @override
  State<ReviewDetailScreen> createState() => _ReviewDetailScreenState();
}

class _ReviewDetailScreenState extends State<ReviewDetailScreen> {
  bool _deleting = false;

  Future<void> _edit(ReviewNote note) async {
    final titleCtrl = TextEditingController(text: note.title ?? '');
    final contentCtrl = TextEditingController(text: note.content);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑复盘'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(hintText: '标题（可留空自动生成）'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: contentCtrl,
                maxLines: 8,
                decoration: const InputDecoration(hintText: '复盘正文'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (contentCtrl.text.trim().isEmpty) return;
    await context.read<SopStore>().updateReviewNote(
          id: note.id,
          title: titleCtrl.text.trim().isEmpty ? null : titleCtrl.text.trim(),
          content: contentCtrl.text,
        );
  }

  Future<void> _delete(ReviewNote note) async {
    if (_deleting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除复盘'),
        content: const Text('确定删除这篇复盘？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
    await context.read<SopStore>().deleteReviewNote(note.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    ReviewNote? note;
    for (final n in store.notes) {
      if (n.id == widget.noteId) {
        note = n;
        break;
      }
    }
    if (note == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('复盘')),
        body: const Center(
          child: Text('复盘不存在', style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }
    final current = note;

    final sop = store.sopById(note.sopId);
    ExecutionRecord? record;
    if (note.executionId != null) {
      for (final r in store.recordsOf(note.sopId)) {
        if (r.id == note.executionId) {
          record = r;
          break;
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('复盘详情'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined, color: AppColors.textSecondary),
            tooltip: '编辑',
            onPressed: () => _edit(current),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: AppColors.red),
            tooltip: '删除',
            onPressed: () => _delete(current),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    note.displayTitle,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (sop != null)
                        InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  SopDetailScreen(sopId: sop.id),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CategoryChip(sop.category),
                              const SizedBox(width: 6),
                              Text(
                                sop.title,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Icon(Icons.chevron_right,
                                  size: 16, color: AppColors.primary),
                            ],
                          ),
                        ),
                      const Text('·',
                          style: TextStyle(color: AppColors.textMuted)),
                      Text(
                        dateTimeToShort(note.createdAt),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  if (record != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.scoreColor(record.score)
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star_rounded,
                              size: 16, color: AppColors.amber),
                          const SizedBox(width: 4),
                          Text(
                            '关联执行 ${formatScore(record.score)} 分',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors
                                  .scoreColor(record.score),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 16),
                  Text(
                    note.content,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textPrimary,
                      height: 1.75,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
