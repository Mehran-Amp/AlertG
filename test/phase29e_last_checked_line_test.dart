import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_last_checked_helper.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;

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

  group('Phase 29e — formatAlertLastCheckedLine authority unit tests', () {
    test('Bourse (tsetmc) rule uses serverLastCheckedAt and ignores local lastCheckedAt', () {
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
      expect(
        formatAlertLastCheckedLine(withServer, lang: 'fa', now: now),
        'آخرین بررسی ۳ دقیقه پیش',
      );

      // Bourse with serverLastCheckedAt == null and local lastCheckedAt != null -> MUST return null!
      final localOnlyBourse = _makeRule(
        uuid: 'bourse-local-only',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverLastCheckedAt: null,
        lastCheckedAt: now.subtract(const Duration(minutes: 2)),
      );
      expect(
        formatAlertLastCheckedLine(localOnlyBourse, lang: 'fa', now: now),
        isNull,
      );
    });

    test('local-only non-Bourse rule uses local lastCheckedAt', () {
      final localCrypto = _makeRule(
        uuid: 'crypto-local-only',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverLastCheckedAt: null,
        lastCheckedAt: now.subtract(const Duration(minutes: 3)),
      );
      expect(
        formatAlertLastCheckedLine(localCrypto, lang: 'en', now: now),
        'Checked 3 min ago',
      );
    });

    test('both serverLastCheckedAt and lastCheckedAt null returns null', () {
      final neverChecked = _makeRule(
        uuid: 'crypto-never-checked',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverLastCheckedAt: null,
        lastCheckedAt: null,
      );
      expect(
        formatAlertLastCheckedLine(neverChecked, lang: 'en', now: now),
        isNull,
      );
    });

    test('non-Bourse rule picks whichever of serverLastCheckedAt or lastCheckedAt is fresher', () {
      // Stale cached server timestamp (13 min ago) + fresh local check (2 min ago) -> 2 min ago
      final localFresherCrypto = _makeRule(
        uuid: 'crypto-local-fresher',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverLastCheckedAt: now.subtract(const Duration(minutes: 13)),
        lastCheckedAt: now.subtract(const Duration(minutes: 2)),
      );
      expect(
        formatAlertLastCheckedLine(localFresherCrypto, lang: 'fa', now: now),
        'آخرین بررسی ۲ دقیقه پیش',
      );
      expect(
        formatAlertLastCheckedLine(localFresherCrypto, lang: 'en', now: now),
        'Checked 2 min ago',
      );

      // Fresh server timestamp (1 min ago) + older local check (15 min ago) -> 1 min ago
      final serverFresherCrypto = _makeRule(
        uuid: 'crypto-server-fresher',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverLastCheckedAt: now.subtract(const Duration(minutes: 1)),
        lastCheckedAt: now.subtract(const Duration(minutes: 15)),
      );
      expect(
        formatAlertLastCheckedLine(serverFresherCrypto, lang: 'fa', now: now),
        'آخرین بررسی ۱ دقیقه پیش',
      );
      expect(
        formatAlertLastCheckedLine(serverFresherCrypto, lang: 'en', now: now),
        'Checked 1 min ago',
      );
    });
  });
}
