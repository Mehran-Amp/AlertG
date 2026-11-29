import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_row.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

/// Phase 29b safety net: pins the CURRENT AlertRow output for crypto, stock,
/// and Iranian Bourse (`tsetmc`) rules — key texts, existing widget keys
/// (`Key(rule.uuid)`, `alert_row_volume_ratio`, `alert_row_volume_progress`),
/// and zero layout overflow across light and dark themes.
class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'en'})
      : _fakeSettings = AppSettings(language: language),
        super('');

  @override
  AppSettings get settings => _fakeSettings;

  @override
  Future<void> updateSettings(AppSettings newSettings) async {
    _fakeSettings = newSettings;
    notifyListeners();
  }
}

Widget _wrapAlertRow(
  AlertRule rule, {
  String language = 'en',
  Brightness brightness = Brightness.light,
}) {
  final isRtl = language == 'fa' || language == 'ar' || language == 'ckb';
  return ChangeNotifierProvider<SettingsService>.value(
    value: _FakeSettingsService(language: language),
    child: MaterialApp(
      theme: brightness == Brightness.dark
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true),
      home: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: AlertRow(
            rule: rule,
            onToggle: (_) {},
            onSwipeDelete: () {},
            onRearm: () {},
            onDuplicate: () {},
            onEdit: () {},
            onExport: () {},
          ),
        ),
      ),
    ),
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(430, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

AlertRule _cryptoRule({bool isActive = true}) {
  return AlertRule(
    uuid: 'pin-crypto-btc',
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTCUSDT',
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 100000.0,
    basePrice: 90000.0,
    lastCheckedPrice: 95000.0,
    previousPrice: 90000.0,
    customNote: 'Breakout watch',
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

AlertRule _stockRule({bool isActive = true}) {
  return AlertRule(
    uuid: 'pin-stock-aapl',
    baseCurrency: 'AAPL',
    counterCurrency: 'USD',
    marketSymbol: 'AAPL',
    exchangeId: 'global_stocks',
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 250.0,
    basePrice: 200.0,
    lastCheckedPrice: 225.0,
    previousPrice: 220.0,
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

AlertRule _boursePriceRule({bool isActive = true}) {
  return AlertRule(
    uuid: 'pin-bourse-price',
    baseCurrency: 'فولاد',
    counterCurrency: 'IRR',
    marketSymbol: '46348559193224090',
    exchangeId: bourseExchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 6000.0,
    basePrice: 5000.0,
    lastCheckedPrice: 5400.0,
    previousPrice: 5000.0,
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

AlertRule _bourseVolumeRule({double? currentVolume = 3500000.0}) {
  return AlertRule(
    uuid: 'pin-bourse-volume',
    baseCurrency: 'توریل',
    counterCurrency: 'IRR',
    marketSymbol: '35425587644337450',
    exchangeId: bourseExchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.volumeAbove,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 10000000.0,
    basePrice: 4900.0,
    lastCheckedPrice: 5000.0,
    currentVolume: currentVolume,
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

void main() {
  group('Phase 29b — AlertRow baseline pin tests', () {
    testWidgets('pins crypto AlertRow texts, progress, keys and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _cryptoRule();

      await tester.pumpWidget(_wrapAlertRow(rule, language: 'en'));
      expect(tester.takeException(), isNull);

      expect(find.byKey(Key(rule.uuid)), findsOneWidget);
      expect(find.text('BTC / USDT'), findsOneWidget);
      expect(find.text('BINANCE'), findsOneWidget);
      expect(find.text('Bitcoin'), findsOneWidget);
      expect(find.text('\u202A\$95,000\u202C'), findsOneWidget);
      expect(find.text('+5.56%'), findsOneWidget);
      expect(
        find.text('Price crosses ABOVE \u202A\$100,000\u202C'),
        findsOneWidget,
      );
      expect(find.text('95%'), findsOneWidget);
      expect(find.text('Breakout watch'), findsOneWidget);
      expect(find.text('Snd'), findsOneWidget);
      expect(find.text('Vib'), findsOneWidget);
      expect(find.text('TTS'), findsOneWidget);
      expect(find.text('60s'), findsOneWidget);

      final barFinder = find.byType(LinearProgressIndicator);
      expect(barFinder, findsOneWidget);
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.95, 1e-6),
      );
      expect(find.byKey(const Key('alert_row_volume_ratio')), findsNothing);
      expect(find.byKey(const Key('alert_row_volume_progress')), findsNothing);
    });

    testWidgets('pins stock AlertRow texts, progress, keys and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _stockRule();

      await tester.pumpWidget(_wrapAlertRow(rule, language: 'en'));
      expect(tester.takeException(), isNull);

      expect(find.byKey(Key(rule.uuid)), findsOneWidget);
      expect(find.text('AAPL / USD'), findsOneWidget);
      expect(find.text('GLOBAL_STOCKS'), findsOneWidget);
      expect(find.text('Apple Inc.'), findsOneWidget);
      expect(find.text('\u202A\$225\u202C'), findsOneWidget);
      expect(find.text('+2.27%'), findsOneWidget);
      expect(
        find.text('Price crosses ABOVE \u202A\$250\u202C'),
        findsOneWidget,
      );
      expect(find.text('90%'), findsOneWidget);
      expect(find.text('Snd'), findsOneWidget);
      expect(find.text('Vib'), findsOneWidget);
      expect(find.text('TTS'), findsOneWidget);
      expect(find.text('180s'), findsOneWidget);

      final barFinder = find.byType(LinearProgressIndicator);
      expect(barFinder, findsOneWidget);
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.90, 1e-6),
      );
      expect(find.byKey(const Key('alert_row_volume_ratio')), findsNothing);
      expect(find.byKey(const Key('alert_row_volume_progress')), findsNothing);
    });

    testWidgets(
        'pins Bourse (tsetmc) price AlertRow Persian texts, keys and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _boursePriceRule();

      await tester.pumpWidget(_wrapAlertRow(rule, language: 'fa'));
      expect(tester.takeException(), isNull);

      expect(find.byKey(Key(rule.uuid)), findsOneWidget);
      expect(find.text('فولاد / IRR'), findsOneWidget);
      expect(find.text('TSETMC'), findsOneWidget);
      expect(find.text('۵,۴۰۰ ریال', findRichText: true), findsOneWidget);
      expect(find.text('+8.00%'), findsOneWidget);
      expect(find.text('عبور قیمت به بالاتر از ۶٬۰۰۰ ریال'), findsOneWidget);
      expect(find.text('90%'), findsOneWidget);
      expect(find.text('Snd'), findsOneWidget);
      expect(find.text('Vib'), findsOneWidget);
      expect(find.text('TTS'), findsOneWidget);
      expect(find.text('180s'), findsOneWidget);

      final barFinder = find.byType(LinearProgressIndicator);
      expect(barFinder, findsOneWidget);
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.90, 1e-6),
      );
      expect(find.byKey(const Key('alert_row_volume_ratio')), findsNothing);
      expect(find.byKey(const Key('alert_row_volume_progress')), findsNothing);
    });

    testWidgets(
        'pins Bourse (tsetmc) volumeAbove AlertRow keys alert_row_volume_ratio and alert_row_volume_progress',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _bourseVolumeRule(currentVolume: 3500000.0);

      await tester.pumpWidget(_wrapAlertRow(rule, language: 'fa'));
      expect(tester.takeException(), isNull);

      expect(find.byKey(Key(rule.uuid)), findsOneWidget);
      expect(find.text('توریل / IRR'), findsOneWidget);
      expect(find.text('TSETMC'), findsOneWidget);
      expect(find.text('حجم معاملات امروز ≥ ۱۰٬۰۰۰٬۰۰۰ سهم'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);

      final ratioFinder = find.byKey(const Key('alert_row_volume_ratio'));
      expect(ratioFinder, findsOneWidget);
      expect(
        tester.widget<Text>(ratioFinder).data,
        '۳٬۵۰۰٬۰۰۰ / ۱۰٬۰۰۰٬۰۰۰ سهم',
      );

      final progressFinder = find.byKey(const Key('alert_row_volume_progress'));
      expect(progressFinder, findsOneWidget);
      expect(
        tester.widget<LinearProgressIndicator>(progressFinder).value,
        closeTo(0.35, 1e-6),
      );
    });

    testWidgets(
        'pins inactive state and zero overflow across light and dark themes for all three markets',
        (tester) async {
      _setPhoneViewport(tester);

      final inactiveBourse = _boursePriceRule(isActive: false);
      await tester.pumpWidget(
        _wrapAlertRow(
          inactiveBourse,
          language: 'fa',
          brightness: Brightness.dark,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('غیرفعال'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.descendant(
                of: find.byType(AlertRow),
                matching: find.byType(AnimatedOpacity),
              ),
            )
            .opacity,
        0.65,
      );

      for (final brightness in [Brightness.light, Brightness.dark]) {
        for (final entry in [
          (_cryptoRule(), 'en'),
          (_stockRule(), 'en'),
          (_boursePriceRule(), 'fa'),
          (_bourseVolumeRule(), 'fa'),
        ]) {
          await tester.pumpWidget(
            _wrapAlertRow(
              entry.$1,
              language: entry.$2,
              brightness: brightness,
            ),
          );
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
