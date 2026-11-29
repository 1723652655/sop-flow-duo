// 模块用途: RestPromptsService 单元测试，覆盖默认回退、trim 清洗、增删改、排序、空态与恢复默认。
// 输入: SharedPreferences mock 初始值 + RestPromptsService 的 save/load/loadForDisplay/resetToDefault 调用。
// 输出: flutter test 断言结果（全部通过为 6+ 用例无失败）。
// 状态文件: 无（使用 SharedPreferences.setMockInitialValues 的内存 mock）。
// 调用方: 开发者本地或 CI 运行 `flutter test test/rest_prompts_service_test.dart`。
// 已知坑: 每个用例前必须重置 mock，否则会串用上一用例的持久化结果；空列表是合法持久化状态，load 与 loadForDisplay 语义不同。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sop_flow/services/rest_prompts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('首次无数据时 load() 返回 defaultPrompts', () async {
    final prompts = await RestPromptsService.load();
    expect(prompts, RestPromptsService.defaultPrompts);
  });

  test('保存时 trim 并过滤空白项', () async {
    await RestPromptsService.save(['  甲  ', '', '   ', '乙']);
    final prompts = await RestPromptsService.load();
    expect(prompts, ['甲', '乙']);
  });

  test('新增/修改/删除通过完整列表保存', () async {
    await RestPromptsService.save(['第一条', '第二条']);
    expect(await RestPromptsService.load(), ['第一条', '第二条']);

    // 改名 + 新增 + 删除一条
    await RestPromptsService.save(['第一条（改）', '第三条']);
    expect(await RestPromptsService.load(), ['第一条（改）', '第三条']);
  });

  test('调整顺序后持久化', () async {
    await RestPromptsService.save(['A', 'B', 'C']);
    await RestPromptsService.save(['C', 'A', 'B']);
    expect(await RestPromptsService.load(), ['C', 'A', 'B']);
  });

  test('全部删除后 load() 为空，loadForDisplay() 回退默认', () async {
    await RestPromptsService.save(['A', 'B']);
    await RestPromptsService.save([]);

    expect(await RestPromptsService.load(), isEmpty);
    expect(await RestPromptsService.loadForDisplay(),
        RestPromptsService.defaultPrompts);
  });

  test('恢复默认：resetToDefault 后 load() 返回 defaultPrompts', () async {
    await RestPromptsService.save(['自定义']);
    expect(await RestPromptsService.load(), ['自定义']);

    await RestPromptsService.resetToDefault();
    expect(await RestPromptsService.load(), RestPromptsService.defaultPrompts);
  });

  test('修改后重新构造读取仍一致', () async {
    await RestPromptsService.save(['持久化一', '持久化二']);
    // 重新获取 SharedPreferences 实例读取，验证已落盘到 mock 存储。
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(RestPromptsService.storageKey),
        ['持久化一', '持久化二']);
  });
}
