import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import '../services/recurrence_service.dart';
import '../services/suggestion_service.dart';
import 'task_editor_screen.dart';

class MyWeekScreen extends StatefulWidget {
  const MyWeekScreen({super.key});

  @override
  State<MyWeekScreen> createState() => _MyWeekScreenState();
}

class _MyWeekScreenState extends State<MyWeekScreen> {
  late DateTime _weekStart;
  List<Task> _tasks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _weekStart = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    _loadWeek();
  }

  DateTime get _weekEnd => _weekStart.add(const Duration(days: 7));

  Future<void> _loadWeek() async {
    setState(() => _isLoading = true);

    await RecurrenceService.instance.ensureGeneratedThrough(
      _weekEnd.subtract(const Duration(seconds: 1)),
    );

    final tasks = await AppDatabase.instance.getTasksForRange(
      _weekStart,
      _weekEnd,
      layer: TaskLayer.suggested,
    );

    if (!mounted) return;
    setState(() {
      _tasks = tasks.where((task) => !task.isCompleted).toList();
      _isLoading = false;
    });
  }

  Future<void> _changeWeek(int offset) async {
    setState(() {
      _weekStart = _weekStart.add(Duration(days: offset * 7));
    });
    await _loadWeek();
  }

  Future<void> _addTask(DateTime date) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorScreen(
          initialDate: date,
          initialLayer: TaskLayer.suggested,
        ),
      ),
    );
    if (changed == true) await _loadWeek();
  }

  Future<void> _openTask(Task task) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => TaskEditorScreen(task: task)),
    );
    if (changed == true) await _loadWeek();
  }

  Future<void> _completeTask(Task task) async {
    await SuggestionService.instance.complete(task);
    await _loadWeek();
  }

  List<Task> _tasksForDay(DateTime day) {
    return _tasks.where((task) {
      final date = task.scheduledAt;
      return date.year == day.year &&
          date.month == day.month &&
          date.day == day.day;
    }).toList();
  }

  String _dayTitle(DateTime date) {
    const weekdays = [
      'Понедельник',
      'Вторник',
      'Среда',
      'Четверг',
      'Пятница',
      'Суббота',
      'Воскресенье',
    ];
    return '${weekdays[date.weekday - 1]}, ${date.day}';
  }

  String _rangeTitle() {
    final last = _weekEnd.subtract(const Duration(days: 1));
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

    if (_weekStart.month == last.month && _weekStart.year == last.year) {
      return '${_weekStart.day}–${last.day} ${months[last.month - 1]}';
    }

    if (_weekStart.year == last.year) {
      return '${_weekStart.day} ${months[_weekStart.month - 1]} – '
          '${last.day} ${months[last.month - 1]}';
    }

    return '${_weekStart.day} ${months[_weekStart.month - 1]} ${_weekStart.year} – '
        '${last.day} ${months[last.month - 1]} ${last.year}';
  }

  String _formatTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Моя неделя')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 30),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => _changeWeek(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          _rangeTitle(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _changeWeek(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                for (var index = 0; index < 7; index++)
                  _DayBlock(
                    date: _weekStart.add(Duration(days: index)),
                    tasks: _tasksForDay(
                      _weekStart.add(Duration(days: index)),
                    ),
                    title: _dayTitle(
                      _weekStart.add(Duration(days: index)),
                    ),
                    formatTime: _formatTime,
                    onAdd: _addTask,
                    onOpen: _openTask,
                    onComplete: _completeTask,
                  ),
              ],
            ),
    );
  }
}

class _DayBlock extends StatelessWidget {
  const _DayBlock({
    required this.date,
    required this.tasks,
    required this.title,
    required this.formatTime,
    required this.onAdd,
    required this.onOpen,
    required this.onComplete,
  });

  final DateTime date;
  final List<Task> tasks;
  final String title;
  final String Function(DateTime) formatTime;
  final Future<void> Function(DateTime) onAdd;
  final Future<void> Function(Task) onOpen;
  final Future<void> Function(Task) onComplete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 86),
            decoration: BoxDecoration(
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(12),
            ),
            child: tasks.isEmpty
                ? InkWell(
                    onTap: () => onAdd(date),
                    borderRadius: BorderRadius.circular(12),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          '+ добавить',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < tasks.length; i++) ...[
                        _WeekTaskRow(
                          task: tasks[i],
                          time: formatTime(tasks[i].scheduledAt),
                          onOpen: () => onOpen(tasks[i]),
                          onComplete: () => onComplete(tasks[i]),
                        ),
                        if (i < tasks.length - 1)
                          Divider(
                            height: 1,
                            indent: 18,
                            endIndent: 18,
                            color: colors.outlineVariant.withValues(alpha: 0.55),
                          ),
                      ],
                      Divider(
                        height: 1,
                        indent: 18,
                        endIndent: 18,
                        color: colors.outlineVariant.withValues(alpha: 0.55),
                      ),
                      InkWell(
                        onTap: () => onAdd(date),
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '+ добавить',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _WeekTaskRow extends StatelessWidget {
  const _WeekTaskRow({
    required this.task,
    required this.time,
    required this.onOpen,
    required this.onComplete,
  });

  final Task task;
  final String time;
  final VoidCallback onOpen;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        child: Row(
          children: [
            SizedBox(
              width: 58,
              child: Text(
                time,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(task.title, style: const TextStyle(fontSize: 16)),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onComplete,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Container(
                  width: 23,
                  height: 23,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(width: 2, color: colors.outline),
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
