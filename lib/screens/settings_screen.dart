import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_database.dart';
import '../services/app_settings.dart';
import '../services/notification_service.dart';
import '../services/task_timer_service.dart';
import 'backup_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _settings = AppSettings.instance;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      await _settings.load();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Не удалось загрузить настройки iOS: ${_error(e)}'),
        ));
      }
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
    child: Text(title, style: TextStyle(
      fontSize: 13, fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.primary)),
  );

  Widget _item(IconData icon, String title, VoidCallback? tap, {String? subtitle}) =>
      ListTile(leading: Icon(icon), title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: const Icon(Icons.chevron_right), onTap: tap);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Настройки')),
    body: ListView(padding: const EdgeInsets.fromLTRB(4, 0, 4, 24), children: [
      if (_settings.isIOS) ...[
        _heading('Оформление'),
        _item(Icons.palette_outlined, 'Иконка приложения',
          _ready && _settings.supportsIcons ? () => _open(const _IconScreen()) : null,
          subtitle: _ready && !_settings.supportsIcons ? 'Недоступно в этой сборке' : null),
        const Divider(indent: 16, endIndent: 16),
        _heading('Уведомления'),
        _item(Icons.notifications_none, 'Звук напоминаний',
          _ready ? () => _open(const _SoundScreen(kind: NotificationKind.task)) : null,
          subtitle: _settings.soundName(NotificationKind.task)),
        _item(Icons.timer_outlined, 'Звук таймера',
          _ready ? () => _open(const _SoundScreen(kind: NotificationKind.timer)) : null,
          subtitle: _settings.soundName(NotificationKind.timer)),
        const Divider(indent: 16, endIndent: 16),
      ],
      _heading('Данные'),
      _item(Icons.cloud_upload_outlined, 'Экспорт, импорт и резервные копии',
        () => _open(const BackupScreen())),
      const Divider(indent: 16, endIndent: 16),
      _heading('О приложении'),
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: const Text("Let's DO"),
        subtitle: Text('Версия ${_settings.version}'),
      ),
    ]),
  );
}

String _error(Object e) => e is PlatformException
    ? (e.message ?? 'Ошибка iOS') : e.toString();

class _IconScreen extends StatefulWidget {
  const _IconScreen();
  @override
  State<_IconScreen> createState() => _IconScreenState();
}

class _IconScreenState extends State<_IconScreen> {
  final _settings = AppSettings.instance;
  bool _busy = false;
  static const _icons = [
    ('default', 'Основная', 'assets/icons/lets_do.png'),
    ('AppIconButterflyLight', 'Светлая сфера', 'assets/icons/butterfly_light.png'),
    ('AppIconButterflyDark', 'Фиолетовая сфера', 'assets/icons/butterfly_dark.png'),
  ];

  Future<void> _choose(String id) async {
    if (_busy || id == _settings.icon) return;
    setState(() => _busy = true);
    try {
      await _settings.setIcon(id);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось поменять иконку: ${_error(e)}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Иконка приложения')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      for (final (id, name, asset) in _icons)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          leading: ClipRRect(borderRadius: BorderRadius.circular(13),
            child: Image.asset(asset, width: 52, height: 52)),
          title: Text(name),
          trailing: Icon(id == _settings.icon
            ? Icons.check_circle : Icons.radio_button_unchecked,
            color: id == _settings.icon ? Theme.of(context).colorScheme.primary : null),
          onTap: _busy ? null : () => _choose(id),
        ),
      if (_busy) const LinearProgressIndicator(),
    ]),
  );
}

class _SoundScreen extends StatefulWidget {
  const _SoundScreen({required this.kind});
  final NotificationKind kind;
  @override
  State<_SoundScreen> createState() => _SoundScreenState();
}

class _SoundScreenState extends State<_SoundScreen> {
  final _settings = AppSettings.instance;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await action(); }
    catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_error(e))));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _select(String id) async {
    await _settings.setSound(widget.kind, id);
    // Refresh only the affected notifications, not the user's tasks or diary.
    if (widget.kind == NotificationKind.task) {
      for (final task in await AppDatabase.instance.getNotifiablePlannerTasks()) {
        await NotificationService.instance.scheduleTask(task);
      }
    } else {
      await NotificationService.instance.cancelTimerAlert();
      await TaskTimerService.instance.restoreRunningNotification();
    }
  }

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
      allowedExtensions: ['wav', 'caf', 'aif', 'aiff', 'm4a', 'mp3']);
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final path = file.path;
    if (path == null) throw StateError('Не удалось прочитать файл.');
    final id = await _settings.importSound(path, file.name);
    await _select(id);
  }

  Future<void> _test() async {
    await _settings.stopPreview();
    await NotificationService.instance.testSound(widget.kind);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Тест через 5 секунд. Можно заблокировать экран.')));
  }

  @override
  void dispose() {
    unawaited(_settings.stopPreview().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.kind == NotificationKind.task
      ? 'Звук напоминаний' : 'Звук таймера')),
    body: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
      for (final sound in _settings.sounds)
        ListTile(
          leading: Icon(sound.id == _settings.soundId(widget.kind)
            ? Icons.check_circle : Icons.radio_button_unchecked,
            color: sound.id == _settings.soundId(widget.kind)
              ? Theme.of(context).colorScheme.primary : null),
          title: Text(sound.name),
          trailing: sound.id == 'system' ? null : IconButton(
            tooltip: 'Прослушать', icon: const Icon(Icons.play_circle_outline),
            onPressed: _busy ? null : () => _run(() => _settings.preview(sound.id))),
          onTap: _busy ? null : () => _run(() => _select(sound.id)),
        ),
      const Divider(),
      ListTile(leading: const Icon(Icons.add), title: const Text('Выбрать из Файлов'),
        subtitle: const Text('Аудиофайл короче 30 секунд'),
        onTap: _busy ? null : () => _run(_import)),
      ListTile(leading: const Icon(Icons.notifications_active_outlined),
        title: const Text('Тестовое уведомление'),
        onTap: _busy ? null : () => _run(_test)),
      const Padding(padding: EdgeInsets.all(16),
        child: Text('Уведомления учитывают беззвучный режим, фокусирование и разрешения iOS.')),
      if (_busy) const LinearProgressIndicator(),
    ]),
  );
}
