// 模块用途: 新建 SOP 半屏表单（标题 / 分类 / 周期 / 每日执行 / 今日待执行 / 正文）。
// 输入: SopStore.categories 与用户输入；「每日执行」开关。
// 输出: 调用 SopStore.createSop 落库并关闭弹层；新 SOP 带 isDaily 标记。
// 状态文件: sop_flow.db（sops / sop_versions，经 SopStore 写入）。
// 调用方: sop_flow/lib/screens/library_screen.dart。
// 已知坑: 表单内 Switch 只改本地状态，提交时才落库；每日执行与「今日待执行」相互独立，不要互相覆盖。

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/sop_store.dart';
import '../theme/app_colors.dart';

/// 新建 SOP 半屏表单。
class NewSopSheet extends StatefulWidget {
  const NewSopSheet({super.key});

  @override
  State<NewSopSheet> createState() => _NewSopSheetState();
}

class _NewSopSheetState extends State<NewSopSheet> {
  final _titleCtrl = TextEditingController();
  late final TextEditingController _categoryCtrl;
  final _ruleCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  bool _isPeriodic = true;
  bool _isDaily = false;
  bool _isDueToday = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final store = context.read<SopStore>();
    _categoryCtrl =
        TextEditingController(text: store.categories.isEmpty ? '运营' : store.categories.first);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _categoryCtrl.dispose();
    _ruleCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  bool get _canSave =>
      _titleCtrl.text.trim().isNotEmpty && _contentCtrl.text.trim().isNotEmpty;

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    setState(() => _saving = true);
    final store = context.read<SopStore>();
    try {
      final sop = await store.createSop(
        title: _titleCtrl.text,
        category: _categoryCtrl.text,
        isPeriodic: _isPeriodic,
        periodicRule: _ruleCtrl.text,
        isDaily: _isDaily,
        isDueToday: _isDueToday,
        content: _contentCtrl.text,
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已创建「${sop.title}」')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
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
                Icon(Icons.add_circle_outline,
                    color: AppColors.primary, size: 20),
                SizedBox(width: 6),
                Text('新建 SOP',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 18),

            TextField(
              controller: _titleCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'SOP 名称'),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _categoryCtrl,
              decoration: const InputDecoration(hintText: '分类标签'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: store.categories
                  .map((c) => ActionChip(
                        label: Text(c),
                        onPressed: () =>
                            setState(() => _categoryCtrl.text = c),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 14),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('定期执行',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  Switch(
                    value: _isPeriodic,
                    activeTrackColor: AppColors.primary,
                    onChanged: (v) => setState(() => _isPeriodic = v),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              child: _isPeriodic
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: TextField(
                        controller: _ruleCtrl,
                        decoration: const InputDecoration(
                          hintText: '周期规则，如「每日 09:00」「每周五」',
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('每日执行',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                        SizedBox(height: 2),
                        Text('每天出现在执行舱，当天打卡后隐藏',
                            style: TextStyle(
                                fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  Switch(
                    value: _isDaily,
                    activeTrackColor: AppColors.primary,
                    onChanged: (v) => setState(() => _isDaily = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('今日待执行',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  Switch(
                    value: _isDueToday,
                    activeTrackColor: AppColors.primary,
                    onChanged: (v) => setState(() => _isDueToday = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            const Text('SOP 标准内容',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            TextField(
              controller: _contentCtrl,
              maxLines: 6,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '按步骤填写作业内容，每行一步…',
              ),
            ),
            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _canSave && !_saving ? _save : null,
                child: Text(_saving ? '创建中…' : '创建 SOP'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
