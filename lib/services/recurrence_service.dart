import 'package:uuid/uuid.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import 'notification_service.dart';

class RecurrenceService {
  RecurrenceService._();

  static final RecurrenceService instance = RecurrenceService._();

  Future<void> ensureGeneratedThrough(DateTime until) async {
    final tasks = await AppDatabase.instance.getRecurringTasks();
    final series = <String, List<Task>>{};

    for (final task in tasks) {
      final seriesId = task.seriesId;
      if (seriesId == null) continue;
      series.putIfAbsent(seriesId, () => []).add(task);
    }

    for (final entry in series.entries) {
      final occurrences = entry.value
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

      var last = occurrences.last;
      var guard = 0;

      while (!last.scheduledAt.isAfter(until) && guard < 2500) {
        final nextDate = _nextDate(last);
        if (!nextDate.isAfter(last.scheduledAt)) break;

        final now = DateTime.now();
        final nextTask = Task(
          id: const Uuid().v4(),
          title: last.title,
          description: last.description,
          scheduledAt: nextDate,
          character: last.character,
          repeat: last.repeat,
          isCompleted: false,
          completedAt: null,
          createdAt: now,
          updatedAt: now,
          seriesId: entry.key,
          layer: last.layer,
          isArchivedIncomplete: false,
          notificationMinutesBefore: last.notificationMinutesBefore,
          customRepeatEvery: last.customRepeatEvery,
          customRepeatUnit: last.customRepeatUnit,
          suggestedWeekdays: last.suggestedWeekdays,
          suggestedMonthDays: last.suggestedMonthDays,
          plannedDurationMinutes: last.plannedDurationMinutes,
          sphereId: last.sphereId,
        );

        await AppDatabase.instance.insertTask(nextTask);
        await NotificationService.instance.scheduleTask(nextTask);

        last = nextTask;
        guard += 1;
      }
    }
  }

  Future<void> updateSeries({
    required Task originalTask,
    required Task updatedTask,
    required bool scheduleChanged,
    required bool repeatChanged,
  }) async {
    final seriesId = originalTask.seriesId;

    if (seriesId == null) {
      await AppDatabase.instance.updateTask(updatedTask);
      return;
    }

    final now = DateTime.now();

    await AppDatabase.instance.updateSeriesCommonFields(
      seriesId: seriesId,
      title: updatedTask.title,
      description: updatedTask.description,
      character: updatedTask.character,
      repeat: updatedTask.repeat,
      hour: updatedTask.scheduledAt.hour,
      minute: updatedTask.scheduledAt.minute,
      notificationMinutesBefore: updatedTask.notificationMinutesBefore,
      customRepeatEvery: updatedTask.customRepeatEvery,
      customRepeatUnit: updatedTask.customRepeatUnit,
      suggestedWeekdays: updatedTask.suggestedWeekdays,
      suggestedMonthDays: updatedTask.suggestedMonthDays,
      plannedDurationMinutes: updatedTask.plannedDurationMinutes,
      sphereId: updatedTask.sphereId,
      updatedAt: now,
    );

    if (scheduleChanged || repeatChanged) {
      await AppDatabase.instance.deleteFutureSeriesOccurrences(
        seriesId: seriesId,
        after: originalTask.scheduledAt,
        exceptTaskId: originalTask.id,
      );

      await AppDatabase.instance.updateTask(
        updatedTask.copyWith(updatedAt: now),
      );

      if (_needsFutureOccurrences(updatedTask)) {
        await ensureGeneratedThrough(updatedTask.scheduledAt);
      }
    } else {
      await AppDatabase.instance.updateTask(
        updatedTask.copyWith(updatedAt: now),
      );
    }
  }

  bool _needsFutureOccurrences(Task task) {
    return task.repeat != TaskRepeat.none ||
        (task.layer == TaskLayer.suggested && task.hasSuggestedPattern);
  }

  DateTime _nextDate(Task task) {
    final current = task.scheduledAt;

    switch (task.repeat) {
      case TaskRepeat.daily:
        return _addDaysKeepingTime(current, 1);

      case TaskRepeat.weekly:
        return _addDaysKeepingTime(current, 7);

      case TaskRepeat.monthly:
        // По согласованной логике «ежемесячно» = каждые 30 дней.
        return _addDaysKeepingTime(current, 30);

      case TaskRepeat.yearly:
        return _sameDateNextYear(current);

      case TaskRepeat.custom:
        final every = task.customRepeatEvery ?? 1;
        switch (task.customRepeatUnit ?? CustomRepeatUnit.days) {
          case CustomRepeatUnit.days:
            return _addDaysKeepingTime(current, every);
          case CustomRepeatUnit.weeks:
            return _addDaysKeepingTime(current, every * 7);
          case CustomRepeatUnit.months:
            return _addCalendarMonths(current, every);
        }

      case TaskRepeat.none:
        return _nextSuggestedPatternDate(task);
    }
  }

  DateTime _nextSuggestedPatternDate(Task task) {
    final weekdays = task.suggestedWeekdays.toSet();
    final monthDays = task.suggestedMonthDays.toSet();

    if (weekdays.isEmpty && monthDays.isEmpty) {
      return task.scheduledAt;
    }

    var candidate = task.scheduledAt.add(const Duration(days: 1));
    for (var i = 0; i < 800; i++) {
      final weekdayMatches = weekdays.contains(candidate.weekday);
      final monthDayMatches = monthDays.contains(candidate.day);

      if (weekdayMatches || monthDayMatches) {
        return DateTime(
          candidate.year,
          candidate.month,
          candidate.day,
          task.scheduledAt.hour,
          task.scheduledAt.minute,
        );
      }

      candidate = candidate.add(const Duration(days: 1));
    }

    return task.scheduledAt;
  }


  DateTime _addDaysKeepingTime(DateTime current, int days) {
    return DateTime(
      current.year,
      current.month,
      current.day + days,
      current.hour,
      current.minute,
    );
  }

  DateTime _sameDateNextYear(DateTime current) {
    final nextYear = current.year + 1;
    final maxDay = DateTime(nextYear, current.month + 1, 0).day;
    final safeDay = current.day > maxDay ? maxDay : current.day;

    return DateTime(
      nextYear,
      current.month,
      safeDay,
      current.hour,
      current.minute,
    );
  }

  DateTime _addCalendarMonths(DateTime current, int months) {
    final base = DateTime(current.year, current.month + months, 1);
    final maxDay = DateTime(base.year, base.month + 1, 0).day;
    final safeDay = current.day > maxDay ? maxDay : current.day;

    return DateTime(
      base.year,
      base.month,
      safeDay,
      current.hour,
      current.minute,
    );
  }
}
