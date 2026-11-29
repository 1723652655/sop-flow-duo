// 模块用途: 番茄结算面板与可复用结算表单（专注度 / 舒适度 / 完成质量 / 体感标签 / 复盘 / 问题）；simpleMode 提供纯番茄结算（仅精力/舒适度/整体备注）。
// 输入: SettleDraft 元信息、initial* 编辑初值、可用体感标签与新建标签回调；secondaryLabel 控制次要按钮文案。
// 输出: SettleResult / SettleFormData / SettleSkip；SettleForm 供番茄结算与 SOP 快捷执行两处复用同一套表单。
// 状态文件: 无（表单控件状态仅在内存，落库由调用方的 Store 完成）。
// 调用方: FocusTimerScreen、BoardScreen、QuickExecuteSheet。
// 已知坑: 快捷执行与结算必须复用本文件表单，别再复制第二套；历史记录无新字段时调用方要按 null 隐藏区块；secondaryLabel 用于中途/结束结算的「跳过」，simpleMode 仅供情况 C 纯番茄结算，QuickExecuteSheet 不传即维持原行为。
import 'package:flutter/material.dart';

import '../../models/custom_tag.dart';
import '../../models/session.dart';
import '../../theme/app_colors.dart';
import '../../utils/color_utils.dart';
import '../../utils/format_utils.dart';

/// 结算前由计时页拼装的一次专注快照。
class SettleDraft {
  final DateTime startTime;
  final DateTime endTime;
  final int plannedDurationMin;
  final int actualDurationSec;
  final SessionStatus status;
  final String? sopId;
  final String? sopTitle;
  final String categoryName;
  final String categoryColor;

  const SettleDraft({
    required this.startTime,
    required this.endTime,
    required this.plannedDurationMin,
    required this.actualDurationSec,
    required this.status,
    this.sopId,
    this.sopTitle,
    required this.categoryName,
    required this.categoryColor,
  });
}

/// 结算弹窗的提交结果（6 项，含体感标签快照）。
class SettleResult {
  final int energyScore; // 专注度 1~5
  final int comfortScore; // 舒适度 1~5
  final String qualityLabel; // 劣质/平庸/优秀
  final String reviewContent; // 简单复盘文本
  final String problemDesc; // 发现问题
  final List<TagSnapshot> tags; // 体感标签快照

  const SettleResult({
    required this.energyScore,
    required this.comfortScore,
    required this.qualityLabel,
    this.reviewContent = '',
    this.problemDesc = '',
    this.tags = const [],
  });
}

/// 可复用结算表单的提交值。
class SettleFormData {
  final int energyScore;
  final int comfortScore;
  final String qualityLabel;
  final String reviewContent;
  final String problemDesc;
  final List<TagSnapshot> tags;

  const SettleFormData({
    required this.energyScore,
    required this.comfortScore,
    required this.qualityLabel,
    this.reviewContent = '',
    this.problemDesc = '',
    this.tags = const [],
  });
}

/// 结算窗的次要出口：跳过 / 不记录当前段落。
class SettleSkip {
  const SettleSkip();
}

/// 结算表单 BottomSheet：专注度 / 舒适度 / 完成情况 / 体感标签 / 复盘 / 发现问题。
///
/// 既用于专注结束结算（默认值），也用于看板卡片的事后编辑（传入 initial* 值）。
class SettleSheet extends StatefulWidget {
  final SettleDraft draft;
  final int initialEnergy;
  final int? initialComfort;
  final String initialQuality;
  final String initialReview;
  final String initialProblem;
  final List<TagSnapshot> initialTags;
  final List<CustomTag> availableTags;
  final Future<CustomTag?> Function(String name, String polarity)? onCreateTag;
  final String title;
  final String submitLabel;
  final Future<void> Function()? onDelete;
  final String? secondaryLabel; // 非空时在提交按钮下方显示次要按钮
  final bool simpleMode;       // true = 纯番茄结算（仅精力/舒适度/整体备注）

  const SettleSheet({
    super.key,
    required this.draft,
    this.initialEnergy = 4,
    this.initialComfort,
    this.initialQuality = '平庸',
    this.initialReview = '',
    this.initialProblem = '',
    this.initialTags = const [],
    this.availableTags = const [],
    this.onCreateTag,
    this.title = '结算本次专注',
    this.submitLabel = '生成卡片并休息',
    this.onDelete,
    this.secondaryLabel,
    this.simpleMode = false,
  });

  @override
  State<SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<SettleSheet> {
  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除卡片'),
        content: const Text('确定删除这张番茄卡片吗？此操作不可撤销。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      Navigator.of(context).pop(); // 关闭结算弹层
      await widget.onDelete?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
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
            _buildMeta(draft),
            const SizedBox(height: 20),
            SettleForm(
              initialEnergy: widget.initialEnergy,
              initialComfort: widget.initialComfort,
              initialQuality: widget.initialQuality,
              initialReview: widget.initialReview,
              initialProblem: widget.initialProblem,
              initialTags: widget.initialTags,
              availableTags: widget.availableTags,
              onCreateTag: widget.onCreateTag,
              submitLabel: widget.submitLabel,
              simpleMode: widget.simpleMode,
              onDelete: widget.onDelete == null ? null : _confirmDelete,
              onSubmit: (data) async {
                Navigator.of(context).pop(SettleResult(
                  energyScore: data.energyScore,
                  comfortScore: data.comfortScore,
                  qualityLabel: data.qualityLabel,
                  reviewContent: data.reviewContent,
                  problemDesc: data.problemDesc,
                  tags: data.tags,
                ));
              },
            ),
            if (widget.secondaryLabel != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(const SettleSkip()),
                child: Text(widget.secondaryLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMeta(SettleDraft draft) {
    final isCompleted = draft.status == SessionStatus.completed;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _MetaChip(
          label: isCompleted ? '✅ 完成' : '⏹ 中止',
          color: isCompleted ? const Color(0xFF2ECC71) : const Color(0xFFE67E22),
        ),
        if (draft.sopTitle != null && draft.sopTitle!.isNotEmpty)
          _MetaChip(label: draft.sopTitle!, color: const Color(0xFF3B82F6)),
        _MetaChip(label: draft.categoryName, color: const Color(0xFF607D8B)),
        _MetaChip(
          label: '${timeToHHMM(draft.startTime)} - ${timeToHHMM(draft.endTime)}',
          color: const Color(0xFF607D8B),
        ),
        _MetaChip(
          label: '${draft.actualDurationSec ~/ 60}min',
          color: const Color(0xFF607D8B),
        ),
      ],
    );
  }
}

/// 结算表单体：番茄结算与 SOP 快捷执行共用。
///
/// [optionalFieldsAsToggles] 为 true 时，复盘 / 问题默认折叠为开关（快捷执行风格）；
/// 为 false 时始终展示两个输入框（番茄结算风格）。提交值统一为 [SettleFormData]。
class SettleForm extends StatefulWidget {
  final int initialEnergy;
  final int? initialComfort;
  final String initialQuality;
  final String initialReview;
  final String initialProblem;
  final List<TagSnapshot> initialTags;
  final List<CustomTag> availableTags;
  final Future<CustomTag?> Function(String name, String polarity)? onCreateTag;
  final bool optionalFieldsAsToggles;
  final bool simpleMode;
  final String submitLabel;
  final Future<void> Function(SettleFormData data)? onSubmit;
  final VoidCallback? onDelete;

  const SettleForm({
    super.key,
    this.initialEnergy = 4,
    this.initialComfort,
    this.initialQuality = '平庸',
    this.initialReview = '',
    this.initialProblem = '',
    this.initialTags = const [],
    this.availableTags = const [],
    this.onCreateTag,
    this.optionalFieldsAsToggles = false,
    this.simpleMode = false,
    this.submitLabel = '保存',
    this.onSubmit,
    this.onDelete,
  });

  @override
  State<SettleForm> createState() => _SettleFormState();
}

class _SettleFormState extends State<SettleForm> {
  static const _qualityLabels = ['劣质', '平庸', '优秀'];

  late int _energy;
  late int _comfort;
  late String _quality;
  late bool _reviewEnabled;
  late bool _problemEnabled;
  late final Set<String> _selectedTags;
  final Map<String, String> _tagPolarity = {};
  final TextEditingController _reviewCtrl = TextEditingController();
  final TextEditingController _problemCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _energy = widget.initialEnergy;
    _comfort = widget.initialComfort ?? 4;
    _quality = widget.initialQuality;
    _reviewCtrl.text = widget.initialReview;
    _problemCtrl.text = widget.initialProblem;
    _reviewEnabled = widget.initialReview.trim().isNotEmpty;
    _problemEnabled = widget.initialProblem.trim().isNotEmpty;
    _selectedTags = widget.initialTags.map((t) => t.name).toSet();
    for (final t in widget.initialTags) {
      _tagPolarity[t.name] = t.polarity;
    }
    for (final t in widget.availableTags) {
      _tagPolarity[t.name] = t.polarity;
    }
  }

  @override
  void didUpdateWidget(covariant SettleForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父层新建标签后刷新极性映射；已选集合保持不变。
    for (final t in widget.availableTags) {
      _tagPolarity[t.name] = t.polarity;
    }
  }

  @override
  void dispose() {
    _reviewCtrl.dispose();
    _problemCtrl.dispose();
    super.dispose();
  }

  bool get _canSubmit {
    if (_submitting) return false;
    if (widget.optionalFieldsAsToggles &&
        _problemEnabled &&
        _problemCtrl.text.trim().isEmpty) {
      return false;
    }
    return true;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() => _submitting = true);
    try {
      await widget.onSubmit?.call(SettleFormData(
        energyScore: _energy,
        comfortScore: _comfort,
        qualityLabel: _quality,
        reviewContent: (!widget.optionalFieldsAsToggles || _reviewEnabled)
            ? _reviewCtrl.text.trim()
            : '',
        problemDesc: (!widget.optionalFieldsAsToggles || _problemEnabled)
            ? _problemCtrl.text.trim()
            : '',
        tags: _selectedTags
            .map((name) => TagSnapshot(
                  name: name,
                  polarity: _tagPolarity[name] ?? 'neu',
                ))
            .toList(),
      ));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  List<_TagOption> get _tagOptions {
    final byName = <String, _TagOption>{};
    for (final t in widget.availableTags) {
      byName[t.name] = _TagOption(t.name, t.polarity);
    }
    // 历史快照中可能含已归档/已删除标签，仍需回显。
    for (final name in _selectedTags) {
      byName.putIfAbsent(
          name, () => _TagOption(name, _tagPolarity[name] ?? 'neu'));
    }
    return byName.values.toList();
  }

  Future<void> _createTag() async {
    final onCreateTag = widget.onCreateTag;
    if (onCreateTag == null) return;
    final spec = await _showNewTagDialog();
    if (spec == null) return;
    CustomTag? created;
    try {
      created = await onCreateTag(spec.name, spec.polarity);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('标签创建失败（可能已存在同名标签）')),
        );
      }
      return;
    }
    if (!mounted) return;
    final name = created?.name ?? spec.name;
    final polarity = created?.polarity ?? spec.polarity;
    setState(() {
      _tagPolarity[name] = polarity;
      _selectedTags.add(name);
    });
  }

  Future<_NewTagSpec?> _showNewTagDialog() async {
    final ctrl = TextEditingController();
    var polarity = TagPolarity.neu;
    final result = await showDialog<_NewTagSpec>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('新建体感标签'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(hintText: '例如：心流 / 疲惫 / 分心'),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: TagPolarity.all.map((p) {
                  final color = polarityColor(p);
                  return ChoiceChip(
                    label: Text(TagPolarity.label(p)),
                    selected: polarity == p,
                    showCheckmark: false,
                    selectedColor: color.withValues(alpha: 0.22),
                    labelStyle: TextStyle(
                      color: polarity == p ? color : AppColors.textSecondary,
                      fontWeight:
                          polarity == p ? FontWeight.w700 : FontWeight.w500,
                    ),
                    onSelected: (_) => setDialogState(() => polarity = p),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final name = ctrl.text.trim();
                if (name.isEmpty) return;
                Navigator.of(ctx).pop(_NewTagSpec(name, polarity));
              },
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('专注度', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _buildScoreSelector(
            value: _energy, onChanged: (v) => setState(() => _energy = v)),
        const SizedBox(height: 20),
        Text('舒适度', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _buildScoreSelector(
            value: _comfort, onChanged: (v) => setState(() => _comfort = v)),
        const SizedBox(height: 20),
        if (!widget.simpleMode) ...[
          Text('完成情况', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _buildQualitySelector(),
        ],
        if (!widget.simpleMode &&
            (_tagOptions.isNotEmpty || widget.onCreateTag != null)) ...[
          const SizedBox(height: 20),
          Text('体感标签（选填）', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _buildTagSelector(),
        ],
        const SizedBox(height: 20),
        if (widget.simpleMode) ...[
          Text('整体备注（选填）', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _buildReviewField(),
        ] else if (widget.optionalFieldsAsToggles) ...[
          _ToggleRow(
            icon: Icons.report_problem_outlined,
            label: '本次执行碰到问题？',
            value: _problemEnabled,
            activeColor: AppColors.amber,
            onChanged: (v) => setState(() => _problemEnabled = v),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: _problemEnabled
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _buildProblemField(),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: 12),
          _ToggleRow(
            icon: Icons.edit_note,
            label: '顺手写复盘',
            value: _reviewEnabled,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _reviewEnabled = v),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: _reviewEnabled
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _buildReviewField(),
                  )
                : const SizedBox.shrink(),
          ),
        ] else ...[
          Text('简单复盘（选填）', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _buildReviewField(),
          const SizedBox(height: 20),
          Text('发现问题（选填）', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _buildProblemField(),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: Text(_submitting ? '保存中…' : widget.submitLabel),
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: widget.onDelete,
            icon: const Icon(Icons.delete_outline, color: AppColors.red),
            label:
                const Text('删除卡片', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ],
    );
  }

  Widget _buildReviewField() {
    return TextField(
      controller: _reviewCtrl,
      maxLines: 3,
      minLines: 2,
      textInputAction: TextInputAction.newline,
      decoration:
          const InputDecoration(hintText: '记录刚完成的进展，或让你卡壳的具体问题…'),
    );
  }

  Widget _buildProblemField() {
    return TextField(
      controller: _problemCtrl,
      maxLines: 3,
      minLines: 2,
      textInputAction: TextInputAction.newline,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(hintText: '记录执行中发现的待闭环问题…'),
    );
  }

  Widget _buildScoreSelector({
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      children: List.generate(5, (i) {
        final score = i + 1;
        final selected = value == score;
        final color = energyColor(score);
        return Expanded(
          child: GestureDetector(
            onTap: () => onChanged(score),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? color : color.withValues(alpha: 0.14),
                    border: Border.all(color: color, width: selected ? 2.5 : 1),
                  ),
                  child: Text(
                    '$score',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: selected ? Colors.white : color,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$score 分',
                  style: TextStyle(
                    fontSize: 10,
                    color: selected ? color : null,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildQualitySelector() {
    return Row(
      children: List.generate(_qualityLabels.length, (i) {
        final label = _qualityLabels[i];
        final selected = _quality == label;
        final color = AppColors.qualityColor(label);
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i < _qualityLabels.length - 1 ? 8 : 0),
            child: ChoiceChip(
              label: Text(label),
              selected: selected,
              showCheckmark: false,
              selectedColor: color.withValues(alpha: 0.25),
              labelStyle: TextStyle(
                color: selected ? color : Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
              onSelected: (_) => setState(() {
                _quality = label;
                // 快捷执行沿用旧交互：评「劣质」时主动展开问题输入。
                if (widget.optionalFieldsAsToggles && label == '劣质') {
                  _problemEnabled = true;
                }
              }),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildTagSelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ..._tagOptions.map((tag) {
          final selected = _selectedTags.contains(tag.name);
          final color = polarityColor(tag.polarity);
          return FilterChip(
            label: Text(tag.name),
            selected: selected,
            showCheckmark: false,
            selectedColor: color.withValues(alpha: 0.22),
            side: BorderSide(
              color: selected ? color : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
            labelStyle: TextStyle(
              color: selected ? color : AppColors.textSecondary,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
            onSelected: (v) => setState(() {
              if (v) {
                _selectedTags.add(tag.name);
              } else {
                _selectedTags.remove(tag.name);
              }
            }),
          );
        }),
        if (widget.onCreateTag != null)
          ActionChip(
            avatar: const Icon(Icons.add, size: 16, color: AppColors.primary),
            label: const Text('新标签',
                style: TextStyle(color: AppColors.primary, fontSize: 12)),
            side: const BorderSide(color: AppColors.border),
            onPressed: _createTag,
          ),
      ],
    );
  }
}

class _TagOption {
  final String name;
  final String polarity;
  const _TagOption(this.name, this.polarity);
}

class _NewTagSpec {
  final String name;
  final String polarity;
  const _NewTagSpec(this.name, this.polarity);
}

class _ToggleRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final Color activeColor;
  final ValueChanged<bool> onChanged;
  const _ToggleRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: value ? activeColor : AppColors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          Switch(
            value: value,
            activeTrackColor: activeColor,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final String label;
  final Color color;
  const _MetaChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
