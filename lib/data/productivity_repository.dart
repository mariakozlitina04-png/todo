import 'dart:math' as math;
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import '../models/productivity.dart';

class ProductivityRepository {
  ProductivityRepository._();
  static final instance = ProductivityRepository._();

  /// Reads manually entered minutes + completed timer contributions + corrections.
  /// Unfinished tasks never appear here. Every task log has a unique key.
  Future<Map<String, DailySphereEntry>> readDay(DateTime day) async {
    final db = await AppDatabase.instance.database;
    final date = dayKey(day);
    final manualRows = await db.query('journal_entries',
        where: 'day = ?', whereArgs: [date]);
    final timedRows = await db.rawQuery('''
      SELECT sphere_id, SUM(minutes) AS minutes FROM journal_task_minutes
      WHERE day = ? GROUP BY sphere_id
    ''', [date]);
    final corrections = await db.query('journal_time_adjustments',
        where: 'day = ?', whereArgs: [date]);
    final manual = {
      for (final row in manualRows)
        (row['sphere_id'] as String): DailySphereEntry.fromMap(row),
    };
    final timer = {
      for (final row in timedRows)
        (row['sphere_id'] as String): row['minutes'] as int? ?? 0,
    };
    final adjust = {
      for (final row in corrections)
        (row['sphere_id'] as String): row['delta_minutes'] as int? ?? 0,
    };
    final ids = {...manual.keys, ...timer.keys, ...adjust.keys};
    final result = <String, DailySphereEntry>{};
    for (final id in ids) {
      if (id == LifeSphere.home.id) continue;
      final rating = manual[id]?.rating;
      final minutes = (manual[id]?.minutes ?? 0) + (timer[id] ?? 0) +
          (adjust[id] ?? 0);
      result[id] = DailySphereEntry(categoryId: id,
          rating: rating, minutes: minutes < 0 ? 0 : minutes);
    }
    final children = homeSubcategories.keys.map((id) => result[id]);
    final childMinutes = children.fold<int>(0, (total, e) =>
        total + (e?.minutes ?? 0));
    final homeMinutes = childMinutes + (timer[LifeSphere.home.id] ?? 0) +
        (adjust[LifeSphere.home.id] ?? 0);
    if (ids.contains(LifeSphere.home.id) ||
        children.any((e) => e != null)) {
      result[LifeSphere.home.id] = DailySphereEntry(
        categoryId: LifeSphere.home.id,
        rating: manual[LifeSphere.home.id]?.rating,
        minutes: homeMinutes < 0 ? 0 : homeMinutes,
      );
    }
    return result;
  }

  /// An edit sets the desired visible total, without rewriting an automatic
  /// task log. Future timed work still increases the visible total normally.
  Future<void> putDayEntry(DateTime day, DailySphereEntry entry) async {
    if (entry.rating != null && (entry.rating! < 1 || entry.rating! > 6)) {
      throw ArgumentError('Рейтинг должен быть от 1 до 6');
    }
    if (entry.minutes < 0 || entry.minutes > 1440) {
      throw ArgumentError('Длительность должна быть от 0 до 24 часов');
    }
    final date = dayKey(day);
    final db = await AppDatabase.instance.database;
    await db.transaction((tx) async {
      final existing = await tx.query('journal_entries',
          where: 'day = ? AND sphere_id = ?',
          whereArgs: [date, entry.categoryId], limit: 1);
      final manualMinutes = existing.isEmpty ? 0 :
          existing.first['minutes'] as int? ?? 0;
      final autoRows = await tx.rawQuery('''
        SELECT COALESCE(SUM(minutes), 0) AS total FROM journal_task_minutes
        WHERE day = ? AND sphere_id = ?
      ''', [date, entry.categoryId]);
      final autoMinutes = autoRows.first['total'] as int? ?? 0;
      await tx.insert('journal_entries', {
        'day': date, 'sphere_id': entry.categoryId,
        'rating': entry.rating, 'minutes': manualMinutes,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      if (entry.categoryId != LifeSphere.home.id) {
        final delta = entry.minutes - manualMinutes - autoMinutes;
        await tx.insert('journal_time_adjustments', {
          'day': date, 'sphere_id': entry.categoryId,
          'delta_minutes': delta,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (homeSubcategories.containsKey(entry.categoryId)) {
        final childRows = await tx.query('journal_entries',
          where: 'day = ? AND sphere_id IN (?, ?, ?)',
          whereArgs: [date, ...homeSubcategories.keys]);
        final ratings = <int>[];
        var legacyMinutes = 0;
        for (final row in childRows) {
          legacyMinutes += row['minutes'] as int? ?? 0;
          if (row['rating'] != null) ratings.add(row['rating'] as int);
        }
        await tx.insert('journal_entries', {
          'day': date, 'sphere_id': LifeSphere.home.id,
          'rating': ratings.isEmpty ? null :
              (ratings.reduce((a,b) => a+b) / ratings.length).round(),
          'minutes': legacyMinutes,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<JournalPreferences> getPreferences(DateTime day) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('journal_preferences',
      where: 'effective_on <= ?', whereArgs: [dayKey(day)],
      orderBy: 'effective_on DESC', limit: 1);
    return rows.isEmpty
        ? JournalPreferences.defaults()
        : JournalPreferences.fromMap(rows.first);
  }

  Future<void> savePreferences(DateTime day, JournalPreferences prefs) async {
    final db = await AppDatabase.instance.database;
    await db.insert('journal_preferences', prefs.toMap(dayKey(day)),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<MonthQuality> readMonthQuality(DateTime month) async {
    final db = await AppDatabase.instance.database;
    final first = DateTime(month.year, month.month, 1);
    final last = DateTime(month.year, month.month + 1, 1);
    final rows = await db.query('journal_entries',
      where: 'day >= ? AND day < ? AND rating IS NOT NULL',
      whereArgs: [dayKey(first), dayKey(last)]);
    final byDay = <String, List<int>>{};
    final bySphere = <String, List<int>>{};
    for (final row in rows) {
      final rating = row['rating'] as int;
      final date = row['day'] as String;
      final sphere = row['sphere_id'] as String;
      if (LifeSphere.byId(sphere) == null) continue;
      byDay.putIfAbsent(date, () => []).add(rating);
      bySphere.putIfAbsent(sphere, () => []).add(rating);
    }
    final scores = <String, double>{};
    for (final entry in byDay.entries) {
      scores[entry.key] = entry.value.reduce((a, b) => a + b) /
          (6 * entry.value.length) * 100;
    }
    return MonthQuality(
      month: first, dailyScores: scores, sphereScores: bySphere,
      ratedDays: byDay.length,
      ratedMarks: rows.where((r) => LifeSphere.byId(r['sphere_id'] as String) != null).length,
    );
  }

  Future<List<MonthQuality>> readTrend(DateTime until, int monthCount) async {
    final months = List.generate(monthCount, (i) =>
      DateTime(until.year, until.month - monthCount + 1 + i, 1));
    return Future.wait(months.map(readMonthQuality));
  }

  /// Physical time accounting: 24h for each elapsed day, with any unknown
  /// portion explicitly untracked (never incorrectly called procrastination).
  Future<Map<String, int>> readMonthTime(DateTime month) async {
    final first = DateTime(month.year, month.month, 1);
    final now = DateTime.now();
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final visibleDays = first.isAfter(DateTime(now.year, now.month, 1))
        ? 0
        : (first.year == now.year && first.month == now.month
            ? now.day : daysInMonth);
    final result = <String, int>{};
    for (var day = 1; day <= visibleDays; day++) {
      final entries = await readDay(DateTime(month.year, month.month, day));
      var total = 0;
      for (final row in entries.entries) {
        if (homeSubcategories.containsKey(row.key)) continue;
        if (row.value.minutes <= 0) continue;
        result[row.key] = (result[row.key] ?? 0) + row.value.minutes;
        total += row.value.minutes;
      }
      result['untracked'] = (result['untracked'] ?? 0) +
          math.max(0, 1440 - total);
    }
    return result;
  }

  Future<int> readMonthLoggedDays(DateTime month) async {
    final db = await AppDatabase.instance.database;
    final first = DateTime(month.year, month.month, 1);
    final last = DateTime(month.year, month.month + 1, 1);
    final result = await db.rawQuery('''
      SELECT COUNT(DISTINCT day) AS count FROM (
        SELECT day FROM journal_entries WHERE day >= ? AND day < ?
          AND (rating IS NOT NULL OR minutes > 0)
        UNION
        SELECT day FROM journal_task_minutes WHERE day >= ? AND day < ?
          AND minutes > 0
        UNION
        SELECT day FROM journal_time_adjustments WHERE day >= ? AND day < ?
          AND delta_minutes != 0
      )
    ''', [dayKey(first), dayKey(last), dayKey(first), dayKey(last),
           dayKey(first), dayKey(last)]);
    return result.first['count'] as int? ?? 0;
  }
}
