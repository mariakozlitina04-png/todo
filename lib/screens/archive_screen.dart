import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import '../services/notification_service.dart';
import '../services/task_timer_service.dart';
import 'task_editor_screen.dart';

class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key});

  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  List<Task> _incomplete = [];
  List<Task> _completed = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadArchive();
  }

  Future<void> _loadArchive() async {
    final today = DateTime.now();

    await AppDatabase.instance.deleteCompletedGrayTasksBeforeDay(today);

    final incomplete =
        await AppDatabase.instance.getArchivedIncompleteTasks(today);
    final completed = await AppDatabase.instance.getArchivedCompletedTasks(today);

    if (!mounted) return;
    setState(() {
      _incomplete = incomplete;
      _completed = completed;
      _isLoading = false;
    });
  }

  Future<void> _openTask(Task task) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => TaskEditorScreen(task: task)),
    );

    if (changed == true) await _loadArchive();
  }

  Future<void> _completeLate(Task task) async {
    final completed = task.copyWith(
      isCompleted: true,
      completedAt: DateTime.now(),
      isArchivedIncomplete: false,
      updatedAt: DateTime.now(),
    );

    await NotificationService.instance.cancelTask(task);
    await AppDatabase.instance.updateTask(completed);
    await TaskTimerService.instance.syncCompletedTask(completed);
    await _loadArchive();
  }

  String _formatTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _formatDate(DateTime date) {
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
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Widget _buildTaskList(
    List<Task> tasks, {
    required String emptyText,
    required bool allowComplete,
    bool useCompletionDate = false,
  }) {
    if (tasks.isEmpty) {
      return Center(
        child: Text(emptyText, style: const TextStyle(fontSize: 18)),
      );
    }

    final widgets = <Widget>[];
    DateTime? previousDate;

    for (final task in tasks) {
      final sourceDate = useCompletionDate
          ? (task.completedAt ?? task.scheduledAt)
          : task.scheduledAt;
      final taskDate = DateTime(
        sourceDate.year,
        sourceDate.month,
        sourceDate.day,
      );

      final isNewDate = previousDate == null ||
          previousDate.year != taskDate.year ||
          previousDate.month != taskDate.month ||
          previousDate.day != taskDate.day;

      if (isNewDate) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 8),
            child: Text(
              _formatDate(taskDate),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        );
        previousDate = taskDate;
      }

      widgets.add(
        _ArchiveTaskRow(
          task: task,
          time: _formatTime(task.scheduledAt),
          allowComplete: allowComplete,
          onOpen: () => _openTask(task),
          onComplete: () => _completeLate(task),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
      children: widgets,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Архив'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Невыполненные'),
              Tab(text: 'Выполненные'),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _buildTaskList(
                    _incomplete,
                    emptyText: 'Невыполненных задач нет',
                    allowComplete: true,
                  ),
                  _buildTaskList(
                    _completed,
                    emptyText: 'Выполненных задач нет',
                    allowComplete: false,
                    useCompletionDate: true,
                  ),
                ],
              ),
      ),
    );
  }
}

class _ArchiveTaskRow extends StatelessWidget {
  const _ArchiveTaskRow({
    required this.task,
    required this.time,
    required this.allowComplete,
    required this.onOpen,
    required this.onComplete,
  });

  final Task task;
  final String time;
  final bool allowComplete;
  final VoidCallback onOpen;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          children: [
            SizedBox(
              width: 62,
              child: Text(
                time,
                style: TextStyle(
                  fontSize: 16,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(task.title, style: const TextStyle(fontSize: 17)),
            ),
            if (allowComplete) ...[
              const SizedBox(width: 12),
              GestureDetector(
                onTap: onComplete,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Container(
                    width: 25,
                    height: 25,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(width: 2, color: colors.outline),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
