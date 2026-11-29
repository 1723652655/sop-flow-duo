# SOP Flow 项目索引

## 项目位置

- **根目录** `D:\Document\agent2\` = **旧版番茄能量 `pomodoro_energy`（已废弃，不要改动、不要构建）**；根目录的 `README.md` / `DEVELOPMENT_NOTES.md` 描述的是旧版，勿据此判断现状。
- **当前活跃项目** = `D:\Document\agent2\sop_flow\`：数据库 `sop_flow.db`、Schema v6（8 张表，v6 新增 `sops.is_daily`）、底部 4 Tab（执行舱 / SOP 库 / 双维看板 / 数据与设置）。
- **权威交接文档** = `sop_flow/AGENTS.md`（改代码前先读；含架构、Schema、耦合点、构建环境适配与红线）。

> 本索引覆盖 `sop_flow/lib/**/*.dart`（55 个）与 `sop_flow/test/*.dart`（10 个），共 **65** 个 Dart 文件；路径均相对项目根目录。不含 `build/`。

## 入口与装配

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/main.dart | App 入口：`WidgetsFlutterBinding.ensureInitialized()`；Windows/Linux 下 `sqfliteFfiInit()` 并注入 `databaseFactoryFfi`，随后 `runApp(SopFlowApp)`。 | 系统 entrypoint（Flutter 引擎） |
| sop_flow/lib/app.dart | `SopFlowApp` 根组件：`MultiProvider` 注入 `SopStore` / `PomodoroStore` / `TimerController`；`_FocusAutoSettleBinder` 仅把 `onNaturalFocusComplete` 接入全局监听入口，自然到点由 Controller 冻结并置 `pendingSettlement`，App 壳不再直接落库（结算交由专注页 / 全局弹窗按情况 A/B/C 处理）；`MaterialApp` 仅深色主题。 | sop_flow/lib/main.dart |
| sop_flow/lib/screens/home_screen.dart | `HomeScreen`：底部导航 + `IndexedStack` 保活 4 Tab（执行舱 / SOP 库 / 双维看板 / 数据与设置）；`_openReview()` 切换看板到「问题·复盘」维度。 | sop_flow/lib/app.dart |

## models

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/models/category.dart | `Category` 实体（id / name / sortOrder / colorHex / defaultDurationMin / isArchived），`fromMap` / `toMap` / `copyWith`。SOP 按分类名引用，SOP 与番茄共享该实体。 | DatabaseHelper、SopStore、PomodoroStore、TimerController、两侧 CategoryManageSheet |
| sop_flow/lib/models/custom_tag.dart | `TagPolarity` 常量（pos/neg/neu + `label`）；`CustomTag` 实体（自增 id / name / polarity / useCount / lastUsedAt / isArchived），`fromMap` / `toMap` / `copyWith`。 | DatabaseHelper、PomodoroStore、TagManageSheet、AiReportGenerator、ExportService |
| sop_flow/lib/models/execution_record.dart | `ExecutionRecord` 实体：一次 SOP 打卡（sopId / versionNumber / score / executedAt / note / sessionId / durationSec / qualityLabel / v5 新增 energyScore / comfortScore / tagsSnapshot），`tagsSnapshot` 以 JSON 字符串落库并容忍历史空值，`fromMap` / `toMap` / `copyWith`。 | DatabaseHelper、SopStore、PomodoroStore、BoardScreen、FocusTimerScreen、RecordDetailScreen、ScoreChart、QuickExecuteSheet |
| sop_flow/lib/models/issue.dart | `IssueStatus` 枚举（open/resolved/ignored，`fromValue` 对未知值回退 open）；`Issue` 实体（sopId / executionId / description / status / resolution / resolvedByVersion / 时间戳），`isOpen`（仅 open 为 true）/ `fromMap` / `toMap`。闭环引擎核心实体。 | DatabaseHelper、SopStore、RecordDetailScreen、SopDetailScreen、ReviewScreen、IssueCloseSheet |
| sop_flow/lib/models/review_note.dart | `ReviewNote` 实体（sopId / executionId / 可空 title / content / createdAt），`displayTitle` 在无标题时取正文首行前 24 字；`fromMap` / `toMap` / `copyWith`。 | DatabaseHelper、SopStore、RecordDetailScreen、ReviewDetailScreen |
| sop_flow/lib/models/session.dart | `SessionStatus` 枚举；`TagSnapshot`（name/polarity 的 JSON 快照）；`Session` 番茄卡片实体（dateStr / 起止时间 / 计划与实际时长 / completed-abandoned / 分类名与颜色快照 / interruptionCount / energyScore / comfortScore / sopId / tagsSnapshot / note），含 `actualDurationMin`、`isCompleted`、`copyWith`、`fromMap` / `toMap`。 | DatabaseHelper、PomodoroStore、BoardScreen、DailyTrendChart、EnergyChart、SessionCard、FocusTimerScreen、SettleSheet、AiReportGenerator、ExportService |
| sop_flow/lib/models/sop.dart | `Sop` 实体（title / category 按名称 / isPeriodic / periodicRule / **isDaily（v6 新增，旧行缺字段默认 false）** / isDueToday / currentVersion / content / openIssuesCount / avgScore），`periodLabel` 对每日执行优先显示「每日」或自定义规则，`fromMap` / `toMap` / `copyWith`。 | DatabaseHelper、SopStore、FocusTimerScreen、SopPickerSheet、LibraryScreen、SopDetailScreen、TodayScreen、history / issue_close / quick_execute sheets |
| sop_flow/lib/models/sop_version.dart | `SopVersion` 实体（sopId / versionNumber / content / changeLog / createdAt），`fromMap` / `toMap`；顶层 `bumpVersion()` 递增版本号（v1.2→v1.3、v2.9→v2.10、v3→v4）。 | DatabaseHelper、SopStore、HistorySheets、IssueCloseSheet |

## db

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/db/database_helper.dart | `DatabaseHelper` 单例：Schema **v6** 建表/`onUpgrade` 增量迁移/种子数据；v4→v5 为 `execution_records` 逐列 try/catch 新增 `energy_score` / `comfort_score` / `tags_snapshot`，v5→v6 为 `sops` 独立 try/catch 新增 `is_daily INTEGER NOT NULL DEFAULT 0`（不 drop、不重建）。缓存 `Future<Database>` 防并发重复 open；`uncategorized` 兜底分类幂等补齐。CRUD 含 SOP/版本/记录/问题/复盘/分类/标签/会话，关键事务方法 `recordExecutionWithArtifacts`、`saveFocusExecution`（sessions + execution_records 双写）、`deleteCategoryAndReassign`、`renameCategoryCascade`、`ensureCategory`、`bumpTagUseCounts`、`deleteSops`，另有 `dbFilePath` / `close`。新增 1:N 查询 getRecordsBySessionId（executed_at ASC, id ASC）/ getSessionById / upsertSession / recalculateSessionAggregate（按 session_id 汇总执行记录均值回写 sessions，Schema 仍 v6）。 | SopStore、PomodoroStore、两侧 CategoryManageSheet、ExportService、PomodoroImportService |

## providers

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/providers/category_sync.dart | `CategorySync` 单例：共享 categories 表的跨 Store 变更广播；`addListener` / `removeListener` / `notifyChanged`，广播期间再次通知置 pending 合并重放以防重入。 | SopStore、PomodoroStore、PomodoroImportService |
| sop_flow/lib/providers/session_sync.dart | SessionSync 单例：执行记录变更后按 sessionId 广播，通知 PomodoroStore 重算外层 Session 精力/舒适度聚合；广播期间新通知入 pending 后重放。 | SopStore.updateRecord 触发；PomodoroStore.init 订阅、dispose 退订 |
| sop_flow/lib/providers/pomodoro_store.dart | `PomodoroStore`（ChangeNotifier）：番茄线内存状态（分类 / 标签 / 当日与全量会话 / 选中日期 / 最近分类）；`init` / `reloadAll` / `setSelectedDate` / `shiftDate` / `saveSession` / `saveFocusSession` / `autoSettleCompletedFocus` / `updateSession` / `deleteSession`、标签增改归档、分类增改归档删除、`sessionsBetween` / `allSessions`；聚合 getter（totalFocusSec / avgEnergy 等）。新增 finalizeSessionWithRecords（整卡聚合/自由专注兜底）与 recalculateSessionAggregate，并订阅 SessionSync。 | app.dart 创建；BoardScreen、FocusTimerScreen、SettingsScreen、TagManageSheet、番茄 CategoryManageSheet、TodayScreen |
| sop_flow/lib/providers/sop_store.dart | `SopStore`（ChangeNotifier）：SOP / 版本 / 执行记录 / 问题 / 复盘 / 分类全量内存镜像；`_reload()` 每次权威重算并回写 `avgScore` / `openIssuesCount`（仅统计 isOpen，ignored 不计入）；`todaySops` 过滤「定期且今日待执行」+「每日执行且今日未打卡」，`isExecutedToday` 按本地自然日判断，`dueTodayCount` 与 `todaySops` 同源；`createSop`（可带 isDaily）/ `setDailyExecution` / `recordExecution` / `updateRecord` / `addIssue` / `resolveIssue` / `ignoreIssue` / `addReviewNote` / `upgradeSop` / `restoreVersion` / 分类增删改 / `deleteSops` / 复盘增改删。新增 recordsBySessionId / fetchRecordsBySessionId；recordExecution 支持 sessionId/durationSec/executedAt；updateRecord 联动外层 Session 聚合重算与 SessionSync 广播。 | app.dart 创建；HomeScreen、TodayScreen、LibraryScreen、SopDetailScreen、ReviewScreen、RecordDetailScreen、ReviewDetailScreen、VersionDetailScreen、BoardScreen、FocusTimerScreen、SopPickerSheet 及 5 个 sheets |
| sop_flow/lib/providers/timer_controller.dart | `TimerMode`（countdown / countUp）、`TimerPhase`（idle / focusing / resting / paused）、`FocusCompletion` 落库快照、`TimerController` 计时状态机：绝对时间戳反算 + 可注入时钟 + `WidgetsBindingObserver` 校准；`totalElapsedSec` / `segmentElapsedSec` 双计时，`pauseForSwitch` / `resumeAfterSwitch` 暂停等待不计入有效时长并重置段落；预生成 `activeSessionId`，`markSegmentSettled` / `discardCurrentSegment` 管理分段落库；自然归零冻结计时并置 `pendingSettlement` + `onNaturalFocusComplete`（旧 `autoSettle` 保留兼容）；`SharedPreferences` 运行态持久化与恢复（含 mode / 暂停态 / 累计秒）。 | app.dart 创建；FocusTimerScreen、TodayScreen |

## screens

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/screens/today_screen.dart | `TodayScreen` 执行舱（Tab 1）：`_FocusLaunchCard` 番茄钟入口、`_OverviewBar` / `_OverviewCard` 概览（「今日待执行」与列表同用 `todaySops`）、今日 SOP 列表 `_TodaySopCard`；每日执行 SOP 当天打卡后从列表隐藏，次日自动回归。 | HomeScreen |
| sop_flow/lib/screens/library_screen.dart | `LibraryScreen` SOP 库（Tab 2）：搜索 / 分类 / 类型 / 仅待闭环过滤、`SopDetailScreen` 跳转、新建 SOP、SOP 侧分类管理、长按多选批量删除；内部 `_LibraryItem` / `_OpenCountBadge` / `_TypeChip` / `_TypeFilter`。 | HomeScreen |
| sop_flow/lib/screens/dashboard_screen.dart | `DashboardScreen` 双维看板壳（Tab 3）：`SegmentedButton` 在「精力·番茄」`BoardScreen` 与「问题·复盘」`ReviewScreen` 间切换。 | HomeScreen |
| sop_flow/lib/screens/settings/settings_screen.dart | `SettingsScreen` 数据与设置（Tab 4）：AI 诊断 Markdown 导出（`_RangePreset` 今日/本周/自定义区间）、全量番茄精力卡片一键 Markdown 导出（不受区间筛选影响，含关联执行记录）、结构化 JSON 备份、Markdown/JSON/DB 分享、番茄 `.db`/`.json` 导入、分类与标签管理入口、休息提示语管理入口（副标题显示已配置条数）。 | HomeScreen |
| sop_flow/lib/screens/sop_detail_screen.dart | `SopDetailScreen` SOP 独立看板：四宫格指标（`_ModuleA`）、「每日执行」开关 `_DailyExecutionCard`（调 `setDailyExecution`，不升版本）、近 12 次 `ScoreChart`、待闭环问题（`去闭环` + 次要`忽略`入口）、标准正文 `_StepContent` + 底部打卡。 | LibraryScreen、TodayScreen、ReviewDetailScreen |
| sop_flow/lib/screens/record_detail_screen.dart | `RecordDetailScreen` 单次执行记录详情：精确时间 / 版本 / 完成质量 / 精力·舒适度 / 体感标签 / 时长 / 备注 / 衍生问题 `_IssueRow`（按 open/resolved/ignored 分别渲染）/ 关联复盘跳转；历史记录缺失新字段时自动隐藏对应区块。 | HistorySheets（RecordsSheet） |
| sop_flow/lib/screens/review_detail_screen.dart | `ReviewDetailScreen` 复盘全文：沉浸阅读、编辑/删除、跳所属 SOP、展示关联执行评分。 | ReviewScreen、RecordDetailScreen、HistorySheets（NotesSheet） |
| sop_flow/lib/screens/review_screen.dart | `ReviewScreen` 看板「问题·复盘」维度：待闭环问题池 `_IssuePool`（`去闭环` + 次要`忽略`入口）/ 复盘归档流 `_ReviewTimeline`，闭环弹窗入口。 | DashboardScreen |
| sop_flow/lib/screens/version_detail_screen.dart | `VersionDetailScreen` 历史版本快照：完整正文 `_ContentView`、变更说明、创建时间、「恢复为最新版」（调 `restoreVersion`）。 | HistorySheets（VersionSheet） |
| sop_flow/lib/screens/score_chart.dart | `ScoreChart`：fl_chart 近 N 次执行分数平滑折线（Y 轴 1~5，低分节点红色高亮，空态提示）。 | SopDetailScreen |
| sop_flow/lib/screens/focus_timer/focus_timer_screen.dart | `FocusTimerScreen` 专注计时页（从执行舱 push）：待机态支持倒计时/正计时切换（正计时隐藏时长选择器、表盘 00:00），经 `SopPickerSheet` 选 SOP 或「自由专注」启动；专注态绑定 SOP 显示标题 + 步骤清单，自由态显示「自由专注中」；主按钮「完成当前任务 / 切换」严格执行 pauseForSwitch → 前段结算落 ExecutionRecord(activeSessionId) → 选下一任务 → resumeAfterSwitch（取消则恢复原任务）；暂停态显示「已暂停 / 继续专注」。结束按 A（绑定 SOP：确认结算写末段并聚合 / 跳过则 discard 当前段后聚合已有记录）/ B（自由态已有记录静默聚合）/ C（全程自由 0 记录走 pure 结算）归档并进入休息；倒计时启动时长始终取待机页手选的 `_durationMin`（分类默认时长仅写入 Category 元数据，不再覆盖用户选择），正计时传 0；休息态经 RestPromptsService.loadForDisplay() 按用户顺序逐条展示提示语（原 spa_outlined 小草图标，区域限高 220 可滚动）。 | TodayScreen |
| sop_flow/lib/screens/focus_timer/settle_sheet.dart | `SettleDraft` / `SettleResult` / `SettleSheet` + 可复用表单 `SettleForm` / `SettleFormData`：番茄结算面板（专注度/舒适度、完成质量、体感标签、复盘、问题），表单体同时供 `QuickExecuteSheet` 复用，避免两套近似 UI；SettleSheet 另支持 secondaryLabel + SettleSkip（跳过当前段落）与 simpleMode（仅精力/舒适度/整体备注，隐藏完成质量、问题、体感标签），QuickExecuteSheet 默认不传保持原行为。 | FocusTimerScreen、BoardScreen、QuickExecuteSheet |
| sop_flow/lib/screens/focus_timer/sop_picker_sheet.dart | `SopPickerSheet`：开始专注 / 中途切换时的 SOP 选择弹层，顶部固定「不绑定 SOP（自由专注）」入口，分类筛选胶囊 + is_due_today 置顶；返回 `SopPickResult`（bound 具体 SOP / free 自由专注，取消为 null），title 可定制。 | FocusTimerScreen |
| sop_flow/lib/screens/board/board_screen.dart | `BoardScreen` 精力·番茄看板：日期切换、当日概览统计 `_Stat`、`EnergyChart` + `DailyTrendChart`、极简卡片流（按 `recordsBySessionId` 注入执行记录、`sopTitleOf` 解析标题、记录级 `_onRecordEdit` 与无记录 `_onEditCard`）；标签筛选入口已移除。 | DashboardScreen |
| sop_flow/lib/screens/board/daily_trend_chart.dart | `DailyTrendChart`：fl_chart 按日平均专注度 & 舒适度双折线（舒适度跳过无数据日），含 `_LegendDot`。 | BoardScreen |
| sop_flow/lib/screens/board/energy_chart.dart | `EnergyChart`：当日 24h 专注度 & 舒适度双序列走势（x 轴取结束时刻），含 `_LegendDot`。 | BoardScreen |
| sop_flow/lib/screens/board/session_card.dart | `SessionCard`（StatefulWidget）极简番茄卡：日期/起止时间/总时长/聚合精力·舒适度 + SOP 序列胶囊（无记录为「自由专注」）+ `AnimatedSize` 手风琴明细 + 记录点击；`_MetricText` / `_SequenceChip` / `_RecordRow` / `_QualityChip` / `_TagChip`；已删除 `_CategoryBadge` / `_TagBadge` / `_TagFilter`。 | BoardScreen |
| sop_flow/lib/screens/settings/category_manage_sheet.dart | 番茄侧 `CategoryManageSheet`：分类新增/编辑/改色/默认时长/归档/删除，走 `PomodoroStore`。 | SettingsScreen |
| sop_flow/lib/screens/settings/tag_manage_sheet.dart | `TagManageSheet`：体感标签新增/改名/改极性/归档，`_TagEditResult` 编辑弹窗。 | SettingsScreen |
| sop_flow/lib/screens/settings/rest_prompt_manage_sheet.dart | `RestPromptManageSheet`：休息提示语管理弹层，支持新增/编辑/删除/拖拽排序（ReorderableListView.onReorderItem）/恢复默认，每次操作立即持久化。 | SettingsScreen |

## services

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/services/pomodoro_import_service.dart | `ImportResult` 计数 + `PomodoroImportService.importDb` / `importJson`：把旧番茄能量导出的 `.db` / `.json` 合并进当前库（categories 按 name 对齐、custom_tags 合并计数与最近使用、sessions 按主键 replace），单事务执行并广播分类变更。 | SettingsScreen |
| sop_flow/lib/services/ai_report_generator.dart | `AiReportGenerator.generateDay` / `generateRange`：把番茄会话拼成 Markdown 诊断日志（概览、时间线、高频标签、AI Prompt）。 | SettingsScreen |
| sop_flow/lib/services/pomodoro_cards_export_generator.dart | `PomodoroCardsExportGenerator.generate`：全量 Session（6 字段白名单）+ 1:N 执行记录（按 `executed_at ASC, id ASC`）拼装 Markdown；缺失 SOP 回退 `[已删除 SOP]`，多行备注用引用块，空数据输出合法空文档。 | SettingsScreen |
| sop_flow/lib/services/export_service.dart | `ExportService`：`copyToClipboard`、`shareMarkdown(content, dateLabel, {fileName})`（fileName 为空时沿用 `番茄能量_日期.md`）/ `shareJson` / `shareDb` 文件分享、`buildExportJson` 结构化备份、`fileDateLabel`。 | SettingsScreen |
| sop_flow/lib/services/notification_service.dart | `NotificationService` 单例：Android/iOS 通知渠道、时区库 + 定时通知、到点长震动，桌面端静默跳过；`init` / `scheduleFocusComplete` / `cancelAll` / `vibrate`。 | TimerController |
| sop_flow/lib/services/rest_prompts_service.dart | `RestPromptsService`：休息提示语 SharedPreferences 持久化（key `rest_prompts.v1`，不碰 SQLite、不参与导入导出备份）；`load` 原样读取（无记录返回默认副本）/ `loadForDisplay` 空态回退默认 / `save` trim 并过滤空串 / `resetToDefault` 移除存储。 | SettingsScreen、RestPromptManageSheet、FocusTimerScreen |

## sheets

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/sheets/new_sop_sheet.dart | `NewSopSheet`：新建 SOP 半屏表单（标题 / 分类 / 周期规则 / 每日执行 / 正文 / 今日待办 / 定期）。 | LibraryScreen |
| sop_flow/lib/sheets/quick_execute_sheet.dart | `QuickExecuteSheet`：快捷执行打卡，直接复用 `SettleForm`（专注度/舒适度、完成质量、体感标签、复盘、问题），保留衍生问题与顺手复盘开关；提交走 `SopStore.recordExecution` 单事务。 | SopDetailScreen、TodayScreen |
| sop_flow/lib/sheets/issue_close_sheet.dart | `IssueCloseSheet`：问题闭环弹窗（解决方案 + 可选同步修改 SOP 并升级版本：bumpVersion / 展开正文编辑 / 写 ChangeLog / 置 resolved）。 | SopDetailScreen、ReviewScreen |
| sop_flow/lib/sheets/category_manage_sheet.dart | SOP 侧 `CategoryManageSheet`：分类新增 / 重命名 / 删除（含级联说明），走 `SopStore`。 | LibraryScreen |
| sop_flow/lib/sheets/history_sheets.dart | 5 个 SOP 弹层：`VersionSheet` 历史版本、`RecordsSheet` 执行流水、`NotesSheet` 复盘列表、`EditUpgradeSheet` 编辑并升级、`AddIssueSheet` 记问题；公共壳 `_SheetScaffold`。 | SopDetailScreen |

## theme / utils / widgets

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/lib/theme/app_colors.dart | `AppColors` OLED 设计令牌：黑曜石背景 / 表面 / 文本层级 / 主色 / 语义色 / 质量色 / `categoryColor` 等静态常量。 | app_theme、widgets/common 及 20+ UI 文件 |
| sop_flow/lib/theme/app_theme.dart | `AppTheme.dark()`：Material 3 暗色主题（纯黑画布、深色卡片、微光边框、组件统一配色）。 | sop_flow/lib/app.dart |
| sop_flow/lib/theme/category_palette.dart | `categoryPalette`：10 色分类色板常量，SOP 与番茄两侧分类管理共用。 | SOP 侧与番茄侧 CategoryManageSheet |
| sop_flow/lib/utils/color_utils.dart | 颜色工具：`parseHex`、`energyColor` / `energyColorHex`（精力 1~5 映射）、`polarityColor` / `polarityColorHex`、`onColor`。 | Board 卡片与图表、FocusTimerScreen、SettleSheet、TagManageSheet、两侧 CategoryManageSheet |
| sop_flow/lib/utils/format_utils.dart | 日期/时间/分数/时长格式化（无 locale 依赖）：`dateToStr`、`dateOnly`、`dateToCn`、`relativeDate`、`timeToHHMM`、`formatScore`、`formatDurationSec`、`stars`、`qualityFromScore`、`scoreFromQuality`、`sessionIdFrom` 等。 | SopStore/PomodoroStore、Board 全组、FocusTimer 组、SOP 详情/列表/详情页、SettingsScreen、sheets、common |
| sop_flow/lib/utils/sheets.dart | `openSheet<T>()`：统一 `showModalBottomSheet` 半屏弹层入口（isScrollControlled + useSafeArea）。 | LibraryScreen、ReviewScreen、SopDetailScreen、TodayScreen |
| sop_flow/lib/widgets/common.dart | 通用 UI 组件：`CategoryChip`、`TypeTag`、`OpenIssueBadge`、`ResolvedBadge`、`PeriodTag`、`ScoreStar`、`SectionHeader`、`StatTile`、`EmptyHint`；轻量交互 `confirmIgnoreIssue`（忽略问题二次确认）。 | LibraryScreen、RecordDetailScreen、ReviewDetailScreen、ReviewScreen、SopDetailScreen、TodayScreen、HistorySheets |

## test

| 文件 | 用途 | 入口/调用方 |
|---|---|---|
| sop_flow/test/models_test.dart | 12 个用例：`bumpVersion` 递增、`IssueStatus.fromValue` 容错（含 ignored）、Sop/ExecutionRecord/Issue（含 ignored）/ReviewNote 序列化往返、`periodLabel`、`format_utils`（formatScore/dateToStr/relativeDate）。 | `flutter test` |
| sop_flow/test/store_test.dart | 10 个用例：SopStore 聚合字段权威重算、`recordExecution` 联动建问题/复盘、`resolveIssue` 升级与不升级、`ignoreIssue` 权威重算计数并移出待闭环列表、`createSop` 生成 v1.0、每日执行今日未执行入列、今日打卡后隐藏且计数同步、昨日打卡今日仍显示、`isDaily` 序列化往返与旧数据默认 false。 | `flutter test` |
| sop_flow/test/v4_test.dart | 6 个用例：3→4 迁移新增 comfort_score/sop_id/quality_label、4→5 迁移新增 energy_score/comfort_score/tags_snapshot 且旧行保留、5→6 迁移新增 sops.is_daily 且旧行保留默认 0、`saveFocusExecution` 单事务双写、`scoreFromQuality`/`qualityFromScore` 质量标签映射。 | `flutter test` |
| sop_flow/test/regression_test.dart | 7 个用例：未分类兜底幂等与删除归入、打卡事务失败回滚/成功同事务、并发初始化同一连接、TimerController 自动落库。 | `flutter test` |
| sop_flow/test/category_sync_test.dart | 4 个用例：SOP 新增分类番茄侧可见、番茄删分类 SOP 刷新且引用归未分类、改名/改色双向同步、未分类两侧均不可删。 | `flutter test` |
| sop_flow/test/session_records_test.dart | 6 个用例：单 Session 多条记录乱序写入后按 executedAt 升序查询、整卡均值聚合覆盖手动值、records 传空时回查数据库聚合、纯自由专注手动分值、无记录缺 energyScore 抛错、二次编辑记录后 SOP 均分与 Session 聚合双向同步。 | flutter test |
| sop_flow/test/pomodoro_cards_export_generator_test.dart | 8 个用例：空数据、纯自由专注白名单、记录排序（同时间戳 id 兜底）、已删除 SOP 回退、执行记录全字段与标签极性、可空字段、多行备注引用块、内存库全量聚合且 Schema 仍 v6。 | `flutter test` |
| sop_flow/test/timer_modes_test.dart | 8 个用例：倒计时走表、正计时累加且不自动结束、`pauseForSwitch` 暂停期间不累计、`resumeAfterSwitch` 切换 SOP 并重置段落、`discardCurrentSegment` 只扣未完成段落、`activeSessionId` / `markSegmentSettled` 去重累计、自然归零进入 `pendingSettlement` 且旧 `autoSettle` 兼容、回调后绑定补触发。 | flutter test |
| sop_flow/test/focus_timer_duration_test.dart | 3 个 widget 用例：待机页手选 25 分钟后选择分类默认 40 的 SOP，`plannedDurationMin` 仍为 25 且 `Category.defaultDurationMin` 保留 40；自由专注仍为 25；正计时模式 `durationMin` 为 0。 | flutter test |
| sop_flow/test/rest_prompts_service_test.dart | 7 个用例：首次无数据返回默认、trim 过滤空白、增删改完整列表保存、排序后持久化一致、全删后 load 为空且 loadForDisplay 回退默认、恢复默认、重新读取一致。 | `flutter test` |
