// 模块用途: SQLite 单例：建表 / 增量迁移 / 种子数据 / 全部读写与关键事务。
// 输入: 各实体 toMap、SQL 条件、事务回调；测试可覆盖 pathOverride。
// 输出: 查询结果实体列表 / 最终落盘 id；saveFocusExecution 与 recordExecutionWithArtifacts 原子写多表。
// 状态文件: sop_flow.db（8 张表，Schema v6：sops.is_daily）。
// 调用方: SopStore、PomodoroStore、两侧 CategoryManageSheet、ExportService、PomodoroImportService。
// 已知坑: 迁移只能走 onUpgrade 的 oldVersion < N 增量分支，每条 ALTER 独立 try/catch；严禁 DROP / deleteDatabase / 重建库；session 可通过 session_id 软关联多条 execution_records，聚合字段由 recalculateSessionAggregate 重算。
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/category.dart';
import '../models/custom_tag.dart';
import '../models/execution_record.dart';
import '../models/issue.dart';
import '../models/review_note.dart';
import '../models/session.dart';
import '../models/sop.dart';
import '../models/sop_version.dart';

/// SQLite 初始化与全部读写入口（单例）。
///
/// 桌面端（Windows）的 ffi 工厂已在 [main] 中注入，此处依赖 sqflite
/// 的统一 [openDatabase] 接口。
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const _dbName = 'sop_flow.db';

  /// 数据库 Schema 版本。升级仅允许走 [onUpgrade] 增量迁移，严禁破坏性重置。
  static const int currentDbVersion = 6;

  /// 删除分类时的兜底分类约定 id / 名称 / 颜色（幂等补齐，不占用用户可编辑 id）。
  static const String uncategorizedCategoryId = 'cat-uncategorized';
  static const String uncategorizedCategoryName = '未分类';
  static const String uncategorizedCategoryColor = '#64748B';

  /// 缓存「打开中/已打开」的 Future，而不是缓存已完成的 Database。
  ///
  /// 两个 Store 并发 init 时都会拿到同一个 Future，避免 [openDatabase] 被执行两次。
  Future<Database>? _dbFuture;

  /// 测试时可覆盖数据库文件路径（如 `inMemoryDatabasePath`）。
  String? pathOverride;

  Future<Database> get database => _dbFuture ??= _initDb();

  Future<Database> _initDb() async {
    final path = pathOverride ??
        p.join((await getApplicationDocumentsDirectory()).path, _dbName);
    final db = await openDatabase(
      path,
      version: currentDbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    );
    // 数据库打开后无条件幂等补齐「未分类」兜底分类（不提升 schema 版本）。
    await _ensureUncategorizedCategory(db);
    return db;
  }

  /// 返回数据库文件的绝对路径（用于导出 / 冷备份分享）。
  Future<String> dbFilePath() async {
    final path = pathOverride ??
        p.join((await getApplicationDocumentsDirectory()).path, _dbName);
    return path;
  }

  /// 增量迁移：逐级演进，绝不 drop 表 / 重建库，保证覆盖安装不丢数据。
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // 预留版本阶梯：if (oldVersion < 2) { ... }
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS categories (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          sort_order INTEGER NOT NULL DEFAULT 0
        )
      ''');
      try {
        await db.execute("ALTER TABLE review_notes ADD COLUMN title TEXT");
      } catch (_) {
        // 列已存在时忽略（幂等兜底）。
      }
      await _ensureCategories(db);
    }
    if (oldVersion < 3) {
      // 每条 ALTER 独立 try/catch：列已存在时忽略，保证迁移幂等。
      try {
        await db.execute(
            "ALTER TABLE categories ADD COLUMN color_hex TEXT NOT NULL DEFAULT '#3B82F6'");
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE categories ADD COLUMN default_duration_min INTEGER NOT NULL DEFAULT 40');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE categories ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE execution_records ADD COLUMN session_id TEXT');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE execution_records ADD COLUMN duration_sec INTEGER NOT NULL DEFAULT 0');
      } catch (_) {
        // 列已存在时忽略。
      }
      await _createPomodoroTables(db);
    }
    if (oldVersion < 4) {
      // v4：番茄结算新增舒适度 + SOP 关联；执行记录新增完成质量标签。
      // 每条 ALTER 独立 try/catch，保证幂等（列已存在时忽略）。
      try {
        await db.execute('ALTER TABLE sessions ADD COLUMN comfort_score INTEGER');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute('ALTER TABLE sessions ADD COLUMN sop_id TEXT');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE execution_records ADD COLUMN quality_label TEXT');
      } catch (_) {
        // 列已存在时忽略。
      }
    }
    if (oldVersion < 5) {
      // v5：SOP 执行记录对齐番茄结算的体感维度。
      // 每条 ALTER 独立 try/catch，保证幂等（列已存在时忽略，单列失败不影响其他列）。
      try {
        await db.execute(
            'ALTER TABLE execution_records ADD COLUMN energy_score INTEGER');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE execution_records ADD COLUMN comfort_score INTEGER');
      } catch (_) {
        // 列已存在时忽略。
      }
      try {
        await db.execute(
            'ALTER TABLE execution_records ADD COLUMN tags_snapshot TEXT');
      } catch (_) {
        // 列已存在时忽略。
      }
    }
    if (oldVersion < 6) {
      // v6：SOP 支持「每日执行」标记。单列独立 try/catch，幂等。
      try {
        await db.execute(
            'ALTER TABLE sops ADD COLUMN is_daily INTEGER NOT NULL DEFAULT 0');
      } catch (_) {
        // 列已存在（或旧测试库没有 sops 表）时忽略。
      }
    }
  }

  /// 创建番茄能量核心表（custom_tags / sessions）及索引（幂等）。
  Future<void> _createPomodoroTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS custom_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE NOT NULL,
        polarity TEXT NOT NULL DEFAULT 'neu',
        use_count INTEGER NOT NULL DEFAULT 0,
        last_used_at TEXT,
        is_archived INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sessions (
        id TEXT PRIMARY KEY,
        date_str TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        planned_duration_min INTEGER NOT NULL,
        actual_duration_sec INTEGER NOT NULL,
        status TEXT NOT NULL,
        category_name TEXT NOT NULL,
        category_color TEXT NOT NULL,
        interruption_count INTEGER NOT NULL DEFAULT 0,
        energy_score INTEGER NOT NULL,
        comfort_score INTEGER,
        sop_id TEXT,
        tags_snapshot TEXT NOT NULL,
        note TEXT DEFAULT ''
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sessions_date ON sessions(date_str)');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE sops (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        is_periodic INTEGER NOT NULL,
        periodic_rule TEXT,
        is_daily INTEGER NOT NULL DEFAULT 0,
        is_due_today INTEGER NOT NULL,
        current_version TEXT NOT NULL,
        content TEXT NOT NULL,
        open_issues_count INTEGER NOT NULL DEFAULT 0,
        avg_score REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE sop_versions (
        id TEXT PRIMARY KEY,
        sop_id TEXT NOT NULL,
        version_number TEXT NOT NULL,
        content TEXT NOT NULL,
        change_log TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE execution_records (
        id TEXT PRIMARY KEY,
        sop_id TEXT NOT NULL,
        version_number TEXT NOT NULL,
        score REAL NOT NULL,
        executed_at TEXT NOT NULL,
        note TEXT,
        session_id TEXT,
        duration_sec INTEGER NOT NULL DEFAULT 0,
        quality_label TEXT,
        energy_score INTEGER,
        comfort_score INTEGER,
        tags_snapshot TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE issues (
        id TEXT PRIMARY KEY,
        sop_id TEXT NOT NULL,
        execution_id TEXT,
        description TEXT NOT NULL,
        status TEXT NOT NULL,
        resolution TEXT,
        resolved_by_version TEXT,
        created_at TEXT NOT NULL,
        resolved_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE review_notes (
        id TEXT PRIMARY KEY,
        sop_id TEXT NOT NULL,
        execution_id TEXT,
        title TEXT,
        content TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        color_hex TEXT NOT NULL DEFAULT '#3B82F6',
        default_duration_min INTEGER NOT NULL DEFAULT 40,
        is_archived INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute(
        'CREATE INDEX idx_versions_sop ON sop_versions(sop_id)');
    await db.execute(
        'CREATE INDEX idx_records_sop ON execution_records(sop_id)');
    await db.execute('CREATE INDEX idx_issues_sop ON issues(sop_id)');
    await db.execute(
        'CREATE INDEX idx_notes_sop ON review_notes(sop_id)');

    // ------------------------------------------------------------ v3 番茄能量
    await _createPomodoroTables(db);

    await _seed(db);
  }

  // ------------------------------------------------------------------- SOP

  Future<List<Sop>> getSops() async {
    final db = await database;
    final rows = await db.query('sops');
    return rows.map(Sop.fromMap).toList();
  }

  Future<void> insertSop(Sop s) async {
    final db = await database;
    await db.insert('sops', s.toMap());
  }

  Future<void> updateSop(Sop s) async {
    final db = await database;
    await db.update('sops', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
  }

  // ------------------------------------------------------------- SOPVersion

  Future<List<SopVersion>> getVersions() async {
    final db = await database;
    final rows = await db.query('sop_versions', orderBy: 'created_at DESC');
    return rows.map(SopVersion.fromMap).toList();
  }

  Future<void> insertVersion(SopVersion v) async {
    final db = await database;
    await db.insert('sop_versions', v.toMap());
  }

  // --------------------------------------------------------- ExecutionRecord

  Future<List<ExecutionRecord>> getRecords() async {
    final db = await database;
    final rows =
        await db.query('execution_records', orderBy: 'executed_at DESC');
    return rows.map(ExecutionRecord.fromMap).toList();
  }

  /// 按 session_id 取一个 Session 挂载的全部执行记录（1:N）。
  ///
  /// 按执行时间升序返回，时间相同用 id 升序兜底，保证聚合与展示顺序稳定。
  Future<List<ExecutionRecord>> getRecordsBySessionId(String sessionId) async {
    final db = await database;
    final rows = await db.query(
      'execution_records',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'executed_at ASC, id ASC',
    );
    return rows.map(ExecutionRecord.fromMap).toList();
  }

  /// 单事务写入一次执行打卡及其派生物（问题 / 复盘）。
  ///
  /// 任一步失败整体回滚，避免留下「有执行记录却没有问题/复盘」的半截数据。
  Future<void> recordExecutionWithArtifacts({
    required ExecutionRecord record,
    Issue? issue,
    ReviewNote? note,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('execution_records', record.toMap());
      if (issue != null) {
        await txn.insert('issues', issue.toMap());
      }
      if (note != null) {
        await txn.insert('review_notes', note.toMap());
      }
    });
  }

  /// 更新单条执行记录（看板卡片编辑时同步完成情况/评分/备注）。
  Future<void> updateRecord(ExecutionRecord r) async {
    final db = await database;
    await db.update(
      'execution_records',
      r.toMap(),
      where: 'id = ?',
      whereArgs: [r.id],
    );
  }

  /// 按 session_id 反查执行记录（番茄结算双写时回填，编辑卡片时同步）。
  Future<ExecutionRecord?> getRecordBySessionId(String sessionId) async {
    final db = await database;
    final rows = await db.query(
      'execution_records',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ExecutionRecord.fromMap(rows.first);
  }

  // ------------------------------------------------------------------ Issue

  Future<List<Issue>> getIssues() async {
    final db = await database;
    final rows = await db.query('issues', orderBy: 'created_at DESC');
    return rows.map(Issue.fromMap).toList();
  }

  Future<void> insertIssue(Issue i) async {
    final db = await database;
    await db.insert('issues', i.toMap());
  }

  Future<void> updateIssue(Issue i) async {
    final db = await database;
    await db.update('issues', i.toMap(), where: 'id = ?', whereArgs: [i.id]);
  }

  // ------------------------------------------------------------- ReviewNote

  Future<List<ReviewNote>> getNotes() async {
    final db = await database;
    final rows = await db.query('review_notes', orderBy: 'created_at DESC');
    return rows.map(ReviewNote.fromMap).toList();
  }

  Future<void> insertNote(ReviewNote n) async {
    final db = await database;
    await db.insert('review_notes', n.toMap());
  }

  Future<void> updateNote(ReviewNote n) async {
    final db = await database;
    await db.update('review_notes', n.toMap(), where: 'id = ?', whereArgs: [n.id]);
  }

  Future<void> deleteNote(String id) async {
    final db = await database;
    await db.delete('review_notes', where: 'id = ?', whereArgs: [id]);
  }

  // -------------------------------------------------------------- Category

  Future<List<Category>> getCategories({bool includeArchived = false}) async {
    final db = await database;
    final rows = await db.query(
      'categories',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(Category.fromMap).toList();
  }

  Future<void> insertCategory(Category c) async {
    final db = await database;
    await db.insert('categories', c.toMap());
  }

  Future<void> updateCategory(Category c) async {
    final db = await database;
    await db.update('categories', c.toMap(), where: 'id = ?', whereArgs: [c.id]);
  }

  /// 删除分类并把它名下的全部引用归入「未分类」。
  ///
  /// 事务内顺序：ensure 兜底分类 → 删除 categories 行 → 批量改写
  /// `sops.category` 与 `sessions` 的分类引用 → 提交。任一步失败整体回滚。
  ///
  /// 说明：当前 Schema v4 的 `sessions` 以 `category_name/category_color`
  /// 快照引用分类，没有 `category_id` 列；这里会检测该列是否真实存在，
  /// 若未来 schema 新增则一并改写，避免遗漏。方法幂等：重复调用直接返回，
  /// 不报错。「未分类」自身（按 id 或名称识别）禁止删除。
  Future<void> deleteCategoryAndReassign(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'categories',
        columns: ['name'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final name = rows.first['name'] as String;
      if (id == uncategorizedCategoryId || name == uncategorizedCategoryName) {
        return;
      }

      await _ensureUncategorizedCategory(txn);
      await txn.delete('categories', where: 'id = ?', whereArgs: [id]);

      // SOP 按名称引用分类。
      await txn.update(
        'sops',
        {'category': uncategorizedCategoryName},
        where: 'category = ?',
        whereArgs: [name],
      );

      // 番茄 session：当前按名称/颜色快照引用；兼容未来可能新增的 category_id。
      final sessionCols = await txn.rawQuery('PRAGMA table_info(sessions)');
      final colNames =
          sessionCols.map((r) => r['name'] as String).toSet();
      if (colNames.contains('category_id')) {
        await txn.update(
          'sessions',
          {'category_id': uncategorizedCategoryId},
          where: 'category_id = ?',
          whereArgs: [id],
        );
      }
      if (colNames.contains('category_name')) {
        final values = <String, Object?>{
          'category_name': uncategorizedCategoryName,
        };
        if (colNames.contains('category_color')) {
          values['category_color'] = uncategorizedCategoryColor;
        }
        await txn.update(
          'sessions',
          values,
          where: 'category_name = ?',
          whereArgs: [name],
        );
      }
    });
  }

  /// 分类改名：事务内同步 categories 行与全部引用它的 SOP。
  ///
  /// 与删除一样禁止改动「未分类」自身；重复传入相同名称时直接返回。
  Future<void> renameCategoryCascade(String id, String newName) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'categories',
        columns: ['name'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final oldName = rows.first['name'] as String;
      if (id == uncategorizedCategoryId || oldName == uncategorizedCategoryName) {
        return;
      }
      if (oldName == newName.trim()) return;

      await txn.update(
        'categories',
        {'name': newName.trim()},
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.update(
        'sops',
        {'category': newName.trim()},
        where: 'category = ?',
        whereArgs: [oldName],
      );
    });
  }

  Future<void> archiveCategory(String id) async {
    final db = await database;
    await db.update('categories', {'is_archived': 1},
        where: 'id = ?', whereArgs: [id]);
  }

  /// 分类名变更时，级联同步所有引用该分类名的 SOP（重命名/删除均复用）。
  Future<void> updateSopCategory(String oldName, String newName) async {
    final db = await database;
    await db.update('sops', {'category': newName},
        where: 'category = ?', whereArgs: [oldName]);
  }

  /// 若分类不存在则落盘（保证新建 SOP 的自定义分类可被筛选）。
  ///
  /// [colorHex] 仅供新建时使用；同名分类已存在时不覆盖其颜色/时长。
  Future<void> ensureCategory(
    String name, {
    String colorHex = '#3B82F6',
  }) async {
    final db = await database;
    final exists = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM categories WHERE name = ?',
        [name],
      ),
    );
    if ((exists ?? 0) > 0) return;
    final order = Sqflite.firstIntValue(
          await db.rawQuery('SELECT MAX(sort_order) FROM categories'),
        ) ??
        0;
    await db.insert('categories', {
      'id': 'cat-${DateTime.now().microsecondsSinceEpoch}',
      'name': name,
      'sort_order': order + 1,
      'color_hex': colorHex,
    });
  }

  // ------------------------------------------------------------- CustomTag

  Future<List<CustomTag>> getTags({bool includeArchived = false}) async {
    final db = await database;
    final rows = await db.query(
      'custom_tags',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'use_count DESC, id ASC',
    );
    return rows.map(CustomTag.fromMap).toList();
  }

  Future<int> insertTag(CustomTag t) async {
    final db = await database;
    return db.insert(
      'custom_tags',
      t.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> updateTag(CustomTag t) async {
    final db = await database;
    await db.update(
      'custom_tags',
      t.toMap(),
      where: 'id = ?',
      whereArgs: [t.id],
    );
  }

  Future<void> archiveTag(int id) async {
    final db = await database;
    await db.update(
      'custom_tags',
      {'is_archived': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 结算时批量累加所选标签的使用频次。
  Future<void> bumpTagUseCounts(List<TagSnapshot> tags) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final batch = db.batch();
    for (final t in tags) {
      batch.rawUpdate(
        'UPDATE custom_tags SET use_count = use_count + 1, last_used_at = ? WHERE name = ?',
        [now, t.name],
      );
    }
    await batch.commit(noResult: true);
  }

  // --------------------------------------------------------------- Session

  Future<List<Session>> getSessionsByDate(String dateStr) async {
    final db = await database;
    final rows = await db.query(
      'sessions',
      where: 'date_str = ?',
      whereArgs: [dateStr],
      orderBy: 'start_time ASC',
    );
    return rows.map(Session.fromMap).toList();
  }

  Future<List<Session>> getSessionsBetween(
    String startDate,
    String endDate,
  ) async {
    final db = await database;
    final rows = await db.query(
      'sessions',
      where: 'date_str >= ? AND date_str <= ?',
      whereArgs: [startDate, endDate],
      orderBy: 'date_str ASC, start_time ASC',
    );
    return rows.map(Session.fromMap).toList();
  }

  Future<List<Session>> getAllSessions() async {
    final db = await database;
    final rows =
        await db.query('sessions', orderBy: 'date_str ASC, start_time ASC');
    return rows.map(Session.fromMap).toList();
  }

  /// 按主键取单张 Session 卡片；不存在返回 null。
  Future<Session?> getSessionById(String id) async {
    final db = await database;
    final rows = await db.query(
      'sessions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Session.fromMap(rows.first);
  }

  /// 幂等写入 Session：事务内先 update，受影响行数为 0 再 insert。
  ///
  /// 不使用 [ConflictAlgorithm.replace]，避免整行替换带来的隐式删除语义。
  Future<void> upsertSession(Session s) async {
    final db = await database;
    await db.transaction((txn) async {
      final affected = await txn.update(
        'sessions',
        s.toMap(),
        where: 'id = ?',
        whereArgs: [s.id],
      );
      if (affected == 0) {
        await txn.insert('sessions', s.toMap());
      }
    });
  }

  /// 重算单张 Session 的聚合字段（精力 / 舒适度）。
  ///
  /// 取该 session 通过 `execution_records.session_id` 软关联的全部记录：
  /// - 每个维度分别收集非空值求算术平均并四舍五入；
  /// - 某维度没有任何非空值时保留 Session 原值；
  /// - 与当前值无变化则不写库，直接返回原 Session。
  Future<Session?> recalculateSessionAggregate(String sessionId) async {
    final session = await getSessionById(sessionId);
    if (session == null) return null;

    final records = await getRecordsBySessionId(sessionId);
    final energies =
        records.map((r) => r.energyScore).whereType<int>().toList();
    final comforts =
        records.map((r) => r.comfortScore).whereType<int>().toList();

    final energy = energies.isEmpty
        ? session.energyScore
        : (energies.reduce((a, b) => a + b) / energies.length).round();
    final comfort = comforts.isEmpty
        ? session.comfortScore
        : (comforts.reduce((a, b) => a + b) / comforts.length).round();

    if (energy == session.energyScore && comfort == session.comfortScore) {
      return session;
    }

    final db = await database;
    await db.update(
      'sessions',
      {'energy_score': energy, 'comfort_score': comfort},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    return session.copyWith(energyScore: energy, comfortScore: comfort);
  }

  /// 插入新卡片；主键冲突时追加序号避免丢失。返回最终落盘 id。
  Future<String> insertSession(Session s) async {
    final db = await database;
    var id = s.id;
    var attempt = 0;
    while (true) {
      try {
        await db.insert('sessions', s.copyWithId(id).toMap());
        return id;
      } on DatabaseException {
        attempt++;
        id = '${s.id}_$attempt';
      }
    }
  }

  /// 单事务双写：有效番茄结算同时写入 sessions + execution_records，
  /// 并按需派生 review_notes（复盘文本）与 issues（发现问题），
  /// 保证 SOP↔番茄流水原子一致。返回最终落盘的 session id。
  ///
  /// - [session] 已拼装好的会话（其 id 若与已有主键冲突，将自动追加 _N 后缀，
  ///   并把最终 id 回写到 [ExecutionRecord.sessionId] 上，保证关联一致）；
  /// - [record] 已拼装好的执行记录（sessionId 可先填 null，本方法会补齐）；
  /// - [reviewContent] 非空时生成一条关联本次执行的复盘；
  /// - [problemDesc] 非空时生成一条 open 状态的待闭环问题。
  Future<String> saveFocusExecution({
    required Session session,
    required ExecutionRecord record,
    String? reviewContent,
    String? problemDesc,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      // 1) 处理 sessions 主键冲突：同秒多次结算时追加 _N 后缀。
      var finalId = session.id;
      var attempt = 0;
      while (true) {
        try {
          await txn.insert('sessions', session.copyWithId(finalId).toMap());
          break;
        } on DatabaseException {
          attempt++;
          finalId = '${session.id}_$attempt';
        }
      }

      // 2) 执行记录：session_id 指向最终落盘的 id。
      final rec = record.copyWith(sessionId: finalId);
      await txn.insert('execution_records', rec.toMap());

      // 3) 复盘文本 → review_notes。
      if (reviewContent != null && reviewContent.trim().isNotEmpty) {
        final now = DateTime.now();
        await txn.insert('review_notes', {
          'id': 'note-${now.microsecondsSinceEpoch}',
          'sop_id': rec.sopId,
          'execution_id': rec.id,
          'title': null,
          'content': reviewContent.trim(),
          'created_at': now.toIso8601String(),
        });
      }

      // 4) 发现问题 → issues（open）。
      if (problemDesc != null && problemDesc.trim().isNotEmpty) {
        final now = DateTime.now();
        await txn.insert('issues', {
          'id': 'iss-${now.microsecondsSinceEpoch}',
          'sop_id': rec.sopId,
          'execution_id': rec.id,
          'description': problemDesc.trim(),
          'status': 'open',
          'resolution': null,
          'resolved_by_version': null,
          'created_at': now.toIso8601String(),
          'resolved_at': null,
        });
      }

      return finalId;
    });
  }

  Future<void> updateSession(Session s) async {
    final db = await database;
    await db.update(
      'sessions',
      s.toMap(),
      where: 'id = ?',
      whereArgs: [s.id],
    );
  }

  Future<void> deleteSession(String id) async {
    final db = await database;
    await db.delete('sessions', where: 'id = ?', whereArgs: [id]);
  }

  // -------------------------------------------------------------- 级联删除

  /// 级联删除 SOP 及其全部关联数据（版本 / 执行记录 / 问题 / 复盘）。
  Future<void> deleteSops(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      for (final id in ids) {
        await txn.delete('sop_versions', where: 'sop_id = ?', whereArgs: [id]);
        await txn.delete('execution_records', where: 'sop_id = ?', whereArgs: [id]);
        await txn.delete('issues', where: 'sop_id = ?', whereArgs: [id]);
        await txn.delete('review_notes', where: 'sop_id = ?', whereArgs: [id]);
        await txn.delete('sops', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  /// 关闭连接（测试/冷备份场景），下次访问自动重连。
  ///
  /// 同时清空 Future 缓存；若此时仍在初始化，则等待同一个 Future 完成后关闭。
  Future<void> close() async {
    final future = _dbFuture;
    _dbFuture = null;
    if (future == null) return;
    try {
      final db = await future;
      await db.close();
    } catch (_) {
      // 初始化失败时无连接可关，仅清空缓存即可。
    }
  }

  // -------------------------------------------------------------- 种子数据

  /// 一次性注入 Mock 数据：6 个 SOP（覆盖 4 个分类、定期/非定期）、
  /// 历史版本、8~10 条执行分数曲线、待闭环问题与复盘文本。
  ///
  /// 注意：`open_issues_count` / `avg_score` 此处统一写入 0，
  /// 由 [SopStore._reload] 在首次加载时从源表权威重算并回写。
  Future<void> _seed(Database db) async {
    final count = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM sops'),
    );
    if ((count ?? 0) > 0) return;

    // 先落盘默认分类，SOP 的分类显示与筛选均依赖分类表。
    await _ensureCategories(db);

    final batch = db.batch();

    // ------------------------------------------------- 1. 服务器每日巡检
    _seedSop(
      batch,
      id: 'sop-srv-patrol',
      title: '服务器每日巡检',
      category: '运营',
      isPeriodic: true,
      rule: '每日 09:00',
      dueToday: true,
      current: 'v2.1',
      content: [
        '登录统一监控平台，核对全部服务器在线状态。',
        '检查 CPU、内存、磁盘 IO 水位（阈值 80% 告警）。',
        '浏览告警队列，处理未关闭的告警项。',
        '抽检核心服务进程存活与端口监听。',
        '填写巡检台账，异常项同步到待闭环问题。',
      ],
      versions: [
        ('v1.0', '初版：基础巡检清单', 40, ['登录监控平台检查在线状态。', '检查 CPU/内存/磁盘水位。']),
        ('v2.0', '新增告警队列核对与磁盘水位阈值', 14, ['登录监控平台检查在线状态。', '检查 CPU/内存/磁盘 IO 水位。', '浏览告警队列并处理。']),
        ('v2.1', '增加端口监听抽检，水位阈值统一 80%', 5, null),
      ],
      scores: [
        (4.5, 12), (5.0, 11), (4.0, 10), (3.0, 9), (4.5, 8),
        (5.0, 6), (4.5, 4), (4.0, 2),
      ],
      issues: [
        ('数据库主库磁盘水位连续 3 天超过 85%，需扩容或归档冷数据。', 1),
        ('巡检脚本偶发漏采 2 台边缘节点，需修复采集定时器。', 3),
      ],
      notes: [
        ('巡检耗时稳定在 15 分钟内，告警核对流程顺畅。', 2),
        ('磁盘水位问题已进入闭环跟踪，建议本周完成扩容评估。', 1),
      ],
    );

    // ------------------------------------------------- 2. 版本发布上线流程
    _seedSop(
      batch,
      id: 'sop-release',
      title: '版本发布上线流程',
      category: '研发',
      isPeriodic: true,
      rule: '每周五 16:00',
      dueToday: true,
      current: 'v1.3',
      content: [
        '发布前评审：确认变更清单、回滚方案与影响面。',
        '跑通测试与预发布环境回归。',
        '锁定变更窗口，通知相关方。',
        '灰度/全量发布，观察核心指标。',
        '发布后复盘，遗留问题登记待闭环。',
      ],
      versions: [
        ('v1.0', '初版', 30, ['发布前评审变更清单。', '测试与预发布回归。', '全量发布观察指标。']),
        ('v1.1', '补充回滚方案检查项', 20, null),
        ('v1.2', '增加灰度发布阶段', 12, null),
        ('v1.3', '新增发布后复盘与问题登记', 3, null),
      ],
      scores: [
        (4.0, 12), (4.5, 10), (3.5, 9), (4.0, 7), (4.5, 6),
        (5.0, 5), (4.0, 3), (4.5, 1),
      ],
      issues: [
        ('上周发布回滚预案缺少数据库变更的降级步骤。', 2),
        ('灰度阶段监控看板关键指标缺失，需补齐。', 6),
      ],
      notes: [
        ('灰度发布比例从 10% 起更稳妥，本次 20% 起略有波动。', 1),
      ],
    );

    // ------------------------------------------------- 3. 硬件老化测试
    _seedSop(
      batch,
      id: 'sop-hw-burnin',
      title: '硬件老化测试',
      category: '硬件测试',
      isPeriodic: false,
      dueToday: false,
      current: 'v1.2',
      content: [
        '上电前检查供电、接线与保护回路。',
        '设定老化温度曲线与时长。',
        '挂载监控探针，记录关键点温度与功耗。',
        '老化结束判定：无异常重启/掉电/超温。',
        '生成老化报告，异常项登记待闭环。',
      ],
      versions: [
        ('v1.0', '初版', 45, ['上电前检查供电接线。', '设定温度曲线与时长。', '记录温度与功耗。']),
        ('v1.1', '细化温度探针点位', 21, null),
        ('v1.2', '增加异常重启/超温判定标准', 8, null),
      ],
      scores: [
        (3.0, 13), (2.5, 12), (4.0, 11), (3.5, 10), (4.5, 9),
        (3.0, 7), (4.0, 6), (4.5, 4), (3.5, 2),
      ],
      issues: [
        ('某批次电源模块在 55℃ 老化 4h 后出现电压跌落 3%。', 1),
        ('老化报告模板字段不全，缺少环境湿度记录。', 4),
        ('高温箱风扇异响，疑似轴承磨损，需更换。', 8),
      ],
      notes: [
        ('探针点位细化后温度曲线更完整，异常定位更快。', 2),
        ('电源模块批次问题需推动供应商给出批次范围。', 1),
      ],
    );

    // ------------------------------------------------- 4. 每日站会
    _seedSop(
      batch,
      id: 'sop-daily-standup',
      title: '每日站会',
      category: '日常',
      isPeriodic: true,
      rule: '每日 09:30',
      dueToday: true,
      current: 'v1.1',
      content: [
        '每人 1 分钟：昨天完成 / 今天计划 / 阻塞项。',
        '记录阻塞项，当场指派负责人与截止时间。',
        '确认跨团队依赖与优先级调整。',
        '会后同步纪要，阻塞项登记待闭环。',
      ],
      versions: [
        ('v1.0', '初版', 25, ['每人汇报昨日/今日/阻塞。', '记录阻塞项并指派。']),
        ('v1.1', '增加阻塞项闭环跟踪', 6, null),
      ],
      scores: [
        (4.5, 11), (5.0, 10), (4.5, 9), (4.0, 8), (4.5, 6),
        (5.0, 4), (4.5, 2),
      ],
      issues: [],
      notes: [
        ('站会节奏稳定在 12 分钟，阻塞项闭环率明显提升。', 1),
        ('建议周五站会增加本周风险汇总环节。', 3),
      ],
    );

    // ------------------------------------------------- 5. 数据备份与恢复演练
    _seedSop(
      batch,
      id: 'sop-backup-drill',
      title: '数据备份与恢复演练',
      category: '运营',
      isPeriodic: true,
      rule: '每周一 10:00',
      dueToday: false,
      current: 'v2.0',
      content: [
        '检查备份任务最近一次执行结果。',
        '随机抽取库表做恢复演练。',
        '校验恢复数据完整性与 RPO/RTO。',
        '记录演练结论，失败项登记待闭环。',
      ],
      versions: [
        ('v1.0', '初版', 36, ['检查备份任务执行结果。', '抽取库表恢复演练。']),
        ('v2.0', '按季度全量演练 + 恢复校验升级', 9, null),
      ],
      scores: [
        (4.0, 12), (4.5, 10), (3.5, 9), (4.0, 7), (5.0, 5),
        (3.0, 3), (4.0, 1),
      ],
      issues: [
        ('上月恢复演练 RTO 超标 12 分钟，需优化恢复脚本。', 2),
        ('冷备份介质在异地容灾点缺失最近两次快照。', 7),
      ],
      notes: [
        ('恢复脚本并行化后 RTO 有望压回目标线内。', 1),
      ],
    );

    // ------------------------------------------------- 6. 新成员入职引导
    _seedSop(
      batch,
      id: 'sop-onboarding',
      title: '新成员入职引导',
      category: '日常',
      isPeriodic: false,
      dueToday: false,
      current: 'v1.0',
      content: [
        '开通账号与权限，发放设备与门禁。',
        '安排导师，走读团队规范与代码库。',
        '首周任务拆解与里程碑对齐。',
        '首月 1:1 反馈与转正目标确认。',
      ],
      versions: [
        ('v1.0', '初版', 30, null),
      ],
      scores: [
        (4.5, 11), (4.0, 9), (4.5, 6), (5.0, 4), (4.5, 1),
      ],
      issues: [
        ('部分新成员未配置测试环境权限，入职第二天才开通。', 2),
      ],
      notes: [
        ('设备与权限提前一天备齐，首日体验更顺畅。', 1),
      ],
    );

    // ------------------------------------------------- 长篇复盘（体现缩略与沉浸式阅读）
    _seedLongNote(
      batch,
      id: 'note-long-hw',
      sopId: 'sop-hw-burnin',
      title: '老化测试批次复盘：电源模块跌落根因与改进方向',
      content: '本批次老化共投入 48 台样机，覆盖 -20℃ ~ 70℃ 温度循环与 4 小时满负载拷机。\n'
          '\n'
          '【亮点】探针点位细化后，温度曲线完整度明显提升，异常定位耗时从平均 40 分钟缩短到 15 分钟。\n'
          '\n'
          '【不足】某批次电源模块在 55℃ 老化 4 小时后出现约 3% 的电压跌落，虽未触发宕机判定，但已超出设计裕度；\n'
          '老化报告模板仍缺少环境湿度字段，导致同批次异常无法横向对比。\n'
          '\n'
          '【改进计划】推动供应商给出问题批次范围并增加来料抽检项；下周补齐湿度采集点；\n'
          '将电压跌落阈值从 5% 收紧到 3%，并在报告模板中新增环境湿度一列。',
      daysAgo: 6,
    );
    _seedLongNote(
      batch,
      id: 'note-long-release',
      sopId: 'sop-release',
      title: '版本发布复盘：灰度策略与回滚预案的取舍',
      content: '本次发布首次引入 10% 灰度窗口，整体平稳，但过程中暴露两个问题。\n'
          '\n'
          '【亮点】灰度观察期内的核心指标看板基本可用，能在 3 分钟内确认无异常；\n'
          '回滚演练在预发布环境完整跑通，团队对降级步骤更熟悉。\n'
          '\n'
          '【不足】灰度阶段监控看板关键指标缺失，缺少数据库连接池与慢查询两个维度；\n'
          '回滚预案中数据库变更的降级步骤不完整，真发生故障时仍要人工判断。\n'
          '\n'
          '【改进计划】灰度比例建议从 10% 起而非 20%；补齐看板指标；\n'
          '将数据库变更的回滚脚本纳入版本发布检查清单，形成可执行的一键回滚。',
      daysAgo: 13,
    );
    _seedLongNote(
      batch,
      id: 'note-long-patrol',
      sopId: 'sop-srv-patrol',
      title: '巡检流程季度复盘：从人工到半自动化的演进',
      content: '本季度巡检共执行 90 余次，覆盖 200+ 台服务器与 30 余项核心指标。\n'
          '\n'
          '【亮点】告警队列核对流程顺畅，巡检耗时稳定在 15 分钟以内；\n'
          '端口监听抽检新纳入后，提前发现了两处服务假活问题。\n'
          '\n'
          '【不足】巡检脚本偶发漏采 2 台边缘节点，采集定时器需要修复；\n'
          '数据库主库磁盘水位连续多日超过 85%，扩容与冷数据归档仍停留在评估阶段。\n'
          '\n'
          '【改进计划】本周完成扩容评估并给出归档策略；\n'
          '下季度试点自动采集 + 人工抽检结合的巡检模式，进一步压缩例行耗时。',
      daysAgo: 18,
    );

    await batch.commit(noResult: true);
  }

  /// 追加一条带标题的长篇复盘。
  void _seedLongNote(
    Batch batch, {
    required String id,
    required String sopId,
    required String title,
    required String content,
    required int daysAgo,
  }) {
    batch.insert('review_notes', {
      'id': id,
      'sop_id': sopId,
      'execution_id': null,
      'title': title,
      'content': content,
      'created_at': _ago(daysAgo, 15).toIso8601String(),
    });
  }

  /// 幂等补齐「未分类」兜底分类。
  ///
  /// - 约定 id 或同名分类已存在时直接跳过；
  /// - 使用 `INSERT OR IGNORE`，可在应用启动、迁移后、删除分类事务内反复调用；
  /// - 兼容缺少 categories 表的极简测试库（直接跳过，不抛异常）。
  Future<void> _ensureUncategorizedCategory(DatabaseExecutor db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'categories'",
    );
    if (tables.isEmpty) return;

    final byId = await db.query(
      'categories',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [uncategorizedCategoryId],
      limit: 1,
    );
    if (byId.isNotEmpty) return;

    final byName = await db.query(
      'categories',
      columns: ['id'],
      where: 'name = ?',
      whereArgs: [uncategorizedCategoryName],
      limit: 1,
    );
    if (byName.isNotEmpty) return;

    final maxOrder = Sqflite.firstIntValue(
          await db.rawQuery('SELECT MAX(sort_order) FROM categories'),
        ) ??
        0;
    await db.rawInsert(
      'INSERT OR IGNORE INTO categories '
      '(id, name, sort_order, color_hex, default_duration_min, is_archived) '
      'VALUES (?, ?, ?, ?, ?, 0)',
      [
        uncategorizedCategoryId,
        uncategorizedCategoryName,
        maxOrder + 1,
        uncategorizedCategoryColor,
        40,
      ],
    );
  }

  /// 确保分类表包含默认分类，并同步 sops 中出现的任意分类名（幂等）。
  Future<void> _ensureCategories(Database db) async {
    const defaults = ['运营', '研发', '硬件测试', '日常'];
    final existing = (await db.query('categories', columns: ['name']))
        .map((r) => r['name'] as String)
        .toSet();
    final fromSops = (await db.query('sops', columns: ['category'], distinct: true))
        .map((r) => r['category'] as String)
        .toList();

    var order = existing.length;
    Future<void> add(String name) async {
      if (existing.contains(name)) return;
      await db.insert('categories', {
        'id': 'cat-${DateTime.now().microsecondsSinceEpoch}-$order',
        'name': name,
        'sort_order': order,
      });
      existing.add(name);
      order++;
    }

    for (final d in defaults) {
      await add(d);
    }
    for (final c in fromSops) {
      await add(c);
    }
  }

  /// 把单个 SOP 及其版本/执行记录/问题/复盘全部并入 batch。
  void _seedSop(
    Batch batch, {
    required String id,
    required String title,
    required String category,
    required bool isPeriodic,
    String? rule,
    required bool dueToday,
    required String current,
    required List<String> content,
    required List<(String, String, int, List<String>?)> versions,
    required List<(double, int)> scores,
    required List<(String, int)> issues,
    required List<(String, int)> notes,
  }) {
    final currentContent = _steps(content);
    batch.insert('sops', {
      'id': id,
      'title': title,
      'category': category,
      'is_periodic': isPeriodic ? 1 : 0,
      'periodic_rule': rule,
      'is_due_today': dueToday ? 1 : 0,
      'current_version': current,
      'content': currentContent,
      'open_issues_count': 0,
      'avg_score': 0.0,
    });

    // 历史版本（versions 中 content 为 null 时用当前内容作为快照，保证完整）。
    for (var i = 0; i < versions.length; i++) {
      final (ver, changelog, daysAgo, verSteps) = versions[i];
      final verContent = verSteps == null ? currentContent : _steps(verSteps);
      batch.insert('sop_versions', {
        'id': 'ver-$id-$i',
        'sop_id': id,
        'version_number': ver,
        'content': verContent,
        'change_log': changelog,
        'created_at': _ago(daysAgo, 10).toIso8601String(),
      });
    }

    // 执行记录（近 13 天内，形成分数曲线）。
    for (var i = 0; i < scores.length; i++) {
      final (score, daysAgo) = scores[i];
      final at = _ago(daysAgo, 9 + (i % 8));
      batch.insert('execution_records', {
        'id': 'exe-$id-$i',
        'sop_id': id,
        'version_number': current,
        'score': score,
        'executed_at': at.toIso8601String(),
        'note': null,
      });
    }

    // 待闭环问题。
    for (var i = 0; i < issues.length; i++) {
      final (desc, daysAgo) = issues[i];
      batch.insert('issues', {
        'id': 'iss-$id-$i',
        'sop_id': id,
        'execution_id': null,
        'description': desc,
        'status': 'open',
        'resolution': null,
        'resolved_by_version': null,
        'created_at': _ago(daysAgo, 14).toIso8601String(),
        'resolved_at': null,
      });
    }

    // 复盘文本。
    for (var i = 0; i < notes.length; i++) {
      final (txt, daysAgo) = notes[i];
      batch.insert('review_notes', {
        'id': 'note-$id-$i',
        'sop_id': id,
        'execution_id': null,
        'content': txt,
        'created_at': _ago(daysAgo, 20).toIso8601String(),
      });
    }
  }

  /// 距今 [daysAgo] 天、[hour] 点（默认分钟 0）。
  DateTime _ago(int daysAgo, int hour, [int minute = 0]) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - daysAgo, hour, minute);
  }

  /// 步骤列表 → 编号文本。
  String _steps(List<String> lines) => lines
      .asMap()
      .entries
      .map((e) => '${e.key + 1}. ${e.value}')
      .join('\n');
}

extension on Session {
  Session copyWithId(String newId) => Session(
        id: newId,
        dateStr: dateStr,
        startTime: startTime,
        endTime: endTime,
        plannedDurationMin: plannedDurationMin,
        actualDurationSec: actualDurationSec,
        status: status,
        categoryName: categoryName,
        categoryColor: categoryColor,
        interruptionCount: interruptionCount,
        energyScore: energyScore,
        comfortScore: comfortScore,
        sopId: sopId,
        tags: tags,
        note: note,
      );
}
