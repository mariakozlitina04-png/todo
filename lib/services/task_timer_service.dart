import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../data/app_database.dart';
import '../models/productivity.dart';
import '../models/task.dart';
import 'notification_service.dart';

class TaskTimerSnapshot {
  const TaskTimerSnapshot({
    this.elapsedSeconds = 0,
    this.runningSince,
    this.limitAlerted = false,
  });

  final int elapsedSeconds;
  final DateTime? runningSince;
  final bool limitAlerted;
  bool get isRunning => runningSince != null;

  int at(DateTime now) => elapsedSeconds +
      (runningSince == null ? 0 :
          math.max(0, now.difference(runningSince!).inSeconds));
}

/// One running timer across the app. Persisted clock time survives app restarts.
/// Segments are stored by the date when the work happened, not the due date.
class TaskTimerService {
  TaskTimerService._();
  static final instance = TaskTimerService._();

  Future<TaskTimerSnapshot> read(String taskId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('task_timer_state',
        where: 'task_id = ?', whereArgs: [taskId], limit: 1);
    if (rows.isEmpty) return const TaskTimerSnapshot();
    final row = rows.first;
    final since = row['running_since'] as String?;
    return TaskTimerSnapshot(
      elapsedSeconds: row['elapsed_seconds'] as int? ?? 0,
      runningSince: since == null ? null : DateTime.parse(since),
      limitAlerted: (row['limit_alerted'] as int? ?? 0) == 1,
    );
  }

  Future<String?> runningTaskId() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('task_timer_state', columns: ['task_id'],
        where: 'running_since IS NOT NULL', limit: 1);
    return rows.isEmpty ? null : rows.first['task_id'] as String;
  }

  /// Returns false if another task has an active timer.
  Future<bool> start(Task task) async {
    if (task.isCompleted) return false;
    final other = await runningTaskId();
    if (other != null && other != task.id) return false;
    final current = await read(task.id);
    if (current.isRunning) return true;
    final db = await AppDatabase.instance.database;
    final now = DateTime.now();
    await db.insert('task_timer_state', {
      'task_id': task.id,
      'elapsed_seconds': current.elapsedSeconds,
      'running_since': now.toIso8601String(),
      'limit_alerted': current.limitAlerted ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (!current.limitAlerted && task.plannedDurationMinutes != null) {
      final remaining = task.plannedDurationMinutes! * 60 - current.elapsedSeconds;
      if (remaining > 0) {
        await NotificationService.instance.scheduleTimerAlert(
          task.title, now.add(Duration(seconds: remaining)));
      }
    }
    return true;
  }

  /// Accrues elapsed real time, splitting a midnight-crossing session by date.
  Future<void> pause(String taskId) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now();
    var wasRunning = false;
    await db.transaction((tx) async {
      final rows = await tx.query('task_timer_state',
          where: 'task_id = ?', whereArgs: [taskId], limit: 1);
      if (rows.isEmpty || rows.first['running_since'] == null) return;
      wasRunning = true;
      final since = DateTime.parse(rows.first['running_since'] as String);
      var cursor = since;
      var totalSeconds = 0;
      while (cursor.isBefore(now)) {
        final nextMidnight = DateTime(cursor.year, cursor.month, cursor.day + 1);
        final end = nextMidnight.isBefore(now) ? nextMidnight : now;
        final seconds = end.difference(cursor).inSeconds;
        if (seconds > 0) {
          final day = dayKey(cursor);
          await tx.rawInsert('''
            INSERT INTO task_timer_segments(task_id, day, seconds)
            VALUES (?, ?, ?)
            ON CONFLICT(task_id, day)
            DO UPDATE SET seconds = seconds + excluded.seconds
          ''', [taskId, day, seconds]);
          totalSeconds += seconds;
        }
        cursor = end;
      }
      await tx.update('task_timer_state', {
        'elapsed_seconds': (rows.first['elapsed_seconds'] as int? ?? 0) + totalSeconds,
        'running_since': null,
      }, where: 'task_id = ?', whereArgs: [taskId]);
    });
    if (wasRunning) await NotificationService.instance.cancelTimerAlert();
  }

  Future<void> markLimitAcknowledged(String taskId) async {
    final db = await AppDatabase.instance.database;
    await db.update('task_timer_state', {'limit_alerted': 1},
        where: 'task_id = ?', whereArgs: [taskId]);
    await NotificationService.instance.cancelTimerAlert();
  }

  /// Idempotent. Completing twice never doubles recorded diary time.
  Future<void> syncCompletedTask(Task task) async {
    await pause(task.id);
    final db = await AppDatabase.instance.database;
    await db.transaction((tx) async {
      await tx.delete('journal_task_minutes',
          where: 'task_id = ?', whereArgs: [task.id]);
      final sphere = task.sphereId;
      if (!task.isCompleted || sphere == null || sphere.isEmpty) return;
      if (LifeSphere.byId(sphere) == null && sphere != restCategoryId &&
          sphere != idleCategoryId) return;
      final segments = await tx.query('task_timer_segments',
          where: 'task_id = ?', whereArgs: [task.id]);
      for (final segment in segments) {
        final seconds = segment['seconds'] as int? ?? 0;
        final minutes = (seconds + 30) ~/ 60;
        if (minutes <= 0) continue;
        await tx.insert('journal_task_minutes', {
          'task_id': task.id,
          'day': segment['day'],
          'sphere_id': sphere,
          'minutes': minutes,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> removeCompletion(String taskId) async {
    final db = await AppDatabase.instance.database;
    await db.delete('journal_task_minutes',
        where: 'task_id = ?', whereArgs: [taskId]);
  }

  Future<void> discardTask(String taskId) async {
    await pause(taskId);
    final db = await AppDatabase.instance.database;
    await db.transaction((tx) async {
      for (final table in ['task_timer_state', 'task_timer_segments', 'journal_task_minutes']) {
        await tx.delete(table, where: 'task_id = ?', whereArgs: [taskId]);
      }
    });
  }

  Future<void> refreshRunningNotification() async {
    await NotificationService.instance.cancelTimerAlert();
    final activeId = await runningTaskId();
    if (activeId == null) return;
    final task = await AppDatabase.instance.getTask(activeId);
    if (task == null) return;
    final snapshot = await read(activeId);
    final target = task.plannedDurationMinutes;
    if (target == null) return;
    final left = target * 60 - snapshot.at(DateTime.now());
    if (left > 0) {
      final db = await AppDatabase.instance.database;
      if (snapshot.limitAlerted) {
        await db.update('task_timer_state', {'limit_alerted': 0},
            where: 'task_id = ?', whereArgs: [activeId]);
      }
      await NotificationService.instance.scheduleTimerAlert(
          task.title, DateTime.now().add(Duration(seconds: left)));
    }
  }

  Future<void> restoreRunningNotification() async {
    final activeId = await runningTaskId();
    if (activeId == null) return;
    final task = await AppDatabase.instance.getTask(activeId);
    if (task == null || task.isCompleted) {
      await pause(activeId);
      return;
    }
    final snapshot = await read(activeId);
    final limit = task.plannedDurationMinutes;
    if (limit == null || snapshot.limitAlerted) return;
    final secondsLeft = limit * 60 - snapshot.at(DateTime.now());
    if (secondsLeft > 0) {
      await NotificationService.instance.scheduleTimerAlert(
        task.title, DateTime.now().add(Duration(seconds: secondsLeft)));
    }
  }
}
