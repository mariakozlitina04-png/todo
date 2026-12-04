import 'dart:convert';
import 'package:flutter/material.dart';

/// The order is the user's fixed palette, not a rank.
enum LifeSphere {
  work('work', 'Работа и учёба', 0xFFD25E5E),
  home('home', 'Дом и быт', 0xFFD2B69A),
  selfCare('selfCare', 'Уход за собой', 0xFFE6A5BC),
  growth('growth', 'Саморазвитие', 0xFF568AC4),
  learningLeisure('learningLeisure', 'Умный досуг', 0xFF76A88A),
  hobbies('hobbies', 'Хобби и творчество', 0xFFE4A255),
  friends('friends', 'Окружение и друзья', 0xFFE0C34D),
  mind('mind', 'Ментальное пространство', 0xFFF4E9D1),
  digital('digital', 'Цифровой порядок', 0xFF98D4E6),
  sleep('sleep', 'Сон', 0xFF34343A);

  const LifeSphere(this.id, this.title, this.colorValue);
  final String id;
  final String title;
  final int colorValue;
  Color get color => Color(colorValue);

  static LifeSphere? byId(String id) {
    for (final sphere in values) {
      if (sphere.id == id) return sphere;
    }
    return null;
  }
}

const homeSubcategories = <String, String>{
  'home.cleaning': 'Уборка',
  'home.cooking': 'Готовка',
  'home.laundry': 'Стирка',
};

const String restCategoryId = 'rest';
const String idleCategoryId = 'idle';
const String dividerId = '__focus_divider__';

String dayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

String readableDuration(int minutes) {
  if (minutes <= 0) return '0 мин';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m мин';
  if (m == 0) return '$h ч';
  return '$h ч $m мин';
}

const monthNamesRu = [
  'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
  'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
];
const shortMonthNamesRu = [
  'янв', 'фев', 'мар', 'апр', 'май', 'июн',
  'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
];

class DailySphereEntry {
  const DailySphereEntry({
    required this.categoryId,
    this.rating,
    this.minutes = 0,
  });

  final String categoryId;
  final int? rating;
  final int minutes;

  DailySphereEntry copyWith({int? rating, int? minutes, bool clearRating = false}) {
    return DailySphereEntry(
      categoryId: categoryId,
      rating: clearRating ? null : rating ?? this.rating,
      minutes: minutes ?? this.minutes,
    );
  }

  factory DailySphereEntry.fromMap(Map<String, Object?> row) => DailySphereEntry(
        categoryId: row['sphere_id'] as String,
        rating: row['rating'] as int?,
        minutes: row['minutes'] as int? ?? 0,
      );
}

class JournalPreferences {
  JournalPreferences({
    required this.order,
    required this.focusCount,
    this.workGoal = 480,
    this.sleepMin = 420,
    this.sleepGoal = 480,
    this.learningGoal = 120,
    this.restGoal = 180,
  });

  final List<String> order;
  final int focusCount;
  final int workGoal;
  final int sleepMin;
  final int sleepGoal;
  final int learningGoal;
  final int restGoal;

  factory JournalPreferences.defaults() => JournalPreferences(
        order: LifeSphere.values.map((s) => s.id).toList(),
        focusCount: 0,
      );

  factory JournalPreferences.fromMap(Map<String, Object?> row) {
    final defaults = JournalPreferences.defaults().order;
    final saved = (jsonDecode(row['sphere_order'] as String) as List)
        .whereType<String>()
        .where(defaults.contains)
        .toList();
    final merged = [...saved, ...defaults.where((id) => !saved.contains(id))];
    final focus = row['focus_count'] as int? ?? 0;
    return JournalPreferences(
      order: merged,
      focusCount: focus.clamp(0, merged.length).toInt(),
      workGoal: row['work_goal'] as int? ?? 480,
      sleepMin: row['sleep_min'] as int? ?? 420,
      sleepGoal: row['sleep_goal'] as int? ?? 480,
      learningGoal: row['learning_goal'] as int? ?? 120,
      restGoal: row['rest_goal'] as int? ?? 180,
    );
  }

  Map<String, Object?> toMap(String date) => {
        'effective_on': date,
        'sphere_order': jsonEncode(order),
        'focus_count': focusCount,
        'work_goal': workGoal,
        'sleep_min': sleepMin,
        'sleep_goal': sleepGoal,
        'learning_goal': learningGoal,
        'rest_goal': restGoal,
      };

  JournalPreferences copyWith({
    List<String>? order,
    int? focusCount,
    int? workGoal,
    int? sleepMin,
    int? sleepGoal,
    int? learningGoal,
    int? restGoal,
  }) => JournalPreferences(
        order: order ?? this.order,
        focusCount: focusCount ?? this.focusCount,
        workGoal: workGoal ?? this.workGoal,
        sleepMin: sleepMin ?? this.sleepMin,
        sleepGoal: sleepGoal ?? this.sleepGoal,
        learningGoal: learningGoal ?? this.learningGoal,
        restGoal: restGoal ?? this.restGoal,
      );
}

class MonthQuality {
  const MonthQuality({required this.month, required this.dailyScores,
    required this.sphereScores, required this.ratedDays, required this.ratedMarks});
  final DateTime month;
  final Map<String, double> dailyScores;
  final Map<String, List<int>> sphereScores;
  final int ratedDays;
  final int ratedMarks;

  double? get percent {
    if (dailyScores.isEmpty) return null;
    return dailyScores.values.reduce((a, b) => a + b) / dailyScores.length;
  }

  double? averageFor(String id) {
    final values = sphereScores[id];
    if (values == null || values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }
}
