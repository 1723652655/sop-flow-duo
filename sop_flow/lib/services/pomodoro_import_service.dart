import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../db/database_helper.dart';
import '../providers/category_sync.dart';

/// 一次导入合并的统计结果，便于上层展示 Toast / 汇总。
class ImportResult {
  final int categories;
  final int tags;
  final int sessions;

  const ImportResult(this.categories, this.tags, this.sessions);
}

/// 番茄能量数据导入服务：把导出的 `.db` 或 `.json` 合并进当前 SOP 数据库。
///
/// 合并策略：
/// - 分类按 `name` 对齐，同名仅覆盖颜色与默认时长；
/// - 标签按 `name` 合并，累加使用次数并取较新的最后使用时间；
/// - 会话按主键幂等写入（`ConflictAlgorithm.replace`）。
class PomodoroImportService {
  PomodoroImportService._();

  /// 导入番茄能量导出的 SQLite 数据库文件。
  static Future<ImportResult> importDb(String dbPath) async {
    final src = await openDatabase(dbPath, readOnly: true);
    try {
      final categories = await src.query('categories');
      final tags = await src.query('custom_tags');
      final sessions = await src.query('sessions');
      return await _merge(categories, tags, sessions);
    } finally {
      await src.close();
    }
  }

  /// 导入番茄能量导出的 JSON 文本。
  static Future<ImportResult> importJson(String content) async {
    final decoded = jsonDecode(content) as Map<String, dynamic>;

    final categories = _asMapList(decoded['categories']);
    final tags = _asMapList(decoded['custom_tags']);
    final sessions = _asMapList(decoded['sessions']).map((raw) {
      final map = Map<String, dynamic>.from(raw);
      // 番茄 JSON 中 session 用 `tags` 数组，SOP 库统一用 `tags_snapshot`。
      if (map.containsKey('tags')) {
        final tagsValue = map.remove('tags');
        map['tags_snapshot'] = jsonEncode(tagsValue ?? const []);
      }
      return map;
    }).toList();

    return _merge(categories, tags, sessions);
  }

  static List<Map<String, dynamic>> _asMapList(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<ImportResult> _merge(
    List<Map<String, dynamic>> categories,
    List<Map<String, dynamic>> tags,
    List<Map<String, dynamic>> sessions,
  ) async {
    final db = await DatabaseHelper.instance.database;
    var categoryCount = 0;
    var tagCount = 0;
    var sessionCount = 0;

    await db.transaction((txn) async {
      // ------------------------------------------------------------ categories
      final maxOrder = Sqflite.firstIntValue(
            await txn.rawQuery('SELECT MAX(sort_order) FROM categories'),
          ) ??
          0;
      var nextOrder = maxOrder + 1;
      final handledNames = <String>{};

      for (final raw in categories) {
        final name = (raw['name'] as String?)?.trim() ?? '';
        if (name.isEmpty || !handledNames.add(name)) continue;

        final colorHex = (raw['color_hex'] as String?) ?? '#3B82F6';
        final durationMin =
            (raw['default_duration_min'] as num?)?.toInt() ?? 40;

        final existing = await txn.query(
          'categories',
          columns: ['id'],
          where: 'name = ?',
          whereArgs: [name],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          await txn.update(
            'categories',
            {
              'color_hex': colorHex,
              'default_duration_min': durationMin,
            },
            where: 'name = ?',
            whereArgs: [name],
          );
        } else {
          await txn.insert('categories', {
            'id': 'cat-${DateTime.now().microsecondsSinceEpoch}-$nextOrder',
            'name': name,
            'sort_order': nextOrder,
            'color_hex': colorHex,
            'default_duration_min': durationMin,
            'is_archived': 0,
          });
          nextOrder++;
        }
        categoryCount++;
      }

      // ----------------------------------------------------------- custom_tags
      for (final raw in tags) {
        final name = (raw['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;

        final polarity = (raw['polarity'] as String?) ?? 'neu';
        final useCount = (raw['use_count'] as num?)?.toInt() ?? 0;
        final lastUsedAt = raw['last_used_at'] as String?;

        final existing = await txn.query(
          'custom_tags',
          where: 'name = ?',
          whereArgs: [name],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          final old = existing.first;
          final oldCount = (old['use_count'] as num?)?.toInt() ?? 0;
          final oldLastUsedAt = old['last_used_at'] as String?;

          String? newest;
          if (oldLastUsedAt == null) {
            newest = lastUsedAt;
          } else if (lastUsedAt == null) {
            newest = oldLastUsedAt;
          } else {
            newest = lastUsedAt.compareTo(oldLastUsedAt) > 0
                ? lastUsedAt
                : oldLastUsedAt;
          }

          // 保留原 polarity，仅合并使用频次与最后使用时间。
          await txn.update(
            'custom_tags',
            {
              'use_count': oldCount + useCount,
              'last_used_at': newest,
            },
            where: 'id = ?',
            whereArgs: [old['id']],
          );
        } else {
          await txn.insert('custom_tags', {
            'name': name,
            'polarity': polarity,
            'use_count': useCount,
            'last_used_at': lastUsedAt,
            'is_archived': 0,
          });
        }
        tagCount++;
      }

      // -------------------------------------------------------------- sessions
      for (final raw in sessions) {
        final id = raw['id'] as String?;
        final dateStr = raw['date_str'] as String?;
        final startTime = raw['start_time'] as String?;
        final endTime = raw['end_time'] as String?;
        if (id == null || dateStr == null || startTime == null || endTime == null) {
          continue;
        }

        await txn.insert(
          'sessions',
          {
            'id': id,
            'date_str': dateStr,
            'start_time': startTime,
            'end_time': endTime,
            'planned_duration_min':
                (raw['planned_duration_min'] as num?)?.toInt() ?? 0,
            'actual_duration_sec':
                (raw['actual_duration_sec'] as num?)?.toInt() ?? 0,
            'status': (raw['status'] as String?) ?? 'completed',
            'category_name': (raw['category_name'] as String?) ?? '',
            'category_color': (raw['category_color'] as String?) ?? '#3B82F6',
            'interruption_count':
                (raw['interruption_count'] as num?)?.toInt() ?? 0,
            'energy_score': (raw['energy_score'] as num?)?.toInt() ?? 0,
            'comfort_score': null,
            'sop_id': null,
            'tags_snapshot': _tagsSnapshot(raw),
            'note': (raw['note'] as String?) ?? '',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        sessionCount++;
      }
    });

    // 导入事务提交后广播分类变更，让 SOP 侧也刷新共享分类缓存。
    await CategorySync.instance.notifyChanged();

    return ImportResult(categoryCount, tagCount, sessionCount);
  }

  /// 统一取出标签快照字符串（兼容 `tags_snapshot` 与 `tags` 两种键）。
  static String _tagsSnapshot(Map<String, dynamic> raw) {
    final snapshot = raw['tags_snapshot'];
    if (snapshot is String) return snapshot;
    final tags = raw['tags'];
    if (tags != null) return jsonEncode(tags);
    return '[]';
  }
}
