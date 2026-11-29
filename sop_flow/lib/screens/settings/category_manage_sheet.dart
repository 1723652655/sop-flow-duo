import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../db/database_helper.dart';
import '../../models/category.dart';
import '../../providers/pomodoro_store.dart';
import '../../theme/category_palette.dart';
import '../../utils/color_utils.dart';

/// 任务分类管理：增删改与归档。
class CategoryManageSheet extends StatefulWidget {
  const CategoryManageSheet({super.key});

  @override
  State<CategoryManageSheet> createState() => _CategoryManageSheetState();
}

class _CategoryManageSheetState extends State<CategoryManageSheet> {
  bool _editing = false;
  String? _editingId;
  final TextEditingController _nameCtrl = TextEditingController();
  int _duration = 40;
  String _colorHex = categoryPalette.first;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _openAdd() {
    setState(() {
      _editing = true;
      _editingId = null;
      _nameCtrl.clear();
      _duration = 40;
      _colorHex = categoryPalette.first;
    });
  }

  void _openEdit(Category c) {
    setState(() {
      _editing = true;
      _editingId = c.id;
      _nameCtrl.text = c.name;
      _duration = c.defaultDurationMin;
      _colorHex = c.colorHex;
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final app = context.read<PomodoroStore>();
    if (_editingId == null) {
      await app.addCategory(name, _colorHex, _duration);
    } else {
      final c = app.categories.firstWhere((e) => e.id == _editingId);
      await app.updateCategory(c.copyWith(
        name: name,
        colorHex: _colorHex,
        defaultDurationMin: _duration,
      ));
    }
    if (mounted) setState(() => _editing = false);
  }

  Future<void> _archive(Category c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('归档分类'),
        content: Text('归档「${c.name}」后不再出现在计时页，历史卡片不受影响。'),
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
      if (!mounted) return;
      await context.read<PomodoroStore>().archiveCategory(c.id);
    }
  }

  /// 删除分类：与 SOP 侧走同一个数据库事务，引用统一归入「未分类」。
  Future<void> _delete(Category c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除分类'),
        content: Text('删除「${c.name}」后将归入「未分类」，SOP 与番茄记录都会同步调整。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    await context.read<PomodoroStore>().deleteCategory(c.id);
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
                    child: Text('任务分类管理',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  IconButton.filledTonal(
                    onPressed: _openAdd,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  if (_editing) _editForm(context),
                  ...app.categories.map((c) => _row(context, c)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editForm(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '分类名称'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('默认专注时长',
                    style: Theme.of(context).textTheme.bodyMedium),
                const Spacer(),
                IconButton.filledTonal(
                  onPressed: () =>
                      setState(() => _duration = (_duration - 5).clamp(5, 240)),
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    '$_duration min',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: () =>
                      setState(() => _duration = (_duration + 5).clamp(5, 240)),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('颜色', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: categoryPalette.map((hex) {
                final color = parseHex(hex);
                final selected = _colorHex == hex;
                return GestureDetector(
                  onTap: () => setState(() => _colorHex = hex),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.onSurface
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: selected
                        ? Icon(Icons.check, size: 18, color: onColor(color))
                        : null,
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() => _editing = false),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _save,
                    child: Text(_editingId == null ? '添加' : '保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, Category c) {
    final color = parseHex(c.colorHex);
    // 系统兜底分类禁止改名 / 改色 / 归档 / 删除。
    final locked = c.id == DatabaseHelper.uncategorizedCategoryId ||
        c.name == DatabaseHelper.uncategorizedCategoryName;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        locked ? '系统兜底分类' : '默认 ${c.defaultDurationMin} 分钟',
      ),
      trailing: locked
          ? Icon(
              Icons.lock_outline,
              size: 18,
              color: Theme.of(context).colorScheme.outline,
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => _openEdit(c),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: '编辑',
                ),
                IconButton(
                  onPressed: () => _archive(c),
                  icon: const Icon(Icons.archive_outlined, size: 20),
                  tooltip: '归档',
                ),
                IconButton(
                  onPressed: () => _delete(c),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  tooltip: '删除',
                ),
              ],
            ),
    );
  }
}
