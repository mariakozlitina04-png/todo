import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../models/task.dart';
import 'app_settings.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      tz.initializeTimeZones();
      final zoneInfo = await FlutterTimezone.getLocalTimezone();
      try {
        tz.setLocalLocation(tz.getLocation(zoneInfo.identifier));
      } catch (_) {
        // Если системная зона не найдена в базе timezone,
        // приложение всё равно продолжит работать без падения.
      }

      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );

      await _plugin.initialize(settings);
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  Future<bool> requestPermissions() async {
    await initialize();

    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final androidResult = await android?.requestNotificationsPermission();
      if (androidResult != null) return androidResult;

      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final iosResult = await ios?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      if (iosResult != null) return iosResult;

      final macos = _plugin.resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin>();
      final macosResult = await macos?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      if (macosResult != null) return macosResult;
    } catch (_) {
      return false;
    }

    return true;
  }

  Future<void> scheduleTask(Task task) async {
    await initialize();

    if (!_initialized ||
        task.layer != TaskLayer.planner ||
        task.isCompleted ||
        task.isArchivedIncomplete ||
        task.notificationMinutesBefore == null) {
      await cancelTask(task);
      return;
    }

    final scheduled = task.scheduledAt.subtract(
      Duration(minutes: task.notificationMinutesBefore!),
    );

    if (!scheduled.isAfter(DateTime.now())) {
      await cancelTask(task);
      return;
    }

    try {
      await _plugin.zonedSchedule(
        _notificationId(task.id),
        task.title,
        _notificationBody(task),
        tz.TZDateTime.from(scheduled, tz.local),
        NotificationDetails(
          android: const AndroidNotificationDetails(
            'tasks',
            'Задачи',
            channelDescription: 'Напоминания о запланированных задачах',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            sound: AppSettings.instance.notificationSound(NotificationKind.task),
          ),
          macOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: task.id,
      );
    } catch (_) {
      // Уведомление не должно мешать сохранению самой задачи.
    }
  }

  /// Fixed notification ID: at most one running task timer is allowed.
  static const int _timerNotificationId = 2147483000;

  Future<void> scheduleTimerAlert(String taskTitle, DateTime when) async {
    await initialize();
    if (!_initialized || !when.isAfter(DateTime.now())) return;
    await requestPermissions();
    final details = NotificationDetails(
      android: const AndroidNotificationDetails(
        'task_timers', 'Таймеры задач',
        channelDescription: 'Звуковой сигнал окончания запланированного времени',
        importance: Importance.max, priority: Priority.max,
        playSound: true, enableVibration: true,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true,
        sound: AppSettings.instance.notificationSound(NotificationKind.timer)),
      macOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
    );
    try {
      await _plugin.zonedSchedule(
        _timerNotificationId, 'Время задачи истекло',
        '$taskTitle. Продолжить?', tz.TZDateTime.from(when, tz.local),
        details, androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'task_timer',
      );
    } catch (_) {
      // Some Android versions forbid exact alarms; use an inexact fallback.
      try {
        await _plugin.zonedSchedule(
          _timerNotificationId, 'Время задачи истекло',
          '$taskTitle. Продолжить?', tz.TZDateTime.from(when, tz.local),
          details, androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'task_timer',
        );
      } catch (_) {}
    }
  }

  /// Explicitly requested test, delivered by iOS even on the locked screen.
  Future<void> testSound(NotificationKind kind) async {
    await initialize();
    if (!_initialized || !await requestPermissions()) {
      throw StateError('Разреши уведомления и звуки для приложения в настройках iPhone.');
    }
    await _plugin.zonedSchedule(
      2147483001, "Let's DO", 'Проверка выбранного звука',
      tz.TZDateTime.now(tz.local).add(const Duration(seconds: 5)),
      NotificationDetails(iOS: DarwinNotificationDetails(
        presentAlert: true, presentSound: true,
        sound: AppSettings.instance.notificationSound(kind))),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'sound_test',
    );
  }

  Future<void> cancelTimerAlert() async {
    await initialize();
    if (!_initialized) return;
    try { await _plugin.cancel(_timerNotificationId); } catch (_) {}
  }

  Future<void> cancelTask(Task task) {
    return cancelTaskById(task.id);
  }

  Future<void> cancelTaskById(String taskId) async {
    await initialize();
    if (!_initialized) return;

    try {
      await _plugin.cancel(_notificationId(taskId));
    } catch (_) {}
  }

  Future<void> rescheduleAll(Iterable<Task> tasks) async {
    await initialize();
    if (!_initialized) return;

    try {
      await _plugin.cancelAll();
    } catch (_) {}

    for (final task in tasks) {
      await scheduleTask(task);
    }
  }

  Future<void> syncSeries(Iterable<Task> tasks) async {
    for (final task in tasks) {
      await cancelTask(task);
      await scheduleTask(task);
    }
  }

  int _notificationId(String value) {
    var hash = 0x811C9DC5;
    for (final codeUnit in value.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  String _notificationBody(Task task) {
    final minutes = task.notificationMinutesBefore ?? 0;
    if (minutes == 0) return 'Время выполнить задачу';
    if (minutes < 60) return 'Через $minutes мин.';
    if (minutes == 60) return 'Через 1 час';
    if (minutes == 120) return 'Через 2 часа';
    if (minutes == 1440) return 'Задача запланирована на завтра';
    return 'Скоро по плану';
  }
}
