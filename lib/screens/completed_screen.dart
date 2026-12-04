import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import '../services/notification_service.dart';
import '../services/task_timer_service.dart';
import 'task_editor_screen.dart';

class CompletedScreen extends StatefulWidget {
  const CompletedScreen({super.key});

  @override
  State<CompletedScreen> createState() => _CompletedScreenState();
}

class _CompletedScreenState extends State<CompletedScreen> {
  List<Task> _tasks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  Future<void> _loadTasks() async {
    final tasks = await AppDatabase.instance.getCompletedTasksForDay(
      DateTime.now(),
    );

    if (!mounted) return;
    setState(() {
      _tasks = tasks;
      _isLoading = false;
    });
  }

  Future<void> _restoreTask(Task task) async {
    final restored = task.copyWith(
      isCompleted: false,
      clearCompletedAt: true,
      isArchivedIncomplete: false,
      updatedAt: DateTime.now(),
    );

    await AppDatabase.instance.updateTask(restored);
    await TaskTimerService.instance.removeCompletion(task.id);
    await NotificationService.instance.scheduleTask(restored);
    await _loadTasks();
  }

  Future<void> _openTask(Task task) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => TaskEditorScreen(task: task)),
    );
    if (changed == true) await _loadTasks();
  }

  String _formatTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Завершённые')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _tasks.isEmpty
              ? const Center(
                  child: Text(
                    'Завершённых задач нет',
                    style: TextStyle(fontSize: 18),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
                  itemCount: _tasks.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: colors.outlineVariant.withValues(alpha: 0.45),
                  ),
                  itemBuilder: (context, index) {
                    final task = _tasks[index];
                    return InkWell(
                      onTap: () => _openTask(task),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 17),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 62,
                              child: Text(
                                _formatTime(task.scheduledAt),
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
                                style: TextStyle(
                                  fontSize: 18,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            GestureDetector(
                              onTap: () => _restoreTask(task),
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Container(
                                  width: 25,
                                  height: 25,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.primary,
                                    border: Border.all(
                                      width: 2,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
