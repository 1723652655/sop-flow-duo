import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/sop.dart';
import '../providers/sop_store.dart';
import '../sheets/category_manage_sheet.dart';
import '../sheets/new_sop_sheet.dart';
import '../theme/app_colors.dart';
import '../utils/sheets.dart';
import '../widgets/common.dart';
import 'sop_detail_screen.dart';

enum _TypeFilter { all, periodic, nonPeriodic }

/// SOP 库（底部导航第 2 个 Tab）：搜索 / 分类 / 类型 / 待闭环过滤 + 全量列表 +
/// 分类增删改 + 长按多选批量删除。
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _searchCtrl = TextEditingController();
  String? _category;
  _TypeFilter _type = _TypeFilter.all;
  bool _onlyOpen = false;

  bool _multiSelect = false;
  final Set<String> _selected = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Sop> _filtered(SopStore store) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return store.sops.where((s) {
      if (_category != null && s.category != _category) return false;
      if (_type == _TypeFilter.periodic && !s.isPeriodic) return false;
      if (_type == _TypeFilter.nonPeriodic && s.isPeriodic) return false;
      if (_onlyOpen && s.openIssuesCount == 0) return false;
      if (q.isNotEmpty &&
          !s.title.toLowerCase().contains(q) &&
          !s.content.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  void _enterMultiSelect(String id) {
    HapticFeedback.mediumImpact();
    setState(() {
      _multiSelect = true;
      _selected.add(id);
    });
  }

  void _toggle(String id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
      if (_selected.isEmpty) _multiSelect = false;
    });
  }

  void _selectAll(List<Sop> list) {
    setState(() {
      if (_selected.length == list.length) {
        _selected.clear();
        _multiSelect = false;
      } else {
        _selected.addAll(list.map((s) => s.id));
      }
    });
  }

  void _cancelMultiSelect() {
    setState(() {
      _multiSelect = false;
      _selected.clear();
    });
  }

  Future<void> _deleteSelected() async {
    final n = _selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除所选 SOP'),
        content: Text(
          '确定删除所选的 $n 个 SOP？其关联的历史版本、执行记录、问题与复盘将一并删除，且不可恢复。',
        ),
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
    if (confirmed != true || !mounted) return;

    await context.read<SopStore>().deleteSops(_selected.toList());
    if (!mounted) return;
    setState(() {
      _multiSelect = false;
      _selected.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已删除 $n 个 SOP')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final filtered = _filtered(store);

    return Scaffold(
      appBar: _multiSelect
          ? AppBar(
              title: Text('已选择 ${_selected.length} 项'),
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _cancelMultiSelect,
              ),
              actions: [
                TextButton(
                  onPressed: () => _selectAll(filtered),
                  child: Text(
                    _selected.length == filtered.length ? '取消全选' : '全选',
                    style: const TextStyle(
                        color: AppColors.primary, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: _cancelMultiSelect,
                  child: const Text('取消',
                      style: TextStyle(color: AppColors.textSecondary)),
                ),
              ],
            )
          : AppBar(title: const Text('SOP 库')),
      floatingActionButton: _multiSelect
          ? null
          : FloatingActionButton(
              onPressed: () => openSheet(context, const NewSopSheet()),
              tooltip: '新建 SOP',
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: _multiSelect ? _buildDeleteBar() : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索 SOP 标题或正文…',
                prefixIcon:
                    const Icon(Icons.search, color: AppColors.textMuted),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear,
                            color: AppColors.textMuted),
                        onPressed: () => setState(_searchCtrl.clear),
                      ),
              ),
            ),
          ),
          _ChipsRow(
            options: [null, ...store.categories],
            labelOf: (c) => c ?? '全部',
            selected: _category,
            onSelect: (c) => setState(() => _category = c),
            onManage: () => openSheet(context, const CategoryManageSheet()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                _TypeChip(
                  label: '全部',
                  selected: _type == _TypeFilter.all,
                  onTap: () => setState(() => _type = _TypeFilter.all),
                ),
                const SizedBox(width: 6),
                _TypeChip(
                  label: '定期',
                  selected: _type == _TypeFilter.periodic,
                  onTap: () => setState(() => _type = _TypeFilter.periodic),
                ),
                const SizedBox(width: 6),
                _TypeChip(
                  label: '非定期',
                  selected: _type == _TypeFilter.nonPeriodic,
                  onTap: () =>
                      setState(() => _type = _TypeFilter.nonPeriodic),
                ),
                const Spacer(),
                const Text('仅看待闭环',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(width: 4),
                Switch(
                  value: _onlyOpen,
                  activeTrackColor: AppColors.amber,
                  onChanged: (v) => setState(() => _onlyOpen = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const EmptyHint(
                    icon: Icons.search_off, text: '没有匹配的 SOP')
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                    itemCount: filtered.length,
                    itemBuilder: (context, i) {
                      final sop = filtered[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _LibraryItem(
                          sop: sop,
                          multiSelect: _multiSelect,
                          selected: _selected.contains(sop.id),
                          onTap: _multiSelect
                              ? () => _toggle(sop.id)
                              : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          SopDetailScreen(sopId: sop.id),
                                    ),
                                  ),
                          onLongPress: () => _enterMultiSelect(sop.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// 底部红色删除操作栏（多选模式）。
  Widget _buildDeleteBar() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.red,
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: _selected.isEmpty ? null : _deleteSelected,
            icon: const Icon(Icons.delete_outline),
            label: Text('删除所选 SOP (${_selected.length})'),
          ),
        ),
      ),
    );
  }
}

class _LibraryItem extends StatelessWidget {
  final Sop sop;
  final bool multiSelect;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  const _LibraryItem({
    required this.sop,
    required this.multiSelect,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ClipRect(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  width: multiSelect ? 36 : 0,
                  child: multiSelect
                      ? Checkbox(
                          value: selected,
                          activeColor: AppColors.primary,
                          onChanged: (_) => onTap(),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sop.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        CategoryChip(sop.category),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        TypeTag(isPeriodic: sop.isPeriodic),
                        const SizedBox(width: 8),
                        Text(
                          sop.currentVersion,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (sop.openIssuesCount > 0)
                _OpenCountBadge(count: sop.openIssuesCount)
              else
                const ResolvedBadge(),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenCountBadge extends StatelessWidget {
  final int count;
  const _OpenCountBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
            '待闭环: $count',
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

class _ChipsRow extends StatelessWidget {
  final List<String?> options;
  final String Function(String?) labelOf;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final VoidCallback onManage;
  const _ChipsRow({
    required this.options,
    required this.labelOf,
    required this.selected,
    required this.onSelect,
    required this.onManage,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          ...options.map((o) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(labelOf(o)),
                  selected: selected == o,
                  onSelected: (_) => onSelect(o),
                ),
              )),
          // 末尾固定分类管理入口
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: InkWell(
              onTap: onManage,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tune, size: 15, color: AppColors.primary),
                    SizedBox(width: 4),
                    Text(
                      '分类管理',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

class _TypeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _TypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
