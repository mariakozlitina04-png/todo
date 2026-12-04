import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import '../services/recurrence_service.dart';
import 'task_editor_screen.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _month;
  late DateTime _selectedDate;

  final Map<DateTime, List<Task>> _tasksByDay = {};

  List<Task> _selectedTasks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();

    final now = DateTime.now();

    _month = DateTime(now.year, now.month);
    _selectedDate = DateTime(
      now.year,
      now.month,
      now.day,
    );

    _loadCalendar();
  }

  DateTime _dayKey(DateTime date) {
    return DateTime(
      date.year,
      date.month,
      date.day,
    );
  }

  Future<void> _loadCalendar() async {
    setState(() {
      _isLoading = true;
    });

    final endOfMonth = DateTime(
      _month.year,
      _month.month + 1,
      0,
      23,
      59,
    );

    await RecurrenceService.instance.ensureGeneratedThrough(
      endOfMonth,
    );

    _tasksByDay.clear();

    final daysInMonth = DateUtils.getDaysInMonth(
      _month.year,
      _month.month,
    );

    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(
        _month.year,
        _month.month,
        day,
      );

      final tasks = await AppDatabase.instance.getTasksForDay(
        date,
      );

      if (tasks.isNotEmpty) {
        _tasksByDay[_dayKey(date)] = tasks;
      }
    }

    _selectedTasks =
    await AppDatabase.instance.getTasksForDay(
      _selectedDate,
    );

    if (!mounted) return;

    setState(() {
      _isLoading = false;
    });
  }

  Future<void> _selectDate(DateTime date) async {
    final tasks = await AppDatabase.instance.getTasksForDay(
      date,
    );

    if (!mounted) return;

    setState(() {
      _selectedDate = date;
      _selectedTasks = tasks;
    });
  }

  Future<void> _addTask() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorScreen(
          initialDate: _selectedDate,
        ),
      ),
    );

    if (changed == true) {
      await _loadCalendar();
    }
  }

  Future<void> _openTask(Task task) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorScreen(
          task: task,
        ),
      ),
    );

    if (changed == true) {
      await _loadCalendar();
    }
  }

  Future<void> _previousMonth() async {
    final newMonth = DateTime(
      _month.year,
      _month.month - 1,
    );

    final day = math.min(
      _selectedDate.day,
      DateUtils.getDaysInMonth(
        newMonth.year,
        newMonth.month,
      ),
    );

    setState(() {
      _month = newMonth;
      _selectedDate = DateTime(
        newMonth.year,
        newMonth.month,
        day,
      );
    });

    await _loadCalendar();
  }

  Future<void> _nextMonth() async {
    final newMonth = DateTime(
      _month.year,
      _month.month + 1,
    );

    final day = math.min(
      _selectedDate.day,
      DateUtils.getDaysInMonth(
        newMonth.year,
        newMonth.month,
      ),
    );

    setState(() {
      _month = newMonth;
      _selectedDate = DateTime(
        newMonth.year,
        newMonth.month,
        day,
      );
    });

    await _loadCalendar();
  }

  String _monthName(DateTime date) {
    const months = [
      'Январь',
      'Февраль',
      'Март',
      'Апрель',
      'Май',
      'Июнь',
      'Июль',
      'Август',
      'Сентябрь',
      'Октябрь',
      'Ноябрь',
      'Декабрь',
    ];

    return '${months[date.month - 1]} ${date.year}';
  }

  String _selectedMonthName(DateTime date) {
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

    return months[date.month - 1];
  }

  String _formatTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');

    return '$hour:$minute';
  }

  List<TaskCharacter> _charactersForDay(DateTime date) {
    final tasks = _tasksByDay[_dayKey(date)] ?? [];

    final characters = <TaskCharacter>{};

    for (final task in tasks) {
      // Серый характер не создаёт цветную полосу.
      if (task.character != TaskCharacter.gray) {
        characters.add(task.character);
      }
    }

    const order = [
      TaskCharacter.red,
      TaskCharacter.orange,
      TaskCharacter.yellow,
      TaskCharacter.green,
    ];

    return order.where(characters.contains).toList();
  }

  Color _characterColor(TaskCharacter character) {
    switch (character) {
      case TaskCharacter.red:
        return const Color(0xFFD95555);
      case TaskCharacter.orange:
        return const Color(0xFFE8943A);
      case TaskCharacter.yellow:
        return const Color(0xFFD8B436);
      case TaskCharacter.green:
        return const Color(0xFF61A36B);
      case TaskCharacter.gray:
        return const Color(0xFF909090);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final firstDay = DateTime(
      _month.year,
      _month.month,
      1,
    );

    final daysInMonth = DateUtils.getDaysInMonth(
      _month.year,
      _month.month,
    );

    final offset = firstDay.weekday - 1;
    final totalCells = offset + daysInMonth;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Календарь'),
      ),

      body: _isLoading
          ? const Center(
        child: CircularProgressIndicator(),
      )
          : SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          16,
          4,
          16,
          110,
        ),
        child: Column(
          crossAxisAlignment:
          CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: _previousMonth,
                  icon: const Icon(
                    Icons.chevron_left,
                  ),
                ),

                Expanded(
                  child: Center(
                    child: Text(
                      _monthName(_month),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),

                IconButton(
                  onPressed: _nextMonth,
                  icon: const Icon(
                    Icons.chevron_right,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            const Row(
              children: [
                _WeekDay('Пн'),
                _WeekDay('Вт'),
                _WeekDay('Ср'),
                _WeekDay('Чт'),
                _WeekDay('Пт'),
                _WeekDay('Сб'),
                _WeekDay('Вс'),
              ],
            ),

            const SizedBox(height: 8),

            GridView.builder(
              shrinkWrap: true,
              physics:
              const NeverScrollableScrollPhysics(),
              itemCount: totalCells,
              gridDelegate:
              const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 7,
                crossAxisSpacing: 7,
                childAspectRatio: 0.88,
              ),
              itemBuilder: (context, index) {
                if (index < offset) {
                  return const SizedBox.shrink();
                }

                final day = index - offset + 1;

                final date = DateTime(
                  _month.year,
                  _month.month,
                  day,
                );

                return _CalendarDay(
                  day: day,
                  characters:
                  _charactersForDay(date),
                  colorForCharacter:
                  _characterColor,
                  onTap: () => _selectDate(date),
                );
              },
            ),

            const SizedBox(height: 28),

            RichText(
              text: TextSpan(
                style: TextStyle(
                  fontFamily: 'Play',
                  fontSize: 18,
                  color: colors.onSurface,
                ),
                children: [
                  const TextSpan(
                    text: 'Вы выбрали: ',
                  ),
                  TextSpan(
                    text:
                    '${_selectedDate.day}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextSpan(
                    text:
                    ' ${_selectedMonthName(_selectedDate)}',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            if (_selectedTasks.isEmpty)
              Padding(
                padding:
                const EdgeInsets.symmetric(
                  vertical: 28,
                ),
                child: Text(
                  'На эту дату задач нет',
                  style: TextStyle(
                    fontSize: 17,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              ..._selectedTasks.map(
                    (task) => InkWell(
                  onTap: () => _openTask(task),
                  borderRadius:
                  BorderRadius.circular(8),
                  child: Padding(
                    padding:
                    const EdgeInsets.symmetric(
                      vertical: 15,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 62,
                          child: Text(
                            _formatTime(
                              task.scheduledAt,
                            ),
                            style: TextStyle(
                              fontSize: 17,
                              color: colors
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),

                        const SizedBox(width: 12),

                        Expanded(
                          child: Text(
                            task.title,
                            style: const TextStyle(
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),

      floatingActionButton: FloatingActionButton(
        onPressed: _addTask,
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _WeekDay extends StatelessWidget {
  const _WeekDay(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context)
                .colorScheme
                .onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({
    required this.day,
    required this.characters,
    required this.colorForCharacter,
    required this.onTap,
  });

  final int day;
  final List<TaskCharacter> characters;
  final Color Function(TaskCharacter)
  colorForCharacter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius:
                BorderRadius.circular(7),
              ),
              child: Text(
                day.toString(),
                style: const TextStyle(
                  fontSize: 17,
                ),
              ),
            ),
          ),

          const SizedBox(height: 4),

          SizedBox(
            height: 5,
            child: characters.isEmpty
                ? const SizedBox.shrink()
                : ClipRRect(
              borderRadius:
              BorderRadius.circular(3),
              child: Row(
                children:
                characters.map((character) {
                  return Expanded(
                    child: Container(
                      color: colorForCharacter(
                        character,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}