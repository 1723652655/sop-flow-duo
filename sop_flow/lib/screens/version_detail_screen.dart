import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/sop_store.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';

/// 历史版本快照详情：完整正文 + 升级原因 + 创建时间 + 恢复为最新版。
class VersionDetailScreen extends StatefulWidget {
  final String versionId;
  const VersionDetailScreen({super.key, required this.versionId});

  @override
  State<VersionDetailScreen> createState() => _VersionDetailScreenState();
}

class _VersionDetailScreenState extends State<VersionDetailScreen> {
  bool _restoring = false;

  Future<void> _restore(String sopId, String versionNumber) async {
    if (_restoring) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复为最新版'),
        content: Text('将以 $versionNumber 的内容生成新版本并设为当前版本，原历史记录保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _restoring = true);
    await context.read<SopStore>().restoreVersion(widget.versionId);
    if (mounted) {
      setState(() => _restoring = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已恢复该版本为最新版')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    final version = store.versionById(widget.versionId);
    if (version == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('版本快照')),
        body: const Center(
          child: Text('版本不存在', style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }

    final sop = store.sopById(version.sopId);
    final isCurrent = sop != null && sop.currentVersion == version.versionNumber;

    return Scaffold(
      appBar: AppBar(title: Text(version.versionNumber)),
      floatingActionButton: isCurrent
          ? null
          : FloatingActionButton.extended(
              onPressed: _restoring
                  ? null
                  : () => _restore(version.sopId, version.versionNumber),
              icon: _restoring
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.restore_rounded),
              label: Text(_restoring ? '恢复中…' : '恢复为最新版'),
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? AppColors.greenSoft
                              : AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isCurrent ? '当前版本' : version.versionNumber,
                          style: TextStyle(
                            color: isCurrent
                                ? AppColors.green
                                : AppColors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        dateTimeToShort(version.createdAt),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  if (version.changeLog.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('升级说明',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary)),
                          const SizedBox(height: 4),
                          Text(
                            version.changeLog,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text('完整正文',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _ContentView(content: version.content),
            ),
          ),
        ],
      ),
    );
  }
}

/// 与看板模块 D 一致的步骤渲染。
class _ContentView extends StatelessWidget {
  final String content;
  const _ContentView({required this.content});

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final stepRe = RegExp(r'^(\d+)[.、]\s*(.*)$');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == lines.length - 1 ? 0 : 10),
            child: _renderLine(context, lines[i], stepRe),
          ),
      ],
    );
  }

  Widget _renderLine(BuildContext context, String line, RegExp stepRe) {
    final m = stepRe.firstMatch(line);
    if (m == null) {
      if (line.trim().isEmpty) return const SizedBox.shrink();
      return Text(
        line,
        style: const TextStyle(
          fontSize: 14,
          color: AppColors.textPrimary,
          height: 1.6,
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            m.group(1)!,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            m.group(2)!,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textPrimary,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
