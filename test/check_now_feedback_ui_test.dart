import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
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
        find.text('Market is closed; last price retained. ($expectedLocalSchedule)'),
        findsOneWidget,
      );
    });
  });
}
