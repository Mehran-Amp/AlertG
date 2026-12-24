import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/alarm_sound_settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/settings/services/sound_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const lifecycleChannel =
      MethodChannel('com.example.bitcoin_checker/app_lifecycle');
  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('alarm_sound_custom_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
    messenger.setMockMethodCallHandler(lifecycleChannel, (call) async {
      switch (call.method) {
        case 'getDeviceRingtones':
          return [
            {
              'uri': 'content://media/internal/audio/media/10',
              'title': 'Morning Chime',
              'type': 'alarm',
            },
            {
              'uri': 'content://media/internal/audio/media/22',
              'title': 'Soft Ping',
              'type': 'notification',
            },
          ];
        case 'playAlarm':
        case 'stopAlarm':
        case 'openSoundSettings':
        case 'deleteCustomSound':
          return true;
        default:
          return null;
      }
    });
  });

  tearDownAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(lifecycleChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('CustomAlarmSound & SoundManager helpers', () {
    test('preserves system: and custom: identifiers verbatim', () {
      expect(
        SoundManager.normalizeSoundId('system:content://media/internal/audio/media/42'),
        'system:content://media/internal/audio/media/42',
      );
      expect(
        SoundManager.normalizeSoundId('custom:/data/user/0/app/files/custom_sounds/MyAlert.mp3'),
        'custom:/data/user/0/app/files/custom_sounds/MyAlert.mp3',
      );
      expect(SoundManager.normalizeSoundId('Alarm_Siren.WAV'), 'alarm_siren');
    });

    test('AppSettings persists customSounds and soundDisplayName across JSON round-trip', () {
      final sound = const CustomAlarmSound(
        id: 'custom:/tmp/my_bell.mp3',
        name: 'My Bell',
        path: '/tmp/my_bell.mp3',
        sizeBytes: 120000,
      );
      final original = AppSettings(
        soundName: sound.id,
        soundDisplayName: sound.name,
        customSounds: [sound],
      );
      final decoded = AppSettings.fromJson(original.toJson());
      expect(decoded.soundName, sound.id);
      expect(decoded.soundDisplayName, 'My Bell');
      expect(decoded.customSounds, equals([sound]));
    });

    test('SettingsService adds up to 5 custom sounds, renames, and falls back when removed', () async {
      final runDir = tempDir.createTempSync('svc_custom_');
      final service = SettingsService(runDir.path);
      try {
        for (var i = 1; i <= 5; i++) {
          final ok = await service.addCustomSound(
            CustomAlarmSound(
              id: 'custom:/tmp/s$i.mp3',
              name: 'Sound $i',
              path: '/tmp/s$i.mp3',
              sizeBytes: 1024 * i,
            ),
          );
          expect(ok, isTrue);
        }
        final sixth = await service.addCustomSound(
          const CustomAlarmSound(
            id: 'custom:/tmp/s6.mp3',
            name: 'Sound 6',
            path: '/tmp/s6.mp3',
            sizeBytes: 4096,
          ),
        );
        expect(sixth, isFalse);
        expect(service.settings.customSounds.length, 5);

        await service.renameCustomSound('custom:/tmp/s5.mp3', 'VIP Alert');
        expect(service.settings.soundDisplayName, 'VIP Alert');

        await service.removeCustomSound('custom:/tmp/s5.mp3');
        expect(service.settings.customSounds.length, 4);
        expect(service.settings.soundName, 'alarm_siren');
        expect(service.settings.soundDisplayName, isNull);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });

  group('AlarmSoundSettingsPage redesigned controls', () {
    testWidgets('hides volume slider, shows device volume hint, and renders 3-tab picker cleanly in Persian', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('ui_sound_fa_');
      final service = SettingsService(runDir.path);
      await tester.runAsync(() => service.setLanguage('fa'));

      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: service,
            child: const MaterialApp(
              home: AlarmSoundSettingsPage(),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(Slider), findsNothing);
        expect(find.text(AppStrings.get('alarm_volume_label', 'fa')), findsNothing);
        expect(find.byKey(const Key('sound_follows_device_volume_note')), findsOneWidget);
        expect(find.byKey(const Key('sound_open_device_volume_btn')), findsOneWidget);

        // Open Phone Tones tab in bottom sheet
        await tester.tap(find.byKey(const Key('sound_quick_phone_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
        expect(find.text('Morning Chime'), findsOneWidget);
        expect(find.text('Soft Ping'), findsOneWidget);

        // Select a phone tone
        await tester.tap(find.text('Morning Chime'));
        await tester.pump();
        expect(service.settings.soundName, 'system:content://media/internal/audio/media/10');
        expect(service.settings.soundDisplayName, 'Morning Chime');

        // Switch to My Sounds tab
        await tester.tap(find.text(AppStrings.get('sound_tab_custom', 'fa')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('sound_add_custom_btn')), findsOneWidget);
        expect(find.text(AppStrings.get('sound_custom_empty', 'fa')), findsOneWidget);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });
}
