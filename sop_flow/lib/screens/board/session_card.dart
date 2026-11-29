// 模块用途: 看板「精力·番茄」卡片：极简聚合信息 + 任务序列胶囊 + 手风琴执行明细。
// 输入: Session 聚合卡片、已按 executedAt 升序的 ExecutionRecord 列表、sopId→标题解析函数、记录点击与自由专注编辑回调。
// 输出: SessionCard UI；点击明细记录行回调 onRecordTap，点击无记录卡片回调 onFreeEdit。
// 状态文件: 无（数据由 BoardScreen 经 PomodoroStore / SopStore 注入）。
// 调用方: BoardScreen。
// 已知坑: 明细内层记录的 InkWell 必须独立命中，避免冒泡触发外层卡片收起；records 为空时点击卡片走 onFreeEdit，不进入手风琴。
import 'package:flutter/material.dart';

import '../../models/execution_record.dart';
import '../../models/session.dart';
import '../../theme/app_colors.dart';
import '../../utils/color_utils.dart';
import '../../utils/format_utils.dart';

/// 番茄钟历史卡片：日期 + 起止时间 + 总时长 + 聚合精力/舒适度，
/// 下方以胶囊展示本次执行过的 SOP 序列（无记录显示「自由专注」），
/// 点击卡片展开手风琴明细，逐条展示可点击编辑的 ExecutionRecord。
class SessionCard extends StatefulWidget {
  final Session session;

  /// 已按 executedAt 升序排好的执行记录（同一 SOP 重复执行会重复出现）。
  final List<ExecutionRecord> records;
  final String Function(String sopId) sopTitleOf;
  final ValueChanged<ExecutionRecord> onRecordTap;

  /// 无执行记录（纯自由专注）时点击卡片的回调。
  final VoidCallback onFreeEdit;

  const SessionCard({
    super.key,
    required this.session,
    required this.records,
    required this.sopTitleOf,
    required this.onRecordTap,
    required this.onFreeEdit,
  });

  @override
  State<SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends State<SessionCard> {
  bool _expanded = false;

  bool get _hasRecords => widget.records.isNotEmpty;

  void _handleCardTap() {
    if (_hasRecords) {
      setState(() => _expanded = !_expanded);
    } else {
      widget.onFreeEdit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = widget.session;
    final energy = session.energyScore;
    final comfort = session.comfortScore;
    final freeNote = session.note.trim();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _handleCardTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: energyColor(energy)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(context, scheme, session),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _MetricText(
                            label: '总时长',
                            value: formatDurationSec(session.actualDurationSec),
                          ),
                          _MetricText(
                            label: '精力',
                            value: '${stars(energy)} ($energy/5)',
                          ),
                          _MetricText(
                            label: '舒适度',
                            value: comfort == null
                                ? '—'
                                : '${stars(comfort)} ($comfort/5)',
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _buildSequence(),
                      if (!_hasRecords && freeNote.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          freeNote,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (_hasRecords)
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeInOut,
                          child: _expanded
                              ? ClipRect(child: _buildDetails(context, scheme))
                              : const SizedBox(
                                  width: double.infinity,
                                  height: 0,
                                ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ColorScheme scheme,
    Session session,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dateToCn(session.startTime),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                '${timeToHHMM(session.startTime)} - '
                '${timeToHHMM(session.endTime)}',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (!session.isCompleted) ...[
          const Text(
            '⏹ 中止',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFFE67E22),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 4),
        ],
        if (_hasRecords)
          AnimatedRotation(
            turns: _expanded ? 0.5 : 0,
            duration: const Duration(milliseconds: 220),
            child: Icon(
              Icons.expand_more,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _buildSequence() {
    final labels = _hasRecords
        ? widget.records.map((r) {
            final title = widget.sopTitleOf(r.sopId).trim();
            return title.isEmpty ? '未知 SOP' : title;
          }).toList()
        : const ['自由专注'];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: labels.map((label) => _SequenceChip(label: label)).toList(),
    );
  }

  Widget _buildDetails(BuildContext context, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, color: scheme.outlineVariant),
          for (var i = 0; i < widget.records.length; i++)
            _RecordRow(
              index: i,
              record: widget.records[i],
              title: widget.sopTitleOf(widget.records[i].sopId).trim(),
              onTap: () => widget.onRecordTap(widget.records[i]),
            ),
          const SizedBox(height: 4),
          Text(
            '共 ${widget.records.length} 段',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _MetricText extends StatelessWidget {
  final String label;
  final String value;

  const _MetricText({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          TextSpan(
            text: value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
      style: const TextStyle(fontSize: 12),
    );
  }
}

class _SequenceChip extends StatelessWidget {
  final String label;

  const _SequenceChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  final int index;
  final ExecutionRecord record;
  final String title;
  final VoidCallback onTap;

  const _RecordRow({
    required this.index,
    required this.record,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final energy = record.energyScore;
    final comfort = record.comfortScore;
    final note = record.note?.trim() ?? '';
    final quality = record.qualityLabel;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${index + 1}. ',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Text(
                    title.isEmpty ? '未知 SOP' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  record.durationSec > 0
                      ? formatDurationSec(record.durationSec)
                      : '—',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (quality != null && quality.isNotEmpty)
                  _QualityChip(label: quality)
                else
                  Text(
                    '评分 ${record.score.toStringAsFixed(1)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                Text(
                  energy == null
                      ? '精力 —'
                      : '精力 ${stars(energy)} ($energy/5)',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  comfort == null
                      ? '舒适度 —'
                      : '舒适度 ${stars(comfort)} ($comfort/5)',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            if (record.tagsSnapshot.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: record.tagsSnapshot
                    .map((tag) => _TagChip(
                          name: tag.name,
                          polarity: tag.polarity,
                        ))
                    .toList(),
              ),
            ],
            if (note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                note,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QualityChip extends StatelessWidget {
  final String label;

  const _QualityChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.qualityColor(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final String name;
  final String polarity;

  const _TagChip({required this.name, required this.polarity});

  @override
  Widget build(BuildContext context) {
    final color = polarityColor(polarity);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        name,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
