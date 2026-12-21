import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todoo_marii/services/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('letsdo/settings');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final settings = AppSettings.instance;
  Map<String, dynamic> state() => {
    'task': 'letsdo_drop.wav',
    'timer': 'letsdo_timer.wav',
    'icon': 'default',
    'supportsIcons': true,
    'sounds': [
      {'id': 'system', 'name': 'Системный'},
      {'id': 'letsdo_drop.wav', 'name': 'Капля'},
      {'id': 'letsdo_timer.wav', 'name': 'Таймер'},
      {'id': 'user_example.wav', 'name': 'Мой звук'},
    ],
  };

  test('iOS loads and updates independent notification sounds and icon', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final native = state();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map?;
      switch (call.method) {
        case 'get': return native;
        case 'setSound':
          native[args!['kind'] as String] = args['id'];
          return native;
        case 'setIcon':
          native['icon'] = args!['id'];
          return args['id'];
        case 'importSound': return 'user_example.wav';
        default: throw MissingPluginException();
      }
    });
    try {
      await settings.load();
      expect(settings.notificationSound(NotificationKind.task), 'letsdo_drop.wav');
      expect(settings.notificationSound(NotificationKind.timer), 'letsdo_timer.wav');
      expect(settings.supportsIcons, isTrue);
      await settings.setSound(NotificationKind.task, 'system');
      expect(settings.notificationSound(NotificationKind.task), isNull);
      expect(settings.notificationSound(NotificationKind.timer), 'letsdo_timer.wav');
      final id = await settings.importSound('/tmp/example.wav', 'example.wav');
      await settings.setSound(NotificationKind.timer, id);
      expect(settings.soundName(NotificationKind.timer), 'Мой звук');
      await settings.setIcon('AppIconButterflyDark');
      expect(settings.icon, 'AppIconButterflyDark');
      await settings.load();
      expect(settings.notificationSound(NotificationKind.timer), 'user_example.wav');
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('Confirmed icon is not overwritten by an immediate stale native read', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final native = state();
    var reads = 0;
    var reject = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'get':
          reads++;
          return native;
        case 'setIcon':
          if (reject) throw PlatformException(code: 'ICON');
          return (call.arguments as Map)['id'];
        default: throw MissingPluginException();
      }
    });
    try {
      await settings.load();
      await settings.setIcon('AppIconButterflyLight');
      expect(reads, 1);
      expect(settings.icon, 'AppIconButterflyLight');
      reject = true;
      await expectLater(settings.setIcon('default'), throwsA(isA<PlatformException>()));
      expect(settings.icon, 'AppIconButterflyLight');
      native['icon'] = 'AppIconButterflyLight';
      await settings.load();
      expect(settings.icon, 'AppIconButterflyLight');
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('Non-iOS uses the platform notification sound without native calls', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await settings.load();
      expect(settings.notificationSound(NotificationKind.task), isNull);
      expect(settings.notificationSound(NotificationKind.timer), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
