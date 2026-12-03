import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

/// Safety-net baseline pin test for the actual main-screen alert card rendered
/// inside [WatchlistPage] (`_WatchlistPageState._buildAlertCard`).
///
/// Locks down current texts, keys (`ValueKey(rule.uuid)`, `Key(rule.uuid)`),
/// card height (`115.0`), compact 16px progress strip, progress fraction, and
/// zero layout overflow across crypto, stock, and Iranian Bourse (`tsetmc`)
/// rules.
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

class _InMemoryAlertRuleRepository extends JsonAlertRuleRepository {
  final List<AlertRule> _seededRules;

  _InMemoryAlertRuleRepository(List<AlertRule> rules)
      : _seededRules = List<AlertRule>.from(rules),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_seededRules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_seededRules));

  @override
  int consumeRemovedCoinExNoticeCount() => 0;
}

Widget _wrapWatchlistPage(
  List<AlertRule> rules, {
  String language = 'en',
  Brightness brightness = Brightness.light,
}) {
  ServerAlertService.registerLoadFailedProvider(() => true);
  final repo = _InMemoryAlertRuleRepository(rules);
  final registry = ExchangeRegistry();
  final settingsService = _FakeSettingsService(language: language);
  final scheduler = SchedulerService(
    alertRuleRepository: repo,
    exchangeRegistry: registry,
    notificationService: _NoopNotificationService(),
    settingsService: settingsService,
  );
  final isRtl = language == 'fa' || language == 'ar' || language == 'ckb';

  return MultiProvider(
    key: UniqueKey(),
    providers: [
      Provider<JsonAlertRuleRepository>.value(value: repo),
      Provider<ExchangeRegistry>.value(value: registry),
      Provider<SchedulerService>.value(value: scheduler),
      ChangeNotifierProvider<SettingsService>.value(value: settingsService),
    ],
    child: MaterialApp(
      theme: brightness == Brightness.dark
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true),
      home: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: const WatchlistPage(),
      ),
    ),
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(440, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

AlertRule _cryptoRule({bool isActive = true}) {
  return AlertRule(
    uuid: 'watchlist-pin-crypto-btc',
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTCUSDT',
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 100000.0,
    basePrice: 90000.0,
    lastCheckedPrice: 95000.0,
    previousPrice: 90000.0,
    customNote: 'Breakout watch',
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: true,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

AlertRule _stockRule({bool isActive = true}) {
  return AlertRule(
    uuid: 'watchlist-pin-stock-aapl',
    baseCurrency: 'AAPL',
    counterCurrency: 'USD',
    marketSymbol: 'AAPL',
    exchangeId: 'global_stocks',
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 250.0,
    basePrice: 200.0,
    lastCheckedPrice: 225.0,
    previousPrice: 220.0,
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

AlertRule _boursePriceRule({bool isActive = true}) {
  return AlertRule(
    uuid: 'watchlist-pin-bourse-price',
    baseCurrency: 'فولاد',
    counterCurrency: 'IRR',
    marketSymbol: '46348559193224090',
    exchangeId: bourseExchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 6000.0,
    basePrice: 5000.0,
    lastCheckedPrice: 5400.0,
    previousPrice: 5000.0,
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

AlertRule _bourseVolumeRule({double? currentVolume = 3500000.0}) {
  return AlertRule(
    uuid: 'watchlist-pin-bourse-volume',
    baseCurrency: 'توریل',
    counterCurrency: 'IRR',
    marketSymbol: '35425587644337450',
    exchangeId: bourseExchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.volumeAbove,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 10000000.0,
    basePrice: 4900.0,
    lastCheckedPrice: 5000.0,
    currentVolume: currentVolume,
    soundEnabled: true,
    vibrationEnabled: true,
    ttsEnabled: false,
    createdAt: DateTime(2026, 11, 29, 10, 0),
  );
}

Finder _cardDismissibleFinder(AlertRule rule) =>
    find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.byWidgetPredicate(
        (w) => w is Dismissible && w.key == Key(rule.uuid),
      ),
    );

void main() {
  group('WatchlistPage._buildAlertCard baseline pin tests', () {
    testWidgets(
        'pins crypto WatchlistPage card texts, keys, 115px height, 16px progress strip and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _cryptoRule();

      await tester.pumpWidget(_wrapWatchlistPage([rule], language: 'en'));
      expect(tester.takeException(), isNull);

      final dismissible = _cardDismissibleFinder(rule);
      expect(dismissible, findsOneWidget);
      expect(tester.getSize(dismissible).height, 115.0);
      expect(
        tester
            .getSize(find.byKey(const Key('watchlist_card_progress_strip')))
            .height,
        16.0,
      );

      expect(find.text('BTC / USDT'), findsOneWidget);
      expect(find.text('Bitcoin'), findsOneWidget);
      expect(find.byIcon(Icons.edit_note_rounded), findsOneWidget);
      expect(find.text('\u202A\$90,000\u202C'), findsOneWidget);
      expect(find.text('\u202A\$95,000\u202C'), findsOneWidget);
      expect(find.text('▲ +5.56%'), findsOneWidget);
      expect(
        find.text('Crosses above \u202A\$100,000\u202C'),
        findsOneWidget,
      );
      expect(find.text('50%'), findsNothing);
      expect(find.byKey(const Key('watchlist_card_progress_done')), findsNothing);
      expect(find.text('1 Min'), findsOneWidget);
      expect(find.byIcon(Icons.record_voice_over_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      expect(find.byIcon(Icons.vibration_rounded), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_bottom_rounded), findsNothing);
      expect(find.text('Check Now'), findsOneWidget);

      final fracBox = find.descendant(
        of: dismissible,
        matching: find.byType(FractionallySizedBox),
      );
      expect(fracBox, findsOneWidget);
      expect(
        tester.widget<FractionallySizedBox>(fracBox).widthFactor,
        closeTo(0.50, 1e-6),
      );
    });

    testWidgets(
        'pins stock WatchlistPage card texts, keys, 115px height and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _stockRule();

      await tester.pumpWidget(_wrapWatchlistPage([rule], language: 'en'));
      expect(tester.takeException(), isNull);

      final dismissible = _cardDismissibleFinder(rule);
      expect(dismissible, findsOneWidget);
      expect(tester.getSize(dismissible).height, 115.0);

      expect(find.text('AAPL / USD'), findsOneWidget);
      expect(find.text('Apple Inc.'), findsOneWidget);
      expect(find.text('\u202A\$220\u202C'), findsOneWidget);
      expect(find.text('\u202A\$225\u202C'), findsOneWidget);
      expect(find.text('▲ +12.50%'), findsOneWidget);
      expect(find.text('Crosses above \u202A\$250\u202C'), findsOneWidget);
      expect(find.text('50%'), findsNothing);
      expect(find.text('3 Min'), findsOneWidget);
      expect(find.text('Check Now'), findsOneWidget);

      final fracBox = find.descendant(
        of: dismissible,
        matching: find.byType(FractionallySizedBox),
      );
      expect(fracBox, findsOneWidget);
      expect(
        tester.widget<FractionallySizedBox>(fracBox).widthFactor,
        closeTo(0.50, 1e-6),
      );
    });

    testWidgets(
        'pins Bourse (tsetmc) price WatchlistPage card texts, keys, 115px height and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _boursePriceRule();

      await tester.pumpWidget(_wrapWatchlistPage([rule], language: 'fa'));
      expect(tester.takeException(), isNull);

      final dismissible = _cardDismissibleFinder(rule);
      expect(dismissible, findsOneWidget);
      expect(tester.getSize(dismissible).height, 115.0);

      expect(find.text('فولاد / IRR'), findsOneWidget);
      expect(find.text('5,000 IRR'), findsOneWidget);
      expect(find.text('۵,۴۰۰ ریال', findRichText: true), findsOneWidget);
      expect(find.text('▲ +8.00%'), findsOneWidget);
      expect(find.text('Crosses above 6,000 IRR'), findsOneWidget);
      expect(find.text('40%'), findsNothing);
      expect(find.text('3 Min'), findsOneWidget);
      expect(find.text('Check Now'), findsOneWidget);

      final fracBox = find.descendant(
        of: dismissible,
        matching: find.byType(FractionallySizedBox),
      );
      expect(fracBox, findsOneWidget);
      expect(
        tester.widget<FractionallySizedBox>(fracBox).widthFactor,
        closeTo(0.40, 1e-6),
      );
    });

    testWidgets(
        'pins Bourse (tsetmc) volumeAbove WatchlistPage card texts, progress, 115px height and zero overflow',
        (tester) async {
      _setPhoneViewport(tester);
      final rule = _bourseVolumeRule(currentVolume: 3500000.0);

      await tester.pumpWidget(_wrapWatchlistPage([rule], language: 'fa'));
      expect(tester.takeException(), isNull);

      final dismissible = _cardDismissibleFinder(rule);
      expect(dismissible, findsOneWidget);
      expect(tester.getSize(dismissible).height, 115.0);

      expect(find.text('توریل / IRR'), findsOneWidget);
      expect(find.text('4,900 IRR'), findsOneWidget);
      expect(find.text('۵,۰۰۰ ریال', findRichText: true), findsOneWidget);
      expect(find.text('Vol 3,500,000 / 10,000,000'), findsOneWidget);
      expect(find.text('35%'), findsNothing);
      expect(find.text('3 Min'), findsOneWidget);
      expect(find.text('Check Now'), findsOneWidget);

      final fracBox = find.descendant(
        of: dismissible,
        matching: find.byType(FractionallySizedBox),
      );
      expect(fracBox, findsOneWidget);
      expect(
        tester.widget<FractionallySizedBox>(fracBox).widthFactor,
        closeTo(0.35, 1e-6),
      );
    });

    testWidgets(
        'pins inactive state, 115px card height, and zero overflow across light and dark themes for all three markets',
        (tester) async {
      _setPhoneViewport(tester);

      final inactiveBourse = _boursePriceRule(isActive: false);
      await tester.pumpWidget(
        _wrapWatchlistPage(
          [inactiveBourse],
          language: 'fa',
          brightness: Brightness.dark,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_paused')), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_bottom_rounded), findsNothing);
      expect(
        tester.getSize(_cardDismissibleFinder(inactiveBourse)).height,
        115.0,
      );

      for (final brightness in [Brightness.light, Brightness.dark]) {
        for (final entry in [
          (_cryptoRule(), 'en'),
          (_stockRule(), 'en'),
          (_boursePriceRule(), 'fa'),
          (_bourseVolumeRule(), 'fa'),
        ]) {
          await tester.pumpWidget(
            _wrapWatchlistPage(
              [entry.$1],
              language: entry.$2,
              brightness: brightness,
            ),
          );
          expect(tester.takeException(), isNull);
          expect(
            tester.getSize(_cardDismissibleFinder(entry.$1)).height,
            115.0,
          );
        }
      }
    });

    testWidgets('shows Done badge on triggered one-shot alert strip', (tester) async {
      _setPhoneViewport(tester);
      final triggeredRule = _cryptoRule(isActive: false).copyWith(
        isTriggered: true,
        lastTriggeredAt: DateTime(2026, 11, 29, 10, 5),
        lastCheckedPrice: 100500.0,
      );

      await tester.pumpWidget(_wrapWatchlistPage([triggeredRule], language: 'en'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('watchlist_card_progress_done')), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('100%'), findsNothing);
    });
  });
}
