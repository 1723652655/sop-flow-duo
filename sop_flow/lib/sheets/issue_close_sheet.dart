import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/issue.dart';
import '../models/sop.dart';
import '../models/sop_version.dart';
import '../providers/sop_store.dart';
import '../theme/app_colors.dart';

/// 问题闭环与版本升级弹窗。
///
/// 核心联动：勾选「同步修改 SOP 并升级版本」后，自动递增版本号、
/// 展开正文编辑器，并将解决方案写入 ChangeLog；保存时原子完成
/// 新版本快照 + 更新正文 + 问题置 resolved + 扣减待闭环计数。
class IssueCloseSheet extends StatefulWidget {
  final Issue issue;
  final Sop sop;
  const IssueCloseSheet({super.key, required this.issue, required this.sop});

  @override
  State<IssueCloseSheet> createState() => _IssueCloseSheetState();
}

class _IssueCloseSheetState extends State<IssueCloseSheet> {
  final _resolutionCtrl = TextEditingController();
  late TextEditingController _contentCtrl;
  bool _upgrade = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _contentCtrl = TextEditingController(text: widget.sop.content);
  }

  @override
  void dispose() {
    _resolutionCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  bool get _canSave {
    if (_resolutionCtrl.text.trim().isEmpty) return false;
    if (_upgrade && _contentCtrl.text.trim().isEmpty) return false;
    return true;
  }

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    setState(() => _saving = true);
    final store = context.read<SopStore>();
    try {
      await store.resolveIssue(
        issueId: widget.issue.id,
        resolution: _resolutionCtrl.text,
        upgradeVersion: _upgrade,
        newContent: _upgrade ? _contentCtrl.text : null,
        changeLog: _resolutionCtrl.text,
      );
      if (mounted) {
        Navigator.of(context).pop();
        final next = _upgrade
            ? bumpVersion(widget.sop.currentVersion)
            : null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next == null
                ? '问题已闭环'
                : '问题已闭环，SOP 已升级至 $next'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nextVersion = bumpVersion(widget.sop.currentVersion);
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
                Icon(Icons.task_alt_rounded, color: AppColors.primary, size: 20),
                SizedBox(width: 6),
                Text('问题闭环与版本升级',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amberSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.issue.description,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textPrimary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 18),

            const Text('解决方案说明 *',
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            TextField(
              controller: _resolutionCtrl,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '填写解决方案（将同步写入版本升级 ChangeLog）',
              ),
            ),
            const SizedBox(height: 16),

            // 核心联动开关
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.upgrade_rounded,
                      color: AppColors.primary, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '同步修改 SOP 并升级版本',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '${widget.sop.currentVersion} → $nextVersion',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Switch(
                    value: _upgrade,
                    activeTrackColor: AppColors.primary,
                    onChanged: (v) => setState(() => _upgrade = v),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              child: _upgrade
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SOP 正文（升级为 $nextVersion）',
                              style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 13)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _contentCtrl,
                            maxLines: 8,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              hintText: '编辑 SOP 标准作业内容…',
                              alignLabelWithHint: true,
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _canSave && !_saving ? _save : null,
                child: Text(_saving
                    ? '保存中…'
                    : _upgrade
                        ? '闭环并升级至 $nextVersion'
                        : '确认闭环'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
