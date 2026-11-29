import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/custom_tag.dart';
import '../../providers/pomodoro_store.dart';
import '../../utils/color_utils.dart';

/// 体感标签管理：增删改与归档。
class TagManageSheet extends StatefulWidget {
  const TagManageSheet({super.key});

  @override
  State<TagManageSheet> createState() => _TagManageSheetState();
}

class _TagManageSheetState extends State<TagManageSheet> {
  Future<_TagEditResult?> _showEditDialog({CustomTag? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    var polarity = existing?.polarity ?? TagPolarity.pos;
    return showDialog<_TagEditResult>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(existing == null ? '新增标签' : '编辑标签'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(hintText: '标签名称'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: TagPolarity.all.map((p) {
                  final color = polarityColor(p);
                  final selected = polarity == p;
                  return ChoiceChip(
                    label: Text(TagPolarity.label(p)),
                    selected: selected,
                    selectedColor: color.withValues(alpha: 0.25),
                    onSelected: (_) => setState(() => polarity = p),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                Navigator.pop(
                  ctx,
                  _TagEditResult(name: name, polarity: polarity),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add() async {
    final app = context.read<PomodoroStore>();
    final r = await _showEditDialog();
    if (r != null) await app.addTag(r.name, r.polarity);
  }

  Future<void> _edit(CustomTag tag) async {
    final app = context.read<PomodoroStore>();
    final r = await _showEditDialog(existing: tag);
    if (r != null) {
      await app
          .updateTagInfo(tag.copyWith(name: r.name, polarity: r.polarity));
    }
  }

  Future<void> _archive(CustomTag tag) async {
    final app = context.read<PomodoroStore>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('归档标签'),
        content: Text('归档「${tag.name}」后不再出现在结算弹窗，历史卡片不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('归档'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await app.archiveTag(tag.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<PomodoroStore>();
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) => Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('体感标签管理',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  IconButton.filledTonal(
                    onPressed: _add,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            Expanded(
              child: app.tags.isEmpty
                  ? const Center(child: Text('暂无标签'))
                  : ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: app.tags.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final t = app.tags[i];
                        final color = polarityColor(t.polarity);
                        return ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          leading: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                                color: color, shape: BoxShape.circle),
                          ),
                          title: Text(t.name,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '${TagPolarity.label(t.polarity)} · 使用 ${t.useCount} 次',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                onPressed: () => _edit(t),
                                icon: const Icon(Icons.edit_outlined, size: 20),
                              ),
                              IconButton(
                                onPressed: () => _archive(t),
                                icon: const Icon(Icons.archive_outlined,
                                    size: 20),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagEditResult {
  final String name;
  final String polarity;

  const _TagEditResult({required this.name, required this.polarity});
}
