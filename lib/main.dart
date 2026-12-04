import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'screens/today_screen.dart';
import 'services/notification_service.dart';
import 'services/task_timer_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
      title: 'To-doo Марии',
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Play',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6F56A6),
        ),
      ),
      home: const TodayScreen(),
    );
  }
}
