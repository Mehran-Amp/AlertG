import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/pages/debug_diagnostics_page.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/alarm_sound_settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/appearance_settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/market_events_settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/reliability_settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/telegram_settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');

  late Directory tempDir;

  void safeDeleteDir(Directory dir) {
    try {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } catch (_) {}
  }

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('settings_hub_');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      return null;
    });
  });

  tearDownAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    safeDeleteDir(tempDir);
  });

  Future<(Directory, SettingsService)> pumpSettingsHub(
    WidgetTester tester, {
    required String lang,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runDir = tempDir.createTempSync('hub_${lang}_');
    final settings = SettingsService(runDir.path);
    await tester.runAsync(() => settings.setLanguage(lang));

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsService>.value(
        value: settings,
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return (runDir, settings);
  }

  group('Redesigned Settings Hub & Modular Sub-pages', () {
    testWidgets('renders compact grouped hub cleanly in Persian without overflow', (WidgetTester tester) async {
      final (runDir, _) = await pumpSettingsHub(tester, lang: 'fa');
      try {
        expect(find.byKey(const Key('settings_nav_sound')), findsOneWidget);
        expect(find.byKey(const Key('settings_nav_telegram')), findsOneWidget);
        expect(find.byKey(const Key('settings_nav_radar')), findsOneWidget);
        expect(find.byKey(const Key('settings_nav_reliability')), findsOneWidget);
        expect(find.byKey(const Key('settings_nav_appearance')), findsOneWidget);
        expect(find.byKey(const Key('settings_nav_language')), findsOneWidget);
        expect(find.byKey(const Key('settings_nav_calendar')), findsOneWidget);
        // Iran Markets switch is hidden in Persian.
        expect(find.byKey(const Key('settings_iran_markets_switch')), findsNothing);

        // Scroll to verify Data & Advanced groups render cleanly.
        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_nav_legal')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('settings_nav_diagnostics')), findsNothing);
        expect(find.byKey(const Key('settings_nav_legal')), findsOneWidget);

        // Secret support unlock: 5 taps on the app version row opens DebugDiagnosticsPage.
        final versionRow = find.byKey(const Key('settings_about_app_version'));
        await tester.scrollUntilVisible(
          versionRow,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        for (var i = 0; i < 4; i++) {
          await tester.tap(versionRow);
          await tester.pump();
        }
        expect(find.byType(DebugDiagnosticsPage), findsNothing);
        await tester.tap(versionRow);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(DebugDiagnosticsPage), findsOneWidget);
      } finally {
        safeDeleteDir(runDir);
      }
    });

    testWidgets('opens AlarmSoundSettingsPage, TelegramSettingsPage, and ReliabilitySettingsPage', (WidgetTester tester) async {
      final (runDir, _) = await pumpSettingsHub(tester, lang: 'en');
      try {
        // 1. Alarm Sound sub-page
        await tester.tap(find.byKey(const Key('settings_nav_sound')));
        await tester.pumpAndSettle();
        expect(find.byType(AlarmSoundSettingsPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // 2. Telegram sub-page
        await tester.tap(find.byKey(const Key('settings_nav_telegram')));
        await tester.pumpAndSettle();
        expect(find.byType(TelegramSettingsPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // 3. Unified 24/7 Reliability & Battery sub-page
        await tester.tap(find.byKey(const Key('settings_nav_reliability')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(ReliabilitySettingsPage), findsOneWidget);
      } finally {
        safeDeleteDir(runDir);
      }
    });

    testWidgets('AppearanceSettingsPage switches theme live and MarketEventsSettingsPage toggles radar', (WidgetTester tester) async {
      final (runDir, settings) = await pumpSettingsHub(tester, lang: 'en');
      try {
        // 1. Appearance sub-page -> pick lightSapphire
        await tester.tap(find.byKey(const Key('settings_nav_appearance')));
        await tester.pumpAndSettle();
        expect(find.byType(AppearanceSettingsPage), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('theme_option_lightSapphire')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('theme_option_lightSapphire')));
        await tester.pump();
        expect(settings.settings.themePalette, AppThemePalette.lightSapphire);

        await tester.pageBack();
        await tester.pumpAndSettle();

        // 2. Market Catalysts Radar sub-page -> toggle banner switch
        await tester.tap(find.byKey(const Key('settings_nav_radar')));
        await tester.pumpAndSettle();
        expect(find.byType(MarketEventsSettingsPage), findsOneWidget);

        final beforeBanner = settings.settings.showMarketEventsBanner;
        await tester.tap(find.byKey(const Key('radar_banner_switch')));
        await tester.pump();
        expect(settings.settings.showMarketEventsBanner, !beforeBanner);

        // 3. Back to hub -> open Legal Disclaimer bottom sheet
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_nav_legal')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('settings_nav_legal')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.gavel_rounded), findsWidgets);

        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      } finally {
        safeDeleteDir(runDir);
      }
    });

    testWidgets('TelegramSettingsPage displays @ANIPriceAlert_bot, opens bot, connects Chat ID without Google sign-in, and disconnects', (WidgetTester tester) async {
      const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
      final List<MethodCall> widgetCalls = <MethodCall>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(widgetChannel, (call) async {
        widgetCalls.add(call);
        if (call.method == 'openTelegramBot') return true;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(widgetChannel, null));

      final (runDir, settings) = await pumpSettingsHub(tester, lang: 'fa');
      try {
        await tester.tap(find.byKey(const Key('settings_nav_telegram')));
        await tester.pumpAndSettle();
        expect(find.byType(TelegramSettingsPage), findsOneWidget);
        expect(find.byKey(const Key('telegram_bot_username_text')), findsOneWidget);
        expect(find.text('@ANIPriceAlert_bot'), findsWidgets);

        // Tap Open Bot button -> verifies native channel receives ANIPriceAlert_bot
        await tester.tap(find.byKey(const Key('telegram_open_bot_button')));
        await tester.pump();
        expect(
          widgetCalls.any((c) =>
              c.method == 'openTelegramBot' &&
              (c.arguments as Map?)?['bot'] == 'ANIPriceAlert_bot'),
          isTrue,
        );

        // Enter valid numeric Chat ID and connect (even though isSignedInWithGoogle is false)
        await tester.enterText(find.byKey(const Key('telegram_chat_id_input')), '987654321');
        await tester.tap(find.byKey(const Key('telegram_save_connect_button')));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();

        expect(settings.settings.isTelegramConnected, isTrue);
        expect(settings.settings.telegramChatId, '987654321');
        expect(find.byKey(const Key('telegram_active_chat_id_text')), findsOneWidget);
        expect(find.byKey(const Key('telegram_disconnect_button')), findsOneWidget);
        expect(find.byKey(const Key('telegram_test_alert_button')), findsOneWidget);

        // Disconnect Telegram
        await tester.tap(find.byKey(const Key('telegram_disconnect_button')));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        expect(settings.settings.isTelegramConnected, isFalse);
      } finally {
        safeDeleteDir(runDir);
      }
    });
  });
}
