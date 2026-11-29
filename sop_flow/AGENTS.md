# SOP Flow — 项目协作交接文档

> 面向：AI 编程助手 / 协作模型。开始改动代码前请先通读本文件，避免误判架构或破坏已有环境适配。

## 0. 一句话定位

**SOP Flow** 是一个 **100% 本地优先（Local-First）** 的 Flutter 应用，把两套系统拼装在一起：

1. **SOP（标准作业程序）闭环管理**：SOP 版本管理、执行打卡评分、待闭环问题追踪、复盘归档、历史版本恢复。
2. **番茄能量（番茄钟 + 精力采样）**：专注倒计时、精力水位 1~5 评分、体感标签、单日精力曲线、AI 诊断日志导出。

无后端、无账号、零外网请求，全部数据存于本地单文件 SQLite。

## 1. ⚠️ 先读：哪个目录才是当前项目

- `D:\Document\agent2\` **根目录本身也是一个 Flutter 项目**，是**旧版** `pomodoro_energy`（番茄能量原 App，数据库 `pomodoro_energy.db`，3 张表，3 个 Tab）。**已废弃，不要改动，也不要在根目录构建。**
- **当前项目 = `D:\Document\agent2\sop_flow\`**（数据库 `sop_flow.db`，8 张表，4 个 Tab，Schema v6）。
- 根目录的 `README.md`、`DEVELOPMENT_NOTES.md` 描述的都是旧版番茄能量 App，**不要据此判断现状**；`sop_flow/README.md` 仍是 Flutter 默认模板，无有效信息。

## 2. 技术栈

| 模块 | 选型 |
|---|---|
| 框架 | Flutter（Android / iOS / Windows 桌面），Dart SDK ^3.13.7 |
| 本地存储 | SQLite 单文件 `sop_flow.db`；移动端 `sqflite`，桌面端 `sqflite_common_ffi` + `sqlite3_flutter_libs` |
| 状态管理 | `provider`（3 个 ChangeNotifier：`SopStore` / `PomodoroStore` / `TimerController`） |
| 图表 | `fl_chart` |
| 通知/震动 | `flutter_local_notifications` + `timezone` + `vibration` |
| 导入导出 | `file_picker` + `share_plus` + `path_provider` |
| 计时运行态持久化 / 休息提示语 | `shared_preferences`（key：`pomodoro.running.state`、`rest_prompts.v1`） |

## 3. 目录结构

```
sop_flow/
├── pubspec.yaml                  # 依赖分组注释 + sqlite3 hooks（勿删）
├── lib/
│   ├── main.dart                 # 入口：桌面端注入 ffi 数据库工厂
│   ├── app.dart                  # SopFlowApp 根组件 + MultiProvider 注入 + 仅深色主题
│   ├── db/database_helper.dart   # SQLite 单例：建表/迁移/种子/CRUD
│   ├── models/                   # Sop/SopVersion/ExecutionRecord/Issue/ReviewNote/Category/CustomTag/Session
│   ├── providers/                # SopStore(SOP) / PomodoroStore(番茄) / TimerController(计时)
│   ├── services/                 # pomodoro_import_service / ai_report_generator / export_service / notification_service
│   ├── screens/                  # 页面（board/ focus_timer/ settings/ 子目录）
│   ├── sheets/                   # SOP 侧 BottomSheet 集合
│   ├── theme/ utils/             # 深色主题 / 颜色 / 格式化
└── test/                         # models_test(12)+store_test(10)+v4_test(6)+regression_test(7)+category_sync_test(4)+session_records_test(6)+timer_modes_test(8)+focus_timer_duration_test(3)+pomodoro_cards_export_generator_test(8)+rest_prompts_service_test(7) = 71
```

## 4. 数据库 Schema（8 张表，无外键，全部软关联）

- 库文件 `sop_flow.db`，Schema 版本 `currentDbVersion = 6`。
- v5→v6 仅新增 `sops.is_daily INTEGER NOT NULL DEFAULT 0`（独立 try/catch 的 `ALTER TABLE`，旧行默认 0）。
- `PRAGMA foreign_keys = ON`，但**建表没有声明任何 FOREIGN KEY**；跨表关系靠代码 + 索引 + 业务方法维护。
- 迁移策略：`onUpgrade` 增量迁移、幂等（每条 ALTER 独立 try/catch），**禁止 drop / 重建库**。

### 表与字段

**sops — SOP 主表**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | 主键，前缀 `sop-` |
| title | TEXT NOT NULL | 标题 |
| category | TEXT NOT NULL | 分类名，按名称引用 categories.name（非 id） |
| is_periodic | INTEGER | 是否定期 0/1 |
| periodic_rule | TEXT | 周期规则自由文本（如 `每日 09:00`） |
| is_daily | INTEGER | 每日执行 0/1（v6 新增，默认 0；当天打卡后执行舱隐藏，次日恢复） |
| is_due_today | INTEGER | 今日待执行 0/1（与 is_daily 相互独立） |
| current_version | TEXT | 当前版本号 |
| content | TEXT | 当前正文（编号步骤文本） |
| open_issues_count | INTEGER | 待闭环数缓存（_reload 从 issues 重算回写） |
| avg_score | REAL | 平均分缓存（_reload 从 execution_records 重算回写） |

**sop_versions — 历史版本快照**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | 前缀 `ver-` |
| sop_id | TEXT | 所属 SOP |
| version_number | TEXT | 版本号 |
| content | TEXT | 该版本正文快照 |
| change_log | TEXT | 变更说明 |
| created_at | TEXT | ISO8601 |

**execution_records — 执行打卡记录**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | 前缀 `exe-` |
| sop_id | TEXT | 所属 SOP |
| version_number | TEXT | 执行时版本 |
| score | REAL | 评分 1~5 |
| executed_at | TEXT | ISO8601 |
| note | TEXT | 备注（可空） |
| session_id | TEXT | 关联 sessions.id（番茄结算双写时回填最终 id） |
| duration_sec | INTEGER | 执行耗时（秒，番茄自动落库时写入） |
| quality_label | TEXT | 完成质量标签（v4 新增，可空） |
| energy_score | INTEGER | 精力/专注度 1~5（v5 新增，可空） |
| comfort_score | INTEGER | 舒适度 1~5（v5 新增，可空） |
| tags_snapshot | TEXT | 体感标签 JSON 快照（v5 新增，可空；与 sessions.tags_snapshot 同构） |

**issues — 待闭环问题表（闭环引擎核心）**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | 前缀 `iss-` |
| sop_id | TEXT | 所属 SOP |
| execution_id | TEXT | 可选：来源执行记录 |
| description | TEXT | 问题描述 |
| status | TEXT | `open` / `resolved` |
| resolution | TEXT | 解决说明 |
| resolved_by_version | TEXT | 闭环时若升级版本记录新版本号 |
| created_at / resolved_at | TEXT | ISO8601 |

**review_notes — 复盘文本**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | 前缀 `note-` |
| sop_id | TEXT | 所属 SOP |
| execution_id | TEXT | 可选：关联执行记录 |
| title | TEXT | 显式标题（可空；空则 UI 取正文首行摘要） |
| content | TEXT | 正文 |
| created_at | TEXT | ISO8601 |

**categories — 分类表（SOP 与番茄共享）**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | 前缀 `cat-` |
| name | TEXT | 名称（无 UNIQUE，靠 ensureCategory 先查后插） |
| sort_order | INTEGER | 排序 |
| color_hex | TEXT | 颜色，默认 #3B82F6 |
| default_duration_min | INTEGER | 默认专注时长，默认 40 |
| is_archived | INTEGER | 归档 0/1 |

**custom_tags — 体感/认知标签（番茄线）**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | INTEGER PK AUTOINCREMENT | 自增 |
| name | TEXT UNIQUE | 名称唯一 |
| polarity | TEXT | `pos`/`neg`/`neu` |
| use_count | INTEGER | 使用频次 |
| last_used_at | TEXT | 最近使用（可空） |
| is_archived | INTEGER | 归档 0/1 |

**sessions — 番茄专注卡片（番茄线）**

| 字段 | 类型 | 含义 |
|---|---|---|
| id | TEXT PK | `YYYYMMDD_HHMMSS`，冲突加 `_1`/`_2` 后缀 |
| date_str | TEXT | `YYYY-MM-DD`（按日查询） |
| start_time / end_time | TEXT | ISO8601 |
| planned_duration_min | INTEGER | 计划分钟 |
| actual_duration_sec | INTEGER | 实际秒 |
| status | TEXT | `completed`/`abandoned` |
| category_name / category_color | TEXT | 分类名/颜色快照（不引用 id） |
| interruption_count | INTEGER | 卡点次数 |
| energy_score | INTEGER | 精力 1~5 |
| comfort_score | INTEGER | 舒适度 1~5（v4 新增） |
| sop_id | TEXT | 关联 SOP（v4 新增，可空） |
| tags_snapshot | TEXT | 标签 JSON 快照 |
| note | TEXT | 复盘备注 |

> 注意：`sessions` 没有 `category_id` 列，分类按 `category_name/category_color` 快照引用；删除分类时改写这两个快照字段。

### 索引

`idx_versions_sop(sop_versions.sop_id)`、`idx_records_sop(execution_records.sop_id)`、`idx_issues_sop(issues.sop_id)`、`idx_notes_sop(review_notes.sop_id)`、`idx_sessions_date(sessions.date_str)`。未为 `execution_id`、`session_id` 建索引。

### 种子数据（仅当 sops 表为空时注入）

- 4 个分类：运营 / 研发 / 硬件测试 / 日常
- 6 个 SOP（服务器每日巡检、版本发布上线流程、硬件老化测试、每日站会、数据备份与恢复演练、新成员入职引导）、15 条版本快照、44 条执行记录、10 条待闭环问题、12 条复盘
- `custom_tags` 无种子（新装后标签池为空，结算弹窗内联新建）
- `sops.open_issues_count` / `avg_score` seed 时写 0，由 `SopStore._reload()` 首次加载重算回写

## 5. 模型关系

- `Sop` 1:N `SopVersion` / `ExecutionRecord` / `Issue` / `ReviewNote`（均经 `sop_id`）
- `Issue.executionId`、`ReviewNote.executionId` 可选 → `ExecutionRecord.id`
- `Sop.category` 按**名称**引用 `Category.name`（不是 id）
- `Category` 被 SOP 与番茄两条线**共享**
- `ExecutionRecord.sessionId` 可选 → `Session.id`（1:N 软关联：一张 Session 可挂 0..N 条执行记录；番茄中途分段结算时预生成 sessionId 直接写入）
- `Session` 是番茄线聚合根；v4 新增 `sopId` 可选软关联 SOP（其余字段不引用 SOP）
- `CustomTag` 独立；结算时把选中标签复制为 `TagSnapshot` JSON 写入 `sessions.tags_snapshot`

## 6. 状态管理（3 个 Provider，互不 import）

### SopStore（SOP 线）
- 状态：`_sops/_versions/_records/_issues/_notes/_categories`
- getter：`sops/issues/notes`、`sopById/versionById/recordById`、`versionsOf/recordsOf/issuesOf/openIssuesOf/notesOf`、`todaySops`（定期待办 + 每日执行未打卡，`todayPeriodicSops` 为兼容别名）/`dueTodayCount`（与 todaySops 同源）/`isExecutedToday`/`globalOpenIssuesCount/allOpenIssues/allNotes`
- 方法：`init/createSop（可带 isDaily）/setDailyExecution/recordExecution/addIssue/resolveIssue/addReviewNote/upgradeSop/addCategory/renameCategory/deleteCategory/deleteSops/restoreVersion/updateReviewNote/deleteReviewNote`；新增 `recordsBySessionId/fetchRecordsBySessionId/updateRecord（联动 Session 聚合）`
- 关键：`_reload()` 每次全量重载并权威重算 `avgScore`/`openIssuesCount`，漂移回写

### PomodoroStore（番茄线）
- 状态：`_categories/_tags/_sessions/_selectedDate/_lastCategoryId`
- getter 汇总：`totalFocusSec/completedCount/abandonedCount/avgEnergy/totalInterruptions`
- 方法：`init/reloadAll/setSelectedDate/shiftDate/setLastCategory/saveSession/updateSession/deleteSession/addTag/renameTag/updateTagInfo/archiveTag/addCategory/updateCategory/archiveCategory/sessionsBetween/allSessions`；新增 `finalizeSessionWithRecords/recalculateSessionAggregate`
- 分类支持新增/改名/改色/归档/删除；删除与 SOP 侧共用同一事务归入「未分类」；与 SopStore 共用 `DatabaseHelper.instance` 和同一库文件

### TimerController（计时状态机）
- `TimerMode`: countdown（倒计时，计划时长封顶）/ countUp（正计时，无上限、不调度到点通知）
- `TimerPhase`: idle / focusing / resting / paused
- 绝对时间戳反算剩余秒数 + 可注入时钟 + `WidgetsBindingObserver` 校准，解决后台掉秒
- 双计时：`totalElapsedSec`（总有效专注秒，不含暂停等待与被丢弃段落）/ `segmentElapsedSec`（当前任务段）
- 热切换：`pauseForSwitch()` 冻结总时长与段落；`resumeAfterSwitch(Sop? nextSop)` 重置段落、切换当前 SOP（null = 自由专注）后恢复
- 分段落库：启动预生成 `activeSessionId`；`markSegmentSettled(recordId)` 去重累计、`discardCurrentSegment()` 扣减当前段落
- 自然归零：倒计时冻结计时并置 `pendingSettlement`，同时触发 `onNaturalFocusComplete`；`autoSettle` 仅保留旧测试兼容，App 壳不再直接落库
- 运行态持久化到 SharedPreferences（含 mode / 暂停态 / 累计秒 / 段落起点 / activeSessionId），App 被回收后可恢复
- 到点：`NotificationService`（惰性 init）+ 强震动；正计时不调度倒计时通知

## 7. 两条线如何拼在一起（耦合点）

**总体：同一个 App 壳 + 同一个 SQLite 文件 + 一张共享 categories 表 + 两个基本平行的领域模型。低耦合、并列式拼装。**

直接耦合点：
1. 共享数据库：两个 Store 都用 `DatabaseHelper.instance`，同一 `sop_flow.db`。
2. 共享 `categories` 表：SOP 分类与番茄分类读写同一张表。
3. 同一 App 壳：`app.dart` 同时注入三个 Provider。
4. UI 拼接：`TodayScreen`（执行舱）同时 watch 三个 Provider；`DashboardScreen` 用 SegmentedButton 在 Board(番茄)/Review(SOP) 间切换；`SettingsScreen` 用 PomodoroStore 做番茄导入导出。
5. 执行记录→Session 聚合：SopStore.updateRecord 经 DatabaseHelper.recalculateSessionAggregate 写回 sessions，并用 SessionSync 单例广播给 PomodoroStore 重载缓存（与 CategorySync 同模式，避免两 Store 互相 import）。

**没有**：Provider 之间直接互相调用。跨线动作经 App 壳 / 数据库事务协调：番茄倒计时自然归零由 TimerController 冻结计时并置 `pendingSettlement`；App 壳只保留全局监听入口，不再直接落库，结算由专注页 / 全局弹窗按情况 A/B/C 分流（旧 `autoSettleCompletedFocus` 仅作兼容保留）。

## 8. 页面与导航

底部导航（`IndexedStack` 保活，4 Tab）：

| Tab | 页面 | 职责 |
|---|---|---|
| 执行舱 | TodayScreen | 番茄钟入口卡 + 今日待执行 SOP 列表（每日执行当天打卡后隐藏，次日恢复） |
| SOP 库 | LibraryScreen | 搜索/筛选/批量删除/新建 SOP |
| 双维看板 | DashboardScreen | Board(精力·番茄) / Review(问题·复盘) 切换 |
| 数据与设置 | SettingsScreen | AI 诊断导出 / 备份导入导出 / 分类标签管理 |

关键二级页面：`FocusTimerScreen`（从执行舱 push，非 Tab：倒计时/正计时待机 → 选 SOP 或自由专注 → 多任务热切换 → A/B/C 结束结算 → 休息）、`SopDetailScreen`、`ReviewDetailScreen`、`RecordDetailScreen`、`VersionDetailScreen`、`score_chart`、`board/*`、`focus_timer/settle_sheet`、`settings/*`。

SOP 侧弹层（`lib/sheets/`）：`new_sop_sheet` / `quick_execute_sheet` / `issue_close_sheet` / `category_manage_sheet`(SOP 版) / `history_sheets`(版本/流水/复盘/编辑升级/记问题)。

## 9. 番茄数据导入合并

`services/pomodoro_import_service.dart`：把**旧番茄能量 App** 导出的 `.db` 或 `.json` 吸收进当前库（不是重写旧功能）。

- 只读 3 张表：`categories`/`custom_tags`/`sessions`，**不读 SOP 表**。
- `categories` 按 name 对齐（存在则覆盖 color/duration，不存在则插入 String id）；`custom_tags` 按 name 对齐（use_count 累加、last_used_at 取新、保留原 polarity）；`sessions` 按主键幂等 replace。
- 单事务执行，返回 `ImportResult` 计数。
- ⚠️ `ExportService.shareDb()` 导出的是**整个** `sop_flow.db`（8 表），但 `importDb()` 只读 3 张番茄表 → 用合并版导出的 .db 再导入**不能恢复 SOP 数据**。

## 10. 构建与运行

### 环境（实测）
- Flutter `D:\flutter`（3.47.9 stable / Dart 3.13.7）
- JDK `D:\jdk\jdk-21.0.12.1+1`（Temurin 21）
- Android SDK `D:\android-sdk`（compileSdk 36 / NDK 28.2.13676358）
- 国内网络需配 `PUB_HOSTED_URL` / `FLUTTER_STORAGE_BASE_URL` 镜像

### 命令
```bash
cd /d/Document/agent2/sop_flow
flutter pub get
flutter analyze
flutter test
flutter run            # 连接设备/模拟器
flutter run -d windows # 桌面端（需 VS C++ 工作负载 + 开发者模式）
flutter build apk --release
```

### 已落地的环境适配（**勿回退**）
1. **纯 ASCII 路径**：中文路径会让 Dart AOT 快照生成器读不了 app.dill。当前 `D:\Document\agent2\sop_flow` 是 ASCII 路径，可正常出包（APK 已产出）。
2. **sqlite3 hooks**：`pubspec.yaml` 中 `sqlite3.source: {android: system, default: sqlite3}`，Android 走系统 SQLite，避免构建时从 GitHub 下载预编译 libsqlite3.so。
3. **compileSdk 36**：`android/build.gradle.kts` 的 `subprojects { afterEvaluate }` 统一把 `com.android.library` 提到 36（`file_picker 8.x` 等插件写死较低版本）；该块必须在 `evaluationDependsOn(":app")` 之前。
4. **Kotlin 2.4.0 增量编译 bug**：`kotlin.incremental=false` + `org.gradle.parallel=false`（否则 share_plus 报 `Storage ... already registered`）。
5. **内存控制**：Gradle `-Xmx3G`、Kotlin 守护 `-Xmx2G`。
6. **windows_off/**：桌面目录已改名关闭（Android 构建不需要，避免插件 symlink 需开发者模式）。
7. **核心库脱糖**：`app/build.gradle.kts` 开启 `isCoreLibraryDesugaringEnabled` + `coreLibraryDesugaring`，供 flutter_local_notifications 的 java.time。
8. **aliyun 镜像**：`build.gradle.kts` 仓库用 maven.aliyun.com。
9. **release 用 debug 签名**（`signingConfig = debug`）：可直接安装测试，上架前需换正式签名。

## 11. 当前状态：已完成 / 已知风险

### 已完成
- SOP 完整闭环（版本 / 执行 / 问题 / 复盘 / 版本恢复）
- 番茄能量完整（计时 / 结算 / 看板 / 精力曲线 / AI 导出）
- 番茄数据导入（db/json）
- SOP↔番茄桥接与两套分类统一已收口（见下）
- 64 个单元测试全部通过
- 番茄钟时长修复（2026-11-29）：`_start()` 倒计时始终使用待机页手选 `_durationMin`，分类默认时长不再覆盖用户选择；新增 `focus_timer_duration_test`（3 例）。
- 全量番茄精力卡片导出（2026-11-29）：设置页导出区块新增「一键导出所有番茄精力卡片（Markdown）」，忽略日期区间；全量读取 sessions / execution_records / sops，按 sessionId 分组，生成器输出卡片 6 字段白名单 + 每条记录完整字段（executed_at ASC, id ASC；缺失 SOP 回退 [已删除 SOP]）；空数据仅 SnackBar 提示且不分享，导出期间按钮 loading 防重入；ExportService.shareMarkdown 新增可选 fileName，旧「番茄能量_日期.md」行为不变。
- 自定义休息提示语（2026-11-29）：设置页「休息提示语管理」半屏弹层（新增/编辑/删除/拖拽排序/恢复默认），数据存 SharedPreferences（key rest_prompts.v1，不入 SQLite 与备份）；休息倒计时页按用户顺序逐条展示，空列表回退内置 6 条默认，列表区限高 220 可滚动。
- release APK 已产出（分 ABI：arm64-v8a / armeabi-v7a / x86_64）
- 专注计时三阶段 UI（2026-11-19）：待机倒计时/正计时切换；SopPickerSheet 固定「自由专注」入口；绑定/自由两套专注态与 4 步热切换（pauseForSwitch → 分段结算 → 选下一任务 → resumeAfterSwitch）；结束按 A/B/C 路由（A 确认或跳过当前段后聚合、B 静默聚合、C simpleMode 纯番茄结算）；暂停态可「继续专注」。
- 看板极简卡片 + 手风琴 + 记录级编辑（2026-11-19）：`session_card.dart` 改为 StatefulWidget，仅保留日期/时段/总时长/聚合精力·舒适度 + SOP 序列胶囊（无记录为「自由专注」），`AnimatedSize` 展开执行记录明细，记录行独立点击回调；删除 `_CategoryBadge` / `_TagBadge` 与会话级标签展示；`board_screen.dart` 注入 `recordsBySessionId` / `sopTitleOf` / `onRecordTap` / `onFreeEdit`，新增 `_onRecordEdit` 复用 SettleSheet 并重建完整 `ExecutionRecord`（copyWith 无法把 note 置 null）；删除 `tag_filter_sheet.dart` 与标签筛选入口。

### 已完成（2026-11-18 收口）

原「未完成 / 半成品」9 项已全部闭环：

1. **SOP↔番茄桥接**：`DatabaseHelper.saveFocusExecution` 单事务双写 `sessions` + `execution_records`，并把最终落盘 session id 回填到 `record.sessionId`，`duration_sec` 一并写入。
2. **计时与 SOP 联动**：倒计时自然归零由 TimerController 冻结计时并置 pendingSettlement / onNaturalFocusComplete；App 壳只保留全局监听入口，结算由专注页/全局弹窗分流；旧 autoSettle 自动落库路径仅保留测试兼容，页面退出不再自动写库。
3. **两套分类管理统一**：SOP 侧 `lib/sheets/category_manage_sheet.dart` 与番茄侧 `lib/screens/settings/category_manage_sheet.dart` 均支持新增/改名/改色/删除；删除统一走 `deleteCategoryAndReassign` 事务归入「未分类」`cat-uncategorized`；归档保留为软隐藏（两侧共享同一张表，SOP 侧无归档入口属既有语义）。
4. **跨 Store 刷新**：`lib/providers/category_sync.dart` 单例广播，Store `init` 订阅、`dispose` 退订；写操作事务提交后 `notifyChanged`，广播期间再次触发置 pending、合并重放以防重入。
5. **未分类分类**：DB 打开后 `_ensureUncategorizedCategory` 幂等补齐，删除分类事务内再次 ensure；未分类禁止删除/改名/改色/归档。
6. **SOP 打卡事务化**：`DatabaseHelper.recordExecutionWithArtifacts` 单事务写 record/issue/note，任一步失败整体回滚。
7. **FocusTimer 回调清理**：`FocusTimerScreen.dispose` 清空 `onFocusComplete` / `onRestComplete`，落库职责下沉到 App 壳。
8. **DatabaseHelper 初始化竞态**：缓存 `Future<Database>`（`_dbFuture`），并发 `database` 访问只 `openDatabase` 一次。
9. **注释与导航对齐**：页面注释已按实际二级页面 / 底部 Tab 修正。

### 测试与产物
- 71 个单元测试全部通过：`models_test` 12、`store_test` 10、`v4_test` 6、`regression_test` 7、`category_sync_test` 4、`session_records_test` 6、`timer_modes_test` 8、`focus_timer_duration_test` 3、`pomodoro_cards_export_generator_test` 8、rest_prompts_service_test 7。
- 版本：`version: 1.2.0+4`（versionName 1.2.0；分 ABI versionCode：armeabi-v7a 1004 / arm64-v8a 2004 / x86_64 4004）。
- 2026-11-19 产出分 ABI release APK（release 沿用 debug 签名；`apksigner 36.0.0` 校验三包均 Verifies，仅启用 v2 方案，签名者 `CN=Android Debug`，证书 SHA-256 `3894110c06cc5a8d7d6ef4c786348581114032b0d4058df02310c3e9f03dbe31`）：
  - `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`（19,874,924 B，versionName 1.1.0 / versionCode 2003，手机首选）
  - `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk`（17,376,200 B，versionCode 1003）
  - `build/app/outputs/flutter-apk/app-x86_64-release.apk`（21,431,920 B，versionCode 4003）
  - versionCode 含 Flutter 分 ABI 偏移（+2000/+1000/+4000）。
  - 归档安装包（各附同名 `.apk.sha1`，41 字节仅 40 位小写十六进制）：`D:\Document\agent2\release\SopFlow-二合一-v1.1.0+3-arm64-v8a.apk`（SHA1 `5b945bcff5cbce701b4cd9e26144d1e95090a01c`）、`D:\Document\agent2\release\SopFlow-二合一-v1.1.0+3-armeabi-v7a.apk`（SHA1 `54e08a2ea78655e95b3d0381794a848cc73df3a6`）、`D:\Document\agent2\release\SopFlow-二合一-v1.1.0+3-x86_64.apk`（SHA1 `b29ace8d3b36b9df9d2764846cacd61bce6a7a98`）。旧版 v1.0.1+2 三包仍保留在 `D:\Document\agent2\release\`。
- 2026-11-29 产出 v1.2.0+4 分 ABI release APK（release 沿用 debug 签名；apksigner 36.0.0 三包均 Verifies，仅 v2，`CN=Android Debug`，证书 SHA-256 `3894110c06cc5a8d7d6ef4c786348581114032b0d4058df02310c3e9f03dbe31`）：arm64-v8a 19,940,496 B / SHA1 `2468b60537a23b1018a8318221492e6ece7ef8a0`、armeabi-v7a 17,474,540 B / SHA1 `2be9d123b503d547780e94d95a8e5605fe868cc8`、x86_64 21,497,492 B / SHA1 `be124d7f20e51bf89ca248fee24aa3a42f9aeae4`；归档于 `D:\Document\agent2\release\`，各附同名 41 字节 `.apk.sha1`。

### 测试覆盖缺口
- 仍缺：PomodoroImportService、NotificationService、ExportService（分享文件行为）/ AiReportGenerator、Widget / 集成测试；全量卡片 Markdown 生成器已由 `pomodoro_cards_export_generator_test` 覆盖。
- 已覆盖：跨 Store 分类同步（`category_sync_test`）、`session_id` 桥接（`v4_test`），以及 PomodoroStore / TimerController 关键路径（`category_sync_test` / `regression_test` / `v4_test`）；另有 `timer_modes_test`（TimerController 双模式 / 暂停冻结 / 段落结算）。

### 已知风险
- `sessions` 表没有 `category_id` 列，删除分类改写的是 `category_name/category_color` 快照；如需实体列需在当前 v6 基础上升 v7 增量补列，本次未做。
- release 仍用 debug 签名，上架前需换正式签名。

## 12. 协作约定

1. 改动只在 `sop_flow/` 内进行，别碰根目录旧 `pomodoro_energy`。
2. 表结构变更必须走 `onUpgrade` 增量迁移（`oldVersion < N`），幂等，**禁止 drop / 重建**。
3. 新增 SOP 实体主键遵循前缀约定；跨表关系保持软关联（无外键）。
4. 别回退第 10 节的环境适配（sqlite hooks、compileSdk 36、kotlin.incremental=false、内存参数、desugaring、aliyun 镜像）。
5. 分类是共享表，改分类逻辑时注意两条线都要刷新（当前靠手动 reload，理想方向是抽统一领域服务）。
6. 若要让 SOP 与番茄真正融合（执行一次 SOP 生成番茄 Session），应落地 `execution_records.session_id` / `duration_sec` 的写入路径。
