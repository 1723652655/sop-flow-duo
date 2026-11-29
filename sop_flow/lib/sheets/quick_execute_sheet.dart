// 模块用途: SOP 快捷执行与打卡半屏抽屉（复用番茄结算表单）。
// 输入: 目标 Sop；SettleForm 的专注度 / 舒适度 / 完成质量 / 体感标签 / 复盘 / 问题。
// 输出: 调用 SopStore.recordExecution 单事务写入执行记录 + 衍生问题 + 复盘。
// 状态文件: sop_flow.db（execution_records / issues / review_notes）。
// 调用方: SopDetailScreen、TodayScreen。
// 已知坑: 表单体必须复用 SettleSheet 的 SettleForm，不要复制第二套；问题开关打开时描述不可为空。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sop.dart';
import '../providers/pomodoro_store.dart';
import '../providers/sop_store.dart';
import '../screens/focus_timer/settle_sheet.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';

/// 快捷执行与打卡半屏抽屉：与番茄结算同一套体感表单 + 衍生问题 + 顺手复盘。
class QuickExecuteSheet extends StatefulWidget {
  final Sop sop;
  const QuickExecuteSheet({super.key, required this.sop});

  @override
  State<QuickExecuteSheet> createState() => _QuickExecuteSheetState();
}

class _QuickExecuteSheetState extends State<QuickExecuteSheet> {
  Future<void> _save(SettleFormData data) async {
    final store = context.read<SopStore>();
    final review = data.reviewContent.trim();
    final problem = data.problemDesc.trim();
    await store.recordExecution(
      sopId: widget.sop.id,
      score: scoreFromQuality(data.qualityLabel),
      qualityLabel: data.qualityLabel,
      energyScore: data.energyScore,
      comfortScore: data.comfortScore,
      tagsSnapshot: data.tags,
      note: review.isEmpty ? null : review,
      reviewContent: review.isEmpty ? null : review,
      problemDesc: problem.isEmpty ? null : problem,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已记录本次执行 · ${data.qualityLabel}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pomo = context.watch<PomodoroStore>();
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
                const Icon(Icons.bolt_rounded,
                    color: AppColors.primary, size: 20),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '快捷执行与打卡',
                    style: TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  widget.sop.title,
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettleForm(
              availableTags: pomo.tags,
              onCreateTag: (name, polarity) => pomo.addTag(name, polarity),
              optionalFieldsAsToggles: true,
              submitLabel: '完成打卡',
              onSubmit: _save,
            ),
          ],
        ),
      ),
    );
  }
}
