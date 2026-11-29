// 模块用途: 休息提示语管理弹层（新增/编辑/删除/拖拽排序/恢复默认），每次操作立即持久化。
// 输入: RestPromptsService 已保存列表；用户新增/编辑/删除/拖拽/恢复默认操作。
// 输出: 调用 RestPromptsService.save/resetToDefault 持久化；关闭后设置页计数与休息页读取最新列表。
// 状态文件: SharedPreferences（key = rest_prompts.v1，经 RestPromptsService），不写 SQLite。
// 调用方: SettingsScreen（openSheet）。
// 已知坑: 全删后管理页显示空态但休息页会 loadForDisplay 回退默认；ReorderableListView 的 proxyDecorator 必须给深色底避免白底；操作后立即持久化，不要只改本地列表。
import 'package:flutter/material.dart';

import '../../services/rest_prompts_service.dart';
import '../../theme/app_colors.dart';

class RestPromptManageSheet extends StatefulWidget {
  const RestPromptManageSheet({super.key});

  @override
  State<RestPromptManageSheet> createState() => _RestPromptManageSheetState();
}

class _RestPromptManageSheetState extends State<RestPromptManageSheet> {
  List<_PromptEntry> _entries = [];
  int _nextId = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await RestPromptsService.load();
    final entries = list
        .map((text) => _PromptEntry(id: _nextId++, text: text))
        .toList();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _persist() async {
    await RestPromptsService.save(
      _entries.map((e) => e.text).toList(),
    );
  }

  Future<String?> _showEditDialog({String? existing}) {
    final ctrl = TextEditingController(text: existing ?? '');
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '添加提示语' : '编辑提示语'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: '例如：起身拉伸，活动肩颈',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final text = ctrl.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _add() async {
    final text = await _showEditDialog();
    if (text == null || !mounted) return;
    setState(() {
      _entries.add(_PromptEntry(id: _nextId++, text: text));
    });
    await _persist();
  }

  Future<void> _edit(int index) async {
    final text = await _showEditDialog(existing: _entries[index].text);
    if (text == null || !mounted) return;
    setState(() {
      _entries[index].text = text;
    });
    await _persist();
  }

  Future<void> _delete(int index) async {
    if (!mounted) return;
    setState(() {
      _entries.removeAt(index);
    });
    await _persist();
  }

  // Flutter 3.47 起 onReorder 已废弃，改用 onReorderItem：
  // 回调已按「先移除再插入」调整过 newIndex，无需再手动 -= 1。
  Future<void> _reorder(int oldIndex, int newIndex) async {
    if (!mounted) return;
    setState(() {
      final item = _entries.removeAt(oldIndex);
      _entries.insert(newIndex, item);
    });
    await _persist();
  }

  Future<void> _resetToDefault() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复默认提示语'),
        content: const Text('将清除自定义修改，恢复为内置的 6 条默认提示语。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('恢复默认'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await RestPromptsService.resetToDefault();
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) => Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('休息提示语管理',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  TextButton(
                    onPressed: _resetToDefault,
                    child: const Text('恢复默认'),
                  ),
                  IconButton.filledTonal(
                    onPressed: _add,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '拖动手柄调整顺序，休息计时会按此顺序逐条展示。',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _entries.isEmpty
                      ? _buildEmpty()
                      : ReorderableListView.builder(
                          scrollController: scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          buildDefaultDragHandles: false,
                          onReorderItem: _reorder,
                          proxyDecorator: (child, index, animation) => Material(
                            color: AppColors.surfaceElevated,
                            elevation: 4,
                            borderRadius: BorderRadius.circular(12),
                            child: child,
                          ),
                          itemCount: _entries.length,
                          itemBuilder: (context, i) {
                            final entry = _entries[i];
                            return ListTile(
                              key: ValueKey(entry.id),
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              leading: const Icon(
                                Icons.spa_outlined,
                                size: 18,
                                color: Colors.teal,
                              ),
                              title: Text(entry.text),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () => _edit(i),
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 20),
                                  ),
                                  IconButton(
                                    onPressed: () => _delete(i),
                                    icon: const Icon(Icons.delete_outline,
                                        size: 20),
                                  ),
                                  ReorderableDragStartListener(
                                    index: i,
                                    child: const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(Icons.drag_handle),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.spa_outlined, size: 40, color: scheme.onSurfaceVariant),
          const SizedBox(height: 8),
          const Text('暂无休息提示语'),
          const SizedBox(height: 4),
          Text(
            '休息计时将回退显示默认提示语',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('添加提示语'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _resetToDefault,
            child: const Text('恢复默认'),
          ),
        ],
      ),
    );
  }
}

class _PromptEntry {
  _PromptEntry({required this.id, required this.text});
  final int id;
  String text;
}
