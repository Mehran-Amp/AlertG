import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/native_widget_sync_service.dart';
import 'package:bitcoin_checker/core/utils/format_utils.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/exchanges/models/currency_pair.dart';
import 'package:bitcoin_checker/features/notifications/models/notification_log.dart';
import 'package:bitcoin_checker/features/notifications/utils/history_log_presenter.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

void _safeDeleteDir(Directory dir) {
  try {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  } catch (_) {
    // Ignore transient file locks on Windows CI/PC runs
  }
}

AlertRule _makeRule({
  required String uuid,
  required String exchangeId,
  required String baseCurrency,
  required String counterCurrency,
  required String marketSymbol,
  required double currentPrice,
  required double basePrice,
  double? targetPrice,
  double? percent,
  AlertConditionType conditionType = AlertConditionType.priceThreshold,
  AlertDirection direction = AlertDirection.above,
}) {
  return AlertRule(
    uuid: uuid,
    exchangeId: exchangeId,
    pair: CurrencyPair(
      baseCurrency: baseCurrency,
      counterCurrency: counterCurrency,
      marketSymbol: marketSymbol,
    ),
    conditionType: conditionType,
    direction: direction,
    targetPrice: targetPrice,
    percent: percent,
    currentDisplayPrice: currentPrice,
    basePrice: basePrice,
    isActive: true,
    isTriggered: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('persian_digits_test_');
  });

  tearDown(() {
    FormatUtils.resetPriceDigitsConfigForTest();
    NativeWidgetSyncService.setCachedPersianPriceDigits(false);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.example.bitcoin_checker/app_lifecycle'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.example.bitcoin_checker/widget'),
      null,
    );
  });

  tearDownAll(() {
    _safeDeleteDir(tempDir);
  });

  group('FormatUtils Persian price & percentage digits', () {
    test('default unconfigured state preserves English digits for headless unit tests', () {
      expect(
        FormatUtils.formatPrice(94520.5, currencySymbol: 'USDT'),
        '\u202A\$94,520.50\u202C',
      );
      expect(
        FormatUtils.formatPrice(0.00000845, currencySymbol: 'USDT'),
        '\u202A\$0.00000845\u202C',
      );
      expect(FormatUtils.formatPercent(2.45, signed: true), '+2.45%');
    });

    test('converts prices and percentages to Persian digits when lang=fa and switch=ON', () {
      FormatUtils.configurePriceDigits(lang: 'fa', enabled: true);

      // Crypto / US Stocks USD with LTR isolate + , and . preserved
      expect(
        FormatUtils.formatPrice(94520.5, currencySymbol: 'USDT', lang: 'fa'),
        '\u202A\$۹۴,۵۲۰.۵۰\u202C',
      );
      // Micro-cap crypto preserves decimal clarity
      expect(
        FormatUtils.formatPrice(0.00000845, currencySymbol: 'USDT', lang: 'fa'),
        '\u202A\$۰.۰۰۰۰۰۸۴۵\u202C',
      );
      // Scaled market cap (B USD)
      expect(
        FormatUtils.formatScaledCurrencyPrice(2450.37, 'B USD', lang: 'fa'),
        '\u202A\$۲,۴۵۰.۳۷B\u202C',
      );
      // Iran Domestic Toman & Bourse Rial
      expect(
        FormatUtils.formatIranPrice(92500, unit: 'TMN', lang: 'fa'),
        '۹۲,۵۰۰ تومان',
      );
      expect(
        FormatUtils.formatPrice(14250, currencySymbol: 'IRR', lang: 'fa'),
        '۱۴,۲۵۰ ریال',
      );
      // Percentages (signed + unsigned + negative)
      expect(FormatUtils.formatPercent(2.45, signed: true, lang: 'fa'), '+۲.۴۵%');
      expect(FormatUtils.formatPercent(-1.2, signed: true, lang: 'fa'), '-۱.۲۰%');
      expect(FormatUtils.formatPercent(5.0, decimals: 1, lang: 'fa'), '۵.۰%');

      // TextField numeric input helper must NEVER output Persian digits
      expect(FormatUtils.formatInputNumberForUnit(94520.5, 'USDT'), '94520.50');
    });

    test('switches ALL markets (including Iran Domestic) to English digits when switch=OFF', () {
      FormatUtils.configurePriceDigits(lang: 'fa', enabled: false);

      expect(
        FormatUtils.formatPrice(94520.5, currencySymbol: 'USDT', lang: 'fa'),
        '\u202A\$94,520.50\u202C',
      );
      expect(
        FormatUtils.formatIranPrice(92500, unit: 'TMN', lang: 'fa'),
        '92,500 تومان',
      );
      expect(
        FormatUtils.formatPrice(14250, currencySymbol: 'IRR', lang: 'fa'),
        '14,250 ریال',
      );
      expect(FormatUtils.formatPercent(2.45, signed: true, lang: 'fa'), '+2.45%');
    });

    test('always uses English digits when language is not Persian even if switch=ON', () {
      FormatUtils.configurePriceDigits(lang: 'en', enabled: true);

      expect(
        FormatUtils.formatPrice(94520.5, currencySymbol: 'USDT', lang: 'en'),
        '\u202A\$94,520.50\u202C',
      );
      expect(
        FormatUtils.formatIranPrice(92500, unit: 'TMN', lang: 'en'),
        '92,500 IRT',
      );
      expect(FormatUtils.formatPercent(2.45, signed: true, lang: 'en'), '+2.45%');
    });
  });

  group('AppSettings & SettingsService persistence', () {
    test('defaults persianPriceDigits=true and usePersianPriceDigits depends on lang==fa', () {
      const enDefault = AppSettings();
      expect(enDefault.persianPriceDigits, isTrue);
      expect(enDefault.usePersianPriceDigits, isFalse);

      final faOn = enDefault.copyWith(language: 'fa');
      expect(faOn.usePersianPriceDigits, isTrue);

      final faOff = faOn.copyWith(persianPriceDigits: false);
      expect(faOff.usePersianPriceDigits, isFalse);

      final decoded = AppSettings.fromJson(faOff.toJson());
      expect(decoded.language, 'fa');
      expect(decoded.persianPriceDigits, isFalse);
      expect(decoded.usePersianPriceDigits, isFalse);

      // Missing legacy key defaults to true
      final legacyDecoded = AppSettings.fromJson({'language': 'fa'});
      expect(legacyDecoded.persianPriceDigits, isTrue);
      expect(legacyDecoded.usePersianPriceDigits, isTrue);
    });

    test('SettingsService.setPersianPriceDigits updates FormatUtils & NativeWidgetSyncService', () async {
      final runDir = tempDir.createTempSync('svc_digits_');
      try {
        final svc = SettingsService(runDir.path);
        await svc.setLanguage('fa');
        expect(svc.settings.usePersianPriceDigits, isTrue);
        expect(FormatUtils.shouldUsePersianDigits(lang: 'fa'), isTrue);
        expect(NativeWidgetSyncService.currentPersianPriceDigits, isTrue);

        await svc.setPersianPriceDigits(false);
        expect(svc.settings.usePersianPriceDigits, isFalse);
        expect(FormatUtils.shouldUsePersianDigits(lang: 'fa'), isFalse);
        expect(NativeWidgetSyncService.currentPersianPriceDigits, isFalse);

        // Reload from disk verifies persistence
        final reloaded = SettingsService(runDir.path);
        await reloaded.load();
        expect(reloaded.settings.language, 'fa');
        expect(reloaded.settings.persianPriceDigits, isFalse);
        expect(reloaded.settings.usePersianPriceDigits, isFalse);
      } finally {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        _safeDeleteDir(runDir);
      }
    });
  });

  group('NativeWidgetSyncService & HistoryLogPresenter Persian digits', () {
    test('computeRowViewModel localizes prices & percentages while keeping symbols untouched', () {
      final btcRule = _makeRule(
        uuid: 'btc-1',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        currentPrice: 94520.5,
        basePrice: 90000.0,
        targetPrice: 100000.0,
      );
      final pctRule = _makeRule(
        uuid: 'aapl-1',
        exchangeId: 'global_stocks',
        baseCurrency: 'AAPL',
        counterCurrency: 'USD',
        marketSymbol: 'AAPL',
        currentPrice: 215.5,
        basePrice: 220.0,
        percent: 3.5,
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.bothSides,
      );

      final vmFaBtc = NativeWidgetSyncService.computeRowViewModel(
        btcRule,
        persianDigits: true,
      );
      expect(vmFaBtc.symbolTitle, 'BTC/USDT'); // Symbol strictly untouched
      expect(vmFaBtc.sourceLabel, 'Binance'); // Exchange strictly untouched
      expect(vmFaBtc.formattedPrice, '\u202A\$۹۴,۵۲۰.۵۰\u202C');
      expect(vmFaBtc.badgeText, '+۵.۰۲% ▲');
      expect(vmFaBtc.targetText, 'Target: ▲ \$۱۰۰,۰۰۰');

      final vmEnBtc = NativeWidgetSyncService.computeRowViewModel(
        btcRule,
        persianDigits: false,
      );
      expect(vmEnBtc.symbolTitle, 'BTC/USDT');
      expect(vmEnBtc.formattedPrice, '\u202A\$94,520.50\u202C');
      expect(vmEnBtc.badgeText, '+5.02% ▲');

      final vmFaAapl = NativeWidgetSyncService.computeRowViewModel(
        pctRule,
        persianDigits: true,
      );
      expect(vmFaAapl.symbolTitle, 'AAPL');
      expect(vmFaAapl.formattedPrice, '\u202A\$۲۱۵.۵۰\u202C');
      expect(vmFaAapl.badgeText, '-۲.۰۵% ▼');
      expect(vmFaAapl.targetText, 'Target: ±۳.۵%');
    });

    test('syncAlerts transmits authoritative persianDigits & digitsExplicit to native channel', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.example.bitcoin_checker/app_lifecycle'),
        (call) async {
          calls.add(call);
          return true;
        },
      );

      final btcRule = _makeRule(
        uuid: 'btc-sync',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        currentPrice: 94520.5,
        basePrice: 90000.0,
        targetPrice: 100000.0,
      );

      await NativeWidgetSyncService.syncAlerts(
        [btcRule],
        persianDigits: true,
      );

      expect(calls, hasLength(1));
      final args = Map<String, dynamic>.from(calls.first.arguments as Map);
      expect(args['digitsExplicit'], isTrue);
      expect(args['persianDigits'], isTrue);
      final payload = jsonDecode(args['json'] as String) as Map<String, dynamic>;
      expect(payload['persianDigits'], isTrue);
      expect(payload['digitsExplicit'], isTrue);
      final item = (payload['items'] as List).first as Map<String, dynamic>;
      expect(item['symbol'], 'BTC/USDT');
      expect(item['price'], '\u202A\$۹۴,۵۲۰.۵۰\u202C');
      expect(item['badge'], '+۵.۰۲% ▲');
    });

    test('HistoryLogPresenter respects explicit persianDigits=false even in lang=fa', () {
      final log = NotificationLog(
        uuid: 'log-1',
        alertRuleUuid: 'rule-1',
        marketSymbol: 'BTC/USDT',
        exchangeId: 'binance',
        title: 'BTC Alert',
        message: 'Crossed above',
        triggeredPrice: 94520.5,
        previousPrice: 90000.0,
        targetValue: 94000.0,
        counterCurrency: 'USDT',
        conditionType: 'priceThreshold',
        timestamp: DateTime.utc(2026, 6, 1, 12, 0),
      );

      final vmFaOn = HistoryLogPresenter.present(log, lang: 'fa', persianDigits: true);
      expect(vmFaOn.primarySymbol, 'BTC/USDT');
      expect(vmFaOn.formattedTriggeredValue, '\u202A\$۹۴,۵۲۰.۵۰\u202C');
      expect(vmFaOn.formattedMovePercent, '▲ +۵.۰۲%');

      final vmFaOff = HistoryLogPresenter.present(log, lang: 'fa', persianDigits: false);
      expect(vmFaOff.primarySymbol, 'BTC/USDT');
      expect(vmFaOff.formattedTriggeredValue, '\u202A\$94,520.50\u202C');
      expect(vmFaOff.formattedMovePercent, '▲ +5.02%');
    });
  });

  group('SettingsPage Persian Price Digits switch', () {
    testWidgets('visible in Persian (default ON), toggles cleanly, and hidden in English', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('settings_digits_ui_');
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() => settings.setLanguage('fa'));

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

        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_persian_price_digits_switch')),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('settings_persian_price_digits_switch')),
          findsOneWidget,
        );
        expect(settings.settings.persianPriceDigits, isTrue);
        expect(settings.settings.usePersianPriceDigits, isTrue);

        // Tap switch -> turns OFF
        await tester.tap(find.byKey(const Key('settings_persian_price_digits_switch')));
        await tester.pump();
        expect(settings.settings.persianPriceDigits, isFalse);
        expect(settings.settings.usePersianPriceDigits, isFalse);

        // Switch language to English -> Persian digits toggle disappears
        await tester.runAsync(() => settings.setLanguage('en'));
        await tester.pump();
        expect(
          find.byKey(const Key('settings_persian_price_digits_switch')),
          findsNothing,
        );

        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      } finally {
        _safeDeleteDir(runDir);
      }
    });
  });

  group('Localization & Native Kotlin parity checks', () {
    test('all 10 locales define persian_price_digits_title and persian_price_digits_desc', () {
      const langs = ['fa', 'en', 'ar', 'tr', 'de', 'es', 'fr', 'ru', 'zh', 'ckb'];
      for (final lang in langs) {
        final title = AppStrings.get('persian_price_digits_title', lang);
        final desc = AppStrings.get('persian_price_digits_desc', lang);
        expect(title, isNotEmpty, reason: 'Missing title for $lang');
        expect(title, isNot('persian_price_digits_title'), reason: 'Unresolved title for $lang');
        expect(desc, isNotEmpty, reason: 'Missing desc for $lang');
        expect(desc, isNot('persian_price_digits_desc'), reason: 'Unresolved desc for $lang');
      }
    });

    test('Kotlin widget providers & plugin wire authoritative flutter.widget_persian_digits', () {
      final pluginSrc = File(
        'plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt',
      ).readAsStringSync();
      final mainActivitySrc = File(
        'android/app/src/main/kotlin/com/example/bitcoin_checker/MainActivity.kt',
      ).readAsStringSync();
      final providerSrc = File(
        'android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerAppWidgetProvider.kt',
      ).readAsStringSync();

      expect(pluginSrc, contains('flutter.widget_persian_digits'));
      expect(pluginSrc, contains('digitsExplicit'));
      expect(mainActivitySrc, contains('flutter.widget_persian_digits'));
      expect(mainActivitySrc, contains('digitsExplicit'));
      expect(providerSrc, contains('flutter.widget_persian_digits'));
      expect(providerSrc, contains('private fun toPersianDigits'));
    });
  });
}
