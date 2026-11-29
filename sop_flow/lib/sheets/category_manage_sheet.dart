import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../db/database_helper.dart';
import '../models/category.dart';
import '../providers/sop_store.dart';
import '../theme/app_colors.dart';
import '../theme/category_palette.dart';
import '../utils/color_utils.dart';

/// 分类管理：新增 / 重命名 / 删除（含级联说明）。
class CategoryManageSheet extends StatefulWidget {
  const CategoryManageSheet({super.key});

  @override
  State<CategoryManageSheet> createState() => _CategoryManageSheetState();
}

class _CategoryManageSheetState extends State<CategoryManageSheet> {
  final _addCtrl = TextEditingController();

  @override
  void dispose() {
    _addCtrl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _addCtrl.text.trim();
    if (name.isEmpty) return;
    await context.read<SopStore>().addCategory(name);
    if (mounted) _addCtrl.clear();
  }

  Future<void> _rename(Category cat) async {
    final store = context.read<SopStore>();
    final ctrl = TextEditingController(text: cat.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名分类'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '新分类名称'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await store.renameCategory(cat.id, name);
  }

  Future<void> _pickColor(Category cat) async {
    final hex = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改分类颜色'),
        content: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: categoryPalette.map((item) {
            final color = parseHex(item);
            final selected =
                cat.colorHex.toUpperCase() == item.toUpperCase();
            return GestureDetector(
              onTap: () => Navigator.of(ctx).pop(item),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color:
                        selected ? AppColors.textPrimary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check, size: 18, color: onColor(color))
                    : null,
              ),
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (hex == null) return;
    if (!mounted) return;
    await context.read<SopStore>().updateCategoryColor(cat.id, hex);
  }

  Future<void> _delete(Category cat) async {
    final store = context.read<SopStore>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除分类'),
        content: Text('删除「${cat.name}」后将归入「未分类」，SOP 与番茄记录都会同步调整。'),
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
    if (ok != true) return;
    await store.deleteCategory(cat.id);
  }

  @override
  Widget build(BuildContext context) {
    final cats = context.watch<SopStore>().categoryModels;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Row(
            children: [
              Icon(Icons.sell_outlined, color: AppColors.primary, size: 20),
              SizedBox(width: 6),
              Text('分类管理',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 16),

          // 新增分类
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addCtrl,
                  onSubmitted: (_) => _add(),
                  decoration: const InputDecoration(hintText: '新增分类名称'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _add,
                icon: const Icon(Icons.add),
                tooltip: '添加',
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 分类列表
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.45,
            ),
            child: cats.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text('暂无分类',
                          style: TextStyle(color: AppColors.textSecondary)),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: cats.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, i) {
                      final c = cats[i];
                      // 系统兜底分类禁止改名 / 改色 / 删除。
                      final locked =
                          c.id == DatabaseHelper.uncategorizedCategoryId ||
                              c.name ==
                                  DatabaseHelper.uncategorizedCategoryName;
                      return Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: parseHex(c.colorHex),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              c.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (locked)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(Icons.lock_outline,
                                  size: 18, color: AppColors.textMuted),
                            )
                          else ...[
                            IconButton(
                              icon: const Icon(Icons.edit_outlined,
                                  size: 20, color: AppColors.textSecondary),
                              tooltip: '重命名',
                              onPressed: () => _rename(c),
                            ),
                            IconButton(
                              icon: const Icon(Icons.palette_outlined,
                                  size: 20, color: AppColors.textSecondary),
                              tooltip: '修改颜色',
                              onPressed: () => _pickColor(c),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  size: 20, color: AppColors.red),
                              tooltip: '删除',
                              onPressed: () => _delete(c),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
