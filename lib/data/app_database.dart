import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/task.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _openDatabase();
    return _database!;
  }

  Future<Database> _openDatabase() async {
    final databasePath = await getDatabasesPath();
    final path = p.join(databasePath, 'todoo_marii.db');

    return openDatabase(
      path,
      version: 4,
      onCreate: _createDatabase,
      onUpgrade: _upgradeDatabase,
    );
  }

  Future<void> _createDatabase(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT,
        scheduled_at TEXT NOT NULL,
        character TEXT NOT NULL,
        repeat_type TEXT NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        completed_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        series_id TEXT,
        layer TEXT NOT NULL DEFAULT 'planner',
        is_archived_incomplete INTEGER NOT NULL DEFAULT 0,
        notification_minutes_before INTEGER,
        custom_repeat_every INTEGER,
        custom_repeat_unit TEXT,
        suggested_weekdays TEXT,
        suggested_month_days TEXT,
        planned_duration_minutes INTEGER,
        sphere_id TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX index_tasks_scheduled_at
      ON tasks(scheduled_at)
    ''');

    await db.execute('''
      CREATE INDEX index_tasks_series_id
      ON tasks(series_id)
    ''');

    await _createProductivityTables(db);
    await _createTimerTables(db);
  }

  Future<void> _createProductivityTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal_entries (
        day TEXT NOT NULL,
        sphere_id TEXT NOT NULL,
        rating INTEGER CHECK (rating BETWEEN 1 AND 6),
        minutes INTEGER NOT NULL DEFAULT 0 CHECK (minutes BETWEEN 0 AND 1440),
        PRIMARY KEY (day, sphere_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal_preferences (
        effective_on TEXT PRIMARY KEY,
        sphere_order TEXT NOT NULL,
        focus_count INTEGER NOT NULL DEFAULT 0,
        work_goal INTEGER NOT NULL DEFAULT 480,
        sleep_min INTEGER NOT NULL DEFAULT 420,
        sleep_goal INTEGER NOT NULL DEFAULT 480,
        learning_goal INTEGER NOT NULL DEFAULT 120,
        rest_goal INTEGER NOT NULL DEFAULT 180
      )
    ''');
  }

  Future<void> _createTimerTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS task_timer_state (
        task_id TEXT PRIMARY KEY,
        elapsed_seconds INTEGER NOT NULL DEFAULT 0,
        running_since TEXT,
        limit_alerted INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS task_timer_segments (
        task_id TEXT NOT NULL,
        day TEXT NOT NULL,
        seconds INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(task_id, day)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal_task_minutes (
        task_id TEXT NOT NULL,
        day TEXT NOT NULL,
        sphere_id TEXT NOT NULL,
        minutes INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(task_id, day, sphere_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal_time_adjustments (
        day TEXT NOT NULL,
        sphere_id TEXT NOT NULL,
        delta_minutes INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(day, sphere_id)
      )
    ''');
  }

  Future<void> _upgradeDatabase(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        "ALTER TABLE tasks ADD COLUMN layer TEXT NOT NULL DEFAULT 'planner'",
      );
      await db.execute(
        'ALTER TABLE tasks ADD COLUMN is_archived_incomplete INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'ALTER TABLE tasks ADD COLUMN notification_minutes_before INTEGER',
      );
      await db.execute(
        'ALTER TABLE tasks ADD COLUMN custom_repeat_every INTEGER',
      );
      await db.execute(
        'ALTER TABLE tasks ADD COLUMN custom_repeat_unit TEXT',
      );
      await db.execute(
        'ALTER TABLE tasks ADD COLUMN suggested_weekdays TEXT',
      );
      await db.execute(
        'ALTER TABLE tasks ADD COLUMN suggested_month_days TEXT',
      );
    }
    if (oldVersion < 3) {
      await _createProductivityTables(db);
    }
    if (oldVersion < 4) {
      await db.execute('ALTER TABLE tasks ADD COLUMN planned_duration_minutes INTEGER');
      await db.execute('ALTER TABLE tasks ADD COLUMN sphere_id TEXT');
      await _createTimerTables(db);
    }
  }

  Future<void> insertTask(Task task) async {
    final db = await database;
    await db.insert(
      'tasks',
      task.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateTask(Task task) async {
    final db = await database;
    await db.update(
      'tasks',
      task.toMap(),
      where: 'id = ?',
      whereArgs: [task.id],
    );
  }

  Future<Task?> getTask(String id) async {
    final db = await database;
    final result = await db.query(
      'tasks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (result.isEmpty) return null;
    return Task.fromMap(result.first);
  }

  Future<List<Task>> getTasksForDay(
    DateTime day, {
    TaskLayer layer = TaskLayer.planner,
  }) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    return getTasksForRange(start, end, layer: layer);
  }

  Future<List<Task>> getSuggestedTasksForDay(DateTime day) {
    return getTasksForDay(day, layer: TaskLayer.suggested);
  }

  Future<List<Task>> getTasksForRange(
    DateTime start,
    DateTime end, {
    required TaskLayer layer,
  }) async {
    final db = await database;
    final result = await db.query(
      'tasks',
      where: '''
        scheduled_at >= ?
        AND scheduled_at < ?
        AND layer = ?
      ''',
      whereArgs: [
        start.toIso8601String(),
        end.toIso8601String(),
        layer.name,
      ],
      orderBy: 'scheduled_at ASC, created_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<List<Task>> getActiveTasksForDay(DateTime day) async {
    final db = await database;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));

    final result = await db.query(
      'tasks',
      where: '''
        scheduled_at >= ?
        AND scheduled_at < ?
        AND layer = ?
        AND is_completed = 0
        AND is_archived_incomplete = 0
      ''',
      whereArgs: [
        start.toIso8601String(),
        end.toIso8601String(),
        TaskLayer.planner.name,
      ],
      orderBy: 'scheduled_at ASC, created_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<List<Task>> getCompletedTasksForDay(DateTime day) async {
    final db = await database;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));

    final result = await db.query(
      'tasks',
      where: '''
        completed_at >= ?
        AND completed_at < ?
        AND layer = ?
        AND is_completed = 1
      ''',
      whereArgs: [
        start.toIso8601String(),
        end.toIso8601String(),
        TaskLayer.planner.name,
      ],
      orderBy: 'completed_at ASC, created_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<List<Task>> getTodayActiveTasksIncludingOverdueRecurring(
    DateTime day,
  ) async {
    final db = await database;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));

    final result = await db.query(
      'tasks',
      where: '''
        layer = ?
        AND is_completed = 0
        AND is_archived_incomplete = 0
        AND (
          (scheduled_at >= ? AND scheduled_at < ?)
          OR
          (
            scheduled_at < ?
            AND (
              (series_id IS NOT NULL AND repeat_type != ?)
              OR character = ?
              OR character = ?
            )
          )
        )
      ''',
      whereArgs: [
        TaskLayer.planner.name,
        start.toIso8601String(),
        end.toIso8601String(),
        start.toIso8601String(),
        TaskRepeat.none.name,
        TaskCharacter.red.name,
        TaskCharacter.orange.name,
      ],
      orderBy: 'scheduled_at ASC, created_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<List<Task>> getArchivedIncompleteTasks(DateTime day) async {
    final db = await database;
    final start = DateTime(day.year, day.month, day.day).toIso8601String();

    final result = await db.query(
      'tasks',
      where: '''
        layer = ?
        AND scheduled_at < ?
        AND is_completed = 0
        AND (
          is_archived_incomplete = 1
          OR (
            series_id IS NULL
            AND repeat_type = ?
            AND character != ?
            AND character != ?
          )
        )
      ''',
      whereArgs: [
        TaskLayer.planner.name,
        start,
        TaskRepeat.none.name,
        TaskCharacter.red.name,
        TaskCharacter.orange.name,
      ],
      orderBy: 'scheduled_at DESC, created_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<List<Task>> getArchivedCompletedTasks(DateTime day) async {
    final db = await database;
    final start = DateTime(day.year, day.month, day.day).toIso8601String();

    final result = await db.query(
      'tasks',
      where: '''
        layer = ?
        AND scheduled_at < ?
        AND is_completed = 1
        AND character != ?
      ''',
      whereArgs: [
        TaskLayer.planner.name,
        start,
        TaskCharacter.gray.name,
      ],
      orderBy: 'completed_at DESC, scheduled_at DESC, created_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<void> deleteCompletedGrayTasksBeforeDay(DateTime day) async {
    final db = await database;
    final start = DateTime(day.year, day.month, day.day).toIso8601String();

    await db.delete(
      'tasks',
      where: '''
        layer = ?
        AND scheduled_at < ?
        AND is_completed = 1
        AND character = ?
      ''',
      whereArgs: [
        TaskLayer.planner.name,
        start,
        TaskCharacter.gray.name,
      ],
    );
  }

  Future<void> setArchivedIncomplete(Task task, bool value) async {
    await updateTask(
      task.copyWith(
        isArchivedIncomplete: value,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<List<Task>> getRecurringTasks() async {
    final db = await database;
    final result = await db.query(
      'tasks',
      where: '''
        series_id IS NOT NULL
        AND (
          repeat_type != ?
          OR (
            layer = ?
            AND (
              (suggested_weekdays IS NOT NULL AND suggested_weekdays != '')
              OR
              (suggested_month_days IS NOT NULL AND suggested_month_days != '')
            )
          )
        )
      ''',
      whereArgs: [
        TaskRepeat.none.name,
        TaskLayer.suggested.name,
      ],
      orderBy: 'series_id ASC, scheduled_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<List<Task>> getSeriesTasks(String seriesId) async {
    final db = await database;
    final result = await db.query(
      'tasks',
      where: 'series_id = ?',
      whereArgs: [seriesId],
      orderBy: 'scheduled_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<void> updateSeriesCommonFields({
    required String seriesId,
    required String title,
    required String? description,
    required TaskCharacter character,
    required TaskRepeat repeat,
    required int hour,
    required int minute,
    required int? notificationMinutesBefore,
    required int? customRepeatEvery,
    required CustomRepeatUnit? customRepeatUnit,
    required List<int> suggestedWeekdays,
    required List<int> suggestedMonthDays,
    required int? plannedDurationMinutes,
    required String? sphereId,
    required DateTime updatedAt,
  }) async {
    final db = await database;
    final rows = await db.query(
      'tasks',
      where: 'series_id = ?',
      whereArgs: [seriesId],
    );

    final batch = db.batch();

    for (final row in rows) {
      final task = Task.fromMap(row);
      final newScheduledAt = DateTime(
        task.scheduledAt.year,
        task.scheduledAt.month,
        task.scheduledAt.day,
        hour,
        minute,
      );

      batch.update(
        'tasks',
        {
          'title': title,
          'description': description,
          'character': character.name,
          'repeat_type': repeat.name,
          'scheduled_at': newScheduledAt.toIso8601String(),
          'notification_minutes_before': notificationMinutesBefore,
          'custom_repeat_every': customRepeatEvery,
          'custom_repeat_unit': customRepeatUnit?.name,
          'suggested_weekdays': suggestedWeekdays.join(','),
          'suggested_month_days': suggestedMonthDays.join(','),
          'planned_duration_minutes': plannedDurationMinutes,
          'sphere_id': sphereId,
          'updated_at': updatedAt.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [task.id],
      );
    }

    await batch.commit(noResult: true);
  }

  Future<void> updateSeriesLayer(
    String seriesId,
    TaskLayer layer,
  ) async {
    final db = await database;
    await db.update(
      'tasks',
      {
        'layer': layer.name,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'series_id = ?',
      whereArgs: [seriesId],
    );
  }

  Future<void> updateSeriesLayerFrom(
    String seriesId,
    DateTime from,
    TaskLayer layer,
  ) async {
    final db = await database;
    await db.update(
      'tasks',
      {
        'layer': layer.name,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'series_id = ? AND scheduled_at >= ?',
      whereArgs: [seriesId, from.toIso8601String()],
    );
  }

  Future<void> deleteFutureSeriesOccurrences({
    required String seriesId,
    required DateTime after,
    required String exceptTaskId,
  }) async {
    final db = await database;
    await db.delete(
      'tasks',
      where: '''
        series_id = ?
        AND scheduled_at > ?
        AND id != ?
      ''',
      whereArgs: [
        seriesId,
        after.toIso8601String(),
        exceptTaskId,
      ],
    );
  }

  Future<List<Task>> getNotifiablePlannerTasks() async {
    final db = await database;
    final result = await db.query(
      'tasks',
      where: '''
        layer = ?
        AND is_completed = 0
        AND is_archived_incomplete = 0
        AND notification_minutes_before IS NOT NULL
      ''',
      whereArgs: [TaskLayer.planner.name],
      orderBy: 'scheduled_at ASC',
    );

    return result.map(Task.fromMap).toList();
  }

  Future<void> deleteTask(String id) async {
    final db = await database;
    await db.delete('tasks', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteSeries(String seriesId) async {
    final db = await database;
    await db.delete(
      'tasks',
      where: 'series_id = ?',
      whereArgs: [seriesId],
    );
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
