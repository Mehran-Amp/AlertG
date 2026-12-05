import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/services/native_widget_sync_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';
import 'package:bitcoin_checker/features/widgets/alert_home_widget.dart';

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;
  _InMemoryRepo(this._rules) : super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);
}

AlertRule _makeRule({
  String uuid = 'r1',
  String baseCurrency = 'فولاد',
  String counterCurrency = 'IRR',
  String marketSymbol = '46348559193224090',
  String exchangeId = 'tsetmc',
  AlertConditionType conditionType = AlertConditionType.priceThreshold,
  AlertDirection direction = AlertDirection.above,
  TriggerMode triggerMode = TriggerMode.oneShot,
  double? targetPrice,
  double? upperTargetPrice,
  double? lowerTargetPrice,
  double? percent,
  double? deltaAbsolute,
  double? basePrice,
  double? lastCheckedPrice,
  double? currentVolume,
  double? minQueueVolume,
  bool isActive = true,
  bool isTriggered = false,
  bool? serverMarketOpen,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 60,
    conditionType: conditionType,
    direction: direction,
    triggerMode: triggerMode,
    targetPrice: targetPrice,
    upperTargetPrice: upperTargetPrice,
    lowerTargetPrice: lowerTargetPrice,
    percent: percent,
    deltaAbsolute: deltaAbsolute,
    basePrice: basePrice,
    lastCheckedPrice: lastCheckedPrice,
    currentVolume: currentVolume,
    minQueueVolume: minQueueVolume,
    isActive: isActive,
    isTriggered: isTriggered,
    serverMarketOpen: serverMarketOpen,
    createdAt: DateTime.utc(2026, 12, 1, 9, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeWidgetSyncService — Iran Bourse (tsetmc) & Rial accuracy', () {
    test('formats tsetmc strictly in Rials (ریال), recognizes بورس تهران, and never shows bogus -89% target-distance', () {
      // Previously, target=10,000 vs current=90,000 produced -88.89% (-89%) in the widget badge
      // even though the stock actually rose +2.27% from baseline 88,000!
      final bourseRule = _makeRule(
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        exchangeId: 'tsetmc',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.below,
        basePrice: 88000,
        lastCheckedPrice: 90000,
        targetPrice: 10000,
        serverMarketOpen: false,
      );

      final vm = NativeWidgetSyncService.computeRowViewModel(bourseRule);
      expect(vm.isBourseAsset, isTrue);
      expect(vm.isIranAsset, isTrue);
      expect(vm.symbolTitle, 'فولاد');
      expect(vm.symbolTitle.contains('46348559'), isFalse);
      expect(vm.sourceLabel, 'بورس تهران (بسته)');
      expect(vm.formattedPrice, '90,000 ریال');
      expect(vm.formattedPrice.contains('ت'), isFalse);
      expect(vm.targetText, contains('10,000 ریال'));

      // Badge must match WatchlistPage's true baseline % change (+2.27%), NOT -88.89%!
      expect(vm.badgeText, '+2.27% ▲');
      expect(vm.badgeText.contains('-88'), isFalse);
      expect(vm.badgeText.contains('-89'), isFalse);
      expect(vm.isPositive, isTrue);
      expect(vm.isNegative, isFalse);

      // Moving upward when direction is below -> 0% progress (matches WatchlistPage)
      expect(vm.proximity, computeTargetProgressState(bourseRule).percentageInt);
      expect(vm.proximity, 0);
    });

    test('handles tsetmc volumeAbove and queueBuy with exact Watchlist parity', () {
      final volRule = _makeRule(
        uuid: 'vol1',
        baseCurrency: 'وبملت',
        conditionType: AlertConditionType.volumeAbove,
        basePrice: 2400,
        lastCheckedPrice: 2450,
        targetPrice: 50000000, // 50M shares target
        currentVolume: 32000000, // 32M shares traded
      );

      final vmVol = NativeWidgetSyncService.computeRowViewModel(volRule);
      expect(vmVol.formattedPrice, '2,450 ریال');
      expect(vmVol.targetText, 'حجم هدف: 50.0M سهم');
      expect(vmVol.badgeText, '32.0M سهم');
      expect(vmVol.proximity, computeTargetProgressState(volRule).percentageInt);
      expect(vmVol.proximity, 64);

      final queueRule = _makeRule(
        uuid: 'q1',
        baseCurrency: 'شستا',
        conditionType: AlertConditionType.queueBuy,
        basePrice: 1200,
        lastCheckedPrice: 1200,
        minQueueVolume: 10000000,
      );

      final vmQueue = NativeWidgetSyncService.computeRowViewModel(queueRule);
      expect(vmQueue.formattedPrice, '1,200 ریال');
      expect(vmQueue.targetText, 'صف خرید ≥ 10.0M سهم');
      expect(vmQueue.badgeText, '• 0.00%');
      expect(vmQueue.isNeutral, isTrue);
      expect(vmQueue.proximity, 0);
      expect(vmQueue.proximity, computeTargetProgressState(queueRule).percentageInt);
    });

    test('never appends /ریال or /IRR to Persian symbol titles and enforces left-aligned symbol column in all Android widget layouts', () {
      final iranRialRule = _makeRule(
        baseCurrency: 'فولاد',
        counterCurrency: 'ریال',
        marketSymbol: 'فولاد',
        exchangeId: 'iran_market',
      );
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(iranRialRule),
        'فولاد',
      );

      final customPersianRule = _makeRule(
        baseCurrency: 'سهام آزمایشی',
        counterCurrency: 'IRR',
        marketSymbol: 'TEST_IRR',
        exchangeId: 'custom_ex',
      );
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(customPersianRule),
        'سهام آزمایشی',
      );

      for (final path in const [
        'android/app/src/main/res/layout/alarmer_date_ticker_row_item.xml',
        'android/app/src/main/res/layout/alarmer_widget_row_item.xml',
        'android/app/src/main/res/layout/alarmer_bento_widget_layout.xml',
        'android/app/src/main/res/layout/alarmer_market_widget_layout.xml',
      ]) {
        final xml = File(path).readAsStringSync();
        expect(xml, contains('android:layoutDirection="ltr"'));
        expect(xml, contains('android:gravity="left|center_vertical"'));
        expect(xml, contains('android:textDirection="ltr"'));
      }
    });
  });

  group('NativeWidgetSyncService — 1:1 WatchlistPage parity across all condition types', () {
    test('matches computeTargetProgressState for single, bothSides, percentChange, and paused rules', () {
      final bothWayUp = _makeRule(
        uuid: 'bw1',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        exchangeId: 'binance',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        basePrice: 90000,
        lastCheckedPrice: 95000,
        upperTargetPrice: 100000,
        lowerTargetPrice: 80000,
      );
      final vmUp = NativeWidgetSyncService.computeRowViewModel(bothWayUp);
      expect(vmUp.proximity, computeTargetProgressState(bothWayUp).percentageInt);
      expect(vmUp.proximity, 50);
      expect(vmUp.badgeText, '+5.56% ▲');
      expect(vmUp.isPositive, isTrue);

      final bothWayDown = _makeRule(
        uuid: 'bw2',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        exchangeId: 'binance',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        basePrice: 90000,
        lastCheckedPrice: 81000,
        upperTargetPrice: 100000,
        lowerTargetPrice: 80000,
      );
      final vmDown = NativeWidgetSyncService.computeRowViewModel(bothWayDown);
      expect(vmDown.proximity, computeTargetProgressState(bothWayDown).percentageInt);
      expect(vmDown.proximity, 90);
      expect(vmDown.isNearTarget, isTrue);
      expect(vmDown.badgeText, '🔥 -10.00% ▼');

      final pausedRule = _makeRule(
        uuid: 'p1',
        baseCurrency: 'GERAM18',
        counterCurrency: 'TMN',
        marketSymbol: 'GERAM18',
        exchangeId: 'iran_market',
        basePrice: 6500000,
        lastCheckedPrice: 6550000,
        targetPrice: 6800000,
        isActive: false,
        isTriggered: false,
      );
      final vmPaused = NativeWidgetSyncService.computeRowViewModel(pausedRule);
      expect(vmPaused.formattedPrice, '6,550,000 ت');
      expect(vmPaused.badgeText, '⏸ متوقف');
      expect(vmPaused.isNeutral, isTrue);
      expect(vmPaused.proximity, 0);
    });

    test('serializes full both-way, delta, volume, and Bourse Rial metadata for Kotlin refresh', () async {
      const lifecycleChannel =
          MethodChannel('com.example.bitcoin_checker/app_lifecycle');
      const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
      final List<Map<String, dynamic>> sent = [];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(lifecycleChannel, (call) async {
        if (call.method == 'updateWidgetList') {
          sent.add(jsonDecode((call.arguments as Map)['json'] as String) as Map<String, dynamic>);
        }
        return true;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(widgetChannel, (_) async => true);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(lifecycleChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(widgetChannel, null);
      });

      final bourseBoth = _makeRule(
        uuid: 'sync1',
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        exchangeId: 'tsetmc',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        basePrice: 7000,
        lastCheckedPrice: 7200,
        upperTargetPrice: 7500,
        lowerTargetPrice: 6500,
      );

      await NativeWidgetSyncService.syncAlerts([bourseBoth]);
      expect(sent.length, 1);
      final payload = sent.single;
      expect(payload['lastRefreshEpochMs'], isA<int>());
      final item = (payload['items'] as List).single as Map<String, dynamic>;
      expect(item['isBourseAsset'], isTrue);
      expect(item['counterCurrency'], 'IRR');
      expect(item['price'], '7,200 ریال');
      expect(item['upperTargetPrice'], 7500.0);
      expect(item['lowerTargetPrice'], 6500.0);
      expect(item['baseSourceLabel'], 'بورس تهران');
      expect(item['proximity'], 40);
      expect(item['badge'], '+2.86% ▲');
    });
  });

  group('AlertHomeWidgetView — renders Bourse, neutral, and paused rows cleanly', () {
    testWidgets('renders tsetmc Rial, neutral 0%, and paused alerts in Dark & Light themes without overflow', (tester) async {
      final repo = _InMemoryRepo([
        _makeRule(
          uuid: 'w1',
          baseCurrency: 'فولاد',
          basePrice: 7000,
          lastCheckedPrice: 7200,
          targetPrice: 7500,
        ),
        _makeRule(
          uuid: 'w2',
          baseCurrency: 'شستا',
          conditionType: AlertConditionType.queueBuy,
          basePrice: 1200,
          lastCheckedPrice: 1200,
        ),
        _makeRule(
          uuid: 'w3',
          baseCurrency: 'GERAM18',
          counterCurrency: 'TMN',
          marketSymbol: 'GERAM18',
          exchangeId: 'iran_market',
          basePrice: 6500000,
          lastCheckedPrice: 6500000,
          targetPrice: 7000000,
          isActive: false,
          isTriggered: false,
        ),
      ]);

      for (final isDark in const [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: isDark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true),
            home: Scaffold(
              body: AlertHomeWidgetView(
                repository: repo,
                lang: 'fa',
                onAddNew: () {},
                onRefresh: () {},
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('7,200 ریال'), findsOneWidget);
        expect(find.text('• 0.00%'), findsOneWidget);
        expect(find.text('⏸ متوقف'), findsOneWidget);
      }
    });
  });
}
