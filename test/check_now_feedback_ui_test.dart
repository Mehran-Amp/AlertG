import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/watchlist/utils/check_now_feedback_helper.dart';

AlertRule _sampleRule({
  String exchangeId = ExchangeRegistry.globalStocksId,
  String base = 'EUR/USD',
  String counter = 'USD',
  String? nextOpenFa,
}) {
  return AlertRule(
    uuid: 'test-rule-1',
    baseCurrency: base,
    counterCurrency: counter,
    marketSymbol: 'EURUSD=X',
    exchangeId: exchangeId,
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 1.2,
    basePrice: 1.05,
    lastCheckedPrice: 1.08,
    isActive: true,
    createdAt: DateTime.utc(2026, 12, 2),
    serverMarketOpen: false,
    serverMarketNextOpenFa: nextOpenFa,
  );
}

void main() {
  group('CheckNowFeedbackHelper — reading durations & 10-language localization', () {
    test('durations give comfortable reading time for all outcomes', () {
      expect(
        CheckNowFeedbackHelper.durationFor(CheckOutcome.ok).inSeconds,
        greaterThanOrEqualTo(4),
      );
      expect(
        CheckNowFeedbackHelper.durationFor(CheckOutcome.marketClosed).inSeconds,
        greaterThanOrEqualTo(6),
      );
      expect(
        CheckNowFeedbackHelper.durationFor(CheckOutcome.serverManaged).inSeconds,
        greaterThanOrEqualTo(5),
      );
      expect(
        CheckNowFeedbackHelper.durationFor(CheckOutcome.unavailable).inSeconds,
        greaterThanOrEqualTo(5),
      );
      expect(
        CheckNowFeedbackHelper.durationFor(CheckOutcome.offline).inSeconds,
        greaterThanOrEqualTo(5),
      );
    });

    test('preserves exact server Persian next_open_fa in Persian (fa) when device is in Iran (UTC+03:30)', () {
      const sample = 'جلسه بعدی: شنبه ساعت ۰۹:۰۰';
      const tehranOffset = Duration(hours: 3, minutes: 30);
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          sample,
          'fa',
          localOffsetOverride: tehranOffset,
        ),
        equals(sample),
      );
    });

    test('converts server schedules to user local timezone (e.g. Canada EST/PST and Europe) in Persian and all other languages', () {
      const torontoOffset = Duration(hours: -5); // EST (UTC-05:00)
      const vancouverOffset = Duration(hours: -8); // PST (UTC-08:00)
      const berlinOffset = Duration(hours: 1); // CET (UTC+01:00)

      // 1. US Stocks next open: Monday 18:00 Tehran (UTC+03:30) -> Monday 09:30 Toronto (UTC-05:00)
      const usStocksFa = 'جلسه بعدی: دوشنبه ساعت ۱۸:۰۰ به وقت ایران';
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          usStocksFa,
          'en',
          localOffsetOverride: torontoOffset,
        ),
        equals('Next session: Monday 09:30 (UTC-05:00)'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          usStocksFa,
          'fa',
          localOffsetOverride: torontoOffset,
        ),
        equals('جلسه بعدی: دوشنبه ساعت ۰۹:۳۰ (UTC-05:00)'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          usStocksFa,
          'fr',
          localOffsetOverride: torontoOffset,
        ),
        equals('Prochaine séance : Lundi 09:30 (UTC-05:00)'),
      );

      // 2. Day-boundary rollover: Saturday 09:00 Tehran (UTC+03:30) -> Friday 21:30 Vancouver (UTC-08:00)
      const bourseFa = 'جلسه بعدی: شنبه ساعت ۰۹:۰۰';
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          bourseFa,
          'en',
          localOffsetOverride: vancouverOffset,
        ),
        equals('Next session: Friday 21:30 (UTC-08:00)'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          bourseFa,
          'fa',
          localOffsetOverride: vancouverOffset,
        ),
        equals('جلسه بعدی: جمعه ساعت ۲۱:۳۰ (UTC-08:00)'),
      );

      // 3. Central Europe (UTC+01:00): Sunday 21:30 Tehran -> Sunday 19:00 Berlin
      const forexFa = 'یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)';
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          forexFa,
          'de',
          localOffsetOverride: berlinOffset,
        ),
        equals('Sonntag 19:00 (UTC+01:00)'),
      );
    });

    test('localizes all server calendar next_open_fa templates across all 9 non-Persian languages without leaking Persian text', () {
      const tehranOffset = Duration(hours: 3, minutes: 30);
      const torontoOffset = Duration(hours: -5);
      final serverSamples = [
        'جلسه بعدی: شنبه ساعت ۰۹:۰۰',
        'جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد',
        'یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)',
        'جلسه بعدی: دوشنبه ساعت ۱۸:۰۰ به وقت ایران',
        'دوشنبه ۰۰:۳۰ بامداد',
        'انتشار دوره‌ای ماهانه/هفتگی بر اساس تقویم FRED',
      ];

      for (final offset in [tehranOffset, torontoOffset]) {
        for (final lang in AppStrings.supportedLanguages) {
          if (lang == 'fa') continue;
          for (final raw in serverSamples) {
            final localized = CheckNowFeedbackHelper.localizeMarketNextOpen(
              raw,
              lang,
              localOffsetOverride: offset,
            );
            expect(
              localized,
              isNotNull,
              reason: 'Expected non-null localization for "$raw" in "$lang"',
            );
            expect(localized!.trim(), isNotEmpty);
            // Persian-specific words/digits must never leak into non-Persian locales
            expect(
              localized.contains('جلسه بعدی'),
              isFalse,
              reason: 'Raw Persian prefix leaked into "$lang": $localized',
            );
            expect(
              RegExp(r'[۰-۹]').hasMatch(localized),
              isFalse,
              reason: 'Persian digits leaked into "$lang": $localized',
            );
          }
        }
      }

      // Exact spot checks for English & Arabic when in Tehran (UTC+03:30)
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          'جلسه بعدی: شنبه ساعت ۰۹:۰۰',
          'en',
          localOffsetOverride: tehranOffset,
        ),
        equals('Next session: Saturday 09:00'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          'جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد',
          'en',
          localOffsetOverride: tehranOffset,
        ),
        equals('Next session: next business day 08:30'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          'یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)',
          'en',
          localOffsetOverride: tehranOffset,
        ),
        equals('Sunday 21:30 IRST (17:00 ET)'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(
          'جلسه بعدی: شنبه ساعت ۰۹:۰۰',
          'ar',
          localOffsetOverride: tehranOffset,
        ),
        equals('الجلسة القادمة: السبت 09:00'),
      );
    });

    test('omits unknown untranslatable Persian text in non-Persian languages instead of leaking raw Persian', () {
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen('پیام ناشناخته فارسی', 'en'),
        isNull,
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen('پیام ناشناخته فارسی', 'fa'),
        equals('پیام ناشناخته فارسی'),
      );
    });
  });

  group('CheckNowFeedbackHelper — RTL/LTR SnackBar UI & dismiss interaction', () {
    testWidgets('renders RTL Directionality, title, localized message, and dismiss button for fa and ar', (tester) async {
      final rule = _sampleRule(nextOpenFa: 'جلسه بعدی: شنبه ساعت ۰۹:۰۰');

      for (final rtlLang in ['fa', 'ar', 'ckb']) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('app_$rtlLang'),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CheckNowFeedbackHelper.buildCheckNowSnackBar(
                        context: context,
                        outcome: CheckOutcome.marketClosed,
                        rule: rule,
                        lang: rtlLang,
                      ),
                    );
                  },
                  child: const Text('Trigger'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final cardFinder = find.byKey(const Key('check_now_feedback_marketClosed'));
        expect(cardFinder, findsOneWidget);
        expect(
          Directionality.of(tester.element(cardFinder)),
          TextDirection.rtl,
          reason: '$rtlLang must render RTL',
        );

        expect(find.text(AppStrings.get('check_now_title_closed', rtlLang)), findsOneWidget);
        expect(find.byKey(const Key('check_now_snackbar_close')), findsOneWidget);

        // Tap close button to dismiss cleanly
        await tester.tap(find.byKey(const Key('check_now_snackbar_close')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(cardFinder, findsNothing);
      }
    });

    testWidgets('renders LTR Directionality and device-local English next-open for en', (tester) async {
      final rule = _sampleRule(nextOpenFa: 'جلسه بعدی: شنبه ساعت ۰۹:۰۰');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CheckNowFeedbackHelper.buildCheckNowSnackBar(
                      context: context,
                      outcome: CheckOutcome.marketClosed,
                      rule: rule,
                      lang: 'en',
                    ),
                  );
                },
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final cardFinder = find.byKey(const Key('check_now_feedback_marketClosed'));
      expect(cardFinder, findsOneWidget);
      expect(Directionality.of(tester.element(cardFinder)), TextDirection.ltr);

      expect(find.text('Market Closed'), findsOneWidget);
      final expectedLocalSchedule = CheckNowFeedbackHelper.localizeMarketNextOpen(
        'جلسه بعدی: شنبه ساعت ۰۹:۰۰',
        'en',
      );
      expect(
        find.text('Market is closed; $expectedLocalSchedule'),
        findsOneWidget,
      );
    });
  });

  group('Phase M1 — Tehran Bourse (CheckOutcome.serverManaged) 4-state messages', () {
    setUp(() {
      ServerAlertService.resetServerStatusRefreshForTesting();
    });

    tearDown(() {
      ServerAlertService.resetServerStatusRefreshForTesting();
    });

    AlertRule bourseRule({
      bool? serverMarketOpen,
      String? serverMarketState,
      DateTime? serverLastCheckedAt,
      DateTime? lastCheckedAt,
      int? serverMarketNextOpenUtc,
      String? serverMarketNextOpenFa,
      int? serverNowUtc,
    }) {
      return AlertRule(
        uuid: 'm1-bourse-rule',
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        exchangeId: bourseExchangeId,
        checkIntervalSeconds: 180,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        triggerMode: TriggerMode.oneShot,
        targetPrice: 6000,
        basePrice: 5500,
        lastCheckedPrice: 5700,
        isActive: true,
        createdAt: DateTime.utc(2026, 12, 1),
        serverMarketOpen: serverMarketOpen,
        serverMarketState: serverMarketState,
        serverLastCheckedAt: serverLastCheckedAt,
        lastCheckedAt: lastCheckedAt,
        serverMarketNextOpenUtc: serverMarketNextOpenUtc,
        serverMarketNextOpenFa: serverMarketNextOpenFa,
        serverNowUtc: serverNowUtc,
      );
    }

    test('1. Open & fresh: shows open status + Tehran HH:MM respecting persianDigits toggle', () {
      // Saturday 2026-12-05 06:45 UTC = 10:15 Tehran (UTC+03:30)
      final nowUtc = DateTime.utc(2026, 12, 5, 6, 45);
      final checkedAtUtc = DateTime.utc(2026, 12, 5, 6, 42); // 10:12 Tehran, 3m ago (fresh)
      final rule = bourseRule(
        serverMarketOpen: true,
        serverMarketState: 'OPEN',
        serverLastCheckedAt: checkedAtUtc,
      );

      final msgFaDigits = CheckNowFeedbackHelper.buildMessage(
        outcome: CheckOutcome.serverManaged,
        rule: rule,
        lang: 'fa',
        now: nowUtc,
        persianDigits: true,
      );
      expect(msgFaDigits, 'بازار باز است و قیمت به‌روز است · آخرین بررسی ۱۰:۱۲');

      final msgLatinDigits = CheckNowFeedbackHelper.buildMessage(
        outcome: CheckOutcome.serverManaged,
        rule: rule,
        lang: 'fa',
        now: nowUtc,
        persianDigits: false,
      );
      expect(msgLatinDigits, 'بازار باز است و قیمت به‌روز است · آخرین بررسی 10:12');

      final msgEn = CheckNowFeedbackHelper.buildMessage(
        outcome: CheckOutcome.serverManaged,
        rule: rule,
        lang: 'en',
        now: nowUtc,
        persianDigits: false,
      );
      expect(msgEn, 'Market is open and price is up to date · Last checked 10:12');

      // Falls back gracefully without HH:MM if never checked yet, and also supports rule.lastCheckedAt
      final ruleNoTimestamp = bourseRule(
        serverMarketOpen: true,
        serverMarketState: 'OPEN',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: ruleNoTimestamp,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
        ),
        'بازار باز است و قیمت به‌روز است',
      );

      final ruleWithLocalChecked = bourseRule(
        serverMarketOpen: true,
        serverMarketState: 'OPEN',
        lastCheckedAt: checkedAtUtc,
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: ruleWithLocalChecked,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
        ),
        'بازار باز است و قیمت به‌روز است · آخرین بررسی ۱۰:۱۲',
      );
    });

    test('2. Open & stale: detects server market_state=STALE (even with serverMarketOpen=false) and >10m age', () {
      final nowUtc = DateTime.utc(2026, 12, 5, 7, 0);

      // Case 2a: Server calendar.py returns (False, 'STALE') during Bourse hours when feed_fresh=False
      final serverStaleRule = bourseRule(
        serverMarketOpen: false,
        serverMarketState: 'STALE',
        serverLastCheckedAt: nowUtc.subtract(const Duration(minutes: 2)),
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: serverStaleRule,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
        ),
        'بازار باز است، ولی داده‌ی بورس چند دقیقه به‌روز نشده',
      );

      // Case 2b: Open market with serverLastCheckedAt older than 10 minutes
      final agedStaleRule = bourseRule(
        serverMarketOpen: true,
        serverMarketState: 'OPEN',
        serverLastCheckedAt: nowUtc.subtract(const Duration(minutes: 11)),
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: agedStaleRule,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
        ),
        'بازار باز است، ولی داده‌ی بورس چند دقیقه به‌روز نشده',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: agedStaleRule,
          lang: 'en',
          now: nowUtc,
          persianDigits: false,
        ),
        'Market is open, but Bourse data has not updated for a few minutes.',
      );
    });

    test('3. Closed: shows closed status with Tehran countdown or localized schedule fallback', () {
      // Thursday 2026-12-03 00:30 UTC -> Saturday 2026-12-05 05:30 UTC (Saturday 09:00 Tehran) = 2d 5h
      final nowUtc = DateTime.utc(2026, 12, 3, 0, 30);
      final nextOpenUtc = DateTime.utc(2026, 12, 5, 5, 30);

      final closedWithCountdown = bourseRule(
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenUtc: nextOpenUtc.millisecondsSinceEpoch ~/ 1000,
        serverNowUtc: nowUtc.millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: closedWithCountdown,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
          localOffsetOverride: const Duration(hours: -5),
        ),
        'بازار بسته است؛ در ۲d ۵h دیگر · شنبه ۰۹:۰۰ تهران',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: closedWithCountdown,
          lang: 'fa',
          now: nowUtc,
          persianDigits: false,
          localOffsetOverride: const Duration(hours: -5),
        ),
        'بازار بسته است؛ در 2d 5h دیگر · شنبه 09:00 تهران',
      );

      // Missing serverMarketNextOpenUtc -> falls back to localized serverMarketNextOpenFa
      final closedFallbackOnly = bourseRule(
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenFa: 'جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: closedFallbackOnly,
          lang: 'fa',
          now: nowUtc,
          localOffsetOverride: const Duration(minutes: 210),
        ),
        'بازار بسته است؛ جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد',
      );

      // Neither schedule field present -> clean bare closed message
      final bareClosed = bourseRule(
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: bareClosed,
          lang: 'fa',
          now: nowUtc,
        ),
        'بازار بسته است',
      );
    });

    test('4. Unknown: shows try-shortly message when market_open and market_state are null or unrecognized', () {
      final nowUtc = DateTime.utc(2026, 12, 5, 7, 0);

      final unknownNullRule = bourseRule(
        serverMarketOpen: null,
        serverMarketState: null,
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: unknownNullRule,
          lang: 'fa',
          now: nowUtc,
        ),
        'وضعیت بازار هنوز از سرور نرسیده؛ چند لحظه بعد دوباره امتحان کنید',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.serverManaged,
          rule: unknownNullRule,
          lang: 'en',
          now: nowUtc,
        ),
        'Market status has not arrived from the server yet; please try again shortly.',
      );
    });

    test('Tehran Bourse ok and marketClosed legacy behavior stays unchanged', () {
      final bourseClosed = bourseRule(
        serverMarketOpen: false,
        serverMarketNextOpenFa: 'جلسه بعدی: شنبه ساعت ۰۹:۰۰',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: bourseClosed,
          lang: 'fa',
        ),
        '${AppStrings.get('check_price_done', 'fa')}${bourseClosed.pair.displayName}',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: bourseClosed,
          lang: 'fa',
          localOffsetOverride: const Duration(minutes: 210),
        ),
        'بازار بسته است؛ آخرین قیمت نگه داشته شد (جلسه بعدی: شنبه ساعت ۰۹:۰۰)',
      );
    });
  });

  group('Phase M2 — Global & Crypto unified Check Now messages', () {
    AlertRule makeRule({
      required String exchangeId,
      String base = 'AAPL',
      String counter = 'USD',
      String marketSymbol = 'AAPL',
      bool? serverMarketOpen,
      String? serverMarketState,
      DateTime? lastCheckedAt,
      DateTime? serverLastCheckedAt,
      int? serverMarketNextOpenUtc,
      String? serverMarketNextOpenFa,
      int? serverNowUtc,
    }) {
      return AlertRule(
        uuid: 'm2-$exchangeId-$marketSymbol',
        baseCurrency: base,
        counterCurrency: counter,
        marketSymbol: marketSymbol,
        exchangeId: exchangeId,
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        triggerMode: TriggerMode.oneShot,
        targetPrice: 250,
        basePrice: 200,
        lastCheckedPrice: 220,
        isActive: true,
        createdAt: DateTime.utc(2026, 12, 1),
        serverMarketOpen: serverMarketOpen,
        serverMarketState: serverMarketState,
        lastCheckedAt: lastCheckedAt,
        serverLastCheckedAt: serverLastCheckedAt,
        serverMarketNextOpenUtc: serverMarketNextOpenUtc,
        serverMarketNextOpenFa: serverMarketNextOpenFa,
        serverNowUtc: serverNowUtc,
      );
    }

    test('1. Open & fresh: US stock (REGULAR), Forex (REGULAR), Gold (OPEN) show local HH:MM respecting persianDigits', () {
      // 15:30 UTC -> 19:00 Tehran (UTC+03:30) -> 10:30 Toronto (UTC-05:00)
      final checkedUtc = DateTime.utc(2026, 12, 3, 15, 30);
      final stockRule = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'AAPL',
        marketSymbol: 'AAPL',
        serverMarketOpen: true,
        serverMarketState: 'REGULAR',
        lastCheckedAt: checkedUtc,
      );
      final forexRule = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'EUR/USD',
        marketSymbol: 'EURUSD=X',
        serverMarketOpen: true,
        serverMarketState: 'REGULAR',
        lastCheckedAt: checkedUtc,
      );
      final goldRule = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'GOLD',
        marketSymbol: 'GC=F',
        serverMarketOpen: true,
        serverMarketState: 'OPEN',
        lastCheckedAt: checkedUtc,
      );

      for (final rule in [stockRule, forexRule, goldRule]) {
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.ok,
            rule: rule,
            lang: 'fa',
            now: checkedUtc,
            persianDigits: true,
            localOffsetOverride: const Duration(hours: 3, minutes: 30),
          ),
          'بازار باز است و قیمت به‌روز است · آخرین بررسی ۱۹:۰۰',
        );
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.ok,
            rule: rule,
            lang: 'fa',
            now: checkedUtc,
            persianDigits: false,
            localOffsetOverride: const Duration(hours: -5),
          ),
          'بازار باز است و قیمت به‌روز است · آخرین بررسی 10:30',
        );
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.ok,
            rule: rule,
            lang: 'en',
            now: checkedUtc,
            persianDigits: false,
            localOffsetOverride: const Duration(hours: -5),
          ),
          'Market is open and price is up to date · Last checked 10:30',
        );
      }

      // Without any timestamp or `now`, falls back cleanly without HH:MM
      final stockNoTime = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'NVDA',
        marketSymbol: 'NVDA',
        serverMarketOpen: true,
        serverMarketState: 'REGULAR',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: stockNoTime,
          lang: 'fa',
        ),
        'بازار باز است و قیمت به‌روز است',
      );
    });

    test('2/3. Closed: handles CLOSED, WEEKEND_CLOSED, DAILY_BREAK with countdown, next_open_fa fallback, and bare closed', () {
      final nowUtc = DateTime.utc(2026, 12, 5, 9, 30); // Sat 09:30 UTC
      final nextOpenUtc = DateTime.utc(2026, 12, 7, 14, 30); // Mon 14:30 UTC (2d 5h; 09:30 at UTC-05:00, 18:00 at UTC+03:30)

      final closedStock = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'AAPL',
        marketSymbol: 'AAPL',
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenUtc: nextOpenUtc.millisecondsSinceEpoch ~/ 1000,
        serverNowUtc: nowUtc.millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: closedStock,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
          localOffsetOverride: const Duration(hours: 3, minutes: 30),
        ),
        'بازار بسته است؛ در ۲d ۵h دیگر · دوشنبه ۱۸:۰۰',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: closedStock,
          lang: 'en',
          now: nowUtc,
          persianDigits: false,
          localOffsetOverride: const Duration(hours: -5),
        ),
        'Market is closed; in 2d 5h · Monday 09:30',
      );

      // Forex WEEKEND_CLOSED & Commodity DAILY_BREAK with serverMarketNextOpenFa fallback
      final weekendForex = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'EUR/USD',
        marketSymbol: 'EURUSD=X',
        serverMarketOpen: false,
        serverMarketState: 'WEEKEND_CLOSED',
        serverMarketNextOpenFa: 'یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: weekendForex,
          lang: 'fa',
          localOffsetOverride: const Duration(hours: 3, minutes: 30),
        ),
        'بازار بسته است؛ یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)',
      );

      final dailyBreakGold = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'GOLD',
        marketSymbol: 'GC=F',
        serverMarketOpen: false,
        serverMarketState: 'DAILY_BREAK',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: dailyBreakGold,
          lang: 'fa',
        ),
        'بازار بسته است',
      );
    });

    test('4. Unknown: non-crypto rule with null/unrecognized status shows try-shortly unknown message', () {
      final unknownGlobal = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'MSFT',
        marketSymbol: 'MSFT',
        serverMarketOpen: null,
        serverMarketState: null,
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: unknownGlobal,
          lang: 'fa',
          now: DateTime.utc(2026, 12, 5, 10, 0),
        ),
        'وضعیت بازار هنوز نامشخص است؛ چند لحظه بعد دوباره امتحان کنید',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: unknownGlobal,
          lang: 'en',
          now: DateTime.utc(2026, 12, 5, 10, 0),
        ),
        'Market status is still unknown; please try again shortly.',
      );

      final unrecognizedState = makeRule(
        exchangeId: ExchangeRegistry.globalStocksId,
        base: 'TSLA',
        marketSymbol: 'TSLA',
        serverMarketOpen: null,
        serverMarketState: 'UNKNOWN',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: unrecognizedState,
          lang: 'fa',
        ),
        'وضعیت بازار هنوز نامشخص است؛ چند لحظه بعد دوباره امتحان کنید',
      );
    });

    test('5. Extended hours (PRE / POST) shows thin-liquidity extended hours message', () {
      for (final state in ['PRE', 'POST', 'PRE_MARKET', 'AFTER_HOURS']) {
        final extRule = makeRule(
          exchangeId: ExchangeRegistry.globalStocksId,
          base: 'NVDA',
          marketSymbol: 'NVDA',
          serverMarketOpen: false,
          serverMarketState: state,
          serverMarketNextOpenFa: 'جلسه بعدی: دوشنبه ساعت ۱۸:۰۰ به وقت ایران',
        );
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.marketClosed,
            rule: extRule,
            lang: 'fa',
          ),
          'بازار خارج از ساعت عادی است؛ قیمت ممکن است کم‌حجم باشد',
        );
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.ok,
            rule: extRule,
            lang: 'en',
          ),
          'Market is in extended hours; prices may be thinly traded.',
        );
      }
    });

    test('6. Crypto 24/7 never shows closed or unknown — always shows price up to date + local HH:MM', () {
      final nowUtc = DateTime.utc(2026, 12, 5, 18, 45);
      for (final ex in ['binance', 'okx', 'tabdeal', 'nobitex']) {
        final btcUnknownStatus = makeRule(
          exchangeId: ex,
          base: 'BTC',
          counter: 'USDT',
          marketSymbol: 'BTCUSDT',
          serverMarketOpen: null,
          serverMarketState: null,
          lastCheckedAt: nowUtc,
        );
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.ok,
            rule: btcUnknownStatus,
            lang: 'fa',
            now: nowUtc,
            persianDigits: true,
            localOffsetOverride: const Duration(hours: 3, minutes: 30),
          ),
          'قیمت به‌روز است · آخرین بررسی ۲۲:۱۵',
        );
        expect(
          CheckNowFeedbackHelper.buildMessage(
            outcome: CheckOutcome.ok,
            rule: btcUnknownStatus,
            lang: 'en',
            now: nowUtc,
            persianDigits: false,
            localOffsetOverride: const Duration(hours: -5),
          ),
          'Price is up to date · Last checked 13:45',
        );

        // Even if serverMarketOpen were false / marketClosed triggered, crypto NEVER says "closed"
        final btcWithClosedFlag = makeRule(
          exchangeId: ex,
          base: 'ETH',
          counter: 'USDT',
          marketSymbol: 'ETHUSDT',
          serverMarketOpen: false,
          serverMarketState: 'CLOSED',
          lastCheckedAt: nowUtc,
        );
        final msg = CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: btcWithClosedFlag,
          lang: 'fa',
          now: nowUtc,
          persianDigits: true,
          localOffsetOverride: const Duration(hours: 3, minutes: 30),
        );
        expect(msg, 'قیمت به‌روز است · آخرین بررسی ۲۲:۱۵');
        expect(msg.contains('بسته'), isFalse);
      }

      // 24/7 digital assets on iran_market (e.g. USDT / PAXG) behave as 24/7 crypto
      final usdtIran = makeRule(
        exchangeId: ExchangeRegistry.iranMarketId,
        base: 'USDT',
        counter: 'IRT',
        marketSymbol: 'USDT_IRT',
        lastCheckedAt: nowUtc,
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: usdtIran,
          lang: 'fa',
          persianDigits: true,
          localOffsetOverride: const Duration(hours: 3, minutes: 30),
        ),
        'قیمت به‌روز است · آخرین بررسی ۲۲:۱۵',
      );

      // Without timestamp falls back cleanly
      final cryptoNoTime = makeRule(
        exchangeId: 'binance',
        base: 'SOL',
        counter: 'USDT',
        marketSymbol: 'SOLUSDT',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.ok,
          rule: cryptoNoTime,
          lang: 'fa',
        ),
        'قیمت به‌روز است',
      );
    });
  });
}
