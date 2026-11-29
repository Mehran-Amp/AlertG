import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_last_checked_helper.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_row.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'fa'})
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

AlertRule _makeRule({
  required String uuid,
  required String exchangeId,
  required String baseCurrency,
  required String counterCurrency,
  required String marketSymbol,
  DateTime? serverLastCheckedAt,
  DateTime? lastCheckedAt,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 6000.0,
    basePrice: 5000.0,
    lastCheckedPrice: 5400.0,
    previousPrice: 5000.0,
    serverLastCheckedAt: serverLastCheckedAt,
    lastCheckedAt: lastCheckedAt,
    createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
  );
}

Widget _wrapAlertRow(
  AlertRule rule, {
  required String language,
  required DateTime now,
}) {
  return ChangeNotifierProvider<SettingsService>.value(
    value: _FakeSettingsService(language: language),
    child: MaterialApp(
      home: Directionality(
        textDirection: language == 'fa' ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: AlertRow(
            rule: rule,
            clock: () => now,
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

void main() {
  final now = DateTime.utc(2026, 11, 29, 12, 0, 0);

  group('Phase 29e — formatLastCheckedRelative unit tests (all boundaries)', () {
    test('null returns null', () {
      expect(formatLastCheckedRelative(null, lang: 'en', now: now), isNull);
      expect(formatLastCheckedRelative(null, lang: 'fa', now: now), isNull);
    });

    test('future time (clock skew) formats as just now', () {
      final future = now.add(const Duration(minutes: 5));
      expect(
        formatLastCheckedRelative(future, lang: 'en', now: now),
        'Checked just now',
      );
      expect(
        formatLastCheckedRelative(future, lang: 'fa', now: now),
        'آخرین بررسی لحظاتی پیش',
      );
    });

    test('59 s stays in seconds', () {
      final ts = now.subtract(const Duration(seconds: 59));
      expect(
        formatLastCheckedRelative(ts, lang: 'en', now: now),
        'Checked 59 s ago',
      );
      expect(
        formatLastCheckedRelative(ts, lang: 'fa', now: now),
        'آخرین بررسی ۵۹ ثانیه پیش',
      );
    });

    test('60 s rolls over to 1 min', () {
      final ts = now.subtract(const Duration(seconds: 60));
      expect(
        formatLastCheckedRelative(ts, lang: 'en', now: now),
        'Checked 1 min ago',
      );
      expect(
        formatLastCheckedRelative(ts, lang: 'fa', now: now),
        'آخرین بررسی ۱ دقیقه پیش',
      );
    });

    test('3 min matches exact Persian and English spec copy', () {
      final ts = now.subtract(const Duration(minutes: 3));
      expect(
        formatLastCheckedRelative(ts, lang: 'en', now: now),
        'Checked 3 min ago',
      );
      expect(
        formatLastCheckedRelative(ts, lang: 'fa', now: now),
        'آخرین بررسی ۳ دقیقه پیش',
      );
    });

    test('59 min stays in minutes', () {
      final ts = now.subtract(const Duration(minutes: 59));
      expect(
        formatLastCheckedRelative(ts, lang: 'en', now: now),
        'Checked 59 min ago',
      );
      expect(
        formatLastCheckedRelative(ts, lang: 'fa', now: now),
        'آخرین بررسی ۵۹ دقیقه پیش',
      );
    });

    test('23 h stays in hours', () {
      final ts = now.subtract(const Duration(hours: 23));
      expect(
        formatLastCheckedRelative(ts, lang: 'en', now: now),
        'Checked 23 h ago',
      );
      expect(
        formatLastCheckedRelative(ts, lang: 'fa', now: now),
        'آخرین بررسی ۲۳ ساعت پیش',
      );
    });

    test('2 d formats in days', () {
      final ts = now.subtract(const Duration(days: 2));
      expect(
        formatLastCheckedRelative(ts, lang: 'en', now: now),
        'Checked 2 d ago',
      );
      expect(
        formatLastCheckedRelative(ts, lang: 'fa', now: now),
        'آخرین بررسی ۲ روز پیش',
      );
    });
  });

  group('Phase 29e — AlertRow last-checked widget tests', () {
    void setPhoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(430, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('Bourse (tsetmc) rule uses serverLastCheckedAt and ignores local lastCheckedAt',
        (tester) async {
      setPhoneViewport(tester);

      // Server checked 3 min ago, local checked 10 s ago -> MUST use server (3 min).
      final withServer = _makeRule(
        uuid: 'bourse-server-ts',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverLastCheckedAt: now.subtract(const Duration(minutes: 3)),
        lastCheckedAt: now.subtract(const Duration(seconds: 10)),
      );
      await tester.pumpWidget(_wrapAlertRow(withServer, language: 'fa', now: now));
      expect(tester.takeException(), isNull);
      final lineFinder = find.byKey(const Key('alert_row_last_checked'));
      expect(lineFinder, findsOneWidget);
      expect(tester.widget<Text>(lineFinder).data, 'آخرین بررسی ۳ دقیقه پیش');

      // Bourse with serverLastCheckedAt == null and local lastCheckedAt != null -> MUST hide line!
      final localOnlyBourse = _makeRule(
        uuid: 'bourse-local-only',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverLastCheckedAt: null,
        lastCheckedAt: now.subtract(const Duration(minutes: 2)),
      );
      await tester.pumpWidget(_wrapAlertRow(localOnlyBourse, language: 'fa', now: now));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_row_last_checked')), findsNothing);
    });

    testWidgets('local-only non-Bourse rule uses local lastCheckedAt',
        (tester) async {
      setPhoneViewport(tester);

      final localCrypto = _makeRule(
        uuid: 'crypto-local-only',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverLastCheckedAt: null,
        lastCheckedAt: now.subtract(const Duration(minutes: 3)),
      );
      await tester.pumpWidget(_wrapAlertRow(localCrypto, language: 'en', now: now));
      expect(tester.takeException(), isNull);
      final lineFinder = find.byKey(const Key('alert_row_last_checked'));
      expect(lineFinder, findsOneWidget);
      expect(tester.widget<Text>(lineFinder).data, 'Checked 3 min ago');
    });

    testWidgets('both serverLastCheckedAt and lastCheckedAt null hides the line',
        (tester) async {
      setPhoneViewport(tester);

      final neverChecked = _makeRule(
        uuid: 'crypto-never-checked',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverLastCheckedAt: null,
        lastCheckedAt: null,
      );
      await tester.pumpWidget(_wrapAlertRow(neverChecked, language: 'en', now: now));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_row_last_checked')), findsNothing);
    });
  });
}
