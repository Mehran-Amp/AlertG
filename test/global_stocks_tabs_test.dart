import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/services/catalog_sync_service.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/exchanges/stocks/global_stocks_exchange.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('global_stocks_tabs_');
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  tearDown(() {
    CatalogSyncService.instance.resetForTesting();
  });

  List<CatalogItem> sampleFullCatalog() => [
        CatalogItem(
          id: 'ZZZ',
          symbol: 'ZZZ',
          nameEn: 'Zebra Test Corp',
          nameFa: 'شرکت زبرا',
          category: 'stock',
          marketName: 'NYSE',
          unit: r'$',
        ),
        CatalogItem(
          id: 'NVDA',
          symbol: 'NVDA',
          nameEn: 'NVIDIA Corporation',
          nameFa: 'سهام انویدیا (NVIDIA)',
          category: 'stock',
          marketName: 'NASDAQ',
          unit: r'$',
        ),
        CatalogItem(
          id: 'SPY',
          symbol: 'SPY',
          nameEn: 'SPDR S&P 500 ETF Trust',
          nameFa: 'SPDR S&P 500 ETF Trust',
          category: 'etf',
          marketName: 'NYSE Arca',
          unit: r'$',
        ),
        CatalogItem(
          id: 'IBIT',
          symbol: 'IBIT',
          nameEn: 'iShares Bitcoin Trust ETF',
          nameFa: 'صندوق بیت‌کوین بلک‌راک (IBIT)',
          category: 'etf',
          marketName: 'NASDAQ',
          unit: r'$',
        ),
        CatalogItem(
          id: 'GOLD',
          symbol: 'GOLD',
          nameEn: 'Gold Spot',
          nameFa: 'انس طلای جهانی (Gold XAU/USD)',
          category: 'commodity',
          marketName: 'Commodities',
          unit: r'$',
        ),
        CatalogItem(
          id: 'EURUSD',
          symbol: 'EURUSD',
          nameEn: 'Euro / US Dollar',
          nameFa: 'یورو به دلار آمریکا (EUR/USD)',
          category: 'forex',
          marketName: 'Forex Major',
          unit: r'$',
        ),
        CatalogItem(
          id: 'SP500',
          symbol: 'SP500',
          nameEn: 'S&P 500 Index',
          nameFa: 'شاخص ۵۰۰ شرکت برتر آمریکا (S&P 500)',
          category: 'index',
          marketName: 'US Indices',
          unit: 'pts',
        ),
        CatalogItem(
          id: 'US10Y',
          symbol: 'US10Y',
          nameEn: 'US 10-Year Treasury Yield',
          nameFa: 'بازده اوراق ۱۰ ساله آمریکا (US10Y)',
          category: 'bond',
          marketName: 'US Treasury',
          unit: '%',
        ),
      ];

  group('GlobalStocksExchange catalog mapping & ordering', () {
    test('maps stock->Stocks and etf->ETF, keeps marketName, pins leaders, and appends CryptoMacro last', () {
      CatalogSyncService.instance.resetForTesting(items: sampleFullCatalog());

      final all = GlobalStocksExchange.predefinedStocks;
      final bySym = {for (final m in all) m['symbol'] as String: m};

      expect(bySym['NVDA']?['cat'], equals('Stocks'));
      expect(bySym['NVDA']?['marketName'], equals('NASDAQ'));
      expect(bySym['SPY']?['cat'], equals('ETF'));
      expect(bySym['SPY']?['marketName'], equals('NYSE Arca'));
      expect(bySym['IBIT']?['cat'], equals('ETF'));
      expect(bySym['GOLD']?['cat'], equals('Commodities'));
      expect(bySym['EURUSD']?['cat'], equals('Forex'));
      expect(bySym['SP500']?['cat'], equals('Indices'));
      expect(bySym['US10Y']?['cat'], equals('Macro'));
      expect(bySym['TOTAL']?['cat'], equals('CryptoMacro'));

      // Flagship NVDA should come before ZZZ among stocks.
      final stockSyms = all.where((m) => m['cat'] == 'Stocks').map((m) => m['symbol']).toList();
      expect(stockSyms.indexOf('NVDA'), lessThan(stockSyms.indexOf('ZZZ')));

      // CryptoMacro symbols appear after catalog items, not at index 0.
      expect(all.first['cat'], isNot(equals('CryptoMacro')));
      expect(all.last['cat'], equals('CryptoMacro'));
    });

    test('CatalogItem.categoryFa and searchOffline support etf category', () {
      CatalogSyncService.instance.resetForTesting(items: sampleFullCatalog());

      final spy = CatalogSyncService.instance.items.firstWhere((e) => e.id == 'SPY');
      expect(spy.categoryFa, equals('صندوق ETF'));

      final etfs = CatalogSyncService.instance.searchOffline('', categoryTab: 'etf');
      expect(etfs.map((e) => e.id).toSet(), equals({'SPY', 'IBIT'}));
    });
  });

  group('CreateAlertFlow — Global Markets data-driven tabs', () {
    Future<Directory> pumpMacroPicker(
      WidgetTester tester, {
      required List<CatalogItem> items,
      String lang = 'fa',
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      CatalogSyncService.instance.resetForTesting(items: items);

      final runDir = tempDir.createTempSync('macro_ui_');
      final registry = ExchangeRegistry();
      final repo = JsonAlertRuleRepository(runDir.path);
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() => settings.setLanguage(lang));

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

      final macroCard = find.byKey(const Key('market_card_macro'));
      await tester.ensureVisible(macroCard);
      await tester.tap(macroCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return runDir;
    }

    testWidgets('shows all 8 non-empty tabs (including ETF), hides legacy dead tabs, and renders marketName + nameFa',
        (WidgetTester tester) async {
      final runDir = await pumpMacroPicker(tester, items: sampleFullCatalog(), lang: 'fa');
      try {
        // All 8 data-driven tabs present when catalog has symbols for each category.
        expect(find.byKey(const Key('macro_tab_all')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Stocks')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_ETF')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Commodities')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Forex')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Indices')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Macro')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_CryptoMacro')), findsOneWidget);

        // Legacy dead tabs must NOT exist.
        expect(find.byKey(const Key('macro_tab_Aerospace')), findsNothing);
        expect(find.byKey(const Key('macro_tab_Tech')), findsNothing);
        expect(find.byKey(const Key('macro_tab_FintechMining')), findsNothing);
        expect(find.byKey(const Key('macro_tab_China')), findsNothing);
        expect(find.byKey(const Key('macro_tab_Top100')), findsNothing);

        // In default All tab, GOLD appears before CryptoMacro TOTAL.
        expect(find.text('انس طلای جهانی (Gold XAU/USD)'), findsOneWidget);
        expect(find.text('GOLD · Commodities'), findsOneWidget);
        expect(find.text('NVDA · NASDAQ'), findsOneWidget);

        // Tap ETF tab -> shows SPY & IBIT with real marketName, hides NVDA.
        final etfTab = find.byKey(const Key('macro_tab_ETF'));
        await tester.ensureVisible(etfTab);
        await tester.tap(etfTab);
        await tester.pump();

        expect(find.text('SPY · NYSE Arca'), findsOneWidget);
        expect(find.text('IBIT · NASDAQ'), findsOneWidget);
        expect(find.text('NVDA · NASDAQ'), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets('automatically hides any tab whose category has 0 symbols (e.g. offline fallback without ETFs)',
        (WidgetTester tester) async {
      final onlyStocksAndGold = sampleFullCatalog()
          .where((e) => e.category == 'stock' || e.category == 'commodity')
          .toList();

      final runDir = await pumpMacroPicker(tester, items: onlyStocksAndGold, lang: 'en');
      try {
        expect(find.byKey(const Key('macro_tab_all')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Stocks')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_Commodities')), findsOneWidget);
        expect(find.byKey(const Key('macro_tab_CryptoMacro')), findsOneWidget);

        // Categories with 0 items must be hidden completely.
        expect(find.byKey(const Key('macro_tab_ETF')), findsNothing);
        expect(find.byKey(const Key('macro_tab_Forex')), findsNothing);
        expect(find.byKey(const Key('macro_tab_Indices')), findsNothing);
        expect(find.byKey(const Key('macro_tab_Macro')), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });
}
