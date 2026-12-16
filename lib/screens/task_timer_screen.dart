import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_database.dart';
import '../models/productivity.dart';
import '../models/task.dart';
import '../services/notification_service.dart';
import '../services/app_settings.dart';
import '../services/task_timer_service.dart';

/// The clock is based on persisted wall time, so it survives app suspension.
class TaskTimerScreen extends StatefulWidget {
  const TaskTimerScreen({super.key, required this.task});
  final Task task;

  @override
  State<TaskTimerScreen> createState() => _TaskTimerScreenState();
}

class _TaskTimerScreenState extends State<TaskTimerScreen>
    with WidgetsBindingObserver {
  final _service = TaskTimerService.instance;
  TaskTimerSnapshot _snapshot = const TaskTimerSnapshot();
  Timer? _ticker;
  bool _busy = false;
  bool _asking = false;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _reload() async {
    final snapshot = await _service.read(widget.task.id);
    if (!mounted) return;
    setState(() { _snapshot = snapshot; _now = DateTime.now(); });
    _checkLimit();
  }

  void _tick() {
    if (!mounted) return;
    setState(() => _now = DateTime.now());
    _checkLimit();
  }

  void _checkLimit() {
    final target = widget.task.plannedDurationMinutes;
    if (target == null || ! _snapshot.isRunning ||
        _snapshot.limitAlerted || _asking || _busy) return;
    if (_snapshot.at(_now) < target * 60) return;
    _asking = true;
    Future<void>(() async {
      try {
        // iOS uses the scheduled notification sound, including in the foreground.
        if (!AppSettings.instance.isIOS) {
          await SystemSound.play(SystemSoundType.alert);
          await HapticFeedback.mediumImpact();
        }
        if (!mounted) return;
        final action = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('Время задачи истекло'),
            content: const Text('Установленное время истекло. Продолжить?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, 'finish'),
                  child: const Text('Завершить')),
              FilledButton(onPressed: () => Navigator.pop(context, 'continue'),
                  child: const Text('Продолжить')),
            ],
          ),
        );
        if (action == 'finish') {
          await _complete();
        } else {
          await _service.markLimitAcknowledged(widget.task.id);
          await _reload();
        }
      } finally {
        _asking = false;
      }
    });
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final started = await _service.start(widget.task);
      if (!mounted) return;
      if (!started) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Сначала поставь на паузу таймер другой задачи.'),
        ));
      }
      await _reload();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось запустить таймер: $error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pause() async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await _service.pause(widget.task.id); await _reload(); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _complete() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final task = await AppDatabase.instance.getTask(widget.task.id);
      if (task == null || task.isCompleted) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      await _service.pause(task.id);
      final now = DateTime.now();
      final completed = task.copyWith(isCompleted: true, completedAt: now,
          isArchivedIncomplete: false, updatedAt: now);
      await AppDatabase.instance.updateTask(completed);
      await _service.syncCompletedTask(completed);
      await NotificationService.instance.cancelTask(task);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось завершить: $error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _format(int sec) {
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = _snapshot.at(_now);
    final target = widget.task.plannedDurationMinutes;
    final remaining = target == null ? null : target * 60 - elapsed;
    final colorScheme = Theme.of(context).colorScheme;
    final sphere = LifeSphere.byId(widget.task.sphereId ?? '');
    final categoryName = sphere?.title ??
        (widget.task.sphereId == restCategoryId ? 'Свободный отдых' : null);
    return Scaffold(
      appBar: AppBar(title: const Text('Таймер задачи')),
      body: SafeArea(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 32),
          Text(widget.task.title, textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 21)),
          const SizedBox(height: 38),
          Text(_format(elapsed), textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 47, fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(height: 16),
          Text(target == null ? 'Контрольное время не задано' :
              'Планировалось: ${readableDuration(target)}',
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant)),
          if (target != null) ...[
            const SizedBox(height: 18),
            LinearProgressIndicator(
              value: (elapsed / (target * 60)).clamp(0, 1).toDouble(),
              minHeight: 6, borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 8),
            Text(remaining! > 0 ? 'До сигнала: ${_format(remaining)}' :
                'Плановое время достигнуто',
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 28),
          Text(categoryName == null
              ? 'Сфера не указана. Укажи её в редакторе задачи, чтобы время попадало в дневник.'
              : 'После завершения время попадёт в дневник: $categoryName',
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13)),
          const Spacer(),
          FilledButton.icon(
            onPressed: _busy ? null : (_snapshot.isRunning ? _pause : _start),
            icon: Icon(_snapshot.isRunning ? Icons.pause : Icons.play_arrow),
            label: Text(_snapshot.isRunning ? 'Пауза' : 'Старт / продолжить'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _complete,
            icon: const Icon(Icons.check),
            label: const Text('Завершить задачу'),
          ),
          const SizedBox(height: 20),
          Text('Таймер продолжит считать, даже если ты закроешь приложение. '
              'Пауза исключается из затраченного времени.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant)),
        ]),
      )),
    );
  }
}
