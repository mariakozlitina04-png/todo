enum TaskCharacter {
  red,
  orange,
  yellow,
  green,
  gray,
}

enum TaskRepeat {
  none,
  daily,
  weekly,
  monthly,
  yearly,
  custom,
}

enum TaskLayer {
  planner,
  suggested,
}

enum CustomRepeatUnit {
  days,
  weeks,
  months,
}

class Task {
  const Task({
    required this.id,
    required this.title,
    this.description,
    required this.scheduledAt,
    required this.character,
    this.repeat = TaskRepeat.none,
    this.isCompleted = false,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.seriesId,
    this.layer = TaskLayer.planner,
    this.isArchivedIncomplete = false,
    this.notificationMinutesBefore,
    this.customRepeatEvery,
    this.customRepeatUnit,
    this.suggestedWeekdays = const [],
    this.suggestedMonthDays = const [],
    this.plannedDurationMinutes,
    this.sphereId,
  });

  final String id;
  final String title;
  final String? description;
  final DateTime scheduledAt;
  final TaskCharacter character;
  final TaskRepeat repeat;
  final bool isCompleted;
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? seriesId;

  /// planner = обычный ежедневник; suggested = умное планирование.
  final TaskLayer layer;

  /// Пользователь вручную убрал просроченный экземпляр в архив.
  final bool isArchivedIncomplete;

  /// За сколько минут до времени задачи показать уведомление.
  /// 0 = ровно во время задачи; null = уведомление выключено.
  final int? notificationMinutesBefore;

  /// Параметры для повтора «Задать свой».
  final int? customRepeatEvery;
  final CustomRepeatUnit? customRepeatUnit;

  /// Правила подбора для предположительных задач.
  /// 1 = понедельник ... 7 = воскресенье.
  final List<int> suggestedWeekdays;

  /// Числа месяца: 1...31.
  final List<int> suggestedMonthDays;

  /// Ожидаемое время задачи; null — таймер без контрольного сигнала.
  final int? plannedDurationMinutes;

  /// Сфера дневника для автоматического учёта фактического времени.
  final String? sphereId;

  bool get hasSuggestedPattern =>
      suggestedWeekdays.isNotEmpty || suggestedMonthDays.isNotEmpty;

  bool get isRecurring => repeat != TaskRepeat.none;

  Task copyWith({
    String? id,
    String? title,
    String? description,
    bool clearDescription = false,
    DateTime? scheduledAt,
    TaskCharacter? character,
    TaskRepeat? repeat,
    bool? isCompleted,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? seriesId,
    bool clearSeriesId = false,
    TaskLayer? layer,
    bool? isArchivedIncomplete,
    int? notificationMinutesBefore,
    bool clearNotification = false,
    int? customRepeatEvery,
    bool clearCustomRepeatEvery = false,
    CustomRepeatUnit? customRepeatUnit,
    bool clearCustomRepeatUnit = false,
    List<int>? suggestedWeekdays,
    List<int>? suggestedMonthDays,
    int? plannedDurationMinutes,
    bool clearPlannedDuration = false,
    String? sphereId,
    bool clearSphereId = false,
  }) {
    return Task(
      id: id ?? this.id,
      title: title ?? this.title,
      description: clearDescription ? null : (description ?? this.description),
      scheduledAt: scheduledAt ?? this.scheduledAt,
      character: character ?? this.character,
      repeat: repeat ?? this.repeat,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt:
          clearCompletedAt ? null : (completedAt ?? this.completedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      seriesId: clearSeriesId ? null : (seriesId ?? this.seriesId),
      layer: layer ?? this.layer,
      isArchivedIncomplete:
          isArchivedIncomplete ?? this.isArchivedIncomplete,
      notificationMinutesBefore: clearNotification
          ? null
          : (notificationMinutesBefore ?? this.notificationMinutesBefore),
      customRepeatEvery: clearCustomRepeatEvery
          ? null
          : (customRepeatEvery ?? this.customRepeatEvery),
      customRepeatUnit: clearCustomRepeatUnit
          ? null
          : (customRepeatUnit ?? this.customRepeatUnit),
      suggestedWeekdays: suggestedWeekdays ?? this.suggestedWeekdays,
      suggestedMonthDays: suggestedMonthDays ?? this.suggestedMonthDays,
      plannedDurationMinutes: clearPlannedDuration
          ? null : (plannedDurationMinutes ?? this.plannedDurationMinutes),
      sphereId: clearSphereId ? null : (sphereId ?? this.sphereId),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'scheduled_at': scheduledAt.toIso8601String(),
      'character': character.name,
      'repeat_type': repeat.name,
      'is_completed': isCompleted ? 1 : 0,
      'completed_at': completedAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'series_id': seriesId,
      'layer': layer.name,
      'is_archived_incomplete': isArchivedIncomplete ? 1 : 0,
      'notification_minutes_before': notificationMinutesBefore,
      'custom_repeat_every': customRepeatEvery,
      'custom_repeat_unit': customRepeatUnit?.name,
      'suggested_weekdays': suggestedWeekdays.join(','),
      'suggested_month_days': suggestedMonthDays.join(','),
      'planned_duration_minutes': plannedDurationMinutes,
      'sphere_id': sphereId,
    };
  }

  factory Task.fromMap(Map<String, Object?> map) {
    return Task(
      id: map['id'] as String,
      title: map['title'] as String,
      description: map['description'] as String?,
      scheduledAt: DateTime.parse(map['scheduled_at'] as String),
      character: TaskCharacter.values.byName(map['character'] as String),
      repeat: TaskRepeat.values.byName(map['repeat_type'] as String),
      isCompleted: ((map['is_completed'] as int?) ?? 0) == 1,
      completedAt: map['completed_at'] == null
          ? null
          : DateTime.parse(map['completed_at'] as String),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      seriesId: map['series_id'] as String?,
      layer: TaskLayer.values.byName(
        (map['layer'] as String?) ?? TaskLayer.planner.name,
      ),
      isArchivedIncomplete:
          ((map['is_archived_incomplete'] as int?) ?? 0) == 1,
      notificationMinutesBefore:
          _asNullableInt(map['notification_minutes_before']),
      customRepeatEvery: _asNullableInt(map['custom_repeat_every']),
      customRepeatUnit: map['custom_repeat_unit'] == null
          ? null
          : CustomRepeatUnit.values.byName(
              map['custom_repeat_unit'] as String,
            ),
      suggestedWeekdays: _decodeIntList(map['suggested_weekdays']),
      suggestedMonthDays: _decodeIntList(map['suggested_month_days']),
      plannedDurationMinutes: _asNullableInt(map['planned_duration_minutes']),
      sphereId: map['sphere_id'] as String?,
    );
  }
}

int? _asNullableInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  return int.tryParse(value.toString());
}

List<int> _decodeIntList(Object? value) {
  if (value == null) return const [];

  final text = value.toString().trim();
  if (text.isEmpty) return const [];

  return text
      .split(',')
      .map((item) => int.tryParse(item.trim()))
      .whereType<int>()
      .toList();
}
