import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../db/database_helper.dart';
import '../models/category.dart';
import '../models/custom_tag.dart';
import '../models/session.dart';

/// 导出与分享：剪贴板复制、Markdown/JSON/DB 文件系统分享、结构化 JSON 构建。
class ExportService {
  ExportService._();

  static Future<void> copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  static Future<void> shareMarkdown(
    String content,
    String dateLabel, {
    String? fileName,
  }) async {
    await _shareStringFile(
      fileName ?? '番茄能量_$dateLabel.md',
      content,
      'text/markdown',
    );
  }

  static Future<void> shareJson(String json, String dateLabel) async {
    await _shareStringFile('番茄能量_$dateLabel.json', json, 'application/json');
  }

  static Future<void> shareDb() async {
    final srcPath = await DatabaseHelper.instance.dbFilePath();
    final src = File(srcPath);
    if (!await src.exists()) return;
    final dir = await getTemporaryDirectory();
    final name = 'pomodoro_energy_backup_${_timestamp()}.db';
    final dst = File('${dir.path}${Platform.pathSeparator}$name');
    await src.copy(dst.path);
    await Share.shareXFiles(
      [XFile(dst.path, mimeType: 'application/octet-stream')],
    );
  }

  // ------------------------------------------------------------- JSON 构建

  /// 构建所选日期区间的完整结构化 JSON（分类 + 标签 + 卡片，标签展开为数组）。
  static String buildExportJson({
    required String startDate,
    required String endDate,
    required List<Category> categories,
    required List<CustomTag> tags,
    required List<Session> sessions,
  }) {
    final payload = <String, dynamic>{
      'app': 'pomodoro_energy',
      'exported_at': DateTime.now().toIso8601String(),
      'date_range': {'start': startDate, 'end': endDate},
      'categories': categories.map((c) => c.toMap()).toList(),
      'custom_tags': tags.map((t) => t.toMap()).toList(),
      'sessions': sessions.map(_sessionToJson).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static Map<String, dynamic> _sessionToJson(Session s) => {
        'id': s.id,
        'date_str': s.dateStr,
        'start_time': s.startTime.toIso8601String(),
        'end_time': s.endTime.toIso8601String(),
        'planned_duration_min': s.plannedDurationMin,
        'actual_duration_sec': s.actualDurationSec,
        'status': s.isCompleted ? 'completed' : 'abandoned',
        'category_name': s.categoryName,
        'category_color': s.categoryColor,
        'interruption_count': s.interruptionCount,
        'energy_score': s.energyScore,
        'tags': s.tags.map((t) => t.toJson()).toList(),
        'note': s.note,
      };

  // ------------------------------------------------------------- 内部工具

  static Future<void> _shareStringFile(
    String filename,
    String content,
    String mimeType,
  ) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$filename');
    await f.writeAsString(content);
    await Share.shareXFiles([XFile(f.path, mimeType: mimeType)]);
  }

  static String _timestamp() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
  }

  static String fileDateLabel(String start, String end) =>
      start == end ? start : '${start}_$end';
}
