import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sop.dart';
import '../models/sop_version.dart';
import '../providers/sop_store.dart';
import '../screens/record_detail_screen.dart';
import '../screens/review_detail_screen.dart';
import '../screens/version_detail_screen.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';
import '../widgets/common.dart';

/// 历史版本抽屉：查看所有版本快照与变更说明。
class VersionSheet extends StatelessWidget {
  final Sop sop;
  const VersionSheet({super.key, required this.sop});

  @override
  Widget build(BuildContext context) {
    final versions = context.watch<SopStore>().versionsOf(sop.id);
    return _SheetScaffold(
      title: '历史版本',
      trailing: Text(
        '当前 ${sop.currentVersion}',
        style: const TextStyle(
            color: AppColors.primary,
            fontSize: 13,
            fontWeight: FontWeight.w700),
      ),
      child: versions.isEmpty
          ? const EmptyHint(
              icon: Icons.history, text: '暂无历史版本')
          : ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: versions.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, i) {
                final v = versions[i];
                final isCurrent = v.versionNumber == sop.currentVersion;
                return InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => VersionDetailScreen(versionId: v.id),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? AppColors.primarySoft
                              : AppColors.background,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          v.versionNumber,
                          style: TextStyle(
                            color: isCurrent
                                ? AppColors.primary
                                : AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (v.changeLog.isNotEmpty)
                              Text(
                                v.changeLog,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                  height: 1.4,
                                ),
                              ),
                            const SizedBox(height: 2),
                            Text(
                              dateTimeToShort(v.createdAt),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right,
                          size: 18, color: AppColors.textMuted),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// 历史执行记录流水列表。
class RecordsSheet extends StatelessWidget {
  final Sop sop;
  const RecordsSheet({super.key, required this.sop});

  @override
  Widget build(BuildContext context) {
    final records = context.watch<SopStore>().recordsOf(sop.id);
    return _SheetScaffold(
      title: '历史执行记录',
      trailing: Text(
        '共 ${records.length} 次',
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      ),
      child: records.isEmpty
          ? const EmptyHint(icon: Icons.playlist_add_check, text: '暂无执行记录')
          : ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: records.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, i) {
                final r = records[i];
                final label = r.qualityLabel ?? qualityFromScore(r.score);
                final color = AppColors.qualityColor(label);
                return InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RecordDetailScreen(recordId: r.id),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  r.versionNumber,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    dateTimeToShort(r.executedAt),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (r.note != null && r.note!.isNotEmpty)
                              Text(
                                r.note!,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right,
                          size: 18, color: AppColors.textMuted),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// 关联复盘文本列表（含「写复盘」）。
class NotesSheet extends StatefulWidget {
  final Sop sop;
  const NotesSheet({super.key, required this.sop});

  @override
  State<NotesSheet> createState() => _NotesSheetState();
}

class _NotesSheetState extends State<NotesSheet> {
  final _ctrl = TextEditingController();
  bool _composing = false;
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    await context.read<SopStore>().addReviewNote(
          sopId: widget.sop.id,
          content: text,
        );
    if (mounted) {
      setState(() {
        _saving = false;
        _composing = false;
        _ctrl.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final notes = context.watch<SopStore>().notesOf(widget.sop.id);
    return _SheetScaffold(
      title: '关联复盘',
      trailing: Text(
        '${notes.length} 篇',
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_composing)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _composing = true),
                icon: const Icon(Icons.edit_note, size: 18),
                label: const Text('写复盘'),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _ctrl,
                  maxLines: 3,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: '亮点 / 不足 / 改进计划…',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : _submit,
                        child: Text(_saving ? '保存中…' : '保存复盘'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () =>
                          setState(() => _composing = false),
                      child: const Text('取消'),
                    ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: 12),
          if (notes.isEmpty)
            const EmptyHint(icon: Icons.edit_note, text: '暂无复盘')
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: notes.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, i) {
                final n = notes[i];
                return InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReviewDetailScreen(noteId: n.id),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n.displayTitle,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        n.content,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        dateTimeToShort(n.createdAt),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// 编辑/升级版本（看板模块 D）。
class EditUpgradeSheet extends StatefulWidget {
  final Sop sop;
  const EditUpgradeSheet({super.key, required this.sop});

  @override
  State<EditUpgradeSheet> createState() => _EditUpgradeSheetState();
}

class _EditUpgradeSheetState extends State<EditUpgradeSheet> {
  late final TextEditingController _contentCtrl;
  final _logCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _contentCtrl = TextEditingController(text: widget.sop.content);
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    _logCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_contentCtrl.text.trim().isEmpty || _saving) return;
    setState(() => _saving = true);
    await context.read<SopStore>().upgradeSop(
          sopId: widget.sop.id,
          newContent: _contentCtrl.text,
          changeLog: _logCtrl.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final next = bumpVersion(widget.sop.currentVersion);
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
            Row(
              children: [
                const Icon(Icons.edit_rounded,
                    color: AppColors.primary, size: 20),
                const SizedBox(width: 6),
                const Text('编辑 / 升级版本',
                    style: TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(
                  '${widget.sop.currentVersion} → $next',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _contentCtrl,
              maxLines: 10,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: '编辑 SOP 标准作业内容…'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _logCtrl,
              decoration: const InputDecoration(hintText: '升级说明 / 修改原因（可选）'),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed:
                    _contentCtrl.text.trim().isEmpty || _saving ? null : _save,
                child: Text(_saving ? '保存中…' : '保存并升级至 $next'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 记问题（看板模块 C）。
class AddIssueSheet extends StatefulWidget {
  final Sop sop;
  const AddIssueSheet({super.key, required this.sop});

  @override
  State<AddIssueSheet> createState() => _AddIssueSheetState();
}

class _AddIssueSheetState extends State<AddIssueSheet> {
  final _ctrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_ctrl.text.trim().isEmpty || _saving) return;
    setState(() => _saving = true);
    await context.read<SopStore>().addIssue(
          sopId: widget.sop.id,
          description: _ctrl.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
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
              Icon(Icons.report_problem_outlined,
                  color: AppColors.amber, size: 20),
              SizedBox(width: 6),
              Text('记问题',
                  style:
                      TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _ctrl,
            maxLines: 4,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: '描述待闭环问题…',
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _ctrl.text.trim().isEmpty || _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '登记问题'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 底部弹层公共骨架（标题 + 可滚动内容）。
class _SheetScaffold extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;
  const _SheetScaffold({
    required this.title,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.6,
            ),
            child: SingleChildScrollView(child: child),
          ),
        ],
      ),
    );
  }
}
