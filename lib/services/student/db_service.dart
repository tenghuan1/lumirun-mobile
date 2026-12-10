import 'package:sqflite/sqflite.dart';
import 'package:smart_run_mobile/models/student/run.dart';

/// 本地 SQLite 数据库服务。
///
/// 用于持久化定位点、跑步会话状态，实现异常退出后的断点续传。
class DbService {
  static Database? _db;
  static const int _currentVersion = 6;

  static Future<Database> get database async {
    _db ??= await _initDb();
    return _db!;
  }

  static Future<Database> _initDb() async {
    final databasesPath = await getDatabasesPath();
    final path = '$databasesPath/smart_run.db';
    return await openDatabase(
      path,
      version: _currentVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
    await _createLocationPointsTable(db);
    await _createRunSessionsTable(db);
    await _createPendingEndRunsTable(db);
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createPendingEndRunsTable(db);
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE run_sessions ADD COLUMN last_latitude REAL');
      await db.execute('ALTER TABLE run_sessions ADD COLUMN last_longitude REAL');
    }
    if (oldVersion < 5) {
      await db.execute('ALTER TABLE location_points ADD COLUMN uploaded INTEGER NOT NULL DEFAULT 0');
    }
    if (oldVersion < 6) {
      await db.execute('ALTER TABLE location_points ADD COLUMN step_rate INTEGER');
    }
  }

  static Future<void> _createLocationPointsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS location_points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        run_id INTEGER NOT NULL,
        longitude REAL NOT NULL,
        latitude REAL NOT NULL,
        loc_time TEXT NOT NULL,
        speed REAL,
        gps_accuracy INTEGER,
        step_rate INTEGER,
        uploaded INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  static Future<void> _createRunSessionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS run_sessions (
        run_id INTEGER PRIMARY KEY,
        status INTEGER NOT NULL,
        start_time TEXT,
        elapsed_seconds INTEGER DEFAULT 0,
        distance_meters REAL DEFAULT 0,
        last_loc_time TEXT,
        last_latitude REAL,
        last_longitude REAL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _createPendingEndRunsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_end_runs (
        run_id INTEGER PRIMARY KEY,
        status INTEGER NOT NULL,
        start_time TEXT,
        elapsed_seconds INTEGER DEFAULT 0,
        distance_meters REAL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> insertLocationPoint(int runId, LocationPoint point) async {
    final db = await database;
    await db.insert('location_points', {
      'run_id': runId,
      'longitude': point.longitude,
      'latitude': point.latitude,
      'loc_time': point.locTime,
      'speed': point.speed,
      'gps_accuracy': point.gpsAccuracy,
      'step_rate': point.stepRate,
    });
  }

  static Future<List<LocationPoint>> getLocationPoints(int runId) async {
    final db = await database;
    final rows = await db.query('location_points', where: 'run_id = ?', whereArgs: [runId], orderBy: 'id ASC');
    return rows.map((r) => LocationPoint(
      longitude: r['longitude'] as double,
      latitude: r['latitude'] as double,
      locTime: r['loc_time'] as String,
      speed: r['speed'] as double?,
      gpsAccuracy: r['gps_accuracy'] as int?,
      stepRate: r['step_rate'] as int?,
    )).toList();
  }

  static Future<void> deleteLocationPoints(int runId) async {
    final db = await database;
    await db.delete('location_points', where: 'run_id = ?', whereArgs: [runId]);
  }

  /// 查询尚未成功上传的点位。
  /// 离线补传时只上传这些点，避免把已在跑步中上传过的点位重复提交给服务端。
  static Future<List<LocationPoint>> getUnuploadedLocationPoints(int runId) async {
    final db = await database;
    final rows = await db.query(
      'location_points',
      where: 'run_id = ? AND uploaded = 0',
      whereArgs: [runId],
      orderBy: 'id ASC',
    );
    return rows.map((r) => LocationPoint(
      longitude: r['longitude'] as double,
      latitude: r['latitude'] as double,
      locTime: r['loc_time'] as String,
      speed: r['speed'] as double?,
      gpsAccuracy: r['gps_accuracy'] as int?,
      stepRate: r['step_rate'] as int?,
    )).toList();
  }

  /// 将指定点位标记为已上传，避免断线重试时重复提交。
  static Future<void> markLocationPointsUploaded(int runId, List<String> locTimes) async {
    if (locTimes.isEmpty) return;
    final db = await database;
    final placeholders = List.filled(locTimes.length, '?').join(',');
    await db.rawUpdate(
      'UPDATE location_points SET uploaded = 1 WHERE run_id = ? AND loc_time IN ($placeholders)',
      [runId, ...locTimes],
    );
  }

  /// 保存或更新跑步会话状态。
  static Future<void> saveRunSession({
    required int runId,
    required int status,
    String? startTime,
    int elapsedSeconds = 0,
    double distanceMeters = 0,
    String? lastLocTime,
    double? lastLatitude,
    double? lastLongitude,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert(
      'run_sessions',
      {
        'run_id': runId,
        'status': status,
        'start_time': startTime,
        'elapsed_seconds': elapsedSeconds,
        'distance_meters': distanceMeters,
        'last_loc_time': lastLocTime,
        'last_latitude': lastLatitude,
        'last_longitude': lastLongitude,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 查询最近一次未完成的跑步会话。
  /// 状态说明：0 跑步中，1 暂停（手动/后台退出），2 人脸核验暂停。
  static Future<Map<String, dynamic>?> getActiveRunSession() async {
    final db = await database;
    final rows = await db.query(
      'run_sessions',
      where: 'status IN (?, ?, ?)',
      whereArgs: [0, 1, 2],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  /// 仅更新跑步会话的累计里程，用于后台定位服务持续刷新首页信息栏。
  /// 不覆盖 elapsed_seconds、status 等其他字段。
  static Future<void> updateRunSessionDistance(int runId, double distanceMeters) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'run_sessions',
      {'distance_meters': distanceMeters, 'updated_at': now},
      where: 'run_id = ?',
      whereArgs: [runId],
    );
  }

  /// 完成或清空某次跑步会话（同时清理本地轨迹与待结束记录）。
  static Future<void> clearRunSession(int runId) async {
    final db = await database;
    await db.delete('run_sessions', where: 'run_id = ?', whereArgs: [runId]);
    await deleteLocationPoints(runId);
    await deletePendingEndRun(runId);
  }

  /// 仅删除会话状态，保留本地轨迹点与待结束记录。
  /// 离线结束跑步时使用：待结束记录需要保留到联网后补传，不能被一并清除。
  static Future<void> deleteRunSession(int runId) async {
    final db = await database;
    await db.delete('run_sessions', where: 'run_id = ?', whereArgs: [runId]);
  }

  /// 保存待结束的跑步记录（离线/弱网场景下结束跑步时写入）。
  static Future<void> savePendingEndRun({
    required int runId,
    required int status,
    String? startTime,
    int elapsedSeconds = 0,
    double distanceMeters = 0,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert(
      'pending_end_runs',
      {
        'run_id': runId,
        'status': status,
        'start_time': startTime,
        'elapsed_seconds': elapsedSeconds,
        'distance_meters': distanceMeters,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 查询所有待结束的跑步记录。
  static Future<List<Map<String, dynamic>>> getPendingEndRuns() async {
    final db = await database;
    return await db.query('pending_end_runs', orderBy: 'updated_at DESC');
  }

  /// 删除某条待结束记录。
  static Future<void> deletePendingEndRun(int runId) async {
    final db = await database;
    await db.delete('pending_end_runs', where: 'run_id = ?', whereArgs: [runId]);
  }

  static Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}