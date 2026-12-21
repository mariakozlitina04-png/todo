import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum NotificationKind { task, timer }

class SoundOption {
  const SoundOption(this.id, this.name);
  final String id;
  final String name;
}

/// iOS-only features use native storage; the database schema remains unchanged.
class AppSettings {
  AppSettings._();
  static final instance = AppSettings._();
  static const _channel = MethodChannel('letsdo/settings');
  static const defaultTaskSound = 'letsdo_drop.wav';
  static const defaultTimerSound = 'letsdo_timer.wav';

  bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  String icon = 'default';
  String version = '1.4.1';
  bool supportsIcons = false;
  String _taskSound = defaultTaskSound;
  String _timerSound = defaultTimerSound;
  List<SoundOption> sounds = const [
    SoundOption('system', 'Системный'),
    SoundOption(defaultTaskSound, 'Капля'),
    SoundOption('letsdo_bell.wav', 'Стеклянный звон'),
    SoundOption(defaultTimerSound, 'Таймер'),
  ];

  String soundId(NotificationKind kind) =>
      kind == NotificationKind.task ? _taskSound : _timerSound;
  String? notificationSound(NotificationKind kind) {
    if (!isIOS) return null;
    final id = soundId(kind);
    return id == 'system' ? null : id;
  }

  String soundName(NotificationKind kind) {
    final id = soundId(kind);
    for (final sound in sounds) {
      if (sound.id == id) return sound.name;
    }
    return 'Системный';
  }

  Future<void> load() async {
    if (!isIOS) return;
    _apply(await _channel.invokeMapMethod<String, dynamic>('get'));
  }

  void _apply(Map<String, dynamic>? map) {
    if (map == null) return;
    icon = map['icon'] as String? ?? 'default';
    version = map['version'] as String? ?? version;
    supportsIcons = map['supportsIcons'] == true;
    _taskSound = map['task'] as String? ?? defaultTaskSound;
    _timerSound = map['timer'] as String? ?? defaultTimerSound;
    final raw = map['sounds'] as List?;
    if (raw != null) {
      sounds = raw.map((item) {
        final data = item as Map;
        return SoundOption(data['id'] as String, data['name'] as String);
      }).toList(growable: false);
    }
  }

  Future<void> setIcon(String id) async {
    final selected = await _channel.invokeMethod<String>('setIcon', {'id': id});
    if (selected != id) throw StateError('iOS не подтвердила смену иконки.');
    // Do not immediately overwrite the confirmed choice with a stale iOS read.
    icon = selected!;
  }

  Future<void> setSound(NotificationKind kind, String id) async {
    _apply(await _channel.invokeMapMethod<String, dynamic>(
        'setSound', {'kind': kind.name, 'id': id}));
  }

  Future<String> importSound(String path, String name) async {
    final id = await _channel.invokeMethod<String>('importSound',
        {'path': path, 'name': name});
    if (id == null) throw StateError('Не удалось импортировать звук.');
    await load();
    return id;
  }

  Future<void> preview(String id) =>
      _channel.invokeMethod<void>('preview', {'id': id});
  Future<void> stopPreview() => _channel.invokeMethod<void>('stopPreview');
}
