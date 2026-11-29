// 模块用途: 数据与设置页（Tab 4）：AI 诊断导出、全量番茄卡片导出、结构化备份/导入、分类/标签/休息提示语管理。
// 输入: PomodoroStore / DatabaseHelper 数据、file_picker 选择文件、RestPromptsService 计数。
// 输出: Markdown/JSON/DB 分享与导入；打开分类/标签/休息提示语管理弹层。
// 状态文件: 无直接状态文件（业务数据落 SQLite，提示语落 SharedPreferences）。
// 调用方: HomeScreen（底部第 4 个 Tab）。
// 已知坑: 休息提示语计数需在弹层关闭后重新加载；不要修改 SQLite Schema，也不要把提示语纳入 JSON/DB 备份。
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../db/database_helper.dart';
import '../../models/execution_record.dart';
import '../../providers/pomodoro_store.dart';
import '../../services/ai_report_generator.dart';
import '../../services/export_service.dart';
import '../../services/pomodoro_cards_export_generator.dart';
import '../../services/pomodoro_import_service.dart';
import '../../services/rest_prompts_service.dart';
import '../../utils/format_utils.dart';
import '../../utils/sheets.dart';
import 'category_manage_sheet.dart';
import 'rest_prompt_manage_sheet.dart';
import 'tag_manage_sheet.dart';

enum _RangePreset { today, week, custom }

/// 数据与设置（底部导航第 4 个 Tab）：AI 诊断包 / 结构化备份 / 预设库管理。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _RangePreset _preset = _RangePreset.today;
  DateTime? _customStart;
  DateTime? _customEnd;
  bool _exportingAllCards = false;
  int? _restPromptCount;

  @override
  void initState() {
    super.initState();
    _loadRestPromptCount();
  }

  Future<void> _loadRestPromptCount() async {
    final list = await RestPromptsService.load();
    if (!mounted) return;
    setState(() => _restPromptCount = list.length);
  }

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    switch (_preset) {
      case _RangePreset.today:
        final d = dateOnly(now);
        return (d, d);
      case _RangePreset.week:
        final start = dateOnly(now).subtract(Duration(days: now.weekday - 1));
        return (start, start.add(const Duration(days: 6)));
      case _RangePreset.custom:
        final s = dateOnly(_customStart ?? now);
        final e = dateOnly(_customEnd ?? now);
        return (s.isAfter(e) ? e : s, s.isAfter(e) ? s : e);
    }
  }

  String get _rangeLabel {
    final (s, e) = _range;
    return s == e ? dateToStr(s) : '${dateToStr(s)} ~ ${dateToStr(e)}';
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(
        start: _customStart ?? now,
        end: _customEnd ?? now,
      ),
    );
    if (picked != null) {
      setState(() {
        _preset = _RangePreset.custom;
        _customStart = picked.start;
        _customEnd = picked.end;
      });
    }
  }

  Future<String> _buildMarkdown(PomodoroStore app) async {
    final (s, e) = _range;
    final sessions =
        await app.sessionsBetween(dateToStr(s), dateToStr(e));
    return AiReportGenerator.generateRange(
      dateToStr(s),
      dateToStr(e),
      sessions,
    );
  }

  Future<void> _copyMarkdown() async {
    final app = context.read<PomodoroStore>();
    final md = await _buildMarkdown(app);
    await ExportService.copyToClipboard(md);
    _showSnack('已复制 Markdown 到剪贴板');
  }

  Future<void> _shareMarkdown() async {
    final app = context.read<PomodoroStore>();
    final md = await _buildMarkdown(app);
    final (s, e) = _range;
    await ExportService.shareMarkdown(
      md,
      ExportService.fileDateLabel(dateToStr(s), dateToStr(e)),
    );
  }

  Future<void> _shareJson() async {
    final app = context.read<PomodoroStore>();
    final (s, e) = _range;
    final sessions = await app.sessionsBetween(dateToStr(s), dateToStr(e));
    final json = ExportService.buildExportJson(
      startDate: dateToStr(s),
      endDate: dateToStr(e),
      categories: app.categories,
      tags: app.tags,
      sessions: sessions,
    );
    await ExportService.shareJson(
      json,
      ExportService.fileDateLabel(dateToStr(s), dateToStr(e)),
    );
  }

  Future<void> _exportAllPomodoroCards() async {
    if (_exportingAllCards) return;
    setState(() => _exportingAllCards = true);
    try {
      final db = DatabaseHelper.instance;
      final sessions = await db.getAllSessions();
      if (!mounted) return;
      if (sessions.isEmpty) {
        _showSnack('暂无番茄精力卡片可导出');
        return;
      }

      final records = await db.getRecords();
      final sops = await db.getSops();
      final recordsBySessionId = <String, List<ExecutionRecord>>{};
      for (final r in records) {
        final sid = r.sessionId;
        if (sid == null) continue;
        recordsBySessionId.putIfAbsent(sid, () => <ExecutionRecord>[]).add(r);
      }
      final sopTitles = <String, String>{for (final s in sops) s.id: s.title};

      final now = DateTime.now();
      final dateLabel = dateToStr(now);
      final markdown = PomodoroCardsExportGenerator.generate(
        sessions: sessions,
        recordsBySessionId: recordsBySessionId,
        sopTitles: sopTitles,
        exportedAt: now,
      );
      await ExportService.shareMarkdown(
        markdown,
        dateLabel,
        fileName:
            'pomodoro_cards_all_${dateLabel.replaceAll('-', '')}.md',
      );
    } catch (e) {
      _showSnack('导出失败：$e');
    } finally {
      if (mounted) setState(() => _exportingAllCards = false);
    }
  }

  Future<void> _importPomodoroDb() async {
    final app = context.read<PomodoroStore>();
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['db'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final r = await PomodoroImportService.importDb(path);
    await app.reloadAll();
    _showSnack('已合并吸收：分类 ${r.categories} · 标签 ${r.tags} · 会话 ${r.sessions}');
  }

  Future<void> _importPomodoroJson() async {
    final app = context.read<PomodoroStore>();
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final content = await File(path).readAsString();
    final r = await PomodoroImportService.importJson(content);
    await app.reloadAll();
    _showSnack('已合并吸收：分类 ${r.categories} · 标签 ${r.tags} · 会话 ${r.sessions}');
  }

  Future<void> _openCategoryManage() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CategoryManageSheet(),
    );
  }

  Future<void> _openTagManage() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const TagManageSheet(),
    );
  }

  Future<void> _openRestPromptManage() async {
    await openSheet<void>(context, const RestPromptManageSheet());
    if (!mounted) return;
    await _loadRestPromptCount();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('数据与设置')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildExportCard(context),
            const SizedBox(height: 12),
            _buildBackupCard(context),
            const SizedBox(height: 12),
            _buildImportCard(context),
            const SizedBox(height: 12),
            _buildLibraryCard(context),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }

  Widget _buildExportCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle(context, 'AI 诊断分析包', Icons.auto_awesome_outlined),
            const SizedBox(height: 12),
            SegmentedButton<_RangePreset>(
              segments: const [
                ButtonSegment(value: _RangePreset.today, label: Text('今日')),
                ButtonSegment(value: _RangePreset.week, label: Text('本周')),
                ButtonSegment(value: _RangePreset.custom, label: Text('自定义')),
              ],
              selected: {_preset},
              onSelectionChanged: (s) => setState(() {
                _preset = s.first;
                if (_preset == _RangePreset.custom && _customStart == null) {
                  _customStart = DateTime.now();
                  _customEnd = DateTime.now();
                }
              }),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _preset == _RangePreset.custom ? _pickCustomRange : null,
              icon: const Icon(Icons.date_range_outlined, size: 18),
              label: Text(_rangeLabel),
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _copyMarkdown,
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('复制 Markdown'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _shareMarkdown,
                    icon: const Icon(Icons.ios_share, size: 18),
                    label: const Text('导出 .md'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _exportingAllCards ? null : _exportAllPomodoroCards,
              icon: _exportingAllCards
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.description_outlined, size: 18),
              label: Text(
                _exportingAllCards
                    ? '正在导出番茄精力卡片…'
                    : '一键导出所有番茄精力卡片（Markdown）',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackupCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle(context, '结构化数据备份', Icons.backup_outlined),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _shareJson,
                    icon: const Icon(Icons.data_object, size: 18),
                    label: const Text('导出 JSON'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: ExportService.shareDb,
                    icon: const Icon(Icons.storage_outlined, size: 18),
                    label: const Text('导出 .db'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle(context, '吸收番茄能量备份', Icons.download_outlined),
            const SizedBox(height: 8),
            Text(
              '导入《番茄能量》导出的 .db 或 .json，按名称合并分类/标签、按主键幂等写入会话，不覆盖现有数据。',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _importPomodoroDb,
                    icon: const Icon(Icons.storage_outlined, size: 18),
                    label: const Text('导入 .db'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _importPomodoroJson,
                    icon: const Icon(Icons.data_object, size: 18),
                    label: const Text('导入 .json'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLibraryCard(BuildContext context) {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('任务分类管理'),
            subtitle: const Text('分类、颜色与默认专注时长'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openCategoryManage,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: const Text('体感标签管理'),
            subtitle: const Text('体感与认知状态标签的增删改'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openTagManage,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.spa_outlined),
            title: const Text('休息提示语管理'),
            subtitle: Text(
              _restPromptCount == null
                  ? '休息计时页面按顺序展示的提示语'
                  : '已配置 $_restPromptCount 条 · 可拖拽排序',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openRestPromptManage,
          ),
        ],
      ),
    );
  }
}
