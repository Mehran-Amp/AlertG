import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/settings/widgets/first_launch_onboarding_wizard.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('iran_markets_vis_');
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
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('AppSettings.showIranMarkets logic & persistence', () {
    test('always true for Persian (fa), defaults false for non-Persian, opt-in persists via JSON', () {
      const enDefault = AppSettings(language: 'en');
      expect(enDefault.iranMarketsEnabledForNonPersian, isFalse);
      expect(enDefault.showIranMarkets, isFalse);

      const faDefault = AppSettings(language: 'fa');
      expect(faDefault.showIranMarkets, isTrue);

      final enOptIn = enDefault.copyWith(iranMarketsEnabledForNonPersian: true);
      expect(enOptIn.showIranMarkets, isTrue);

      final restored = AppSettings.fromJson(enOptIn.toJson());
      expect(restored.iranMarketsEnabledForNonPersian, isTrue);
      expect(restored.showIranMarkets, isTrue);

      // Backward compatibility: missing field defaults to false.
      final legacy = AppSettings.fromJson({'language': 'en'});
      expect(legacy.iranMarketsEnabledForNonPersian, isFalse);
      expect(legacy.showIranMarkets, isFalse);
    });
  });

  group('FirstLaunchOnboardingWizard Persian note', () {
    testWidgets('shows Iran Markets availability note under Persian language option', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('onboarding_');
      final settings = SettingsService(runDir.path);
      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settings,
            child: const MaterialApp(
              home: Scaffold(body: FirstLaunchOnboardingWizard()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding_fa_iran_markets_note')), findsOneWidget);
        expect(
          find.textContaining('شامل بورس ایران'),
          findsOneWidget,
        );
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });

  group('CreateAlertFlow language-aware Market Chooser & Crypto exchange ordering', () {
    Future<Directory> pumpChooser(
      WidgetTester tester, {
      required String lang,
      bool optInIran = false,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('chooser_${lang}_');
      final registry = ExchangeRegistry();
      final repo = JsonAlertRuleRepository(runDir.path);
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() async {
        await settings.setLanguage(lang);
        await settings.setIranMarketsEnabledForNonPersian(optInIran);
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            home: CreateAlertFlow(registry: registry, repository: repo),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return runDir;
    }

    testWidgets('non-Persian default shows 2 mature global cards and hides Iran Markets', (WidgetTester tester) async {
      final runDir = await pumpChooser(tester, lang: 'en', optInIran: false);
      try {
        expect(find.byKey(const Key('market_card_crypto')), findsOneWidget);
        expect(find.byKey(const Key('market_card_macro')), findsOneWidget);
        expect(find.byKey(const Key('market_card_iran_bourse')), findsNothing);
        expect(find.byKey(const Key('market_card_iran_domestic')), findsNothing);
        expect(find.byKey(const Key('market_section_iran')), findsNothing);

        // Crypto card highlights global exchanges (Binance/OKX), never Tabdeal/Kifpool.
        expect(find.text('Binance'), findsOneWidget);
        expect(find.text('OKX'), findsOneWidget);
        expect(find.textContaining('Tabdeal'), findsNothing);
        expect(find.textContaining('Kifpool'), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets('Persian automatically shows all 4 cards including Iran Bourse & Gold/FX', (WidgetTester tester) async {
      final runDir = await pumpChooser(tester, lang: 'fa', optInIran: false);
      try {
        expect(find.byKey(const Key('market_card_crypto')), findsOneWidget);
        expect(find.byKey(const Key('market_card_macro')), findsOneWidget);
        expect(find.byKey(const Key('market_card_iran_bourse')), findsOneWidget);
        expect(find.byKey(const Key('market_card_iran_domestic')), findsOneWidget);
        expect(find.textContaining('تبدیل'), findsNothing);
        expect(find.textContaining('کیف پول'), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets('non-Persian with opt-in enabled shows all 4 cards', (WidgetTester tester) async {
      final runDir = await pumpChooser(tester, lang: 'en', optInIran: true);
      try {
        expect(find.byKey(const Key('market_card_crypto')), findsOneWidget);
        expect(find.byKey(const Key('market_card_macro')), findsOneWidget);
        expect(find.byKey(const Key('market_card_iran_bourse')), findsOneWidget);
        expect(find.byKey(const Key('market_card_iran_domestic')), findsOneWidget);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets('crypto exchange picker lists Binance/OKX first and Tabdeal/Kifpool at the end',
        (WidgetTester tester) async {
      final runDir = await pumpChooser(tester, lang: 'en', optInIran: false);
      try {
        await tester.tap(find.byKey(const Key('market_card_crypto')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Global Tier-1 exchanges appear at the top.
        expect(find.text('Binance'), findsOneWidget);
        expect(find.text('OKX'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Binance')).dy,
          lessThan(tester.getTopLeft(find.text('OKX')).dy),
        );

        // Scroll to the bottom of the exchange list -> Tabdeal & Kifpool appear at the end.
        await tester.scrollUntilVisible(
          find.text('Kifpool'),
          300,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('Tabdeal'), findsOneWidget);
        expect(find.text('Kifpool'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Tabdeal')).dy,
          lessThan(tester.getTopLeft(find.text('Kifpool')).dy),
        );
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });

  group('SettingsPage Iran Markets toggle visibility', () {
    testWidgets('toggle appears in English and updates setting; hidden in Persian', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('settings_toggle_');
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() => settings.setLanguage('en'));

      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settings,
            child: const MaterialApp(
              home: SettingsPage(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        // Scroll to Section 6 (Language) where the Iran Markets toggle lives.
        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_iran_markets_switch')),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('settings_iran_markets_switch')), findsOneWidget);
        expect(settings.settings.showIranMarkets, isFalse);

        // Toggle ON -> Iran Markets now enabled for non-Persian.
        await tester.tap(find.byKey(const Key('settings_iran_markets_switch')));
        await tester.pump();
        expect(settings.settings.iranMarketsEnabledForNonPersian, isTrue);
        expect(settings.settings.showIranMarkets, isTrue);

        // Switch language to Persian -> toggle is hidden because Persian always includes Iran Markets.
        await tester.runAsync(() => settings.setLanguage('fa'));
        await tester.pump();
        expect(find.byKey(const Key('settings_iran_markets_switch')), findsNothing);
        expect(settings.settings.showIranMarkets, isTrue);

        // Allow pending settings.json disk writes to complete before deleting temp dir (Windows safe).
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });
}
