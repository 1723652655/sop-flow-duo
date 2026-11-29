// 模块用途: 休息提示语的本地持久化服务（SharedPreferences），供休息页展示与管理页编辑共用。
// 输入: 管理页保存的提示语列表；首次读取无记录时使用内置默认列表。
// 输出: load() 原样读取（含空列表）；loadForDisplay() 空态回退默认；save() 清洗后写入；resetToDefault() 清除存储。
// 状态文件: SharedPreferences（key = rest_prompts.v1），不写入 SQLite。
// 调用方: 专注计时休息页（回退默认）、休息提示语管理页（编辑/恢复默认）。
// 已知坑: 保存统一 trim 并过滤空串；存储为空列表时管理页展示空态但休息页必须 loadForDisplay 回退默认；不写入 SQLite、不参与导入导出备份。
import 'package:shared_preferences/shared_preferences.dart';

/// 休息提示语持久化：本地覆盖默认列表，清除后回到内置默认。
class RestPromptsService {
  RestPromptsService._();

  static const String storageKey = 'rest_prompts.v1';

  static const List<String> defaultPrompts = [
    '起身拉伸，活动肩颈与腰背',
    '整理桌面，清空眼前杂物',
    '倒杯水，补充水分',
    '闭眼深呼吸 1 分钟',
    '眺望远方，放松眼睛',
    '简单洗漱，提神醒脑',
  ];

  /// 读取已保存的提示语。
  ///
  /// 无记录（首次使用）返回默认列表副本；已保存的空列表原样返回空列表。
  static Future<List<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(storageKey);
    if (saved == null) return List<String>.of(defaultPrompts);
    return saved;
  }

  /// 面向休息页的读取：空列表回退默认列表副本。
  ///
  /// 管理页可空态，休息页回退默认。
  static Future<List<String>> loadForDisplay() async {
    final prompts = await load();
    if (prompts.isEmpty) return List<String>.of(defaultPrompts);
    return prompts;
  }

  /// 保存提示语：逐项 trim、过滤空串，保持传入顺序。
  static Future<void> save(List<String> prompts) async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = prompts
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    await prefs.setStringList(storageKey, cleaned);
  }

  /// 恢复默认：移除存储，回到「无存储」状态。
  static Future<void> resetToDefault() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}
