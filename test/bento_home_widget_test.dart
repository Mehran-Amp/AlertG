import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/services/native_widget_sync_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/widgets/alert_bento_home_widget.dart';
import 'package:bitcoin_checker/features/widgets/alert_home_widget.dart';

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
      'paginates smoothly across >4 rules with wrap-around navigation',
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
        expect(find.text('1/2'), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_3')), findsOneWidget);
        expect(find.byKey(const Key('bento_empty_tile_2')), findsNothing);

        // Advance to page 2 -> 2 populated tiles (SOL, XRP) + 2 empty add tiles
        await tester.tap(find.byKey(const Key('bento_next_page_btn')));
        await tester.pump();

        expect(find.text('2/2'), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_0')), findsOneWidget);
        expect(find.byKey(const Key('bento_tile_1')), findsOneWidget);
        expect(find.byKey(const Key('bento_empty_tile_2')), findsOneWidget);
        expect(find.byKey(const Key('bento_empty_tile_3')), findsOneWidget);
        expect(find.textContaining('SOL'), findsOneWidget);
        expect(find.textContaining('XRP'), findsOneWidget);

        // Next wraps back to page 1
        await tester.tap(find.byKey(const Key('bento_next_page_btn')));
        await tester.pump();
        expect(find.text('1/2'), findsOneWidget);

        // Prev from page 1 wraps to page 2
        await tester.tap(find.byKey(const Key('bento_prev_page_btn')));
        await tester.pump();
        expect(find.text('2/2'), findsOneWidget);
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
        'android/app/src/main/res/xml/alarmer_bento_widget_info.xml',
      ).readAsStringSync();
      final listProvider = File(
        'android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerAppWidgetProvider.kt',
      ).readAsStringSync();
      final bentoProvider = File(
        'android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerBentoWidgetProvider.kt',
      ).readAsStringSync();
      final listLayout = File(
        'android/app/src/main/res/layout/alarmer_appwidget_layout.xml',
      ).readAsStringSync();
      final bentoLayout = File(
        'android/app/src/main/res/layout/alarmer_bento_widget_layout.xml',
      ).readAsStringSync();

      expect(manifest, contains('android:name=".AlarmerBentoWidgetProvider"'));
      expect(manifest, contains('ACTION_BENTO_REFRESH'));
      expect(manifest, contains('ACTION_BENTO_NEXT_PAGE'));
      expect(manifest, contains('ACTION_BENTO_PREV_PAGE'));
      expect(manifest, contains('@xml/alarmer_bento_widget_info'));

      expect(strings, contains('name="widget_bento_name"'));
      expect(strings, contains('name="widget_bento_desc"'));

      expect(providerInfo, contains('@layout/alarmer_bento_widget_layout'));
      expect(providerInfo, contains('@string/widget_bento_desc'));

      expect(listProvider, contains('internal fun shouldAutoRefresh'));
      expect(listProvider, contains('internal fun refreshPricesInBackground'));
      expect(listProvider, contains('internal fun isWidgetLocked'));
      expect(listProvider, contains('internal fun remainingManualCooldownSec'));
      expect(listProvider, contains('MANUAL_REFRESH_COOLDOWN_MS = 60_000L'));
      expect(listProvider, contains('internal fun isNonCryptoMarket'));
      expect(listProvider, contains('ACTION_OPEN_SUBSCRIPTION_PLANS'));
      expect(listProvider, contains('AlarmerBentoWidgetProvider.updateAllWidgets(context)'));

      expect(bentoProvider, contains('class AlarmerBentoWidgetProvider'));
      expect(bentoProvider, contains('isWidgetLocked(context)'));
      expect(bentoProvider, contains('remainingManualCooldownSec(context)'));

      expect(listLayout, contains('@+id/widget_locked_container'));
      expect(bentoLayout, contains('@+id/bento_grid_container'));
      expect(bentoLayout, contains('@+id/bento_locked_container'));

      for (int i = 0; i < 4; i++) {
        expect(bentoLayout, contains('@+id/bento_tile_$i'));
        expect(bentoLayout, contains('@+id/bento_symbol_$i'));
        expect(bentoLayout, contains('@+id/bento_price_$i'));
        expect(bentoLayout, contains('@+id/bento_target_$i'));
        expect(bentoLayout, contains('@+id/bento_empty_$i'));
      }
    });
  });
}
