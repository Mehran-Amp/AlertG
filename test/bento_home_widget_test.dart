import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anipricealert/core/services/native_widget_sync_service.dart';
import 'package:anipricealert/features/alert_engine/models/alert_rule.dart';
import 'package:anipricealert/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:anipricealert/features/widgets/alert_bento_home_widget.dart';
import 'package:anipricealert/features/widgets/alert_home_widget.dart';

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;
  _InMemoryRepo(this._rules) : super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);
}

AlertRule _makeRule({
  required String uuid,
  required String baseCurrency,
  required String counterCurrency,
  required String marketSymbol,
  required String exchangeId,
  required double targetPrice,
  required double basePrice,
  required double lastCheckedPrice,
  AlertDirection direction = AlertDirection.above,
  bool isActive = true,
  bool isTriggered = false,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: direction,
    triggerMode: TriggerMode.oneShot,
    targetPrice: targetPrice,
    basePrice: basePrice,
    lastCheckedPrice: lastCheckedPrice,
    isActive: isActive,
    isTriggered: isTriggered,
    createdAt: DateTime.utc(2026, 12, 2, 10, 0),
  );
}

List<AlertRule> _mixedMarketRules() => [
      // 0: Crypto bullish (Emerald)
      _makeRule(
        uuid: 'bento-btc',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        exchangeId: 'binance',
        targetPrice: 100000.0,
        basePrice: 90000.0,
        lastCheckedPrice: 95000.0,
      ),
      // 1: Iran Domestic bearish (Rose)
      _makeRule(
        uuid: 'bento-usd',
        baseCurrency: 'USD',
        counterCurrency: 'TMN',
        marketSymbol: 'USD_TMN',
        exchangeId: 'iran_domestic',
        direction: AlertDirection.below,
        targetPrice: 80000.0,
        basePrice: 86000.0,
        lastCheckedPrice: 83000.0,
      ),
      // 2: Iran Bourse triggered (Gold)
      _makeRule(
        uuid: 'bento-bourse',
        baseCurrency: 'فملی',
        counterCurrency: 'IRR',
        marketSymbol: 'فملی',
        exchangeId: 'tsetmc',
        targetPrice: 7500.0,
        basePrice: 7000.0,
        lastCheckedPrice: 7600.0,
        isActive: false,
        isTriggered: true,
      ),
      // 3: Paused / flat (Neutral)
      _makeRule(
        uuid: 'bento-eth',
        baseCurrency: 'ETH',
        counterCurrency: 'USDT',
        marketSymbol: 'ETHUSDT',
        exchangeId: 'binance',
        targetPrice: 4000.0,
        basePrice: 3500.0,
        lastCheckedPrice: 3500.0,
        isActive: false,
        isTriggered: false,
      ),
    ];

void main() {
  group('AlertBentoHomeWidgetView — 4x2 Bento Grid preview', () {
    testWidgets(
      'renders 4 mixed-market tiles in Obsidian Dark and Crisp Light at 360px with zero overflow and no progress % labels',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final rules = _mixedMarketRules();
        final repo = _InMemoryRepo(rules);
        final btcVm = NativeWidgetSyncService.computeRowViewModel(rules[0]);
        expect(btcVm.proximity, 50);

        // Dark RTL (Persian)
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData.dark(useMaterial3: true),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(12),
                  child: AlertBentoHomeWidgetView(
                    repository: repo,
                    lang: 'fa',
                    onAddNew: () {},
                    onRefresh: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('alert_bento_widget_dark')), findsOneWidget);
        expect(find.byKey(const Key('alert_bento_widget_light')), findsNothing);
        for (int i = 0; i < 4; i++) {
          expect(find.byKey(Key('bento_tile_$i')), findsOneWidget);
          expect(find.byKey(Key('bento_progress_bar_$i')), findsOneWidget);
        }
        // Single page -> pager should not appear
        expect(find.byKey(const Key('bento_page_indicator')), findsNothing);
        // Progress percentage number ("50%") must NOT appear next to Bento progress bar
        expect(find.text('50%'), findsNothing);

        // Light LTR (English)
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData.light(useMaterial3: true),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: AlertBentoHomeWidgetView(
                  repository: repo,
                  lang: 'en',
                  onAddNew: () {},
                  onRefresh: () {},
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('alert_bento_widget_light')), findsOneWidget);
        expect(find.byKey(const Key('alert_bento_widget_dark')), findsNothing);
        expect(find.text('50%'), findsNothing);
      },
    );

    testWidgets(
      'fills remaining slots with interactive empty add tiles and triggers callbacks',
      (tester) async {
        final rules = _mixedMarketRules().take(2).toList();
        final repo = _InMemoryRepo(rules);

        int addCalls = 0;
        int refreshCalls = 0;
        AlertRule? tappedRule;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: AlertBentoHomeWidgetView(
                  repository: repo,
                  lang: 'fa',
                  onAddNew: () => addCalls++,
                  onRefresh: () => refreshCalls++,
                  onTapRule: (r) => tappedRule = r,
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bento_tile_0')), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_1')), findsOneWidget);
        expect(find.byKey(const Key('bento_empty_tile_2')), findsOneWidget);
        expect(find.byKey(const Key('bento_empty_tile_3')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bento_empty_tile_2')));
        await tester.tap(find.byKey(const Key('bento_add_btn')));
        await tester.tap(find.byKey(const Key('bento_refresh_btn')));
        await tester.tap(find.byKey(const Key('bento_tile_0')));
        await tester.pump();

        expect(addCalls, 2);
        expect(refreshCalls, 1);
        expect(tappedRule?.uuid, 'bento-btc');
      },
    );

    testWidgets(
      'scrolls vertically across >4 rules with fixed standard row height and zero pagination buttons',
      (tester) async {
        final rules = [
          ..._mixedMarketRules(),
          _makeRule(
            uuid: 'bento-sol',
            baseCurrency: 'SOL',
            counterCurrency: 'USDT',
            marketSymbol: 'SOLUSDT',
            exchangeId: 'binance',
            targetPrice: 240.0,
            basePrice: 200.0,
            lastCheckedPrice: 220.0,
          ),
          _makeRule(
            uuid: 'bento-xrp',
            baseCurrency: 'XRP',
            counterCurrency: 'USDT',
            marketSymbol: 'XRPUSDT',
            exchangeId: 'binance',
            targetPrice: 3.0,
            basePrice: 2.5,
            lastCheckedPrice: 2.75,
          ),
        ];
        final repo = _InMemoryRepo(rules);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: AlertBentoHomeWidgetView(
                  repository: repo,
                  lang: 'fa',
                  onAddNew: () {},
                  onRefresh: () {},
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        // Zero pagination controls
        expect(find.byKey(const Key('bento_page_indicator')), findsNothing);
        expect(find.byKey(const Key('bento_next_page_btn')), findsNothing);
        expect(find.byKey(const Key('bento_prev_page_btn')), findsNothing);
        expect(find.text('1/2'), findsNothing);
        expect(find.byKey(const Key('bento_scroll_list')), findsOneWidget);

        // Initial viewport shows first 4 tiles with fixed 82px height
        expect(find.byKey(const Key('bento_tile_0')), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_3')), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const Key('bento_tile_0'))).height,
          AlertBentoHomeWidgetView.tileRowHeight,
        );

        // Scroll down to reveal row 3 (SOL & XRP at slots 4 and 5)
        await tester.drag(
          find.byKey(const Key('bento_scroll_list')),
          const Offset(0, -100),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('bento_tile_4')), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_5')), findsOneWidget);
        expect(find.textContaining('SOL'), findsOneWidget);
        expect(find.textContaining('XRP'), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const Key('bento_tile_4'))).height,
          AlertBentoHomeWidgetView.tileRowHeight,
        );
      },
    );

    testWidgets(
      'renders Free-plan locked state cleanly on both Bento and List widget previews and invokes onUpgradeTap',
      (tester) async {
        final repo = _InMemoryRepo(_mixedMarketRules());
        int bentoUpgradeTaps = 0;
        int listUpgradeTaps = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    AlertBentoHomeWidgetView(
                      repository: repo,
                      lang: 'fa',
                      isLocked: true,
                      onAddNew: () {},
                      onRefresh: () {},
                      onUpgradeTap: () => bentoUpgradeTaps++,
                    ),
                    const SizedBox(height: 12),
                    AlertHomeWidgetView(
                      repository: repo,
                      lang: 'en',
                      isLocked: true,
                      onAddNew: () {},
                      onRefresh: () {},
                      onUpgradeTap: () => listUpgradeTaps++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bento_widget_locked')), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_0')), findsNothing);
        expect(find.byKey(const Key('bento_refresh_btn')), findsNothing);
        expect(find.byKey(const Key('alert_home_widget_locked')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bento_widget_upgrade_btn')));
        await tester.tap(find.byKey(const Key('alert_home_widget_upgrade_btn')));
        await tester.pump();

        expect(bentoUpgradeTaps, 1);
        expect(listUpgradeTaps, 1);
      },
    );
  });

  group('Android Native Bento AppWidget wiring sanity', () {
    test('manifest, provider info, layout, strings, plan lock, 1-min cooldown, and closed-market guard are wired', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final strings =
          File('android/app/src/main/res/values/strings.xml').readAsStringSync();
      final providerInfo = File(
        'android/app/src/main/res/xml/anipricealert_bento_widget_info.xml',
      ).readAsStringSync();
      final listProvider = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertAppWidgetProvider.kt',
      ).readAsStringSync();
      final bentoProvider = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertBentoWidgetProvider.kt',
      ).readAsStringSync();
      final widgetService = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertWidgetService.kt',
      ).readAsStringSync();
      final listLayout = File(
        'android/app/src/main/res/layout/anipricealert_appwidget_layout.xml',
      ).readAsStringSync();
      final listRowItem = File(
        'android/app/src/main/res/layout/anipricealert_widget_row_item.xml',
      ).readAsStringSync();
      final bentoLayout = File(
        'android/app/src/main/res/layout/anipricealert_bento_widget_layout.xml',
      ).readAsStringSync();
      final bentoRowItem = File(
        'android/app/src/main/res/layout/anipricealert_bento_row_item.xml',
      ).readAsStringSync();

      expect(manifest, isNot(contains('android:name=".AniPriceAlertBentoWidgetProvider"')));
      expect(manifest, isNot(contains('ACTION_BENTO_REFRESH')));
      expect(manifest, isNot(contains('ACTION_BENTO_NEXT_PAGE')));
      expect(manifest, isNot(contains('ACTION_BENTO_PREV_PAGE')));
      expect(manifest, contains('android:name=".AniPriceAlertDateTickerWidgetProvider"'));

      expect(strings, contains('name="widget_bento_name"'));
      expect(strings, contains('name="widget_bento_desc"'));

      expect(providerInfo, contains('@layout/anipricealert_bento_widget_layout'));
      expect(providerInfo, contains('@layout/anipricealert_bento_widget_preview'));
      expect(providerInfo, contains('@string/widget_bento_desc'));

      expect(listProvider, contains('internal fun shouldAutoRefresh'));
      expect(listProvider, contains('internal fun refreshPricesInBackground'));
      expect(listProvider, contains('internal fun isWidgetLocked'));
      expect(listProvider, contains('internal fun remainingManualCooldownSec'));
      expect(listProvider, contains('MANUAL_REFRESH_COOLDOWN_MS = 60_000L'));
      expect(listProvider, contains('internal fun isNonCryptoMarket'));
      expect(listProvider, contains('ACTION_OPEN_SUBSCRIPTION_PLANS'));
      expect(listProvider, contains('AniPriceAlertBentoWidgetProvider.updateAllWidgets(context)'));

      expect(bentoProvider, contains('class AniPriceAlertBentoWidgetProvider'));
      expect(bentoProvider, contains('isWidgetLocked(context)'));
      expect(bentoProvider, contains('remainingManualCooldownSec(context)'));
      expect(bentoProvider, contains('R.id.bento_listview'));
      expect(bentoProvider, isNot(contains('ACTION_BENTO_NEXT_PAGE')));

      expect(widgetService, contains('MODE_BENTO'));
      expect(widgetService, contains('MODE_MARKET'));
      expect(widgetService, contains('BentoPairRemoteViewsFactory'));

      expect(listLayout, contains('@+id/widget_locked_container'));
      expect(listRowItem, contains('android:layout_height="60dp"'));
      expect(bentoLayout, contains('@+id/bento_grid_container'));
      expect(bentoLayout, contains('@+id/bento_listview'));
      expect(bentoLayout, contains('@+id/bento_empty_container'));
      expect(bentoLayout, contains('@+id/bento_locked_container'));
      expect(bentoLayout, isNot(contains('bento_pager_group')));

      expect(bentoRowItem, contains('android:layout_height="76dp"'));
      for (int i = 0; i < 2; i++) {
        expect(bentoRowItem, contains('@+id/bento_row_tile_$i'));
        expect(bentoRowItem, contains('@+id/bento_row_symbol_$i'));
        expect(bentoRowItem, contains('@+id/bento_row_price_$i'));
        expect(bentoRowItem, contains('@+id/bento_row_target_$i'));
        expect(bentoRowItem, contains('@+id/bento_row_empty_$i'));
      }
    });
  });
}
