// 模块用途: 专注开始 / 中途切换时的 SOP 选择弹层，顶部固定「自由专注」入口。
// 输入: SopStore 的 SOP 与分类缓存；构造参数 title 控制标题。
// 输出: SopPickResult（bound 具体 SOP / free 自由专注）；用户取消时返回 null。
// 状态文件: 无（只读内存缓存，不落盘）。
// 调用方: FocusTimerScreen（开始专注与中途切换）。
// 已知坑: 不能用 null 同时表示「取消」和「自由专注」，必须用 SopPickResult 区分；自由入口必须固定在最顶部，不能被分类筛选隐藏。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/sop.dart';
import '../../providers/sop_store.dart';
import '../../theme/app_colors.dart';

/// SOP 选择结果：区分「选了某个 SOP」与「明确选择自由专注」。
/// 弹层被取消时返回 null。
class SopPickResult {
  final Sop? sop;
  const SopPickResult.free() : sop = null;
  const SopPickResult.bound(this.sop);
  bool get isFree => sop == null;
}

/// 开始专注前的 SOP 选择 BottomSheet：顶部分类筛选胶囊 + 全量 SOP 列表，
/// is_due_today 的 SOP 置顶并标注「今日待办」。点击某项返回 [SopPickResult] 并开始倒计时。
class SopPickerSheet extends StatefulWidget {
  final String title;
  const SopPickerSheet({super.key, this.title = '选择 SOP 开始专注'});
  @override
  State<SopPickerSheet> createState() => _SopPickerSheetState();
}

class _SopPickerSheetState extends State<SopPickerSheet> {
  String? _category; // null 表示「全部」

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final filtered = store.sops
        .where((s) => _category == null || s.category == _category)
        .toList()
      ..sort((a, b) {
        final ad = a.isDueToday ? 0 : 1;
        final bd = b.isDueToday ? 0 : 1;
        if (ad != bd) return ad - bd;
        return a.title.compareTo(b.title);
      });

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
      // 透明 Material 作为 ListTile 最近的 Material，承载 ink splash；
      // 放在 DecoratedBox 内部，避免 debug 断言 "ListTile ... may be invisible"。
      child: Material(type: MaterialType.transparency, child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.self_improvement,
                  size: 18, color: AppColors.primary),
            ),
            title: const Text('不绑定 SOP（自由专注）',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('本轮不挂载 SOP 执行记录',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            onTap: () => Navigator.of(context).pop(const SopPickResult.free()),
          ),
          const Divider(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _filterChip('全部', _category == null,
                    () => setState(() => _category = null)),
                ...store.categories.map((c) => _filterChip(
                    c, _category == c, () => setState(() => _category = c))),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: store.sops.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('暂无 SOP，请先到「SOP 库」创建',
                        style: TextStyle(color: AppColors.textSecondary)),
                  )
                : filtered.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('该分类下暂无 SOP',
                            style: TextStyle(color: AppColors.textSecondary)),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: filtered.map(_item).toList(),
                      ),
          ),
        ],
      )),
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _item(Sop s) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: s.isDueToday
              ? AppColors.amber.withValues(alpha: 0.15)
              : AppColors.primarySoft,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          s.isDueToday ? Icons.event_available : Icons.description_outlined,
          size: 18,
          color: s.isDueToday ? AppColors.amber : AppColors.primary,
        ),
      ),
      title: Text(s.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(s.category,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
      trailing: s.isDueToday
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.amber,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('今日待办',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700)),
            )
          : null,
      onTap: () => Navigator.of(context).pop(SopPickResult.bound(s)),
    );
  }
}
