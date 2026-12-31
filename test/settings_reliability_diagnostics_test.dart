import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:anipricealert/core/utils/oem_reliability_guide.dart';
import 'package:anipricealert/features/settings/pages/debug_diagnostics_page.dart';
import 'package:anipricealert/features/settings/pages/notification_health_page.dart';
import 'package:anipricealert/features/settings/pages/settings_page.dart';
import 'package:anipricealert/features/settings/pages/subpages/reliability_settings_page.dart';
import 'package:anipricealert/features/settings/pages/subpages/telegram_settings_page.dart';
import 'package:anipricealert/features/settings/services/settings_service.dart';
import 'package:anipricealert/features/settings/widgets/device_health_card.dart';
import 'package:anipricealert/features/settings/widgets/first_launch_onboarding_wizard.dart';
import 'package:anipricealert/features/widgets/server_status_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const widgetChannel = MethodChannel('com.faridamp.anipricealert/widget');
  const appLifecycleChannel =
      MethodChannel('com.faridamp.anipricealert/app_lifecycle');
  const permissionChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');
  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');

  late Directory tempDir;

  void safeDeleteDir(Directory dir) {
    try {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } catch (_) {}
  }

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('settings_rel_diag_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      return null;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, null);
    messenger.setMockMethodCallHandler(appLifecycleChannel, null);
  });

  tearDownAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    safeDeleteDir(tempDir);
  });

  group('OemDeviceGuide brand detection & tailored instructions', () {
    test('detects Samsung One UI and builds Samsung-specific guidance', () {
      final guide = OemDeviceGuide.fromMap({
        'manufacturer': 'samsung',
        'brand': 'samsung',
        'model': 'SM-S928B',
        'sdkInt': 34,
        'oemFamily': 'samsung',
        'hasExactAutostart': true,
      });

      expect(guide.family, OemFamily.samsung);
      expect(guide.needsOemBackgroundStep, isTrue);
      expect(guide.batteryExemptCoversNeverSleep, isTrue);
      expect(guide.deviceLabel(isFa: true), contains('سامسونگ'));
      expect(guide.deviceLabel(isFa: true), contains('SM-S928B'));
      expect(guide.autostartTitle(isFa: true), contains('سامسونگ'));
      expect(guide.autostartButtonLabel(isFa: true), contains('سامسونگ'));
      expect(guide.autostartInstruction(isFa: true), contains('خواب'));
      expect(guide.autostartInstruction(isFa: true), contains('Unrestricted'));
      expect(guide.autostartInstruction(isFa: true), contains('Background usage limits'));
      expect(guide.autostartInstruction(isFa: true, batteryExempt: true), contains('انجام شده'));
      expect(guide.autostartInstruction(isFa: false, batteryExempt: true), contains('Unrestricted'));
    });

    test('detects Xiaomi / POCO and enables recent-apps lock tip', () {
      final guide = OemDeviceGuide.fromMap({
        'manufacturer': 'Xiaomi',
        'brand': 'POCO',
        'model': '2311DRK48G',
        'sdkInt': 34,
        'oemFamily': 'xiaomi',
        'hasExactAutostart': true,
      });

      expect(guide.family, OemFamily.xiaomi);
      expect(guide.needsOemBackgroundStep, isTrue);
      expect(guide.benefitsFromRecentLock, isTrue);
      expect(guide.autostartTitle(isFa: true), contains('شیائومی'));
      expect(guide.autostartButtonLabel(isFa: true), contains('Autostart'));
    });

    test('detects Huawei / Honor, Oppo, OnePlus, Vivo accurately', () {
      expect(
        OemDeviceGuide.fromMap({'manufacturer': 'HONOR', 'brand': 'HONOR'}).family,
        OemFamily.huawei,
      );
      expect(
        OemDeviceGuide.fromMap({'manufacturer': 'realme', 'brand': 'realme'}).family,
        OemFamily.oppo,
      );
      expect(
        OemDeviceGuide.fromMap({'manufacturer': 'OnePlus', 'brand': 'OnePlus'}).family,
        OemFamily.oneplus,
      );
      expect(
        OemDeviceGuide.fromMap({'manufacturer': 'vivo', 'brand': 'iQOO'}).family,
        OemFamily.vivo,
      );
    });

    test('treats Stock Android / Pixel without OEM autostart step', () {
      final guide = OemDeviceGuide.fromMap({
        'manufacturer': 'Google',
        'brand': 'google',
        'model': 'Pixel 8',
        'sdkInt': 35,
        'oemFamily': 'stock',
        'hasExactAutostart': false,
      });

      expect(guide.family, OemFamily.stock);
      expect(guide.needsOemBackgroundStep, isFalse);
      expect(guide.benefitsFromRecentLock, isFalse);
      expect(guide.deviceLabel(isFa: false), contains('Pixel 8'));
    });
  });

  group('ServerStatusButton bottom sheet cleanup & Telegram test placement', () {
    testWidgets(
      'ServerStatusButton sheet shows connection statuses and omits Test Push, Heartbeat, and Test Bot buttons',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final runDir = tempDir.createTempSync('server_status_');
        final settings = SettingsService(runDir.path);
        await tester.runAsync(() => settings.setLanguage('fa'));

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings,
              child: const MaterialApp(
                home: Scaffold(
                  body: Center(child: ServerStatusButton(lang: 'fa')),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          await tester.tap(find.byType(IconButton).first);
          await tester.pumpAndSettle();

          // Status sheet title and standard buttons remain intact
          expect(find.text('وضعیت اتصال سرور'), findsOneWidget);
          expect(find.text('بررسی مجدد'), findsOneWidget);
          expect(find.text('بستن'), findsOneWidget);

          // Removed action buttons must not appear in the server status sheet
          expect(find.textContaining('تست پوش'), findsNothing);
          expect(find.textContaining('تست ربات'), findsNothing);
          expect(find.textContaining('ارسال فوری نبض سلامت'), findsNothing);
          expect(find.textContaining('نبض سلامت'), findsNothing);

          // Unmount cleanly so periodic ping timer is disposed
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          safeDeleteDir(runDir);
        }
      },
    );

    testWidgets(
      'TelegramSettingsPage preserves Test Telegram Bot button when connected',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final runDir = tempDir.createTempSync('tg_test_btn_');
        final settings = SettingsService(runDir.path);
        await tester.runAsync(() async {
          await settings.setLanguage('fa');
          await settings.setTelegramChatId('123456789');
        });

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings,
              child: const MaterialApp(home: TelegramSettingsPage()),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('telegram_test_alert_button')), findsOneWidget);
          expect(find.text('تست ربات تلگرام'), findsOneWidget);
        } finally {
          safeDeleteDir(runDir);
        }
      },
    );
  });

  group('SettingsPage backup removal & Persian language label', () {
    testWidgets(
      'omits Backup/Restore rows and shows Iran markets label next to Persian in language picker',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final runDir = tempDir.createTempSync('settings_cleanup_');
        final settings = SettingsService(runDir.path);
        await tester.runAsync(() => settings.setLanguage('fa'));

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings,
              child: const MaterialApp(home: SettingsPage()),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          // Scroll through the entire settings list to confirm export/restore are completely gone
          await tester.scrollUntilVisible(
            find.byKey(const Key('settings_nav_legal')),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.byKey(const Key('settings_action_export')), findsNothing);
          expect(find.byKey(const Key('settings_action_restore')), findsNothing);

          // Scroll back up to Language row and open Language Picker
          await tester.scrollUntilVisible(
            find.byKey(const Key('settings_nav_language')),
            -300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.byKey(const Key('settings_nav_language')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('language_picker_fa_markets_note')),
            findsOneWidget,
          );
          expect(
            find.textContaining('شامل بازار بورس، طلا و ارز'),
            findsOneWidget,
          );
        } finally {
          safeDeleteDir(runDir);
        }
      },
    );
  });

  group('ReliabilitySettingsPage OEM routing & cleanup', () {
    testWidgets(
      'routes Samsung devices directly to native autostart settings and excludes Heartbeat & NotificationHealthPage',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final invokedMethods = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(widgetChannel, (call) async {
          invokedMethods.add(call.method);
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
          if (call.method == 'openAutostartSettings') {
            return true;
          }
          return null;
        });

        final runDir = tempDir.createTempSync('reliability_samsung_');
        final settings = SettingsService(runDir.path);
        await tester.runAsync(() => settings.setLanguage('fa'));

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings,
              child: const MaterialApp(home: ReliabilitySettingsPage()),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));

          expect(find.byKey(const Key('reliability_device_banner')), findsOneWidget);
          expect(find.textContaining('SM-S928B'), findsOneWidget);
          expect(find.byKey(const Key('reliability_step_notification')), findsOneWidget);
          expect(find.byKey(const Key('reliability_step_battery')), findsOneWidget);
          expect(find.byKey(const Key('reliability_step_autostart')), findsOneWidget);
          expect(find.textContaining('سامسونگ'), findsWidgets);

          // Heartbeat card and Notification Delivery Health entry are moved out of Reliability
          expect(find.byType(DeviceHealthCard), findsNothing);
          expect(find.textContaining('بررسی سلامت تحویل اعلان'), findsNothing);
          expect(find.textContaining('ارسال فوری نبض سلامت'), findsNothing);

          // Tap the Samsung autostart button and confirm native channel call
          final autostartBtn = find.descendant(
            of: find.byKey(const Key('reliability_step_autostart')),
            matching: find.byType(FilledButton),
          );
          await tester.ensureVisible(autostartBtn);
          await tester.tap(autostartBtn);
          await tester.pump();

          expect(invokedMethods, contains('openAutostartSettings'));
        } finally {
          safeDeleteDir(runDir);
        }
      },
    );
  });

  group('FirstLaunchOnboardingWizard fast OEM-aware Step 2', () {
    testWidgets(
      'shows 3 steps on Samsung and hides OEM autostart step on Stock Android',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

        // 1. Samsung device -> shows 3rd OEM step
        messenger.setMockMethodCallHandler(widgetChannel, (call) async {
          if (call.method == 'getDeviceOemInfo') {
            return <String, dynamic>{
              'manufacturer': 'samsung',
              'brand': 'samsung',
              'model': 'SM-A546E',
              'sdkInt': 34,
              'oemFamily': 'samsung',
              'hasExactAutostart': true,
            };
          }
          return true;
        });

        final runDir1 = tempDir.createTempSync('onboard_samsung_');
        final settings1 = SettingsService(runDir1.path);
        await tester.runAsync(() => settings1.setLanguage('fa'));

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings1,
              child: const MaterialApp(
                home: Scaffold(
                  body: FirstLaunchOnboardingWizard(
                    key: Key('onboarding_samsung_case'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('onboarding_fa_iran_markets_note')), findsOneWidget);

          await tester.tap(find.byKey(const Key('onboarding_continue_to_setup_btn')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('onboarding_step_notification')), findsOneWidget);
          expect(find.byKey(const Key('onboarding_step_battery')), findsOneWidget);
          expect(find.byKey(const Key('onboarding_step_autostart')), findsOneWidget);
          expect(find.byKey(const Key('onboarding_primary_cta')), findsOneWidget);
          expect(find.byKey(const Key('onboarding_secondary_cta')), findsOneWidget);
        } finally {
          safeDeleteDir(runDir1);
        }

        // 2. Stock Android -> only 2 concise steps, no OEM autostart clutter
        messenger.setMockMethodCallHandler(widgetChannel, (call) async {
          if (call.method == 'getDeviceOemInfo') {
            return <String, dynamic>{
              'manufacturer': 'Google',
              'brand': 'google',
              'model': 'Pixel 8',
              'sdkInt': 35,
              'oemFamily': 'stock',
              'hasExactAutostart': false,
            };
          }
          return true;
        });

        final runDir2 = tempDir.createTempSync('onboard_stock_');
        final settings2 = SettingsService(runDir2.path);
        await tester.runAsync(() => settings2.setLanguage('fa'));

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings2,
              child: const MaterialApp(
                home: Scaffold(
                  body: FirstLaunchOnboardingWizard(
                    key: Key('onboarding_stock_case'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('onboarding_continue_to_setup_btn')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('onboarding_step_notification')), findsOneWidget);
          expect(find.byKey(const Key('onboarding_step_battery')), findsOneWidget);
          expect(find.byKey(const Key('onboarding_step_autostart')), findsNothing);
        } finally {
          safeDeleteDir(runDir2);
        }
      },
    );
  });

  group('Redesigned DebugDiagnosticsPage', () {
    testWidgets(
      'renders all 3 tabs, opens NotificationHealthPage, and exposes Heartbeat & hardware tests',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final runDir = tempDir.createTempSync('diag_page_');
        final settings = SettingsService(runDir.path);
        await tester.runAsync(() => settings.setLanguage('fa'));

        try {
          await tester.pumpWidget(
            ChangeNotifierProvider<SettingsService>.value(
              value: settings,
              child: const MaterialApp(
                home: DebugDiagnosticsPage(autoRunChecks: false),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Tab 1: System Diagnostics + Relocated Notification Delivery Health
          expect(find.byKey(const Key('diag_summary_card')), findsOneWidget);
          expect(find.byKey(const Key('diag_run_all_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_copy_report_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_open_notif_health_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_check_server')), findsOneWidget);
          expect(find.byKey(const Key('diag_check_fcm')), findsOneWidget);

          // Open relocated NotificationHealthPage from Diagnostics while card is at rest
          await tester.tap(find.byKey(const Key('diag_open_notif_health_btn')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(NotificationHealthPage), findsOneWidget);

          await tester.pageBack();
          await tester.pumpAndSettle();

          final verticalScrollable = find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          );

          await tester.scrollUntilVisible(
            find.byKey(const Key('diag_check_permissions')),
            200,
            scrollable: verticalScrollable,
          );
          expect(find.byKey(const Key('diag_check_sync')), findsOneWidget);
          expect(find.byKey(const Key('diag_check_permissions')), findsOneWidget);

          // Tab 2: Live Delivery & Hardware Tests (includes relocated Heartbeat button)
          await tester.tap(find.byKey(const Key('diag_tab_tests')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('diag_test_push_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_send_heartbeat_btn')), findsOneWidget);

          await tester.scrollUntilVisible(
            find.byKey(const Key('diag_test_flash_btn')),
            200,
            scrollable: verticalScrollable,
          );
          expect(find.byKey(const Key('diag_test_alarm_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_stop_alarm_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_test_tts_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_test_vibrate_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_test_flash_btn')), findsOneWidget);

          // Tab 3: Local Service Event Logs
          await tester.tap(find.byKey(const Key('diag_tab_logs')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('diag_logs_refresh_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_logs_copy_btn')), findsOneWidget);
          expect(find.byKey(const Key('diag_logs_clear_btn')), findsOneWidget);
        } finally {
          safeDeleteDir(runDir);
        }
      },
    );
  });
}
