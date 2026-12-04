import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import 'notification_service.dart';

/// Portable data backup. These are app records, not an unsafe SQLite file copy.
/// JSON is exported outside the app using Android/iOS share sheet.
class BackupService {
  BackupService._();
  static final instance = BackupService._();

  static const _tables = [
    'tasks',
    'journal_entries',
    'journal_preferences',
    'task_timer_state',
    'task_timer_segments',
    'journal_task_minutes',
    'journal_time_adjustments',
  ];

  Future<Map<String, Object?>> makeBackup() async {
    final db = await AppDatabase.instance.database;
    final tables = <String, Object?>{};
    for (final name in _tables) {
      tables[name] = (await db.query(name))
          .map((row) => Map<String, Object?>.from(row)).toList();
    }
    // Capture the active part of a running timer in the exported snapshot.
    // The real timer keeps running; the imported snapshot resumes paused.
    final now = DateTime.now();
    final states = tables['task_timer_state']! as List<Map<String, Object?>>;
    final segments = tables['task_timer_segments']! as List<Map<String, Object?>>;
    for (final state in states) {
      final raw = state['running_since'] as String?;
      if (raw == null) continue;
      var cursor = DateTime.parse(raw);
      final taskId = state['task_id'] as String;
      var added = 0;
      while (cursor.isBefore(now)) {
        final midnight = DateTime(cursor.year, cursor.month, cursor.day + 1);
        final until = midnight.isBefore(now) ? midnight : now;
        final seconds = until.difference(cursor).inSeconds;
        if (seconds > 0) {
          final day = '${cursor.year.toString().padLeft(4, '0')}-'
              '${cursor.month.toString().padLeft(2, '0')}-'
              '${cursor.day.toString().padLeft(2, '0')}';
          final existing = segments.where((row) =>
              row['task_id'] == taskId && row['day'] == day);
          if (existing.isEmpty) {
            segments.add({'task_id': taskId, 'day': day, 'seconds': seconds});
          } else {
            final row = existing.first;
            row['seconds'] = (row['seconds'] as int? ?? 0) + seconds;
          }
          added += seconds;
        }
        cursor = until;
      }
      state['elapsed_seconds'] = (state['elapsed_seconds'] as int? ?? 0) + added;
      state['running_since'] = null;
    }
    return {
      'format': 'todoo_marii_backup',
      'version': 1,
      'created_at': DateTime.now().toIso8601String(),
      'tables': tables,
    };
  }

  Future<Uint8List> exportBytes() async =>
      Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ')
          .convert(await makeBackup())));

  Future<File> _autoBackup() async {
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().toIso8601String()
        .replaceAll(':', '-').replaceAll('.', '-');
    final file = File(p.join(dir.path, 'before_restore_$stamp.json'));
    await file.writeAsBytes(await exportBytes(), flush: true);
    return file;
  }

  Future<List<File>> localBackups() async {
    final directory = await getApplicationDocumentsDirectory();
    return directory.listSync().whereType<File>()
        .where((f) => p.basename(f.path).startsWith('before_restore_') &&
            f.path.endsWith('.json')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
  }

  /// Returns importable rows after checking schema and important task fields.
  /// No database changes happen until this succeeds.
  Map<String, List<Map<String, Object?>>> inspect(Uint8List bytes) {
    if (bytes.length > 30 * 1024 * 1024) {
      throw const FormatException('Файл резервной копии слишком большой.');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map ||
        decoded['format'] != 'todoo_marii_backup' ||
        decoded['version'] != 1 || decoded['tables'] is! Map) {
      throw const FormatException('Это не резервная копия To-doo Марии.');
    }
    final tables = decoded['tables'] as Map;
    final result = <String, List<Map<String, Object?>>>{};
    for (final table in _tables) {
      final raw = tables[table];
      if (raw is! List) {
        throw FormatException('В копии отсутствует раздел «$table».');
      }
      result[table] = raw.map<Map<String, Object?>>((row) {
        if (row is! Map || row.keys.any((key) => key is! String)) {
          throw FormatException('Некорректная запись в разделе «$table».');
        }
        final values = <String, Object?>{};
        for (final item in row.entries) {
          if (item.value != null && item.value is! String &&
              item.value is! int && item.value is! double) {
            throw FormatException('Некорректный тип данных в «$table».');
          }
          values[item.key as String] = item.value;
        }
        if (table == 'tasks') {
          try { Task.fromMap(values); }
          catch (_) { throw const FormatException('Повреждены данные задач.'); }
        }
        return values;
      }).toList();
    }
    return result;
  }

  Future<void> restore(Uint8List bytes) async {
    final records = inspect(bytes);
    // Never replace live records without retaining an undo snapshot.
    await _autoBackup();
    final db = await AppDatabase.instance.database;
    final allowed = <String, Set<String>>{};
    for (final table in _tables) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      allowed[table] = columns.map((row) => row['name'] as String).toSet();
      for (final row in records[table]!) {
        if (row.keys.any((column) => !allowed[table]!.contains(column))) {
          throw FormatException('Неизвестный столбец в копии: $table');
        }
      }
    }
    await db.transaction((tx) async {
      for (final table in _tables.reversed) {
        await tx.delete(table);
      }
      for (final table in _tables) {
        for (final row in records[table]!) {
          if (row.isEmpty) continue;
          // Imported running timers are paused to avoid counting the time
          // since the old backup was made as actual work.
          if (table == 'task_timer_state') row['running_since'] = null;
          await tx.insert(table, row);
        }
      }
    });
    await NotificationService.instance.cancelTimerAlert();
    await NotificationService.instance.rescheduleAll(
        await AppDatabase.instance.getNotifiablePlannerTasks());
  }
}
