import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'screens/today_screen.dart';
import 'services/notification_service.dart';
import 'services/app_settings.dart';
import 'services/task_timer_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A failure in the optional iOS settings channel must not block opening tasks.
  try { await AppSettings.instance.load(); } catch (_) {}
  await NotificationService.instance.initialize();

  final notifiableTasks =
      await AppDatabase.instance.getNotifiablePlannerTasks();
  await NotificationService.instance.rescheduleAll(notifiableTasks);
  await TaskTimerService.instance.restoreRunningNotification();

  runApp(const TodoMariaApp());
}

class TodoMariaApp extends StatelessWidget {
  const TodoMariaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: "Let's DO",
      themeMode: ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Play',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6F56A6),
          brightness: Brightness.light,
        ),
      ),
      home: const TodayScreen(),
    );
  }
}
