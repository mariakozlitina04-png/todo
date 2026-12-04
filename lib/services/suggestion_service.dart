import '../data/app_database.dart';
import '../models/task.dart';
import 'notification_service.dart';
import 'recurrence_service.dart';
import 'task_timer_service.dart';

class SuggestionService {
  SuggestionService._();

  static final SuggestionService instance = SuggestionService._();

  Future<void> complete(Task task) async {
    if (task.layer != TaskLayer.suggested) return;

    final now = DateTime.now();

    if (task.repeat != TaskRepeat.none && task.seriesId != null) {
      await AppDatabase.instance.updateSeriesLayerFrom(
        task.seriesId!,
        task.scheduledAt,
        TaskLayer.planner,
      );
    }

    final detachFromSuggestionPattern =
        task.repeat == TaskRepeat.none && task.seriesId != null;

    final completed = task.copyWith(
      layer: TaskLayer.planner,
      isCompleted: true,
      completedAt: now,
      isArchivedIncomplete: false,
      updatedAt: now,
      clearSeriesId: detachFromSuggestionPattern,
      suggestedWeekdays:
          detachFromSuggestionPattern ? const [] : task.suggestedWeekdays,
      suggestedMonthDays:
          detachFromSuggestionPattern ? const [] : task.suggestedMonthDays,
    );

    await AppDatabase.instance.updateTask(completed);
    await TaskTimerService.instance.syncCompletedTask(completed);
    await NotificationService.instance.cancelTask(completed);

    if (task.repeat != TaskRepeat.none && task.seriesId != null) {
      final series = await AppDatabase.instance.getSeriesTasks(task.seriesId!);
      await NotificationService.instance.syncSeries(series);
      await RecurrenceService.instance.ensureGeneratedThrough(now);
    }
  }

  Future<void> promote(Iterable<Task> tasks) async {
    final handledSeries = <String>{};

    for (final task in tasks) {
      if (task.isCompleted || task.layer != TaskLayer.suggested) continue;

      if (task.repeat != TaskRepeat.none && task.seriesId != null) {
        if (handledSeries.add(task.seriesId!)) {
          await AppDatabase.instance.updateSeriesLayerFrom(
            task.seriesId!,
            task.scheduledAt,
            TaskLayer.planner,
          );
          final series =
              await AppDatabase.instance.getSeriesTasks(task.seriesId!);
          await NotificationService.instance.syncSeries(series);
        }
      } else {
        final detachFromSuggestionPattern =
            task.repeat == TaskRepeat.none && task.seriesId != null;
        final promoted = task.copyWith(
          layer: TaskLayer.planner,
          updatedAt: DateTime.now(),
          clearSeriesId: detachFromSuggestionPattern,
          suggestedWeekdays:
              detachFromSuggestionPattern ? const [] : task.suggestedWeekdays,
          suggestedMonthDays:
              detachFromSuggestionPattern ? const [] : task.suggestedMonthDays,
        );
        await AppDatabase.instance.updateTask(promoted);
        await NotificationService.instance.scheduleTask(promoted);
      }
    }
  }
}
