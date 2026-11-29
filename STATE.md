# STATE

## 0. 一句话现状

二合一 App 已收口：SOP 闭环与番茄能量全功能可用，并新增「每日执行」开关与当天打卡后执行舱隐藏；71 个单元测试全绿（DB Schema v6），并新增自定义休息提示语（SharedPreferences 管理 + 休息页按序逐条展示，不写 DB、不进备份）；已支持一个 Session 挂载 0..N 条执行记录（1:N 主从）与整卡精力/舒适度自动聚合；TimerController 已支持倒计时/正计时双模式与任务切换暂停冻结（暂停等待不计入有效专注时长），2026-11-29 已重新产出分 ABI（arm64-v8a / armeabi-v7a / x86_64）release APK，版本 1.2.0+4（versionCode 1004/2004/4004），三包 apksigner 校验通过，仅剩正式签名替换与测试补齐两项收尾工作；专注计时 UI 已落地三阶段（倒计时/正计时启动、自由专注与多任务热切换、A/B/C 结束结算）；看板卡片已极简化（日期/时段/总时长/聚合精力·舒适度 + SOP 序列，明细改手风琴展开并支持记录级二次编辑）。最新安装包见 `D:\Document\agent2\release\`。

## 1. 进度表

| 任务 | 状态 | 对应文件 |
|---|---|---|
| SOP 闭环（版本 / 执行 / 问题 / 复盘 / 恢复） | 完成 | `sop_flow/lib/providers/sop_store.dart`、`sop_flow/lib/sheets/history_sheets.dart`、`sop_flow/lib/sheets/issue_close_sheet.dart`、`sop_flow/lib/screens/review_detail_screen.dart`、`sop_flow/lib/screens/version_detail_screen.dart` |
| 番茄计时 / 结算 / 看板 / 精力曲线 / AI 导出 | 完成 | `sop_flow/lib/providers/timer_controller.dart`、`sop_flow/lib/screens/focus_timer/focus_timer_screen.dart`、`sop_flow/lib/screens/focus_timer/settle_sheet.dart`、`sop_flow/lib/screens/board/*`、`sop_flow/lib/services/ai_report_generator.dart` |
| 番茄数据导入 db/json | 完成 | `sop_flow/lib/services/pomodoro_import_service.dart`、`sop_flow/lib/screens/settings/settings_screen.dart` |
| SOP↔番茄桥接与分类统一（9 项收口） | 完成 | `sop_flow/lib/db/database_helper.dart`（`saveFocusExecution` / `recordExecutionWithArtifacts` / `deleteCategoryAndReassign` / `_ensureUncategorizedCategory` / `_dbFuture`）、`sop_flow/lib/providers/category_sync.dart`、`sop_flow/lib/app.dart`（`_FocusAutoSettleBinder`）、`sop_flow/lib/sheets/category_manage_sheet.dart`、`sop_flow/lib/screens/settings/category_manage_sheet.dart` |
| 压缩执行舱 SOP 卡片尺寸（纯 UI） | 完成 | `sop_flow/lib/screens/today_screen.dart`（`_TodaySopCard`：内边距 16→12/10、圆角 16→12、卡片间距 12→8、标题 16→15 单行省略、版本/分类/周期/评分/待闭环徽章压为两行、快捷按钮最小高度 44→36） |
| 待闭环问题「忽略」能力 | 完成 | `sop_flow/lib/models/issue.dart`、`sop_flow/lib/providers/sop_store.dart`、`sop_flow/lib/screens/review_screen.dart`、`sop_flow/lib/screens/sop_detail_screen.dart`、`sop_flow/lib/screens/record_detail_screen.dart`、`sop_flow/lib/widgets/common.dart` |
| SOP 执行记录对齐番茄结算形态 | 完成 | `sop_flow/lib/screens/focus_timer/settle_sheet.dart`（抽出 `SettleForm` 公共表单 + 体感标签）、`sop_flow/lib/sheets/quick_execute_sheet.dart`（复用表单）、`sop_flow/lib/models/execution_record.dart`（energyScore / comfortScore / tagsSnapshot）、`sop_flow/lib/db/database_helper.dart`（Schema v4→v5）、`sop_flow/lib/providers/sop_store.dart`、`pomodoro_store.dart`、`focus_timer_screen.dart`、`board/board_screen.dart`、`record_detail_screen.dart` |
| SOP 每日执行开关 + 当日完成后执行舱隐藏 | 完成 | `sop_flow/lib/models/sop.dart`（`isDaily`，旧行默认 false）、`sop_flow/lib/db/database_helper.dart`（Schema v5→v6，`sops.is_daily` 单列 try/catch）、`sop_flow/lib/providers/sop_store.dart`（`todaySops` / `isExecutedToday` / `dueTodayCount` 同源 / `setDailyExecution`）、`sop_flow/lib/screens/today_screen.dart`（当日已执行过滤）、`sop_flow/lib/screens/sop_detail_screen.dart`（每日执行开关）、`sop_flow/lib/sheets/new_sop_sheet.dart`（新建时开关） |
| 单元测试 71/71 | 完成 | `sop_flow/test/models_test.dart`（12）、`store_test.dart`（10，新增每日执行 3 例 + 序列化 1 例）、`v4_test.dart`（6，新增 5→6 迁移 1 例）、`regression_test.dart`（7）、`category_sync_test.dart`（4）、`session_records_test.dart`（6）、`timer_modes_test.dart`（8）、`focus_timer_duration_test.dart`（3）、`pomodoro_cards_export_generator_test.dart`（8）、rest_prompts_service_test.dart（7，休息提示语默认/清洗/增删改/排序/空态回退/恢复默认） |
| Session 1:N 主从关联与整卡聚合联动 | 完成 | `sop_flow/lib/providers/session_sync.dart`、`sop_flow/lib/db/database_helper.dart`（getRecordsBySessionId / getSessionById / upsertSession / recalculateSessionAggregate）、`sop_flow/lib/providers/sop_store.dart`（recordsBySessionId / recordExecution 扩展 / updateRecord 联动）、`sop_flow/lib/providers/pomodoro_store.dart`（finalizeSessionWithRecords / recalculateSessionAggregate）、`sop_flow/test/session_records_test.dart` |
| TimerController 双模式 + 暂停冻结 + 自然到点待结算 | 完成 | `sop_flow/lib/providers/timer_controller.dart`、`sop_flow/lib/app.dart`、`sop_flow/test/timer_modes_test.dart` |
| 专注计时三阶段 UI（双模式启动 / 热切换 / A·B·C 结算） | 完成 | sop_flow/lib/screens/focus_timer/focus_timer_screen.dart、sop_picker_sheet.dart、settle_sheet.dart |
| 番茄钟选 SOP 后沿用待机页手选时长 | 完成 | sop_flow/lib/screens/focus_timer/focus_timer_screen.dart（_start 倒计时用 _durationMin，Category 保留分类默认值）、sop_flow/lib/screens/focus_timer/sop_picker_sheet.dart（透明 Material 修 ListTile ink debug 断言）、sop_flow/test/focus_timer_duration_test.dart |
| 全量番茄精力卡片 Markdown 导出 | 完成 | `sop_flow/lib/services/pomodoro_cards_export_generator.dart`、`sop_flow/lib/services/export_service.dart`（shareMarkdown 可选 fileName）、`sop_flow/lib/screens/settings/settings_screen.dart`（_exportAllPomodoroCards）、`sop_flow/test/pomodoro_cards_export_generator_test.dart` |
| 自定义休息提示语（管理入口 + 弹层编辑排序 + 休息页动态展示） | 完成 | sop_flow/lib/services/rest_prompts_service.dart、sop_flow/lib/screens/settings/rest_prompt_manage_sheet.dart、sop_flow/lib/screens/settings/settings_screen.dart、sop_flow/lib/screens/focus_timer/focus_timer_screen.dart、sop_flow/test/rest_prompts_service_test.dart |
| 看板卡片极简 + 手风琴明细 + 记录级二次编辑 | 完成 | sop_flow/lib/screens/board/board_screen.dart、sop_flow/lib/screens/board/session_card.dart |
| release APK 分 ABI 产物 | 完成 | 最新 v1.2.0+4 已整理到 `D:\Document\agent2\release\`：`SopFlow-二合一-v1.2.0+4-arm64-v8a.apk`（19,940,496 B，SHA1 `2468b60537a23b1018a8318221492e6ece7ef8a0`）、`SopFlow-二合一-v1.2.0+4-armeabi-v7a.apk`（17,474,540 B，SHA1 `2be9d123b503d547780e94d95a8e5605fe868cc8`）、`SopFlow-二合一-v1.2.0+4-x86_64.apk`（21,497,492 B，SHA1 `be124d7f20e51bf89ca248fee24aa3a42f9aeae4`），各附同名 `.apk.sha1`；`apksigner verify` 三包均 Verifies（仅 v2，签名者 `CN=Android Debug`，证书 SHA-256 `3894110c06cc5a8d7d6ef4c786348581114032b0d4058df02310c3e9f03dbe31`），versionName 1.2.0 / versionCode 1004·2004·4004；旧 v1.0.1+2、v1.1.0+3 三包仍保留；源出包位置：`sop_flow/build/app/outputs/flutter-apk/app-{arm64-v8a,armeabi-v7a,x86_64}-release.apk` |
| 正式签名替换 | 待办 | `sop_flow/android/app/build.gradle.kts`（`buildTypes.release.signingConfig` 当前为 `debug`） |
| PomodoroImportService 测试 | 待办 | `sop_flow/test/`（新建 `pomodoro_import_service_test.dart`），被测 `sop_flow/lib/services/pomodoro_import_service.dart` |
| NotificationService 测试 | 待办 | `sop_flow/test/`（新建 `notification_service_test.dart`），被测 `sop_flow/lib/services/notification_service.dart` |
| ExportService 测试 | 待办 | `sop_flow/test/`（新建 `export_service_test.dart`），被测 `sop_flow/lib/services/export_service.dart` |
| AiReportGenerator 测试 | 待办 | `sop_flow/test/`（新建 `ai_report_generator_test.dart`），被测 `sop_flow/lib/services/ai_report_generator.dart` |
| Widget / 集成测试 | 待办 | `sop_flow/test/`（新建 `widget_test.dart` / `integration_test/`） |
| （可选）`sessions.category_id` 实体列迁移 | 待办 | `sop_flow/lib/db/database_helper.dart`（当前 schema 已到 v6，若做需 v6→v7 增量补列），`sop_flow/lib/models/session.dart` |
| Dart 文件 5 字段头注释（check_context.py 自检项） | 待办 | `sop_flow/lib/**/*.dart` + `sop_flow/test/*.dart`（INDEX 共 65 个）；check_context 2026-11-19 扫描缺失 38 个（新增的 session_sync.dart / session_records_test.dart / timer_modes_test.dart / sop_picker_sheet.dart 已带头注释）；每文件顶部需含 `输入:` / `输出:` / `状态文件:` / `调用方:` / `已知坑:` 五个字段 |

## 2. 下一步

0. **收尾优先项：正式签名替换**。功能开发已告一段落（Schema v6、64 测试全绿），剩余待办中正式签名是上架前唯一硬阻塞；按下面第 2 步落地 release keystore 并验证 `apksigner`，之后按第 3 步优先补 `PomodoroImportService` / `NotificationService` 测试。

1. 回归基线（每次改动前先跑）：

```bash
cd /d/Document/agent2/sop_flow && flutter pub get && flutter analyze && flutter test
```

2. 正式签名替换（在 `sop_flow/android/` 下）：

```bash
cd /d/Document/agent2/sop_flow/android && keytool -genkey -v -keystore sop-flow-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias sopflow
```

- 把 keystore 放到 `sop_flow/android/app/sop-flow-release.jks`（不要提交仓库），在 `sop_flow/android/key.properties` 写 `storePassword` / `keyPassword` / `keyAlias` / `storeFile`。
- 改 `sop_flow/android/app/build.gradle.kts`：新增 `signingConfigs.create("release")` 读取 `key.properties`，把 `buildTypes.release.signingConfig` 从 `debug` 换为 `release`；`key.properties` 与 `.jks` 加入 `.gitignore`。
- 验证：

```bash
cd /d/Document/agent2/sop_flow && flutter build apk --release --split-per-abi && apksigner verify --verbose build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

3. 补测试切入点（按优先级）：

- `PomodoroImportService`：用临时目录 + `sqflite_common_ffi` 建内存库，构造只含 `categories`/`custom_tags`/`sessions` 的最小旧库 `.db`，断言 name 对齐覆盖、`use_count` 累加、`sessions` 主键幂等 replace、`ImportResult` 计数；再补一个 json 路径用例。
- `NotificationService`：把平台通道与 `flutter_local_notifications` 抽象为接口注入，测试惰性 init 只执行一次、重复 init 幂等、时区初始化调用；不测真实通知投递。
- `ExportService`：`shareDb()` 断言拷贝的是整库 8 表、`importDb()` 只写 3 张番茄表（即“导出整库再导入不能恢复 SOP”这一行为的回归保护）。
- `AiReportGenerator`：纯函数化输入（日期区间 + sessions 列表），断言汇总口径 `totalFocusSec` / `avgEnergy` / 中断数与导出文本关键字段，避免依赖设备。
- Widget / 集成：先做 `TodayScreen` + `_FocusAutoSettleBinder` 的自然到点自动落库链路（fake TimerController 推进时间 → 断言 sessions 与 execution_records 各新增 1 条且 `session_id` 回填）。

4. 可选 `sessions.category_id` 实体列迁移（独立待办，非本轮范围）：

- 当前 schema 已升到 v6（`sops.is_daily`），若要做该列需提 `currentDbVersion = 7`，在 `onUpgrade` 中 `if (oldVersion < 7)` 独立 try/catch 执行 `ALTER TABLE sessions ADD COLUMN category_id TEXT`，随后按 `category_name` 回填已有行；保持幂等，禁止 drop/重建。

5. 补 5 字段头注释（check_context 2026-11-19 扫描缺失 38 个；INDEX 共 65 个 Dart 文件）后重跑自检：
```bash
py -3 "$HOME/.claude/skills/project-context/check_context.py" --root "D:/Document/agent2"
```
注意：工程已是 git 仓库，仅跟踪 `sop_flow/`、`STATE.md`、`INDEX.md`；批量改前先提交或分批实施，每次任务完成后同步更新文档并推送到 GitHub。

## 3. 踩坑记录

| 现象 | 原因 | 解决办法 |
|---|---|---|
| 构建报 AOT 快照 / `app.dill` 读取失败，出包中断 | 中文路径导致 Dart AOT 快照生成器读不了 `app.dill` | 工程放在纯 ASCII 路径 `D:\Document\agent2\sop_flow` 构建；不要在有中文的路径下出包 |
| Android 构建时卡在从 GitHub 下载预编译 `libsqlite3.so`，离线必失败 | `sqlite3` 构建钩子默认 `source: sqlite3` 会拉 GitHub 产物，而 Android 实际走 `sqflite` → 系统 SQLite | `pubspec.yaml` 的 `hooks.user_defines.sqlite3.source` 设为 `android: system` / `default: sqlite3`（勿删该块） |
| `:checkReleaseAarMetadata` 失败，提示插件要求更高 compileSdk | `file_picker 8.x` 等插件写死较低 compileSdk | `android/build.gradle.kts` 在 `subprojects { afterEvaluate }` 里把 `com.android.library` 统一提到 36；该块必须位于 `evaluationDependsOn(":app")` 之前 |
| `share_plus` 报 `Storage ... already registered`，或 Kotlin 编译随机失败 | Kotlin 2.4.0 增量编译在 Windows 上的已知 bug | `android/gradle.properties` 设 `kotlin.incremental=false` + `org.gradle.parallel=false` |
| 构建或 Kotlin 守护进程 OOM / 卡死 | Gradle 与 Kotlin 守护默认堆内存不足 | `org.gradle.jvmargs=-Xmx3G -XX:MaxMetaspaceSize=1G`、`kotlin.daemon.jvmargs=-Xmx2G -XX:MaxMetaspaceSize=1G` |
| Windows 桌面构建因插件 symlink 要求开发者模式而失败 | 桌面目录存在且插件链接需要开发者模式符号链接权限 | 桌面目录已改名 `windows_off/` 关闭，Android 构建不需要它；不要在未开开发者模式时构建 windows |
| 通知相关类编译失败，提示 `java.time` API 不可用 | `flutter_local_notifications` 依赖 `java.time` | `android/app/build.gradle.kts` 开启 `isCoreLibraryDesugaringEnabled = true` 并加 `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")`。这是唯一获准改 `app/build.gradle.kts` 的例外，且仅纯新增，别顺手改别的 |
| release APK 用了调试证书，上架商店被拒 | `buildTypes.release.signingConfig = signingConfigs.getByName("debug")` | 正式签名替换见 §2 第 2 步；替换前 debug 签名仅用于内测安装 |
| 删除分类后番茄历史卡片分类显示错乱 / 需要能按 id 查询 | `sessions` 表没有 `category_id` 列，只存 `category_name` / `category_color` 快照 | 删除分类走 `deleteCategoryAndReassign` 事务，把两列快照改写为「未分类」（`cat-uncategorized`）；若需实体列，按 v5 增量补列，禁止重建表 |
| 升级后数据丢失 / 表结构对不上 | 破坏性迁移（DROP TABLE / `deleteDatabase` / 重建库） | 一切表结构变更必须走 `onUpgrade` 的 `oldVersion < N` 增量分支，每条独立 try/catch 保证幂等；严禁 DROP、`deleteDatabase`、破坏性重置 |
| 在根目录构建或改动后行为不符合预期 | 根目录是已废弃的旧 `pomodoro_energy`（`pomodoro_energy.db`，3 表 3 Tab） | 只在 `sop_flow/` 内改与构建，根目录旧工程勿改、勿在根目录构建 |
| 终端执行 `flutter` 报 `command not found` | Flutter 未加入当前 shell 的 PATH，实际安装在 `D:\flutter` | bash 中先 `export PATH="/d/flutter/bin:$PATH"`，再运行 `flutter analyze` / `flutter test` |
| 文件头 5 字段注释用 `///` 开头时 `flutter analyze` 报 `dangling_library_doc_comments` info | 顶层 `///` 文档注释前没有 `library` 指令 | 文件头元信息改用普通 `//` 注释；check_context 按文本匹配字段，不要求 `///` |
| 新增 ignored 状态后被忽略的问题在执行记录详情里显示成「已闭环」 | 旧 UI 用 `!isOpen` 二分 open/resolved，非 open 不等于已闭环 | 按 `Issue.status` 三分支渲染（open 琥珀「待闭环」/ resolved 绿色「已闭环」/ ignored 灰色「已忽略」）；待闭环筛选统一用 `isOpen`，ignored 不计入 `openIssuesCount` |
| 复用结算表单后，番茄结算（非开关模式）输入复盘/问题却被丢弃 | 提交时用开关态 `_reviewEnabled/_problemEnabled` 判断，非开关模式初值为 false | 提交取值按 `optionalFieldsAsToggles` 分支：非开关模式始终取输入框文本；开关模式才看开关态 |
| 历史执行记录详情因 v5 新列缺值显示 `null` 或布局错乱 | 旧行 `energy_score/comfort_score/tags_snapshot` 为空 | 详情页按 null 隐藏精力/舒适度与标签区块；模型 `fromMap` 对 tags JSON 解析失败降级空列表 |
| 升级到 v6 后测试库迁移报错 / 列表与概览数量不一致 | v6 新增 `sops.is_daily`；旧迁移测试库可能没有 `sops` 表；每日执行过滤若只用 `isDueToday` 无法次日自动回归 | v6 只做单列 `ALTER TABLE sops ADD COLUMN is_daily INTEGER NOT NULL DEFAULT 0` 且独立 try/catch（表不存在也忽略）；「今日待执行」统一用 `SopStore.todaySops`，`dueTodayCount` 与列表同源；「今日已执行」用 `dateToStr(executedAt.toLocal()) == dateToStr(DateTime.now())`，不要用 UTC 或字符串前缀 |
| 「每日执行」SOP 当天打卡后执行舱仍显示，或次日不恢复 | 过滤依赖持久化的 `is_due_today`（不会按日自动重置），或执行记录刷新未触发 UI | 每日语义用 `is_daily` + `execution_records` 本地自然日判断；`recordExecution` / `saveFocusExecution` 后都走 `SopStore._reload()`，UI watch 即刷新 |
| 二次编辑执行记录后，番茄卡片上的精力/舒适度不更新 | 两个 Store 互不 import，记录更新不会自动回写外层 Session | SopStore.updateRecord 先 updateRecord + _reload，再调 DatabaseHelper.recalculateSessionAggregate，最后 SessionSync.notifyChanged；PomodoroStore 订阅后重算并重载缓存 |
| 新增 TimerController 测试报 “A Timer is still pending even after the widget tree was disposed” | testWidgets 在用例体结束时就校验 pending Timer，早于 addTearDown 执行；仅靠 addTearDown(dispose) 来不及取消 Timer.periodic | 每个用例结尾显式调用幂等 disposeTimer(timer) 取消 ticker，addTearDown 只作兜底；测试时钟需先推进注入时钟再 pump 1 秒触发校准 |
| 中途明确选「自由专注」却仍保持原 SOP 绑定 | `picked?.sop ?? prevSop` 把 null（取消）与 free（sop == null）合并 | 先判 `picked == null` 才回退 prevSop；其余一律 `resumeAfterSwitch(picked.sop)` |
| pauseForSwitch 后页面回落到待机态，或冷启动恢复 paused 丢失当前专注 | build 只判断 isFocusing | build 将 paused 视为专注态并渲染专注页，提供「继续专注」按钮调用 resumeAfterSwitch(当前 SOP) |
| 看板记录级编辑清空复盘备注后仍显示旧备注 | `ExecutionRecord.copyWith` 对 `note` 用 `note ?? this.note`，传 null 会被当成「不修改」，无法把备注置回 null | 记录级编辑必须重建完整 `ExecutionRecord` 实体（逐字段显式赋值，`trimmed.isEmpty ? null : trimmed`），再交 `SopStore.updateRecord`；不要用 copyWith 清空可空字段 |
| 选完 SOP 启动番茄钟，待机页手选的时长被重置为分类默认 40 分钟 | \_start() 用 cat?.defaultDurationMin ?? \_durationMin 优先取分类默认时长 | 倒计时统一使用待机页的 _durationMin，分类默认时长只写入 Category 元数据；新增 focus_timer_duration_test 回归覆盖 |

## 4. 更新日志

- 2026-11-18：AGENTS §11 的 9 项收口（桥接双写、自动落库、分类统一、CategorySync、未分类兜底、打卡事务化、回调清理、DB 初始化缓存、注释对齐）；31 测试通过；产出分 ABI release APK；版本 1.0.1+2。
- 2026-11-18：首次建立 project-context 的 STATE.md / INDEX.md（位于项目根 D:\Document\agent2，指向 sop_flow 活跃工程）。
- 2026-11-18：project-context 自检结果：INDEX.md 登记完整（57/57，无遗漏/多余），STATE.md 小节齐全；57 个 Dart 文件均缺 5 字段头注释，已记为待办（本次未改源码）。
- 2026-11-18：压缩执行舱 `_TodaySopCard` 视觉尺寸与垂直占用（纯 UI，无业务逻辑/数据变更）：`sop_flow/lib/screens/today_screen.dart` 中卡片内边距 `16`→`horizontal 12 / vertical 10`、圆角 `16`→`12`、卡片间距 `12`→`8`；标题字号 `16`→`15` 并单行省略；版本徽章/分类/周期/均分/待闭环徽章压为两行（第二行 `Wrap` 防窄屏溢出）；快捷「去执行」按钮最小高度 `44`→`36`、图标 `18`→`16`、水平内边距 `10`，保留点击热区与 `QuickExecuteSheet` 逻辑。`flutter analyze` 无问题，`flutter test` 31/31 通过。INDEX.md 无文件增删改，未变更。
- 2026-11-18：SOP 执行记录对齐番茄结算形态。表单：`settle_sheet.dart` 抽出公共 `SettleForm` / `SettleFormData`，番茄结算与 `QuickExecuteSheet` 共用专注度、舒适度、完成质量、体感标签（支持内联新建）、复盘、问题；快捷执行保留问题/复盘开关，评「劣质」自动展开问题输入。模型/DB：`ExecutionRecord` 新增 `energyScore` / `comfortScore` / `tagsSnapshot`（JSON，解析失败降级空列表），`currentDbVersion` 4→5，`onUpgrade` 的 `oldVersion < 5` 分支对 `execution_records` 三列各自独立 try/catch `ALTER TABLE ADD COLUMN`（保持 3→4 分支原样，未动 `sessions.category_id`）。持久化：`SopStore.recordExecution` 接收并写入新字段；`saveFocusExecution` 双写事务与 `recordExecutionWithArtifacts` 事务语义不变；结算/看板编辑回写 session 与 record 的标签快照。展示：`RecordDetailScreen` 增加精力/舒适度、体感标签、时长，空值隐藏，保留衍生问题与关联复盘。测试：`v4_test` 新增 4→5 迁移旧行保留用例（5 个），`regression_test` 补事务内新字段断言；`flutter analyze` 无问题，`flutter test` 34/34 通过。INDEX.md / AGENTS.md 已同步 Schema v5 与文件说明。
- 2026-11-18：为待闭环问题新增「忽略」能力。数据层：`IssueStatus` 增加 `ignored('ignored','已忽略')`，`fromValue` 仅识别 resolved/ignored、未知值仍回退 open，open/resolved 序列化字符串不变；`SopStore.ignoreIssue({issueId})` 将问题置 ignored 后调用 `_reload()` 权威重算 `openIssuesCount`（ignored 不计入），异常不吞。UI：`ReviewScreen._IssuePool` 与 `SopDetailScreen._ModuleC` 的待闭环卡片新增低对比度 `TextButton`「忽略」（`AppColors.textSecondary`、12 号字、36 高），经 `widgets/common.dart` 新增的 `confirmIgnoreIssue` 轻量二次确认后忽略；`RecordDetailScreen._IssueRow` 改为按 status 三分支渲染，ignored 显示灰色「已忽略」而非「已闭环」。改动文件：`lib/models/issue.dart`、`lib/providers/sop_store.dart`、`lib/screens/review_screen.dart`、`lib/screens/sop_detail_screen.dart`、`lib/screens/record_detail_screen.dart`、`lib/widgets/common.dart`、`test/models_test.dart`、`test/store_test.dart`。DB schema 未变（`issues.status` 仍为 TEXT，`currentDbVersion` 保持 4，无迁移）。`flutter analyze` 无问题，`flutter test` 33/33 通过（models 12 / store 6 / v4 4 / regression 7 / category_sync 4）。
- 2026-11-18：SOP「每日执行」开关 + 当日完成后执行舱隐藏。决策：不复用自由文本 `periodicRule`，新增 `isDaily` 布尔列——`periodicRule` 无结构化语义、无法可靠判断「每天」，`isDueToday` 又是手动标记不会按日重置。Schema v5→v6：`currentDbVersion = 6`，`onCreate` 的 sops 增加 `is_daily INTEGER NOT NULL DEFAULT 0`，`onUpgrade` 新增 `if (oldVersion < 6)`，单列独立 try/catch `ALTER TABLE sops ADD COLUMN is_daily`，旧分支 <4/<5 未动，未做 `sessions.category_id`。模型：`Sop.isDaily`（构造默认 false）、`fromMap` 缺字段默认 false、`toMap`/`copyWith` 同步，`periodLabel` 每日优先。Store：`todaySops`（定期且 isDueToday 或 isDaily；每日已打卡过滤）、`isExecutedToday` 用 `dateToStr(executedAt.toLocal())` 与 `dateToStr(DateTime.now())` 比本地自然日、`dueTodayCount` 与 `todaySops` 同源、`setDailyExecution`、`createSop(isDaily)`。UI：`TodayScreen` 改用 `todaySops` 且概览标签「今日待执行」；`SopDetailScreen` 新增 `_DailyExecutionCard` 开关（不升版本）；`NewSopSheet` 新建可切换。测试：`store_test` 新增 4 例（未执行入列 / 今日打卡后隐藏且计数同步 / 昨日打卡仍显示 / isDaily 序列化与旧数据默认），`v4_test` 新增 5→6 迁移 1 例并把版本断言更新为 6。`flutter analyze` 无问题，`flutter test` 39/39 通过（models 12 / store 10 / v4 6 / regression 7 / category_sync 4）。`AGENTS.md` / `INDEX.md` 已同步 Schema v6。
- 2026-11-18：**重新出包（旧 APK 过于陈旧）**。发现旧 release APK 为 19:18 产物，早于 22:19–22:30 的源码改动，故于 23:00 重新构建：`flutter pub get` 成功、`flutter analyze` 0 问题、`flutter test` 39/39 通过、`flutter build apk --release --split-per-abi` 成功。版本 versionName `1.0.1`，versionCode armeabi-v7a=`1002` / arm64-v8a=`2002` / x86_64=`4002`，applicationId `com.sopflow.sop_flow`；产物整理到 `D:\Document\agent2\release\`：`SopFlow-二合一-v1.0.1+2-arm64-v8a.apk`（19,874,580 B，SHA1 `67c518c6ebc8727bf494d8f050438245c0cc5e4a`）、`SopFlow-二合一-v1.0.1+2-armeabi-v7a.apk`（17,343,088 B，SHA1 `1f9cc9099db241bf81377737fdaf7a8bf2f6b8ad`）、`SopFlow-二合一-v1.0.1+2-x86_64.apk`（21,431,576 B，SHA1 `8da40ada3470505ac85a570cd4d50227d8712b6c`），各附同名 `.apk.sha1`。`apksigner 36.0.0` 验证通过，签名者 `CN=Android Debug`（v2），仅内测可用；同证书同包名可覆盖安装，DB 走 `onUpgrade` 增量迁移（v4→v6，非破坏性）。
- 2026-11-19：实现 Session 1:N 主从架构。数据层：DatabaseHelper 新增 getRecordsBySessionId（executed_at ASC, id ASC）/ getSessionById / upsertSession（update 后 insert，不用 replace）/ recalculateSessionAggregate（按 session_id 汇总非空精力/舒适度均值四舍五入回写 sessions；Schema 保持 v6，无新列、无破坏性迁移）。Store：SopStore 新增 recordsBySessionId / fetchRecordsBySessionId，recordExecution 增加 sessionId/durationSec/executedAt 可选参数用于番茄中途分段落库，updateRecord 更新记录后重算 Session 聚合并广播；PomodoroStore 新增 finalizeSessionWithRecords（≥1 条记录自动聚合，0 条纯自由专注用手动分值且缺 energyScore 抛 ArgumentError）与 recalculateSessionAggregate。跨 Store 用新增 SessionSync 单例广播（仿 CategorySync，防重入）。测试：新增 test/session_records_test.dart 6 例；flutter analyze 0 issues，flutter test 45/45 通过。
- 2026-11-19：TimerController 升级为倒计时/正计时双模式 + 暂停等待冻结。新增 TimerMode 与 TimerPhase.paused；改为 totalElapsedSec / segmentElapsedSec 双计时（暂停期间与被丢弃段落不计入）；pauseForSwitch 冻结、resumeAfterSwitch 重置段落并切换 SOP（null 为自由专注）；启动预生成 activeSessionId，markSegmentSettled 去重累计、discardCurrentSegment 只扣当前段落；自然归零冻结计时并置 pendingSettlement + onNaturalFocusComplete，正计时不调度通知也不自动结束；SharedPreferences 持久化与冷启动恢复兼容旧数据。app.dart 的 _FocusAutoSettleBinder 不再直接落库，结算交由专注页/全局弹窗分流（旧 autoSettle 仅保留测试兼容）。新增 test/timer_modes_test.dart 8 例；flutter analyze 0 issues，flutter test 53/53 通过。
- 2026-11-19：看板卡片重构为极简 + 手风琴 + 记录级二次编辑。`session_card.dart` 改为 StatefulWidget：顶端仅保留日期（`dateToCn`）/起止时间/总有效时长/聚合精力与舒适度，删除 `_CategoryBadge`、`_TagBadge` 与会话级标签展示；下方按执行顺序用 Wrap 渲染 SOP 名称胶囊（无记录显示「自由专注」并展示整卡备注），点击卡片以 `AnimatedSize`（220ms easeInOut）+ `ClipRect` 展开 `ExecutionRecord` 明细（时长/完成质量或评分/精力·舒适度/只读极性标签/分段复盘），记录行独立 InkWell 不冒泡，右侧 `AnimatedRotation` chevron，底部「共 N 段」。`board_screen.dart` 为每张卡注入 `recordsBySessionId` / `sopTitleOf` / `onRecordTap` / `onFreeEdit`，新增 `_onRecordEdit` 复用 `SettleSheet`（标题「编辑执行记录」）并重建完整 `ExecutionRecord` 后 `SopStore.updateRecord`（问题非空时 `addIssue`），不再二次 `updateSession`。删除死代码 `lib/screens/board/tag_filter_sheet.dart` 及 `_onTagTap` / 标签筛选入口。`flutter analyze` 0 issues，`flutter test` 53/53 通过。
- 2026-11-19：版本号递增并重新出包。`pubspec.yaml` 由 `1.0.1+2` 改为 `1.1.0+3`（未动 hooks / android 构建配置）。回归基线：`flutter pub get` 成功、`flutter analyze` 0 issues、`flutter test` 53/53 通过。`flutter build apk --release --split-per-abi` 成功（Gradle assembleRelease 192s），versionName `1.1.0`，versionCode armeabi-v7a=`1003` / arm64-v8a=`2003` / x86_64=`4003`，applicationId `com.sopflow.sop_flow`，minSdk 24 / targetSdk 36。`apksigner 36.0.0` 校验三包均 Verifies（仅启用 v2 签名；v1/v3/v4 为 false），签名者 `C=US, O=Android, CN=Android Debug`，证书 SHA-256 `3894110c06cc5a8d7d6ef4c786348581114032b0d4058df02310c3e9f03dbe31`。归档到 `D:\Document\agent2\release\`：`SopFlow-二合一-v1.1.0+3-arm64-v8a.apk`（19,874,924 B，SHA1 `5b945bcff5cbce701b4cd9e26144d1e95090a01c`）、`SopFlow-二合一-v1.1.0+3-armeabi-v7a.apk`（17,376,200 B，SHA1 `54e08a2ea78655e95b3d0381794a848cc73df3a6`）、`SopFlow-二合一-v1.1.0+3-x86_64.apk`（21,431,920 B，SHA1 `b29ace8d3b36b9df9d2764846cacd61bce6a7a98`），各附同名 `.apk.sha1`（41 字节，仅 40 位小写十六进制，sha1sum 复核一致）。同包名同 debug 证书可覆盖安装，DB 走 Schema v6 `onUpgrade` 非破坏性兼容。
- 2026-11-29：修复番茄钟选 SOP 后时长被分类默认值覆盖。`_start()` 倒计时统一使用待机页手选的 `_durationMin`（正计时仍为 0），`Category.defaultDurationMin` 保留 `cat?.defaultDurationMin ?? _durationMin` 的元数据语义；全局确认仅此一处 `TimerController.start()` 启动入口。`SopPickerSheet` 外层增加透明 `Material`，消除 ListTile ink 的 debug 断言（测试触发）。新增 `test/focus_timer_duration_test.dart` 3 个 widget 用例（SOP 25 分钟 / 自由专注 25 分钟 / 正计时 0）。`flutter test` 56/56 通过，`flutter analyze` No issues found。
- 2026-11-29：新增「一键导出所有番茄精力卡片（Markdown）」。设置页导出区块新增按钮，忽略 `_RangePreset` 区间筛选，直接全量读取 `sessions` / `execution_records` / `sops` 并按 sessionId 分组；新增纯函数 `PomodoroCardsExportGenerator` 输出卡片 6 字段白名单 + 每条记录完整字段（`executed_at ASC, id ASC`；缺失 SOP 回退 `[已删除 SOP]`；多行备注引用块；可空字段输出 null）；空数据仅 SnackBar「暂无番茄精力卡片可导出」且不生成文件/不分享；导出期间按钮 loading 防重入；`ExportService.shareMarkdown` 新增可选 `fileName`，旧调用行为不变；文件名 `pomodoro_cards_all_YYYYMMDD.md`。Schema 仍 v6。新增 `test/pomodoro_cards_export_generator_test.dart` 8 例；`flutter analyze` No issues found，`flutter test` 64/64 通过。
- 2026-11-29：新增「自定义休息提示语」。RestPromptsService（lib/services/rest_prompts_service.dart）用 SharedPreferences key `rest_prompts.v1` 存 StringList，默认 6 条与休息页原静态列表一致；load 无记录回退默认、空列表原样返回，loadForDisplay 空态回退默认，save trim + 过滤空串，resetToDefault 移除存储。设置页新增「休息提示语管理」入口（弹层关闭后刷新已配置条数），RestPromptManageSheet 深色半屏支持新增/编辑/删除/拖拽排序（Flutter 3.47 使用 onReorderItem，已自动校正 newIndex）/二次确认恢复默认。休息页删除静态 _restSuggestions，改为 initState 读取 loadForDisplay 并保持原 Icons.spa_outlined + Colors.teal 样式逐条展示，列表区限高 220 + SingleChildScrollView 防小屏溢出。未改 SQLite Schema（仍 v6）、未改 database_helper.dart、提示语不进入 JSON/DB 备份。新增 test/rest_prompts_service_test.dart 7 例；flutter analyze 0 issues，flutter test 71/71 通过。
- 2026-11-29：版本号递增并重新出包（含自定义休息提示语）。`pubspec.yaml` 由 `1.1.0+3` 改为 `1.2.0+4`；`flutter pub get` 与 `flutter build apk --release --split-per-abi` 成功（构建约 520s，Gradle assembleRelease 315.8s）。versionName 1.2.0，versionCode armeabi-v7a=1004 / arm64-v8a=2004 / x86_64=4004。归档到 `D:\Document\agent2\release\`：arm64-v8a（19,940,496 B，SHA1 `2468b60537a23b1018a8318221492e6ece7ef8a0`）、armeabi-v7a（17,474,540 B，SHA1 `2be9d123b503d547780e94d95a8e5605fe868cc8`）、x86_64（21,497,492 B，SHA1 `be124d7f20e51bf89ca248fee24aa3a42f9aeae4`），各附 41 字节同名 `.apk.sha1`；apksigner 36.0.0 三包均 Verifies（仅 v2，`CN=Android Debug`，证书 SHA-256 `3894110c06cc5a8d7d6ef4c786348581114032b0d4058df02310c3e9f03dbe31`）。同包名同 debug 证书可覆盖安装，DB 仍 Schema v6 非破坏性兼容。
