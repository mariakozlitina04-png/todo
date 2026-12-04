import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../data/app_database.dart';
import '../models/task.dart';
import '../models/productivity.dart';
import '../services/task_timer_service.dart';
import 'task_timer_screen.dart';
import '../services/notification_service.dart';
import '../services/recurrence_service.dart';

class TaskEditorScreen extends StatefulWidget {
  const TaskEditorScreen({
    super.key,
    this.task,
    this.initialDate,
    this.initialLayer = TaskLayer.planner,
  });

  final Task? task;
  final DateTime? initialDate;
  final TaskLayer initialLayer;

  bool get isEditing => task != null;

  @override
  State<TaskEditorScreen> createState() => _TaskEditorScreenState();
}

class _TaskEditorScreenState extends State<TaskEditorScreen> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _customRepeatEveryController = TextEditingController(text: '1');
  final _monthDaysController = TextEditingController();

  late DateTime _selectedDate;
  TimeOfDay? _selectedTime;
  late TaskLayer _layer;

  TaskCharacter _character = TaskCharacter.gray;
  TaskRepeat _repeat = TaskRepeat.none;
  CustomRepeatUnit _customRepeatUnit = CustomRepeatUnit.days;

  int? _notificationMinutesBefore;
  int? _plannedDurationMinutes;
  String? _sphereId;
  final Set<int> _suggestedWeekdays = {};

  bool _isSaving = false;
  bool _seriesScheduleChanged = false;

  @override
  void initState() {
    super.initState();

    final task = widget.task;
    _layer = task?.layer ?? widget.initialLayer;

    if (task != null) {
      _titleController.text = task.title;
      _descriptionController.text = task.description ?? '';
      _selectedDate = DateTime(
        task.scheduledAt.year,
        task.scheduledAt.month,
        task.scheduledAt.day,
      );
      _selectedTime = TimeOfDay(
        hour: task.scheduledAt.hour,
        minute: task.scheduledAt.minute,
      );
      _character = task.character;
      _repeat = task.repeat;
      _notificationMinutesBefore = task.notificationMinutesBefore;
      _plannedDurationMinutes = task.plannedDurationMinutes;
      _sphereId = task.sphereId;
      _customRepeatEveryController.text =
          (task.customRepeatEvery ?? 1).toString();
      _customRepeatUnit = task.customRepeatUnit ?? CustomRepeatUnit.days;
      _suggestedWeekdays.addAll(task.suggestedWeekdays);
      _monthDaysController.text = task.suggestedMonthDays.join(', ');
    } else {
      final initial = widget.initialDate ?? DateTime.now();
      _selectedDate = DateTime(initial.year, initial.month, initial.day);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _customRepeatEveryController.dispose();
    _monthDaysController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final result = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (result == null) return;
    setState(() => _selectedDate = result);
  }

  Future<void> _changeSeriesSchedule() async {
    final task = widget.task;

    if (task == null || task.seriesId == null) {
      await _pickDate();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Изменить расписание серии?'),
        content: const Text(
          'Новая дата станет точкой отсчёта для следующих повторений. '
          'Прошлые экземпляры останутся на своих датах.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Продолжить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (result == null) return;

    setState(() {
      _selectedDate = result;
      _seriesScheduleChanged = true;
    });
  }

  Future<void> _pickTime() async {
    final result = await showTimePicker(
      context: context,
      initialTime: _selectedTime ?? TimeOfDay.now(),
    );

    if (result == null) return;
    setState(() => _selectedTime = result);
  }

  Future<void> _pickPlannedDuration() async {
    var value = Duration(minutes: (_plannedDurationMinutes ?? 60).clamp(1, 1439).toInt());
    final selected = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Предполагаемая продолжительность',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            SizedBox(height: 185, child: CupertinoTimerPicker(
              mode: CupertinoTimerPickerMode.hm,
              minuteInterval: 1,
              initialTimerDuration: value,
              onTimerDurationChanged: (v) => value = v,
            )),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(
                onPressed: () => Navigator.pop(context, 0),
                child: const Text('Без ограничения'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(
                onPressed: () => Navigator.pop(context, value.inMinutes),
                child: const Text('Сохранить'))),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _plannedDurationMinutes = selected == 0 ? null : selected);
  }

  Future<void> _openTimer() async {
    final task = widget.task;
    if (task == null) return;
    final changed = await Navigator.push<bool>(context,
      MaterialPageRoute(builder: (_) => TaskTimerScreen(task: task)));
    if (changed == true && mounted) Navigator.pop(context, true);
  }

  List<int>? _parseMonthDays() {
    final text = _monthDaysController.text.trim();
    if (text.isEmpty) return const [];

    final values = <int>{};
    for (final piece in text.split(RegExp(r'[,;\s]+'))) {
      if (piece.trim().isEmpty) continue;
      final value = int.tryParse(piece.trim());
      if (value == null || value < 1 || value > 31) return null;
      values.add(value);
    }

    final result = values.toList()..sort();
    return result;
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();

    if (title.isEmpty) {
      _showMessage('Введите название задачи');
      return;
    }

    if (_selectedTime == null) {
      _showMessage('Укажите время');
      return;
    }

    int? customRepeatEvery;
    if (_repeat == TaskRepeat.custom) {
      customRepeatEvery =
          int.tryParse(_customRepeatEveryController.text.trim());
      if (customRepeatEvery == null || customRepeatEvery < 1) {
        _showMessage('Укажите интервал повтора не меньше 1');
        return;
      }
    }

    final monthDays = _layer == TaskLayer.suggested
        ? _parseMonthDays()
        : const <int>[];
    if (monthDays == null) {
      _showMessage('Числа месяца должны быть от 1 до 31');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final now = DateTime.now();
      final scheduledAt = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _selectedTime!.hour,
        _selectedTime!.minute,
      );

      final oldTask = widget.task;
      final suggestedWeekdays = _layer == TaskLayer.suggested
          ? (_suggestedWeekdays.toList()..sort())
          : const <int>[];
      final suggestedMonthDays =
          _layer == TaskLayer.suggested ? monthDays : const <int>[];

      final needsSeries = _repeat != TaskRepeat.none ||
          suggestedWeekdays.isNotEmpty ||
          suggestedMonthDays.isNotEmpty;

      final id = oldTask?.id ?? const Uuid().v4();
      final createdAt = oldTask?.createdAt ?? now;
      final seriesId = oldTask?.seriesId ??
          (needsSeries ? const Uuid().v4() : null);

      final task = Task(
        id: id,
        title: title,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        scheduledAt: scheduledAt,
        character: _character,
        repeat: _repeat,
        isCompleted: oldTask?.isCompleted ?? false,
        completedAt: oldTask?.completedAt,
        createdAt: createdAt,
        updatedAt: now,
        seriesId: seriesId,
        layer: _layer,
        isArchivedIncomplete: oldTask?.isArchivedIncomplete ?? false,
        notificationMinutesBefore:
            _layer == TaskLayer.planner ? _notificationMinutesBefore : null,
        customRepeatEvery:
            _repeat == TaskRepeat.custom ? customRepeatEvery : null,
        customRepeatUnit:
            _repeat == TaskRepeat.custom ? _customRepeatUnit : null,
        suggestedWeekdays: suggestedWeekdays,
        suggestedMonthDays: suggestedMonthDays,
        plannedDurationMinutes: _plannedDurationMinutes,
        sphereId: _sphereId,
      );

      if (task.notificationMinutesBefore != null) {
        await NotificationService.instance.requestPermissions();
      }

      if (widget.isEditing) {
        final originalTask = widget.task!;

        if (originalTask.seriesId != null) {
          final oldSeries =
              await AppDatabase.instance.getSeriesTasks(originalTask.seriesId!);
          for (final item in oldSeries) {
            await NotificationService.instance.cancelTask(item);
          }

          final recurrenceChanged =
              originalTask.repeat != task.repeat ||
                  originalTask.customRepeatEvery != task.customRepeatEvery ||
                  originalTask.customRepeatUnit != task.customRepeatUnit ||
                  !_sameInts(
                    originalTask.suggestedWeekdays,
                    task.suggestedWeekdays,
                  ) ||
                  !_sameInts(
                    originalTask.suggestedMonthDays,
                    task.suggestedMonthDays,
                  );

          await RecurrenceService.instance.updateSeries(
            originalTask: originalTask,
            updatedTask: task,
            scheduleChanged: _seriesScheduleChanged,
            repeatChanged: recurrenceChanged,
          );

          final newSeries =
              await AppDatabase.instance.getSeriesTasks(originalTask.seriesId!);
          await NotificationService.instance.syncSeries(newSeries);
          for (final item in newSeries) {
            if (item.isCompleted) {
              await TaskTimerService.instance.syncCompletedTask(item);
            }
          }
        } else {
          await NotificationService.instance.cancelTask(originalTask);
          await AppDatabase.instance.updateTask(task);
          if (task.isCompleted) {
            await TaskTimerService.instance.syncCompletedTask(task);
          }

          if (needsSeries) {
            await RecurrenceService.instance.ensureGeneratedThrough(
              task.scheduledAt,
            );
          }

          await NotificationService.instance.scheduleTask(task);
        }
      } else {
        await AppDatabase.instance.insertTask(task);

        if (needsSeries) {
          await RecurrenceService.instance.ensureGeneratedThrough(
            task.scheduledAt,
          );
        }

        await NotificationService.instance.scheduleTask(task);
      }

      if (widget.isEditing && widget.task!.plannedDurationMinutes !=
          task.plannedDurationMinutes) {
        await TaskTimerService.instance.refreshRunningNotification();
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _delete() async {
    final task = widget.task;
    if (task == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить задачу?'),
        content: Text(
          task.seriesId == null
              ? 'Задача будет удалена навсегда.'
              : 'Будет удалена задача, вся её серия и вся история.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    if (task.seriesId != null) {
      final series = await AppDatabase.instance.getSeriesTasks(task.seriesId!);
      for (final item in series) {
        await NotificationService.instance.cancelTask(item);
        await TaskTimerService.instance.discardTask(item.id);
      }
      await AppDatabase.instance.deleteSeries(task.seriesId!);
    } else {
      await NotificationService.instance.cancelTask(task);
      await TaskTimerService.instance.discardTask(task.id);
      await AppDatabase.instance.deleteTask(task.id);
    }

    if (!mounted) return;
    Navigator.pop(context, true);
  }

  bool _sameInts(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    final left = [...a]..sort();
    final right = [...b]..sort();
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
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

  String _formatTime(TimeOfDay? time) {
    if (time == null) return 'Не выбрано';
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _characterName(TaskCharacter character) {
    switch (character) {
      case TaskCharacter.red:
        return 'Красный';
      case TaskCharacter.orange:
        return 'Оранжевый';
      case TaskCharacter.yellow:
        return 'Жёлтый';
      case TaskCharacter.green:
        return 'Зелёный';
      case TaskCharacter.gray:
        return 'Серый';
    }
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

  String _repeatName(TaskRepeat repeat) {
    switch (repeat) {
      case TaskRepeat.none:
        return 'Не повторять';
      case TaskRepeat.daily:
        return 'Ежедневно';
      case TaskRepeat.weekly:
        return 'Еженедельно';
      case TaskRepeat.monthly:
        return 'Ежемесячно';
      case TaskRepeat.yearly:
        return 'Ежегодно';
      case TaskRepeat.custom:
        return 'Задать свой';
    }
  }

  String _customRepeatUnitName(CustomRepeatUnit unit) {
    switch (unit) {
      case CustomRepeatUnit.days:
        return 'дней';
      case CustomRepeatUnit.weeks:
        return 'недель';
      case CustomRepeatUnit.months:
        return 'месяцев';
    }
  }

  String _notificationName(int value) {
    switch (value) {
      case -1:
        return 'Не уведомлять';
      case 0:
        return 'В момент задачи';
      case 5:
        return 'За 5 минут';
      case 15:
        return 'За 15 минут';
      case 30:
        return 'За 30 минут';
      case 60:
        return 'За 1 час';
      case 120:
        return 'За 2 часа';
      case 1440:
        return 'За 1 день';
      default:
        return 'За $value минут';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSuggested = _layer == TaskLayer.suggested;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isEditing
              ? 'Редактирование'
              : isSuggested
                  ? 'Предположительная задача'
                  : 'Новая задача',
        ),
        actions: [
          if (widget.isEditing && widget.task!.layer == TaskLayer.planner &&
              !widget.task!.isCompleted)
            IconButton(
              tooltip: 'Таймер задачи',
              icon: const Icon(Icons.timer_outlined),
              onPressed: _openTimer,
            ),
          IconButton(
            onPressed: _isSaving ? null : _save,
            icon: const Icon(Icons.check),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _titleController,
            autofocus: !widget.isEditing,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Название',
              hintText: 'Что нужно сделать?',
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _descriptionController,
            textCapitalization: TextCapitalization.sentences,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(
              labelText: 'Описание',
              hintText: 'Дополнительная информация',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 28),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Дата'),
            trailing: Text(_formatDate(_selectedDate)),
            onTap: widget.task?.seriesId == null ? _pickDate : null,
          ),
          if (widget.task?.seriesId != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _changeSeriesSchedule,
                child: const Text('Изменить расписание серии'),
              ),
            ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Время'),
            trailing: Text(_formatTime(_selectedTime)),
            onTap: _pickTime,
          ),
          const SizedBox(height: 28),
          const Text(
            'Характер',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: TaskCharacter.values.map((character) {
              final selected = character == _character;
              final color = _characterColor(character);
              return ChoiceChip(
                label: Text(_characterName(character)),
                selected: selected,
                selectedColor: color.withValues(alpha: 0.20),
                avatar: CircleAvatar(radius: 6, backgroundColor: color),
                onSelected: (_) => setState(() => _character = character),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Предполагаемое время'),
            subtitle: const Text('При истечении таймер подаст сигнал'),
            trailing: Text(_plannedDurationMinutes == null ? 'Не задано' :
              readableDuration(_plannedDurationMinutes!)),
            onTap: _pickPlannedDuration,
          ),
          const Divider(),
          DropdownButtonFormField<String>(
            initialValue: _sphereId ?? '',
            decoration: const InputDecoration(labelText: 'Сфера дневника'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Не учитывать автоматически')),
              ...LifeSphere.values.map((sphere) => DropdownMenuItem(
                value: sphere.id, child: Text(sphere.title))),
              const DropdownMenuItem(value: restCategoryId,
                child: Text('Свободный отдых')),
            ],
            onChanged: (value) => setState(() =>
              _sphereId = value == null || value.isEmpty ? null : value),
          ),
          const SizedBox(height: 28),
          DropdownButtonFormField<TaskRepeat>(
            initialValue: _repeat,
            decoration: const InputDecoration(labelText: 'Повтор'),
            items: TaskRepeat.values
                .map(
                  (repeat) => DropdownMenuItem(
                    value: repeat,
                    child: Text(_repeatName(repeat)),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _repeat = value);
            },
          ),
          if (_repeat == TaskRepeat.custom) ...[
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _customRepeatEveryController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Каждые',
                      hintText: '1',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<CustomRepeatUnit>(
                    initialValue: _customRepeatUnit,
                    decoration: const InputDecoration(labelText: 'Период'),
                    items: CustomRepeatUnit.values
                        .map(
                          (unit) => DropdownMenuItem(
                            value: unit,
                            child: Text(_customRepeatUnitName(unit)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _customRepeatUnit = value);
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
          if (!isSuggested) ...[
            const SizedBox(height: 26),
            DropdownButtonFormField<int>(
              initialValue: _notificationMinutesBefore ?? -1,
              decoration: const InputDecoration(labelText: 'Уведомление'),
              items: const [-1, 0, 5, 15, 30, 60, 120, 1440]
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(_notificationName(value)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                setState(() {
                  _notificationMinutesBefore =
                      value == null || value == -1 ? null : value;
                });
              },
            ),
          ],
          if (isSuggested) ...[
            const SizedBox(height: 32),
            const Text(
              'Подбор в умном планировании',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Можно оставить пустым. Если выбран обычный повтор, он имеет приоритет.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            const Text('Дни недели (1 — Пн, 7 — Вс)'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: List.generate(7, (index) {
                final day = index + 1;
                return FilterChip(
                  label: Text('$day'),
                  selected: _suggestedWeekdays.contains(day),
                  onSelected: (selected) {
                    setState(() {
                      if (selected) {
                        _suggestedWeekdays.add(day);
                      } else {
                        _suggestedWeekdays.remove(day);
                      }
                    });
                  },
                );
              }),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _monthDaysController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Числа месяца',
                hintText: 'Например: 5, 15, 27',
              ),
            ),
          ],
          if (widget.isEditing) ...[
            const SizedBox(height: 50),
            OutlinedButton(
              onPressed: _delete,
              child: const Text('Удалить'),
            ),
          ],
        ],
      ),
    );
  }
}
