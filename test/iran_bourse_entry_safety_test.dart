import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/pages/bourse_browse_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';

/// Market Chooser & Iranian entry safety net:
///
/// 1. Market chooser renders 4 compact cards in 2 sections (International first, then Iran).
/// 2. Tapping Iran Gold, Coins & FX opens the domestic picker directly with no segmented tabs
///    and hides the legacy TSE chips & rows.
/// 3. Tapping Iran Bourse opens BourseBrowsePage directly.
/// 4. Editing legacy saved `iran_market` (TopStocks) and `tabdeal`/`kifpool` rules remains intact.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('iran_bourse_22b_');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
  });

  tearDownAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<Directory> pumpCreateAlertFlow(
    WidgetTester tester, {
    AlertRule? initialRule,
    bool enableIranMarkets = true,
  }) async {
    // Tall logical viewport (540x1600) so all chooser cards and step-2 form controls render cleanly.
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runDir = tempDir.createTempSync('case_');
    final registry = ExchangeRegistry();
    final repo = JsonAlertRuleRepository(runDir.path);
    final settings = SettingsService(runDir.path);
    if (enableIranMarkets) {
      await tester.runAsync(() => settings.setIranMarketsEnabledForNonPersian(true));
    }

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsService>.value(
        value: settings,
        child: MaterialApp(
          home: CreateAlertFlow(
            registry: registry,
            repository: repo,
            initialRule: initialRule,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return runDir;
  }

  group('Market Chooser 4-card redesign & saved-rule safety net', () {
    testWidgets('market chooser renders 4 compact cards in 2 sections (International first, then Iran)',
        (WidgetTester tester) async {
      final runDir = await pumpCreateAlertFlow(tester);
      try {
        // Default SettingsService language is 'en'.
        final intlHeader = find.byKey(const Key('market_section_international'));
        final iranHeader = find.byKey(const Key('market_section_iran'));
        final cryptoCard = find.byKey(const Key('market_card_crypto'));
        final macroCard = find.byKey(const Key('market_card_macro'));
        final bourseCard = find.byKey(const Key('market_card_iran_bourse'));
        final domesticCard = find.byKey(const Key('market_card_iran_domestic'));

        expect(intlHeader, findsOneWidget);
        expect(iranHeader, findsOneWidget);
        expect(cryptoCard, findsOneWidget);
        expect(macroCard, findsOneWidget);
        expect(bourseCard, findsOneWidget);
        expect(domesticCard, findsOneWidget);

        expect(find.text(AppStrings.get('crypto_market_title', 'en')), findsOneWidget);
        expect(find.text(AppStrings.get('macro_market_title', 'en')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_bourse_market_title', 'en')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_market_title', 'en')), findsOneWidget);

        // Verify section ordering: International (Crypto, Macro) above Iran (Bourse, Gold & FX).
        expect(tester.getTopLeft(intlHeader).dy, lessThan(tester.getTopLeft(cryptoCard).dy));
        expect(tester.getTopLeft(cryptoCard).dy, lessThan(tester.getTopLeft(macroCard).dy));
        expect(tester.getTopLeft(macroCard).dy, lessThan(tester.getTopLeft(iranHeader).dy));
        expect(tester.getTopLeft(iranHeader).dy, lessThan(tester.getTopLeft(bourseCard).dy));
        expect(tester.getTopLeft(bourseCard).dy, lessThan(tester.getTopLeft(domesticCard).dy));
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets('Iran Gold, Coins & FX card opens direct domestic picker without segmented tabs and hides legacy TSE chips',
        (WidgetTester tester) async {
      final runDir = await pumpCreateAlertFlow(tester);
      try {
        final domesticCard = find.byKey(const Key('market_card_iran_domestic'));
        await tester.ensureVisible(domesticCard);
        await tester.tap(domesticCard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Segmented switcher tabs are removed; domestic search renders directly.
        expect(find.byKey(const Key('iran_hub_tab_domestic')), findsNothing);
        expect(find.byKey(const Key('iran_hub_tab_bourse')), findsNothing);
        expect(find.byKey(const Key('iran_domestic_search')), findsOneWidget);

        // Kept non-TSE domestic chips (Iran domestic picker is pure Persian 'fa').
        expect(find.text(AppStrings.get('iran_cat_all', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_cat_gold', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_cat_coins', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_cat_currencies', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_cat_tether', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_cat_digital_gold', 'fa')), findsOneWidget);

        // Legacy TSE chips must be hidden.
        expect(find.text(AppStrings.get('iran_cat_gold_funds', 'fa')), findsNothing);
        expect(find.text(AppStrings.get('iran_cat_leveraged', 'fa')), findsNothing);
        expect(find.text(AppStrings.get('iran_cat_top_stocks', 'fa')), findsNothing);
        expect(find.text(AppStrings.get('iran_cat_bourse', 'fa')), findsNothing);

        // Legacy TSE rows must not duplicate Bourse entries in the 'all' list either.
        expect(find.text('فولاد مبارکه اصفهان (فولاد)'), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets('Iran Bourse card opens BourseBrowsePage directly', (WidgetTester tester) async {
      final runDir = await pumpCreateAlertFlow(tester);
      try {
        final bourseCard = find.byKey(const Key('market_card_iran_bourse'));
        await tester.ensureVisible(bourseCard);
        await tester.tap(bourseCard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(BourseBrowsePage), findsOneWidget);
        expect(find.byKey(const Key('bourse_board_search')), findsOneWidget);
        expect(find.byKey(const Key('bourse_sort_menu')), findsOneWidget);
        expect(find.text(AppStrings.get('iran_cat_gold', 'fa')), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
        'editing a saved rule with exchangeId == iran_market and a TopStocks asset opens step 2 directly',
        (WidgetTester tester) async {
      final legacyTopStockRule = AlertRule(
        uuid: 'legacy-iran-topstock-foolad',
        baseCurrency: 'FOOLAD',
        counterCurrency: 'تومان',
        marketSymbol: 'FOOLAD',
        exchangeId: 'iran_market',
        checkIntervalSeconds: 300,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        triggerMode: TriggerMode.oneShot,
        targetPrice: 650.0,
        lastCheckedPrice: 585.0,
        createdAt: DateTime(2026, 11, 1),
      );

      final runDir = await pumpCreateAlertFlow(tester, initialRule: legacyTopStockRule);
      try {
        // Edit mode header (uses SettingsService language = 'en')
        expect(find.text(AppStrings.get('edit_alert_title', 'en')), findsOneWidget);

        // Step 2 (condition & frequency form in pure Persian 'fa') opened directly with FOOLAD resolved
        expect(find.text('فولاد مبارکه اصفهان (فولاد)'), findsOneWidget);
        expect(find.text(AppStrings.get('auto_check_schedule', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('condition_type', 'fa')), findsOneWidget);
        expect(find.text(AppStrings.get('save_changes_cta', 'fa')), findsOneWidget);

        // Neither chooser nor step-1 hub chips are shown
        expect(find.text(AppStrings.get('choose_market_title', 'en')), findsNothing);
        expect(find.text(AppStrings.get('iran_cat_top_stocks', 'fa')), findsNothing);
      } finally {
        if (runDir.existsSync()) runDir.deleteSync(recursive: true);
      }
    });
  });

  group('Phase 24a — Tabdeal & Kifpool edit entry and back navigation safety', () {
    for (final exchangeId in const ['tabdeal', 'kifpool']) {
      testWidgets(
        'editing a saved $exchangeId rule opens step 3 and tapping Back never opens the Bourse tab',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(1080, 3200);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final savedRule = AlertRule(
            uuid: 'phase24a-$exchangeId-usdtirt',
            baseCurrency: 'USDT',
            counterCurrency: 'IRT',
            marketSymbol: 'USDTIRT',
            exchangeId: exchangeId,
            checkIntervalSeconds: 300,
            conditionType: AlertConditionType.priceThreshold,
            direction: AlertDirection.above,
            triggerMode: TriggerMode.oneShot,
            targetPrice: 95000.0,
            lastCheckedPrice: 90000.0,
            createdAt: DateTime(2026, 11, 1),
          );

          final runDir = tempDir.createTempSync('case_24a_${exchangeId}_');
          final registry = ExchangeRegistry();
          final repo = JsonAlertRuleRepository(runDir.path);
          final settings = SettingsService(runDir.path);

          try {
            await tester.pumpWidget(
              ChangeNotifierProvider<SettingsService>.value(
                value: settings,
                child: MaterialApp(
                  home: Scaffold(
                    body: Builder(
                      builder: (ctx) => Center(
                        child: ElevatedButton(
                          key: const Key('open_edit_flow_btn'),
                          onPressed: () {
                            Navigator.of(ctx).push(
                              MaterialPageRoute<void>(
                                builder: (_) => CreateAlertFlow(
                                  registry: registry,
                                  repository: repo,
                                  initialRule: savedRule,
                                ),
                              ),
                            );
                          },
                          child: const Text('PARENT_WATCHLIST'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            // Push CreateAlertFlow(initialRule: tabdeal/kifpool) -> lands on step 3.
            await tester.tap(find.byKey(const Key('open_edit_flow_btn')));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));

            // Step 3 edit form is visible; Bourse tab & Iranian hub are NOT opened.
            expect(find.text(AppStrings.get('edit_alert_title', 'en')), findsOneWidget);
            expect(find.text(AppStrings.get('save_changes_cta', 'fa')), findsOneWidget);
            expect(find.byKey(const Key('bourse_board_search')), findsNothing);
            expect(find.byKey(const Key('iran_hub_tab_bourse')), findsNothing);

            // Press Back -> pops straight back to parent without mounting the Bourse tab.
            await tester.tap(find.byIcon(Icons.arrow_back_rounded));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));

            expect(find.text('PARENT_WATCHLIST'), findsOneWidget);
            expect(find.byKey(const Key('bourse_board_search')), findsNothing);
            expect(find.byKey(const Key('iran_hub_tab_bourse')), findsNothing);
          } finally {
            if (runDir.existsSync()) runDir.deleteSync(recursive: true);
          }
        },
      );
    }
  });
}
