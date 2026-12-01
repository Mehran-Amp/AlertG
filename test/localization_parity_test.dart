import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/localization/symbol_localizer.dart';
import 'package:bitcoin_checker/core/utils/symbol_filter_helper.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/market_events/models/market_event.dart';
import 'package:bitcoin_checker/features/market_events/utils/event_schedule_formatter.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';

void main() {
  const expectedLanguages = [
    'fa',
    'en',
    'ckb',
    'ar',
    'tr',
    'de',
    'es',
    'fr',
    'ru',
    'zh',
  ];

  final placeholderPattern = RegExp(r'\{[a-zA-Z0-9_]+\}');

  group('10-Language AppStrings Parity & RTL', () {
    test('registers exact 10 official languages with 100% key and placeholder parity', () {
      expect(AppStrings.supportedLanguages, equals(expectedLanguages));
      expect(AppStrings.allLocales.keys.toList(), equals(expectedLanguages));

      final enMap = AppStrings.allLocales['en']!;
      expect(enMap.length, greaterThanOrEqualTo(400));

      final enKeys = enMap.keys.toSet();
      for (final lang in expectedLanguages) {
        final locMap = AppStrings.allLocales[lang]!;
        final locKeys = locMap.keys.toSet();

        expect(
          locKeys,
          equals(enKeys),
          reason: 'Locale "$lang" key set drifted from English canonical keys',
        );

        for (final key in enKeys) {
          final enVal = enMap[key]!;
          final locVal = locMap[key]!;
          expect(
            locVal.trim().isNotEmpty,
            isTrue,
            reason: 'Locale "$lang" has empty string for key "$key"',
          );

          final enPlaceholders = placeholderPattern
              .allMatches(enVal)
              .map((m) => m.group(0)!)
              .toSet();
          final locPlaceholders = placeholderPattern
              .allMatches(locVal)
              .map((m) => m.group(0)!)
              .toSet();
          expect(
            locPlaceholders,
            equals(enPlaceholders),
            reason: 'Placeholder mismatch in "$lang.$key": expected $enPlaceholders, got $locPlaceholders',
          );
        }
      }
    });

    test('isRtl and getArrow match RTL languages (fa, ar, ckb) vs LTR languages', () {
      for (final rtl in const ['fa', 'ar', 'ckb']) {
        expect(AppStrings.isRtl(rtl), isTrue, reason: '$rtl must be RTL');
        expect(AppStrings.getArrow(rtl), equals('←'));
      }
      for (final ltr in const ['en', 'tr', 'de', 'es', 'fr', 'ru', 'zh']) {
        expect(AppStrings.isRtl(ltr), isFalse, reason: '$ltr must be LTR');
        expect(AppStrings.getArrow(ltr), equals('→'));
      }
    });

    test('AppStrings.tr interpolates placeholders cleanly across all 10 languages', () {
      for (final lang in expectedLanguages) {
        final rendered = AppStrings.tr('events_forecast_label', lang, {'val': '3.2%'});
        expect(rendered.contains('3.2%'), isTrue, reason: 'Missing value in $lang');
        expect(rendered.contains('{val}'), isFalse, reason: 'Unreplaced placeholder in $lang');
      }
    });
  });

  group('SymbolLocalizer — Bilingual Display & Search', () {
    test('localizes Commodities, Forex, Indices, and CryptoMacro while preserving Stock/ETF brand names', () {
      // Commodities localized across RTL & global languages
      expect(
        SymbolLocalizer.displayName(symbol: 'GOLD', nameEn: 'Gold Spot', category: 'Commodities', lang: 'fa'),
        equals('انس جهانی طلا'),
      );
      expect(
        SymbolLocalizer.displayName(symbol: 'GOLD', nameEn: 'Gold Spot', category: 'Commodities', lang: 'ar'),
        equals('الذهب العالمي'),
      );
      expect(
        SymbolLocalizer.displayName(symbol: 'GOLD', nameEn: 'Gold Spot', category: 'Commodities', lang: 'ckb'),
        equals('زێڕی جیهانی'),
      );
      expect(
        SymbolLocalizer.displayName(symbol: 'GOLD', nameEn: 'Gold Spot', category: 'Commodities', lang: 'ru'),
        equals('Золото (унция)'),
      );
      expect(
        SymbolLocalizer.displayName(symbol: 'GOLD', nameEn: 'Gold Spot', category: 'Commodities', lang: 'zh'),
        equals('现货黄金'),
      );

      // Curated catalog Persian name is preserved when provided for non-stock instruments
      expect(
        SymbolLocalizer.displayName(
          symbol: 'GOLD',
          nameEn: 'Gold Spot',
          nameFa: 'انس طلای جهانی (Gold XAU/USD)',
          category: 'Commodities',
          lang: 'fa',
        ),
        equals('انس طلای جهانی (Gold XAU/USD)'),
      );

      // Forex pair automatic localization
      expect(
        SymbolLocalizer.displayName(symbol: 'EURUSD', nameEn: 'Euro / US Dollar', category: 'Forex', lang: 'ar'),
        equals('اليورو / الدولار الأمريكي'),
      );
      expect(
        SymbolLocalizer.displayName(symbol: 'EURUSD', nameEn: 'Euro / US Dollar', category: 'Forex', lang: 'ckb'),
        equals('یۆرۆ / دۆلاری ئەمریکی'),
      );

      // Global Stocks & ETFs always preserve authentic international brand names
      expect(
        SymbolLocalizer.displayName(
          symbol: 'NVDA',
          nameEn: 'NVIDIA Corporation',
          nameFa: 'سهام انویدیا',
          category: 'Stocks',
          lang: 'fa',
        ),
        equals('NVIDIA Corporation'),
      );
      expect(
        SymbolLocalizer.displayName(
          symbol: 'SPY',
          nameEn: 'SPDR S&P 500 ETF Trust',
          category: 'ETF',
          lang: 'ar',
        ),
        equals('SPDR S&P 500 ETF Trust'),
      );
    });

    test('supports bilingual Persian, Arabic, Kurdish & English search aliases', () {
      for (final query in const ['طلا', 'الذهب', 'زێڕ', 'XAU', 'gold']) {
        expect(
          SymbolLocalizer.matchesQuery(
            symbol: 'GOLD',
            nameEn: 'Gold Spot',
            category: 'Commodities',
            rawQuery: query,
            lang: 'ar',
          ),
          isTrue,
          reason: 'GOLD should match bilingual query "$query"',
        );
      }

      for (final query in const ['اپل', 'أبل', 'ئەپڵ', 'AAPL']) {
        expect(
          SymbolLocalizer.matchesQuery(
            symbol: 'AAPL',
            nameEn: 'Apple Inc.',
            category: 'Stocks',
            rawQuery: query,
            lang: 'fa',
          ),
          isTrue,
          reason: 'AAPL should match bilingual query "$query"',
        );
      }

      // Crypto pair search via SymbolFilterHelper matches Persian/Arabic/Kurdish queries
      final pairs = [
        CurrencyPair(baseCurrency: 'BTC', counterCurrency: 'USDT', marketSymbol: 'BTCUSDT'),
        CurrencyPair(baseCurrency: 'ETH', counterCurrency: 'USDT', marketSymbol: 'ETHUSDT'),
        CurrencyPair(baseCurrency: 'SOL', counterCurrency: 'USDT', marketSymbol: 'SOLUSDT'),
      ];
      for (final q in const ['بیت‌کوین', 'البيتكوين', 'بیتکۆین', 'BTC']) {
        final hits = SymbolFilterHelper.filterAndSort(pairs, q);
        expect(hits.isNotEmpty, isTrue, reason: 'Crypto search should match "$q"');
        expect(hits.first.baseCurrency, equals('BTC'));
      }
    });
  });

  group('EventScheduleFormatter — 10-Language Countdown', () {
    test('renders localized countdowns across non-English languages without falling back to English', () {
      final now = DateTime.utc(2026, 12, 1, 10, 0);
      final ev = MarketEvent(
        id: 'ev_1',
        category: 'macro',
        market: 'US Macro',
        title: 'US CPI',
        summary: 'Inflation release',
        impact: 'high',
        timeUtc: '2026-12-01 12:30 UTC',
        startUtc: DateTime.utc(2026, 12, 1, 12, 30).millisecondsSinceEpoch ~/ 1000,
        badgeColorHex: '#0284C7',
        symbol: 'USD',
      );

      final enLabel = EventScheduleFormatter.formatCountdown(
        ev,
        const AppSettings(language: 'en'),
        nowUtcOverride: now,
      );
      expect(enLabel, equals('in 2h 30m'));

      for (final lang in const ['fa', 'ar', 'ckb', 'tr', 'de', 'es', 'fr', 'ru', 'zh']) {
        final label = EventScheduleFormatter.formatCountdown(
          ev,
          AppSettings(language: lang),
          nowUtcOverride: now,
        );
        expect(label, isNotNull);
        expect(
          label,
          isNot(equals(enLabel)),
          reason: 'Countdown for "$lang" must be localized, not English fallback',
        );
      }
    });
  });
}
