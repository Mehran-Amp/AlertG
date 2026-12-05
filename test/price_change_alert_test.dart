import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/native_widget_sync_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/condition_evaluator.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'en'})
      : _fakeSettings = AppSettings(
          language: language,
          showMarketEventsBanner: false,
        ),
        super('');

  @override
  AppSettings get settings => _fakeSettings;

  @override
  Future<void> updateSettings(AppSettings newSettings) async {
    _fakeSettings = newSettings;
    notifyListeners();
  }
}

class _NoopNotificationService implements NotificationServiceInterface {
  @override
  Future<AlertDispatchResult> enqueueCriticalAlert({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? soundName,
    double volume = 1.0,
    bool soundEnabled = true,
    bool vibrationEnabled = true,
    bool flashEnabled = false,
    bool ttsEnabled = false,
    String? speechText,
    bool inAppFeedback = true,
    bool waitForSpeech = true,
    Duration maxWait = const Duration(seconds: 6),
  }) async {
    return AlertDispatchResult.shown;
  }
}

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;

  _InMemoryRepo(List<AlertRule> seed)
      : _rules = List<AlertRule>.from(seed),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_rules));

  @override
  Future<void> saveRule(AlertRule rule, {bool syncToServer = true}) async {
    final idx = _rules.indexWhere((r) => r.uuid == rule.uuid);
    if (idx >= 0) {
      _rules[idx] = rule;
    } else {
      _rules.add(rule);
    }
  }

  @override
  int consumeRemovedCoinExNoticeCount() => 0;
}

AlertRule _btcPriceChangeRule({
  AlertDirection direction = AlertDirection.bothSides,
  double delta = 500.0,
  double basePrice = 60000.0,
  double lastCheckedPrice = 60250.0,
}) {
  return AlertRule.create(
    pair: const CurrencyPair(
      baseCurrency: 'BTC',
      counterCurrency: 'USDT',
      marketSymbol: 'BTCUSDT',
    ),
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.absolutePriceChange,
    direction: direction,
    deltaAbsolute: delta,
    currentPrice: basePrice,
  ).copyWith(lastCheckedPrice: lastCheckedPrice);
}

void main() {
  group('Price Change (absolutePriceChange) model & evaluator', () {
    test('AlertRule.create derives TriggerMode.recurring across all 3 directions and round-trips JSON', () {
      for (final dir in [
        AlertDirection.bothSides,
        AlertDirection.above,
        AlertDirection.below,
      ]) {
        final rule = _btcPriceChangeRule(direction: dir, delta: 500.0);
        expect(rule.conditionType, AlertConditionType.absolutePriceChange);
        expect(rule.direction, dir);
        expect(rule.deltaAbsolute, 500.0);
        expect(rule.triggerMode, TriggerMode.recurring);

        final decoded = AlertRule.fromJson(rule.toJson());
        expect(decoded.conditionType, AlertConditionType.absolutePriceChange);
        expect(decoded.direction, dir);
        expect(decoded.deltaAbsolute, 500.0);
        expect(decoded.triggerMode, TriggerMode.recurring);
      }
    });

    test('AlertRule.copyWith clears stale condition fields when switching condition types', () {
      final pctRule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
        ),
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.bothSides,
        percent: 2.5,
        currentPrice: 60000.0,
      );

      final switched = pctRule.copyWith(
        conditionType: AlertConditionType.absolutePriceChange,
        deltaAbsolute: 500.0,
        clearPercent: true,
        clearTargetPrice: true,
      );
      expect(switched.conditionType, AlertConditionType.absolutePriceChange);
      expect(switched.deltaAbsolute, 500.0);
      expect(switched.percent, isNull);
      expect(switched.targetPrice, isNull);
    });

    test('ConditionEvaluator evaluates Both way, Above only, and Below only with rolling basePrice', () {
      // 1. Both way: +500 triggers and rolls basePrice
      final bothRule = _btcPriceChangeRule(direction: AlertDirection.bothSides);
      expect(
        ConditionEvaluator.evaluate(rule: bothRule, currentPrice: 60499.0).isTriggered,
        isFalse,
      );
      final upRes = ConditionEvaluator.evaluate(rule: bothRule, currentPrice: 60500.0);
      expect(upRes.isTriggered, isTrue);
      expect(upRes.newBasePrice, 60500.0);
      expect(upRes.newIsActive, isTrue);
      expect(upRes.newIsTriggered, isFalse);

      final downRes = ConditionEvaluator.evaluate(rule: bothRule, currentPrice: 59500.0);
      expect(downRes.isTriggered, isTrue);
      expect(downRes.newBasePrice, 59500.0);

      // 2. Above only: ignores drop, triggers on +500
      final aboveRule = _btcPriceChangeRule(direction: AlertDirection.above);
      expect(
        ConditionEvaluator.evaluate(rule: aboveRule, currentPrice: 59000.0).isTriggered,
        isFalse,
      );
      final aboveHit = ConditionEvaluator.evaluate(rule: aboveRule, currentPrice: 60500.0);
      expect(aboveHit.isTriggered, isTrue);
      expect(aboveHit.newBasePrice, 60500.0);

      // 3. Below only: ignores rise, triggers on -500
      final belowRule = _btcPriceChangeRule(direction: AlertDirection.below);
      expect(
        ConditionEvaluator.evaluate(rule: belowRule, currentPrice: 61000.0).isTriggered,
        isFalse,
      );
      final belowHit = ConditionEvaluator.evaluate(rule: belowRule, currentPrice: 59500.0);
      expect(belowHit.isTriggered, isTrue);
      expect(belowHit.newBasePrice, 59500.0);
    });

    test('Phase R4: recurring absolutePriceChange stays active, sets cooldown, and resets basePrice across cycles while oneShot closes', () {
      final recurringRule = _btcPriceChangeRule(
        direction: AlertDirection.above,
        delta: 500.0,
        basePrice: 60000.0,
      );
      expect(recurringRule.triggerMode, TriggerMode.recurring);

      final firstHit = ConditionEvaluator.evaluate(
        rule: recurringRule,
        currentPrice: 60500.0,
      );
      expect(firstHit.isTriggered, isTrue);
      expect(firstHit.newIsActive, isTrue);
      expect(firstHit.newIsTriggered, isFalse);
      expect(firstHit.newBasePrice, 60500.0);
      expect(firstHit.cooldownUntil, isNotNull);

      // Next cycle after cooldown using the rolled baseline (60500.0)
      final nextCycleRule = recurringRule.copyWith(
        basePrice: firstHit.newBasePrice,
        isActive: firstHit.newIsActive,
        isTriggered: firstHit.newIsTriggered,
      );
      expect(
        ConditionEvaluator.evaluate(rule: nextCycleRule, currentPrice: 60999.0).isTriggered,
        isFalse,
      );
      final secondHit = ConditionEvaluator.evaluate(
        rule: nextCycleRule,
        currentPrice: 61000.0,
      );
      expect(secondHit.isTriggered, isTrue);
      expect(secondHit.newIsActive, isTrue);
      expect(secondHit.newIsTriggered, isFalse);
      expect(secondHit.newBasePrice, 61000.0);
      expect(secondHit.cooldownUntil, isNotNull);

      final oneShotRule = recurringRule.copyWith(triggerMode: TriggerMode.oneShot);
      final oneShotHit = ConditionEvaluator.evaluate(
        rule: oneShotRule,
        currentPrice: 60500.0,
      );
      expect(oneShotHit.isTriggered, isTrue);
      expect(oneShotHit.newIsActive, isFalse);
      expect(oneShotHit.newIsTriggered, isTrue);
      expect(oneShotHit.newBasePrice, 60500.0);
      expect(oneShotHit.cooldownUntil, isNull);
    });

    test('computeTargetProgressState and NativeWidgetSyncService handle all 3 directions', () {
      final bothUp = _btcPriceChangeRule(
        direction: AlertDirection.bothSides,
        delta: 500.0,
        basePrice: 60000.0,
        lastCheckedPrice: 60250.0,
      );
      expect(computeTargetProgressState(bothUp).percentageInt, 50);

      final aboveDrop = _btcPriceChangeRule(
        direction: AlertDirection.above,
        delta: 500.0,
        basePrice: 60000.0,
        lastCheckedPrice: 59700.0,
      );
      expect(computeTargetProgressState(aboveDrop).percentageInt, 0);

      final belowDrop = _btcPriceChangeRule(
        direction: AlertDirection.below,
        delta: 500.0,
        basePrice: 60000.0,
        lastCheckedPrice: 59750.0,
      );
      expect(computeTargetProgressState(belowDrop).percentageInt, 50);

      final vmBoth = NativeWidgetSyncService.computeRowViewModel(bothUp);
      expect(vmBoth.targetText, contains('±'));
      expect(vmBoth.proximity, 50);
      expect(vmBoth.isDone, isFalse);

      final vmAbove = NativeWidgetSyncService.computeRowViewModel(
        _btcPriceChangeRule(direction: AlertDirection.above),
      );
      expect(vmAbove.targetText, contains('+'));

      final vmBelow = NativeWidgetSyncService.computeRowViewModel(belowDrop);
      expect(vmBelow.targetText, contains('-'));
      expect(vmBelow.proximity, 50);
    });
  });

  group('Price Change (absolutePriceChange) UI widget tests', () {
    testWidgets('CreateAlertFlow shows Price Change tab with Both way / Above only / Below only and live preview', (tester) async {
      tester.view.physicalSize = const Size(440, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ServerAlertService.registerLoadFailedProvider(() => true);
      final initial = _btcPriceChangeRule(
        direction: AlertDirection.bothSides,
        delta: 500.0,
        basePrice: 60000.0,
        lastCheckedPrice: 60000.0,
      );
      final repo = _InMemoryRepo([initial]);
      final registry = ExchangeRegistry();
      final settings = _FakeSettingsService(language: 'en');

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<JsonAlertRuleRepository>.value(value: repo),
            Provider<ExchangeRegistry>.value(value: registry),
            ChangeNotifierProvider<SettingsService>.value(value: settings),
          ],
          child: MaterialApp(
            home: CreateAlertFlow(
              repository: repo,
              registry: registry,
              initialRule: initial,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      // All 3 condition tabs exist without overflow
      expect(find.byKey(const Key('condition_tab_percent_change')), findsOneWidget);
      expect(find.byKey(const Key('condition_tab_price_change')), findsOneWidget);
      expect(find.byKey(const Key('condition_tab_price_target')), findsOneWidget);

      // Direction chips exist: Both way, Above only, Below only
      final bothLabel = AppStrings.get('both_ways', 'en');
      final aboveLabel = AppStrings.get('above_only', 'en');
      final belowLabel = AppStrings.get('below_only', 'en');
      expect(find.text(bothLabel), findsOneWidget);
      expect(find.text(aboveLabel), findsOneWidget);
      expect(find.text(belowLabel), findsOneWidget);

      // Price change amount field and live preview strip render for 500 on 60,000
      expect(find.byKey(const Key('price_change_amount_field')), findsOneWidget);
      expect(find.byKey(const Key('price_change_preview_strip')), findsOneWidget);
      expect(find.textContaining('60,500'), findsOneWidget);
      expect(find.textContaining('59,500'), findsOneWidget);

      // Switch to Above only -> lower preview disappears, upper stays
      await tester.ensureVisible(find.text(aboveLabel));
      await tester.tap(find.text(aboveLabel));
      await tester.pump();
      expect(find.textContaining('60,500'), findsOneWidget);
      expect(find.textContaining('59,500'), findsNothing);

      // Switch to Below only -> upper preview disappears, lower stays
      await tester.ensureVisible(find.text(belowLabel));
      await tester.tap(find.text(belowLabel));
      await tester.pump();
      expect(find.textContaining('59,500'), findsOneWidget);
      expect(find.textContaining('60,500'), findsNothing);
    });

    testWidgets('WatchlistPage renders absolutePriceChange cards with direction-aware summary and zero overflow', (tester) async {
      tester.view.physicalSize = const Size(440, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ServerAlertService.registerLoadFailedProvider(() => true);
      final rules = [
        _btcPriceChangeRule(direction: AlertDirection.bothSides, delta: 500.0, basePrice: 60000.0, lastCheckedPrice: 60250.0),
        _btcPriceChangeRule(direction: AlertDirection.above, delta: 1000.0, basePrice: 60000.0, lastCheckedPrice: 60500.0),
        _btcPriceChangeRule(direction: AlertDirection.below, delta: 250.0, basePrice: 60000.0, lastCheckedPrice: 59875.0),
      ];
      final repo = _InMemoryRepo(rules);
      final registry = ExchangeRegistry();
      final settings = _FakeSettingsService(language: 'en');
      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
        settingsService: settings,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<JsonAlertRuleRepository>.value(value: repo),
            Provider<ExchangeRegistry>.value(value: registry),
            Provider<SchedulerService>.value(value: scheduler),
            ChangeNotifierProvider<SettingsService>.value(value: settings),
          ],
          child: const MaterialApp(home: WatchlistPage()),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(find.text('Price change: ±\u202A\$500\u202C'), findsOneWidget);
      expect(find.text('Price increase: +\u202A\$1,000\u202C'), findsOneWidget);
      expect(find.text('Price drop: -\u202A\$250\u202C'), findsOneWidget);
    });
  });
}
