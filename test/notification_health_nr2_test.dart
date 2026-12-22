import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/device_health_service.dart';
import 'package:bitcoin_checker/features/settings/pages/notification_health_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
  const permissionChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('nh_nr2_test_');
    DeviceHealthService.postOverride = null;
    DeviceHealthService.getOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async => tmpDir.path);
  });

  tearDown(() {
    DeviceHealthService.postOverride = null;
    DeviceHealthService.getOverride = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    messenger.setMockMethodCallHandler(pathChannel, null);
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'NR2: shows Xiaomi battery guide with direct links only when restricted and displays last wakeup',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final invoked = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async {
        if (call.method == 'checkPermissionStatus') return 0; // denied -> restricted
        return null;
      });
      messenger.setMockMethodCallHandler(widgetChannel, (call) async {
        invoked.add(call.method);
        if (call.method == 'getDeviceOemInfo') {
          return <String, dynamic>{
            'manufacturer': 'Xiaomi',
            'brand': 'Redmi',
            'model': 'Redmi Note 13',
            'sdkInt': 34,
            'oemFamily': 'xiaomi',
            'hasExactAutostart': true,
          };
        }
        if (call.method == 'openBatteryOptimizationSettings' ||
            call.method == 'openAutostartSettings') {
          return true;
        }
        return null;
      });

      DeviceHealthService.getOverride = (uid) async => {
            'status': 'ok',
            'age_seconds': 180,
            'data': {
              'user_id': uid,
              'battery_unrestricted': false,
              'received_at': DateTime.now()
                      .subtract(const Duration(minutes: 3))
                      .millisecondsSinceEpoch ~/
                  1000,
            },
          };

      await tester.pumpWidget(
        const MaterialApp(home: NotificationHealthPage(lang: 'fa')),
      );
      await tester.pumpAndSettle();

      // Shows last background wakeup row (localized)
      expect(find.text(AppStrings.get('nh_last_bg_wakeup', 'fa')), findsOneWidget);

      // Shows Xiaomi-specific battery guide card
      expect(find.byKey(const Key('nh_oem_battery_guide')), findsOneWidget);
      expect(
        find.text(AppStrings.get('nh_battery_guide_xiaomi', 'fa')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('nh_open_battery_settings_btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('nh_open_autostart_settings_btn')));
      await tester.pump();

      expect(invoked, contains('openBatteryOptimizationSettings'));
      expect(invoked, contains('openAutostartSettings'));
    },
  );

  testWidgets(
    'NR2: hides OEM battery guide when battery_unrestricted is true and shows heartbeat feedback',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async {
        if (call.method == 'checkPermissionStatus') return 1; // granted -> unrestricted
        return null;
      });
      messenger.setMockMethodCallHandler(widgetChannel, (call) async {
        if (call.method == 'getDeviceOemInfo') {
          return <String, dynamic>{
            'manufacturer': 'samsung',
            'brand': 'samsung',
            'model': 'SM-S928B',
            'sdkInt': 34,
            'oemFamily': 'samsung',
            'hasExactAutostart': true,
          };
        }
        return true;
      });

      DeviceHealthService.getOverride = (uid) async => {
            'status': 'ok',
            'age_seconds': 60,
            'data': {
              'user_id': uid,
              'battery_unrestricted': true,
            },
          };

      await tester.pumpWidget(
        const MaterialApp(home: NotificationHealthPage(lang: 'en')),
      );
      await tester.pumpAndSettle();

      // Hidden when unrestricted
      expect(find.byKey(const Key('nh_oem_battery_guide')), findsNothing);

      // Tap Send heartbeat -> success feedback with time
      DeviceHealthService.postOverride = (_) async => true;
      final hbBtn = find.byKey(const Key('nh_send_heartbeat_btn'));
      await tester.ensureVisible(hbBtn);
      await tester.tap(hbBtn);
      await tester.pumpAndSettle();

      final feedback = tester.widget<Text>(find.byKey(const Key('nh_heartbeat_feedback')));
      expect(feedback.data, contains('Success'));
      expect(RegExp(r'\d{2}:\d{2}').hasMatch(feedback.data ?? ''), isTrue);

      // Tap again with TimeoutException -> failure feedback with short reason
      DeviceHealthService.postOverride = (_) async => throw TimeoutException('slow');
      await tester.ensureVisible(hbBtn);
      await tester.tap(hbBtn);
      await tester.pumpAndSettle();

      final failFeedback = tester.widget<Text>(find.byKey(const Key('nh_heartbeat_feedback')));
      expect(failFeedback.data, contains(AppStrings.get('nh_hb_err_timeout', 'en')));
    },
  );
}
