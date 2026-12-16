import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import '../services/notification_service.dart';
import '../services/recurrence_service.dart';
import '../services/task_timer_service.dart';
import 'task_timer_screen.dart';
import 'archive_screen.dart';
import 'settings_screen.dart';
import 'calendar_screen.dart';
import 'completed_screen.dart';
import 'my_week_screen.dart';
import 'productivity_diary_screen.dart';
import 'productivity_analytics_screen.dart';
import 'suggested_calendar_screen.dart';
import 'task_editor_screen.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

enum _SmartPlanningAction { week, calendar }

class _TodayScreenState extends State<TodayScreen>
    with WidgetsBindingObserver {
  List<Task> _tasks = [];
  bool _isLoading = true;
  String? _completingTaskId;

  Task? _undoTask;
  double _undoOpacity = 0;

  Timer? _undoFadeTimer;
  Timer? _undoRemoveTimer;
  Timer? _midnightTimer;

  DateTime _loadedDay = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTasks();
    _scheduleMidnightRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkForNewDay();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _undoFadeTimer?.cancel();
    _undoRemoveTimer?.cancel();
    _midnightTimer?.cancel();
    super.dispose();
  }

  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();

    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    final delay = nextMidnight.difference(now);

    _midnightTimer = Timer(
      delay + const Duration(seconds: 1),
      () async {
        await _loadTasks();
        if (!mounted) return;
        _scheduleMidnightRefresh();
      },
    );
  }

  Future<void> _checkForNewDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (today != _loadedDay) {
      await _loadTasks();
    }

    _scheduleMidnightRefresh();
  }

  Future<void> _loadTasks() async {
    final today = DateTime.now();

    await RecurrenceService.instance.ensureGeneratedThrough(today);
    await AppDatabase.instance.deleteCompletedGrayTasksBeforeDay(today);

    final tasks =
        await AppDatabase.instance.getTodayActiveTasksIncludingOverdueRecurring(
      today,
    );

    _loadedDay = DateTime(today.year, today.month, today.day);

    if (!mounted) return;
    setState(() {
      _tasks = tasks;
      _isLoading = false;
    });
  }

  Future<void> _openCalendar() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CalendarScreen()),
    );
    await _loadTasks();
  }

  Future<void> _openSettings() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()));
    await _loadTasks();
  }

  Future<void> _openArchive() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ArchiveScreen()),
    );
    await _loadTasks();
  }

  Future<void> _openCompleted() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CompletedScreen()),
    );
    await _loadTasks();
  }

  Future<void> _openSmartPlanning(_SmartPlanningAction action) async {
    final Widget screen = switch (action) {
      _SmartPlanningAction.week => const MyWeekScreen(),
      _SmartPlanningAction.calendar => const SuggestedCalendarScreen(),
    };

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    await _loadTasks();
  }

  Future<void> _openProductivityDiary() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProductivityDiaryScreen()),
    );
  }

  Future<void> _openProductivityAnalytics() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProductivityAnalyticsScreen()),
    );
  }

  Future<void> _openNewTask() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorScreen(initialDate: DateTime.now()),
      ),
    );

    if (changed == true) await _loadTasks();
  }

  Future<void> _openTask(Task task) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => TaskEditorScreen(task: task)),
    );

    if (changed == true) await _loadTasks();
  }

  Future<void> _openTimer(Task task) async {
    final changed = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => TaskTimerScreen(task: task)));
    if (changed == true) await _loadTasks();
  }

  Future<void> _completeTask(Task task) async {
    final now = DateTime.now();
    final completedTask = task.copyWith(
      isCompleted: true,
      completedAt: now,
      isArchivedIncomplete: false,
      updatedAt: now,
    );

    setState(() => _completingTaskId = task.id);

    await NotificationService.instance.cancelTask(task);
    await AppDatabase.instance.updateTask(completedTask);
    await TaskTimerService.instance.syncCompletedTask(completedTask);

    await Future.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;

    _showUndo(completedTask);
    await _loadTasks();

    if (!mounted) return;
    setState(() => _completingTaskId = null);
  }

  Future<void> _archiveOverdue(Task task) async {
    final archived = task.copyWith(
      isArchivedIncomplete: true,
      updatedAt: DateTime.now(),
    );

    await NotificationService.instance.cancelTask(task);
    await TaskTimerService.instance.pause(task.id);
    await AppDatabase.instance.updateTask(archived);
    await _loadTasks();
  }

  void _showUndo(Task task) {
    _undoFadeTimer?.cancel();
    _undoRemoveTimer?.cancel();

    setState(() {
      _undoTask = task;
      _undoOpacity = 1;
    });

    _undoFadeTimer = Timer(
      const Duration(milliseconds: 2300),
      () {
        if (!mounted) return;
        setState(() => _undoOpacity = 0);
      },
    );

    _undoRemoveTimer = Timer(
      const Duration(seconds: 3),
      () {
        if (!mounted) return;
        setState(() => _undoTask = null);
      },
    );
  }

  Future<void> _undoComplete() async {
    final task = _undoTask;
    if (task == null) return;

    _undoFadeTimer?.cancel();
    _undoRemoveTimer?.cancel();

    final restoredTask = task.copyWith(
      isCompleted: false,
      clearCompletedAt: true,
      updatedAt: DateTime.now(),
    );

    await AppDatabase.instance.updateTask(restoredTask);
    await TaskTimerService.instance.removeCompletion(task.id);
    await NotificationService.instance.scheduleTask(restoredTask);

    if (!mounted) return;
    setState(() {
      _undoTask = null;
      _undoOpacity = 0;
    });

    await _loadTasks();
  }

  bool _isOverdue(Task task) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final taskDay = DateTime(
      task.scheduledAt.year,
      task.scheduledAt.month,
      task.scheduledAt.day,
    );
    return taskDay.isBefore(today);
  }

  String _formatTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _formatToday(DateTime date) {
    const months = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];
    return '${date.day} ${months[date.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 56,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: IconButton(
                          onPressed: _openCalendar,
                          tooltip: 'Календарь',
                          icon: const Icon(Icons.calendar_month_outlined),
                      ),
                    ),
                    Expanded(
                      child: PopupMenuButton<_SmartPlanningAction>(
                          tooltip: 'Умное планирование',
                          icon: const Icon(Icons.auto_awesome_outlined),
                          onSelected: _openSmartPlanning,
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: _SmartPlanningAction.week,
                              child: Text('Моя неделя'),
                            ),
                            PopupMenuItem(
                              value: _SmartPlanningAction.calendar,
                              child: Text('Предположительный календарь'),
                            ),
                          ],
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                          onPressed: _openProductivityDiary,
                          tooltip: 'Дневник продуктивности',
                          icon: const Icon(Icons.menu_book_outlined),
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                          onPressed: _openProductivityAnalytics,
                          tooltip: 'Продуктивность',
                          icon: const Icon(Icons.donut_large_outlined),
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                          onPressed: _openArchive,
                          tooltip: 'Архив',
                          icon: const Icon(Icons.inventory_2_outlined),
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                          onPressed: _openSettings,
                          tooltip: 'Настройки',
                          icon: const Icon(Icons.settings_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _formatToday(today),
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _tasks.isEmpty
                        ? _EmptyToday(onCompletedPressed: _openCompleted)
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 120),
                            itemCount: _tasks.length + 1,
                            separatorBuilder: (context, index) {
                              if (index >= _tasks.length - 1) {
                                return const SizedBox(height: 8);
                              }
                              return Divider(
                                height: 1,
                                color: colors.outlineVariant
                                    .withValues(alpha: 0.45),
                              );
                            },
                            itemBuilder: (context, index) {
                              if (index == _tasks.length) {
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    top: 28,
                                    bottom: 12,
                                  ),
                                  child: Center(
                                    child: TextButton(
                                      onPressed: _openCompleted,
                                      child: const Text(
                                        'Перейти к завершённым',
                                      ),
                                    ),
                                  ),
                                );
                              }

                              final task = _tasks[index];
                              return _TaskRow(
                                task: task,
                                time: _formatTime(task.scheduledAt),
                                isOverdue: _isOverdue(task),
                                isCompleting: _completingTaskId == task.id,
                                onOpen: () => _openTask(task),
                                onTimer: () => _openTimer(task),
                                onComplete: () => _completeTask(task),
                                onArchiveOverdue: () => _archiveOverdue(task),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: SizedBox(
        width: 170,
        height: 125,
        child: Stack(
          alignment: Alignment.bottomRight,
          children: [
            if (_undoTask != null)
              Positioned(
                right: 0,
                bottom: 72,
                child: IgnorePointer(
                  ignoring: _undoOpacity == 0,
                  child: AnimatedOpacity(
                    opacity: _undoOpacity,
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOut,
                    child: FilledButton(
                      onPressed: _undoComplete,
                      child: const Text('Отменить'),
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 0,
              bottom: 0,
              child: FloatingActionButton(
                onPressed: _openNewTask,
                child: const Icon(Icons.add),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.time,
    required this.isOverdue,
    required this.isCompleting,
    required this.onOpen,
    required this.onTimer,
    required this.onComplete,
    required this.onArchiveOverdue,
  });

  final Task task;
  final String time;
  final bool isOverdue;
  final bool isCompleting;
  final VoidCallback onOpen;
  final VoidCallback onTimer;
  final VoidCallback onComplete;
  final VoidCallback onArchiveOverdue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 17),
        child: Row(
          children: [
            SizedBox(
              width: 62,
              child: Text(
                time,
                style: TextStyle(
                  fontSize: 17,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                task.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            if (isOverdue) ...[
              const SizedBox(width: 8),
              InkWell(
                onTap: onArchiveOverdue,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Просрочено',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
            IconButton(
              onPressed: onTimer,
              tooltip: 'Таймер',
              icon: const Icon(Icons.timer_outlined, size: 20),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(width: 3),
            GestureDetector(
              onTap: onComplete,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 25,
                  height: 25,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isCompleting ? colors.primary : Colors.transparent,
                    border: Border.all(
                      width: 2,
                      color: isCompleting ? colors.primary : colors.outline,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyToday extends StatelessWidget {
  const _EmptyToday({required this.onCompletedPressed});

  final VoidCallback onCompletedPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Expanded(
          child: Center(
            child: Text('На сегодня задач нет', style: TextStyle(fontSize: 18)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 105),
          child: TextButton(
            onPressed: onCompletedPressed,
            child: const Text('Перейти к завершённым'),
          ),
        ),
      ],
    );
  }
}
