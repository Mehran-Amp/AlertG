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

    test('preserves exact server Persian next_open_fa in Persian (fa)', () {
      const sample = 'جلسه بعدی: شنبه ساعت ۰۹:۰۰';
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen(sample, 'fa'),
        equals(sample),
      );
    });

    test('localizes all server calendar next_open_fa templates across all 9 non-Persian languages without leaking Persian text', () {
      final serverSamples = [
        'جلسه بعدی: شنبه ساعت ۰۹:۰۰',
        'جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد',
        'یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)',
        'جلسه بعدی: دوشنبه ساعت ۱۸:۰۰ به وقت ایران',
        'دوشنبه ۰۰:۳۰ بامداد',
        'انتشار دوره‌ای ماهانه/هفتگی بر اساس تقویم FRED',
      ];

      for (final lang in AppStrings.supportedLanguages) {
        if (lang == 'fa') continue;
        for (final raw in serverSamples) {
          final localized = CheckNowFeedbackHelper.localizeMarketNextOpen(raw, lang);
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

      // Exact spot checks for English & Arabic
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen('جلسه بعدی: شنبه ساعت ۰۹:۰۰', 'en'),
        equals('Next session: Saturday 09:00'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen('جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد', 'en'),
        equals('Next session: next business day 08:30'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen('یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)', 'en'),
        equals('Sunday 21:30 IRST (17:00 ET)'),
      );
      expect(
        CheckNowFeedbackHelper.localizeMarketNextOpen('جلسه بعدی: شنبه ساعت ۰۹:۰۰', 'ar'),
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
        await tester.pump(const Duration(milliseconds: 100));

        final cardFinder = find.byKey(const Key('check_now_feedback_marketClosed'));
        expect(cardFinder, findsOneWidget);
        final dir = tester.widget<Directionality>(
          find.ancestor(of: cardFinder, matching: find.byType(Directionality)).first,
        );
        expect(dir.textDirection, TextDirection.rtl, reason: '$rtlLang must render RTL');

        expect(find.text(AppStrings.get('check_now_title_closed', rtlLang)), findsOneWidget);
        expect(find.byKey(const Key('check_now_snackbar_close')), findsOneWidget);

        // Tap close button to dismiss cleanly
        await tester.tap(find.byKey(const Key('check_now_snackbar_close')));
        await tester.pumpAndSettle();
        expect(cardFinder, findsNothing);
      }
    });

    testWidgets('renders LTR Directionality and English localized next-open for en', (tester) async {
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
      await tester.pump(const Duration(milliseconds: 100));

      final cardFinder = find.byKey(const Key('check_now_feedback_marketClosed'));
      expect(cardFinder, findsOneWidget);
      final dir = tester.widget<Directionality>(
        find.ancestor(of: cardFinder, matching: find.byType(Directionality)).first,
      );
      expect(dir.textDirection, TextDirection.ltr);

      expect(find.text('Market Closed'), findsOneWidget);
      expect(
        find.text('Market is closed; last price retained. (Next session: Saturday 09:00)'),
        findsOneWidget,
      );
    });
  });
}
