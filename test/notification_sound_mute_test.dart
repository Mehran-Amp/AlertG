import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';

AlertRule _makeRule({
  required String uuid,
  required bool soundEnabled,
  required bool vibrationEnabled,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTCUSDT',
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 100000,
    basePrice: 95000,
    lastCheckedPrice: 95000,
    soundEnabled: soundEnabled,
    vibrationEnabled: vibrationEnabled,
    flashEnabled: false,
    ttsEnabled: false,
    createdAt: DateTime.utc(2026, 12, 1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const lifecycleChannel = MethodChannel('com.example.bitcoin_checker/app_lifecycle');

  late Directory tempDir;
  final List<MethodCall> lifecycleCalls = <MethodCall>[];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('notif_sound_mute_test_');
    lifecycleCalls.clear();
    notificationSettingsDirOverride = tempDir;
    AlertDedup.baseDirOverride = tempDir;
    NotificationService.areNotificationsEnabledOverride = true;
    NotificationService.showBannerOverride = ({
      required int id,
      required String title,
      required String body,
      String? payload,
    }) async {};

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(lifecycleChannel, (call) async {
      lifecycleCalls.add(call);
      return true;
    });

    await File('${tempDir.path}/settings.json').writeAsString(
      jsonEncode(
        const AppSettings(
          language: 'fa',
          soundEnabled: true,
          vibrationEnabled: true,
          ttsEnabled: false,
        ).toJson(),
      ),
    );
  });

  tearDown(() async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(lifecycleChannel, null);
    notificationSettingsDirOverride = null;
    AlertDedup.baseDirOverride = null;
    NotificationService.areNotificationsEnabledOverride = null;
    NotificationService.showBannerOverride = null;
    NotificationService.onDispatchFeedbackForTesting = null;
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  test('showCriticalAlert passes soundEnabled=false when alert sound is disabled with vibration enabled', () async {
    await NotificationService().showCriticalAlert(
      id: 9001,
      title: 'BTC Alert',
      body: 'Price reached target',
      soundEnabled: false,
      vibrationEnabled: true,
      flashEnabled: false,
      master: const AppSettings(soundEnabled: true, vibrationEnabled: true).toJson(),
      respectSilentMode: false,
    );

    await Future<void>.delayed(const Duration(milliseconds: 50));
    final playCalls = lifecycleCalls.where((c) => c.method == 'playAlarm').toList();
    expect(playCalls, hasLength(1));
    final args = Map<String, dynamic>.from(playCalls.first.arguments as Map);
    expect(args['soundEnabled'], isFalse);
    expect(args['vibrate'], isTrue);
  });

  test('showCriticalAlert skips playAlarm completely when both soundEnabled and vibrationEnabled are false', () async {
    await NotificationService().showCriticalAlert(
      id: 9002,
      title: 'BTC Silent',
      body: 'Visual banner only',
      soundEnabled: false,
      vibrationEnabled: false,
      flashEnabled: false,
      master: const AppSettings(soundEnabled: true, vibrationEnabled: true).toJson(),
      respectSilentMode: false,
    );

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lifecycleCalls.where((c) => c.method == 'playAlarm'), isEmpty);
  });

  test('FCM handleAlertDataMap honors "False", "0" and local rule soundEnabled=false override', () async {
    final recorded = <Map<String, bool>>[];
    NotificationService.onDispatchFeedbackForTesting = ({
      required bool soundEnabled,
      required bool vibrationEnabled,
      required bool flashEnabled,
      required bool ttsEnabled,
      required bool silentModeActive,
    }) {
      recorded.add({
        'sound': soundEnabled,
        'vibration': vibrationEnabled,
        'flash': flashEnabled,
        'tts': ttsEnabled,
      });
    };

    // Case 1: explicit string variants from push payload
    await handleAlertDataMap(
      {
        'alert_id': 'fcm_mute_1',
        'delivery_id': 'del_mute_1',
        'symbol': 'BTCUSDT',
        'price': '100000',
        'sound_enabled': 'False',
        'vibration_enabled': '1',
        'tts_enabled': '0',
      },
      inApp: false,
      source: 'fcm',
    );
    expect(recorded, isNotEmpty);
    expect(recorded.last['sound'], isFalse);
    expect(recorded.last['vibration'], isTrue);
    expect(recorded.last['tts'], isFalse);

    // Case 2: stale push has sound_enabled='true', but local alerts.json rule disabled sound
    final mutedRule = _makeRule(
      uuid: 'local_muted_rule',
      soundEnabled: false,
      vibrationEnabled: true,
    );
    await File('${tempDir.path}/alerts.json').writeAsString(
      jsonEncode([mutedRule.toJson()]),
    );

    await handleAlertDataMap(
      {
        'alert_id': 'local_muted_rule',
        'delivery_id': 'del_mute_2',
        'symbol': 'BTCUSDT',
        'price': '100500',
        'sound_enabled': 'true',
        'vibration_enabled': 'true',
        'tts_enabled': 'false',
      },
      inApp: false,
      source: 'fcm',
    );
    expect(recorded, hasLength(2));
    expect(recorded.last['sound'], isFalse);
    expect(recorded.last['vibration'], isTrue);
  });
}
