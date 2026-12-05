import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/exchanges/base/exchange.dart';
import 'package:bitcoin_checker/features/exchanges/base/models/market_ticker.dart';
import 'package:bitcoin_checker/features/exchanges/base/models/price_snapshot.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

class _ConfigurableFakeExchange extends Exchange {
  @override
  final String id;

  @override
  String get name => 'Fake Exchange';

  @override
  String get defaultCounterCurrency => 'USDT';

  int fetchCalls = 0;
  Future<MarketTicker> Function(CurrencyPair pair) onFetchTicker;

  _ConfigurableFakeExchange({
    required this.id,
    required this.onFetchTicker,
  });

  @override
  Future<List<CurrencyPair>> fetchCurrencyPairs() async => const [];

  @override
  Future<PriceSnapshot> fetchSnapshot(CurrencyPair pair) async {
    final t = await fetchTicker(pair);
    return PriceSnapshot(
      price: t.lastPrice,
      volume: t.volume24h,
      fetchedAt: t.timestamp,
    );
  }

  @override
  Future<MarketTicker> fetchTicker(CurrencyPair pair) async {
    fetchCalls++;
    return await onFetchTicker(pair);
  }
}

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'fa'})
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

  @override
  Future<bool> updateRule(
    String uuid,
    AlertRule Function(AlertRule current) mutate, {
    bool syncToServer = false,
  }) async {
    final idx = _seededRules.indexWhere((r) => r.uuid == uuid);
    if (idx < 0) return false;
    _seededRules[idx] = mutate(_seededRules[idx]);
    return true;
  }
}

final DateTime _fixedNow = DateTime.utc(2026, 11, 29, 12, 0, 0);

AlertRule _makeRule({
  required String uuid,
  required String exchangeId,
  required String baseCurrency,
  required String counterCurrency,
  required String marketSymbol,
  double targetPrice = 200000.0,
  double basePrice = 90000.0,
  double lastCheckedPrice = 95000.0,
  bool? serverMarketOpen,
  String? serverMarketState,
  String? serverMarketNextOpenFa,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: targetPrice,
    basePrice: basePrice,
    lastCheckedPrice: lastCheckedPrice,
    previousPrice: basePrice,
    serverMarketOpen: serverMarketOpen,
    serverMarketState: serverMarketState,
    serverMarketNextOpenFa: serverMarketNextOpenFa,
    createdAt: DateTime.utc(2026, 11, 29, 10, 0, 0),
  );
}

Widget _wrapWatchlistPage({
  required List<AlertRule> rules,
  required ExchangeRegistry registry,
  String language = 'fa',
}) {
  ServerAlertService.registerLoadFailedProvider(() => true);
  final repo = _InMemoryAlertRuleRepository(rules);
  final settingsService = _FakeSettingsService(language: language);
  final scheduler = SchedulerService(
    alertRuleRepository: repo,
    exchangeRegistry: registry,
    notificationService: _NoopNotificationService(),
    settingsService: settingsService,
  );
  final isRtl = AppStrings.isRtl(language);

  return MultiProvider(
    key: UniqueKey(),
    providers: [
      Provider<JsonAlertRuleRepository>.value(value: repo),
      Provider<ExchangeRegistry>.value(value: registry),
      Provider<SchedulerService>.value(value: scheduler),
      ChangeNotifierProvider<SettingsService>.value(value: settingsService),
    ],
    child: MaterialApp(
      home: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: WatchlistPage(clock: () => _fixedNow),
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;

  setUpAll(() {
    testDir = Directory.systemTemp.createTempSync('phase31d_check_now_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'getApplicationDocumentsDirectory') {
          return testDir.path;
        }
        return null;
      },
    );
  });

  tearDownAll(() {
    try {
      if (testDir.existsSync()) {
        testDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.resetServerStatusRefreshForTesting();
    ServerAlertService.setBaseUrlForTesting('https://example.invalid');
  });

  tearDown(() {
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.resetServerStatusRefreshForTesting();
  });

  group('Phase 31d — SchedulerService.checkRuleNow unit tests for all 5 CheckOutcome values', () {
    test('1. Bourse (tsetmc) always returns CheckOutcome.serverManaged without local fetch and triggers server status refresh', () async {
      final bourseRule = _makeRule(
        uuid: 'bourse-31d-1',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverMarketOpen: true,
      );
      final repo = _InMemoryAlertRuleRepository([bourseRule]);
      final registry = ExchangeRegistry();
      final fakeTsetmc = _ConfigurableFakeExchange(
        id: bourseExchangeId,
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: bourseExchangeId,
          pair: pair,
          lastPrice: 5500.0,
          volume24h: 1000.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeTsetmc);

      int serverStatusGets = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          serverStatusGets++;
          return http.Response(
            jsonEncode([
              {
                'id': 'bourse-31d-1',
                'exchange': 'tsetmc',
                'needs_attention': false,
                'last_checked_at': 1795948500.0,
                'market_open': true,
                'market_state': 'OPEN',
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final outcome = await scheduler.checkRuleNow(bourseRule);
      expect(outcome, CheckOutcome.serverManaged);
      // IB-17b: never evaluates Bourse locally
      expect(fakeTsetmc.fetchCalls, 0);
      // Triggers a server status refresh
      expect(serverStatusGets, 1);
    });

    test('2. serverMarketOpen == false returns CheckOutcome.marketClosed immediately without making any price request', () async {
      final closedStockRule = _makeRule(
        uuid: 'stock-closed-31d',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'AAPL',
        counterCurrency: 'USD',
        marketSymbol: 'AAPL',
        targetPrice: 300.0,
        basePrice: 220.0,
        lastCheckedPrice: 225.0,
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenFa: 'دوشنبه ساعت ۱۷:۰۰ به وقت تهران',
      );
      final closedForexRule = _makeRule(
        uuid: 'forex-closed-31d',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'EUR/USD',
        counterCurrency: 'USD',
        marketSymbol: 'EURUSD=X',
        targetPrice: 1.20,
        basePrice: 1.05,
        lastCheckedPrice: 1.08,
        serverMarketOpen: false,
        serverMarketState: 'WEEKEND_CLOSED',
      );

      final repo = _InMemoryAlertRuleRepository([closedStockRule, closedForexRule]);
      final registry = ExchangeRegistry();
      final fakeStocksAdapter = _ConfigurableFakeExchange(
        id: ExchangeRegistry.globalStocksId,
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: ExchangeRegistry.globalStocksId,
          pair: pair,
          lastPrice: 230.0,
          volume24h: 0.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeStocksAdapter);

      int priceHttpCalls = 0;
      int statusRefreshCalls = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          statusRefreshCalls++;
          return http.Response('[]', 200);
        }
        priceHttpCalls++;
        return http.Response('{}', 500);
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      expect(await scheduler.checkRuleNow(closedStockRule), CheckOutcome.marketClosed);
      expect(await scheduler.checkRuleNow(closedForexRule), CheckOutcome.marketClosed);
      expect(fakeStocksAdapter.fetchCalls, 0);
      expect(priceHttpCalls, 0);
      // 60s throttle on refreshServerAlertStatuses coalesces back-to-back calls into 1 GET
      expect(statusRefreshCalls, 1);
    });

    test('3. Valid positive price returns CheckOutcome.ok and updates lastCheckedPrice', () async {
      final cryptoRule = _makeRule(
        uuid: 'crypto-ok-31d',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        lastCheckedPrice: 95000.0,
        serverMarketOpen: true,
      );
      final repo = _InMemoryAlertRuleRepository([cryptoRule]);
      final registry = ExchangeRegistry();
      final fakeBinance = _ConfigurableFakeExchange(
        id: 'binance',
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: 'binance',
          pair: pair,
          lastPrice: 96500.0,
          volume24h: 1200.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeBinance);

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final outcome = await scheduler.checkRuleNow(cryptoRule);
      expect(outcome, CheckOutcome.ok);
      expect(fakeBinance.fetchCalls, 1);
      expect(repo.allRules.single.lastCheckedPrice, 96500.0);
    });

    test('4. Non-positive or missing price without SocketException/TimeoutException returns CheckOutcome.unavailable', () async {
      final stockRule = _makeRule(
        uuid: 'stock-unavail-31d',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'MSFT',
        counterCurrency: 'USD',
        marketSymbol: 'MSFT',
        lastCheckedPrice: 410.0,
        serverMarketOpen: true,
      );
      final repo = _InMemoryAlertRuleRepository([stockRule]);
      final registry = ExchangeRegistry();
      final fakeStocks = _ConfigurableFakeExchange(
        id: ExchangeRegistry.globalStocksId,
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: ExchangeRegistry.globalStocksId,
          pair: pair,
          lastPrice: 0.0,
          volume24h: 0.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeStocks);

      // Server fallback also returns 200 with price: 0 (no network error)
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        return http.Response(jsonEncode({'price': 0}), 200);
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final outcome = await scheduler.checkRuleNow(stockRule);
      expect(outcome, CheckOutcome.unavailable);
      expect(fakeStocks.fetchCalls, 1);
      // Preserves previous authentic price
      expect(repo.allRules.single.lastCheckedPrice, 410.0);
    });

    test('5. SocketException or TimeoutException returns CheckOutcome.offline', () async {
      final cryptoRule = _makeRule(
        uuid: 'crypto-offline-31d',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        lastCheckedPrice: 95000.0,
        serverMarketOpen: true,
      );
      final repo = _InMemoryAlertRuleRepository([cryptoRule]);
      final registry = ExchangeRegistry();

      final fakeBinance = _ConfigurableFakeExchange(
        id: 'binance',
        onFetchTicker: (pair) async =>
            throw const SocketException('Network unreachable'),
      );
      registry.register(fakeBinance);

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      expect(await scheduler.checkRuleNow(cryptoRule), CheckOutcome.offline);

      // Now test TimeoutException
      fakeBinance.onFetchTicker =
          (pair) async => throw TimeoutException('Request timed out');
      expect(await scheduler.checkRuleNow(cryptoRule), CheckOutcome.offline);
      expect(repo.allRules.single.lastCheckedPrice, 95000.0);
    });

    test('6. CheckOutcome.serverManaged forces refresh within 60s when Bourse rule has unknown market status', () async {
      final knownRule = _makeRule(
        uuid: 'bourse-known-1',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverMarketOpen: true,
        serverMarketState: 'OPEN',
      );
      final unknownRule = _makeRule(
        uuid: 'bourse-unknown-2',
        exchangeId: bourseExchangeId,
        baseCurrency: 'کارا',
        counterCurrency: 'IRR',
        marketSymbol: '71843282162462661',
      );
      final repo = _InMemoryAlertRuleRepository([knownRule, unknownRule]);
      final registry = ExchangeRegistry();

      int getCalls = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          getCalls++;
          return http.Response(
            jsonEncode([
              {
                'id': 'bourse-known-1',
                'exchange': 'tsetmc',
                'market_open': true,
                'market_state': 'OPEN',
              },
              {
                'id': 'bourse-unknown-2',
                'exchange': 'tsetmc',
                'market_open': false,
                'market_state': 'CLOSED',
                'market_next_open_fa': 'شنبه ۰۸:۳۰',
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final t0 = DateTime.utc(2026, 12, 5, 12, 0, 0);
      expect(
        await scheduler.checkRuleNow(knownRule, clock: () => t0),
        CheckOutcome.serverManaged,
      );
      expect(getCalls, 1);

      // 10s later: unknown status rule bypasses 60s cooldown so user does not stay stuck
      expect(
        await scheduler.checkRuleNow(
          unknownRule,
          clock: () => t0.add(const Duration(seconds: 10)),
        ),
        CheckOutcome.serverManaged,
      );
      expect(getCalls, 2);
    });
  });

  group('Phase 31e — Stale serverMarketOpen == false refresh before returning marketClosed', () {
    test('1. Stale closed status (false in repository, server returns market_open: true) refreshes rule and proceeds to fetch price => CheckOutcome.ok', () async {
      final staleClosedStock = _makeRule(
        uuid: 'stock-stale-closed-31e',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'AAPL',
        counterCurrency: 'USD',
        marketSymbol: 'AAPL',
        targetPrice: 300.0,
        basePrice: 220.0,
        lastCheckedPrice: 225.0,
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenFa: 'دوشنبه ساعت ۱۷:۰۰ به وقت تهران',
      );
      final repo = _InMemoryAlertRuleRepository([staleClosedStock]);
      final registry = ExchangeRegistry();
      final fakeStocksAdapter = _ConfigurableFakeExchange(
        id: ExchangeRegistry.globalStocksId,
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: ExchangeRegistry.globalStocksId,
          pair: pair,
          lastPrice: 234.50,
          volume24h: 10000.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeStocksAdapter);

      int refreshGets = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          refreshGets++;
          return http.Response(
            jsonEncode([
              {
                'id': 'stock-stale-closed-31e',
                'exchange': ExchangeRegistry.globalStocksId,
                'needs_attention': false,
                'last_checked_at': 1795950000.0,
                'market_open': true,
                'market_state': 'OPEN',
                'market_next_open_fa': null,
              },
            ]),
            200,
          );
        }
        return http.Response('{}', 500);
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final outcome = await scheduler.checkRuleNow(staleClosedStock);
      expect(outcome, CheckOutcome.ok);
      expect(refreshGets, 1);
      expect(fakeStocksAdapter.fetchCalls, 1);
      final updated = repo.allRules.single;
      expect(updated.serverMarketOpen, isTrue);
      expect(updated.serverMarketState, 'OPEN');
      expect(updated.serverMarketNextOpenFa, isNull);
      expect(updated.lastCheckedPrice, 234.50);
    });

    test('2. Still closed on server (false in repository, server returns market_open: false) => CheckOutcome.marketClosed with zero price fetches', () async {
      final stillClosedForex = _makeRule(
        uuid: 'forex-still-closed-31e',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'EUR/USD',
        counterCurrency: 'USD',
        marketSymbol: 'EURUSD=X',
        targetPrice: 1.20,
        basePrice: 1.05,
        lastCheckedPrice: 1.08,
        serverMarketOpen: false,
        serverMarketState: 'WEEKEND_CLOSED',
        serverMarketNextOpenFa: 'دوشنبه ۰۰:۳۰ بامداد',
      );
      final repo = _InMemoryAlertRuleRepository([stillClosedForex]);
      final registry = ExchangeRegistry();
      final fakeStocksAdapter = _ConfigurableFakeExchange(
        id: ExchangeRegistry.globalStocksId,
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: ExchangeRegistry.globalStocksId,
          pair: pair,
          lastPrice: 1.09,
          volume24h: 0.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeStocksAdapter);

      int refreshGets = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          refreshGets++;
          return http.Response(
            jsonEncode([
              {
                'id': 'forex-still-closed-31e',
                'exchange': ExchangeRegistry.globalStocksId,
                'needs_attention': false,
                'last_checked_at': 1795950000.0,
                'market_open': false,
                'market_state': 'WEEKEND_CLOSED',
                'market_next_open_fa': 'دوشنبه ۰۰:۳۰ بامداد',
              },
            ]),
            200,
          );
        }
        return http.Response('{}', 500);
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final outcome = await scheduler.checkRuleNow(stillClosedForex);
      expect(outcome, CheckOutcome.marketClosed);
      expect(refreshGets, 1);
      expect(fakeStocksAdapter.fetchCalls, 0);
      expect(repo.allRules.single.lastCheckedPrice, 1.08);
    });

    test('3. Refresh fails with network error => keeps previous false and returns CheckOutcome.marketClosed with zero price fetches', () async {
      final closedStock = _makeRule(
        uuid: 'stock-refresh-fail-31e',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'NVDA',
        counterCurrency: 'USD',
        marketSymbol: 'NVDA',
        targetPrice: 180.0,
        basePrice: 130.0,
        lastCheckedPrice: 135.0,
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
      );
      final repo = _InMemoryAlertRuleRepository([closedStock]);
      final registry = ExchangeRegistry();
      final fakeStocksAdapter = _ConfigurableFakeExchange(
        id: ExchangeRegistry.globalStocksId,
        onFetchTicker: (pair) async => MarketTicker(
          exchangeId: ExchangeRegistry.globalStocksId,
          pair: pair,
          lastPrice: 140.0,
          volume24h: 0.0,
          timestamp: _fixedNow,
        ),
      );
      registry.register(fakeStocksAdapter);

      int refreshAttempts = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        refreshAttempts++;
        throw const SocketException('Server unreachable during status refresh');
      });

      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
      );

      final outcome = await scheduler.checkRuleNow(closedStock);
      expect(outcome, CheckOutcome.marketClosed);
      expect(refreshAttempts, 1);
      expect(fakeStocksAdapter.fetchCalls, 0);
      expect(repo.allRules.single.serverMarketOpen, isFalse);
      expect(repo.allRules.single.lastCheckedPrice, 135.0);
    });
  });

  group('Phase 31d — WatchlistPage _manualCheck SnackBar messages for all 5 CheckOutcome states', () {
    testWidgets('1. CheckOutcome.ok displays M2 crypto up-to-date SnackBar with local check time', (tester) async {
      _setPhoneViewport(tester);

      final okRegistry = ExchangeRegistry()
        ..register(
          _ConfigurableFakeExchange(
            id: 'binance',
            onFetchTicker: (pair) async => MarketTicker(
              exchangeId: 'binance',
              pair: pair,
              lastPrice: 97000.0,
              volume24h: 500.0,
              timestamp: _fixedNow,
            ),
          ),
        );
      final okRule = _makeRule(
        uuid: 'ui-ok',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverMarketOpen: true,
      );
      await tester.pumpWidget(
        _wrapWatchlistPage(rules: [okRule], registry: okRegistry, language: 'fa'),
      );
      await tester.tap(find.text(AppStrings.get('check_now', 'en')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final localChecked = _fixedNow.toLocal();
      const faDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
      final rawTime =
          '${localChecked.hour.toString().padLeft(2, '0')}:${localChecked.minute.toString().padLeft(2, '0')}';
      final faTime = rawTime.split('').map((c) {
        final d = int.tryParse(c);
        return d == null ? c : faDigits[d];
      }).join();

      expect(
        find.text('قیمت به‌روز است · آخرین بررسی $faTime'),
        findsOneWidget,
      );
    });

    testWidgets('2. CheckOutcome.marketClosed displays M2 closed market SnackBar with serverMarketNextOpenFa', (tester) async {
      _setPhoneViewport(tester);

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        return http.Response('[]', 200);
      });
      final closedRule = _makeRule(
        uuid: 'ui-closed',
        exchangeId: ExchangeRegistry.globalStocksId,
        baseCurrency: 'EUR/USD',
        counterCurrency: 'USD',
        marketSymbol: 'EURUSD=X',
        serverMarketOpen: false,
        serverMarketState: 'WEEKEND_CLOSED',
        serverMarketNextOpenFa: 'دوشنبه ۰۰:۳۰ بامداد',
      );
      await tester.pumpWidget(
        _wrapWatchlistPage(
          rules: [closedRule],
          registry: ExchangeRegistry(),
          language: 'fa',
        ),
      );
      await tester.tap(find.text(AppStrings.get('check_now', 'en')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text('بازار بسته است؛ دوشنبه ۰۰:۳۰ بامداد'),
        findsOneWidget,
      );
    });

    testWidgets('3. CheckOutcome.serverManaged (Bourse / tsetmc) displays server-managed SnackBar', (tester) async {
      _setPhoneViewport(tester);

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        return http.Response('[]', 200);
      });
      final bourseRule = _makeRule(
        uuid: 'ui-bourse',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
      );
      await tester.pumpWidget(
        _wrapWatchlistPage(
          rules: [bourseRule],
          registry: ExchangeRegistry(),
          language: 'fa',
        ),
      );
      await tester.tap(find.text(AppStrings.get('check_now', 'en')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text('وضعیت بازار هنوز از سرور نرسیده؛ چند لحظه بعد دوباره امتحان کنید'),
        findsOneWidget,
      );
    });

    testWidgets('4. CheckOutcome.unavailable displays price unavailable SnackBar (not offline)', (tester) async {
      _setPhoneViewport(tester);

      final unavailRegistry = ExchangeRegistry()
        ..register(
          _ConfigurableFakeExchange(
            id: 'binance',
            onFetchTicker: (pair) async => MarketTicker(
              exchangeId: 'binance',
              pair: pair,
              lastPrice: 0.0,
              volume24h: 0.0,
              timestamp: _fixedNow,
            ),
          ),
        );
      final unavailRule = _makeRule(
        uuid: 'ui-unavail',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverMarketOpen: true,
      );
      await tester.pumpWidget(
        _wrapWatchlistPage(
          rules: [unavailRule],
          registry: unavailRegistry,
          language: 'fa',
        ),
      );
      await tester.tap(find.text(AppStrings.get('check_now', 'en')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text('قیمت دریافت نشد؛ بعداً دوباره تلاش کنید'),
        findsOneWidget,
      );
      expect(find.text(AppStrings.get('offline_error', 'fa')), findsNothing);
    });

    testWidgets('5. CheckOutcome.offline displays offline_error SnackBar only on SocketException/TimeoutException', (tester) async {
      _setPhoneViewport(tester);

      final offlineRegistry = ExchangeRegistry()
        ..register(
          _ConfigurableFakeExchange(
            id: 'binance',
            onFetchTicker: (pair) async =>
                throw const SocketException('Offline'),
          ),
        );
      final offlineRule = _makeRule(
        uuid: 'ui-offline',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        serverMarketOpen: true,
      );
      await tester.pumpWidget(
        _wrapWatchlistPage(
          rules: [offlineRule],
          registry: offlineRegistry,
          language: 'fa',
        ),
      );
      await tester.tap(find.text(AppStrings.get('check_now', 'en')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text(AppStrings.get('offline_error', 'fa')),
        findsOneWidget,
      );
    });
  });
}
