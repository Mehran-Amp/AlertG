import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';

AlertRule _baseRule({
  required String uuid,
  required String exchangeId,
  required String baseCurrency,
  required String counterCurrency,
  required String marketSymbol,
  double targetPrice = 100.0,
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
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: targetPrice,
    serverMarketOpen: serverMarketOpen,
    serverMarketState: serverMarketState,
    serverMarketNextOpenFa: serverMarketNextOpenFa,
    createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;

  setUpAll(() {
    testDir = Directory.systemTemp.createTempSync('phase31b_market_status_');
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

  group('Phase 31b — AlertRule optional server market status JSON serialization', () {
    test('legacy JSON without serverMarket* keys parses with nulls and toJson omits null keys', () {
      final legacyJson = <String, dynamic>{
        'uuid': 'legacy-31b-1',
        'baseCurrency': 'BTC',
        'counterCurrency': 'USDT',
        'marketSymbol': 'BTCUSDT',
        'exchangeId': 'binance',
        'checkIntervalSeconds': 60,
        'conditionType': 'priceThreshold',
        'direction': 'above',
        'bothWayBehavior': 'oco',
        'triggerMode': 'oneShot',
        'targetPrice': 100000.0,
        'isActive': true,
        'isTriggered': false,
        'triggerCount': 0,
        'createdAt': '2026-11-29T08:00:00.000Z',
      };

      final parsed = AlertRule.fromJson(legacyJson);
      expect(parsed.serverMarketOpen, isNull);
      expect(parsed.serverMarketState, isNull);
      expect(parsed.serverMarketNextOpenFa, isNull);

      final encoded = parsed.toJson();
      expect(encoded.containsKey('serverMarketOpen'), isFalse);
      expect(encoded.containsKey('serverMarketState'), isFalse);
      expect(encoded.containsKey('serverMarketNextOpenFa'), isFalse);
    });

    test('round-trip preserves serverMarketOpen, serverMarketState, and serverMarketNextOpenFa, and copyWith clear flags work', () {
      final original = _baseRule(
        uuid: 'rt-31b-1',
        exchangeId: 'tsetmc',
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenFa: 'شنبه تا چهارشنبه ۰۸:۳۰ تا ۱۹:۰۰ به وقت تهران',
      );

      final jsonMap = original.toJson();
      expect(jsonMap['serverMarketOpen'], isFalse);
      expect(jsonMap['serverMarketState'], 'CLOSED');
      expect(
        jsonMap['serverMarketNextOpenFa'],
        'شنبه تا چهارشنبه ۰۸:۳۰ تا ۱۹:۰۰ به وقت تهران',
      );

      final decoded = AlertRule.fromJson(jsonMap);
      expect(decoded.serverMarketOpen, isFalse);
      expect(decoded.serverMarketState, 'CLOSED');
      expect(
        decoded.serverMarketNextOpenFa,
        'شنبه تا چهارشنبه ۰۸:۳۰ تا ۱۹:۰۰ به وقت تهران',
      );
      expect(decoded, original);

      final cleared = decoded.copyWith(
        clearServerMarketOpen: true,
        clearServerMarketState: true,
        clearServerMarketNextOpenFa: true,
      );
      expect(cleared.serverMarketOpen, isNull);
      expect(cleared.serverMarketState, isNull);
      expect(cleared.serverMarketNextOpenFa, isNull);
    });
  });

  group('Phase 31b — GET /api/alerts/{user_id} market status mapping in restore & refresh', () {
    test('restoreUserAlertsFromCloud populates serverMarketOpen, serverMarketState, and serverMarketNextOpenFa in raw_rule and fallback branches', () async {
      final repoDir = testDir.createTempSync('restore_31b_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      ServerAlertService.registerLoadFailedProvider(() => true);

      final cryptoRaw = _baseRule(
        uuid: 'crypto-31b',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
      ).toJson();

      final bourseRaw = _baseRule(
        uuid: 'bourse-31b',
        exchangeId: 'tsetmc',
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
      ).toJson();

      final payload = [
        {
          'id': 'crypto-31b',
          'exchange': 'binance',
          'symbol': 'BTCUSDT',
          'raw_rule': cryptoRaw,
          'market_open': true,
          'market_state': 'OPEN',
          'market_next_open_fa': '۲۴ ساعته فعال',
        },
        {
          // Fallback branch without raw_rule (closed US stock)
          'id': 'stock-31b',
          'exchange': 'global_stocks',
          'symbol': 'AAPL',
          'base_currency': 'AAPL',
          'counter_currency': 'USD',
          'target_price': 250.0,
          'condition': 'ABOVE',
          'market_open': false,
          'market_state': 'CLOSED',
          'market_next_open_fa': 'دوشنبه تا جمعه ۱۷:۰۰ تا ۰۱:۰۰ به وقت تهران',
        },
        {
          // Null market status (e.g. unknown symbol)
          'id': 'bourse-31b',
          'exchange': 'tsetmc',
          'symbol': '46348559193224090',
          'raw_rule': bourseRaw,
          'market_open': null,
          'market_state': null,
          'market_next_open_fa': null,
        },
      ];

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/alerts/owner@example.com');
        return http.Response(
          jsonEncode(payload),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final count = await ServerAlertService.restoreUserAlertsFromCloud(
        repository: repo,
        userEmail: 'owner@example.com',
      );
      expect(count, 3);

      final byId = {for (final r in repo.allRules) r.uuid: r};

      expect(byId['crypto-31b']!.serverMarketOpen, isTrue);
      expect(byId['crypto-31b']!.serverMarketState, 'OPEN');
      expect(byId['crypto-31b']!.serverMarketNextOpenFa, '۲۴ ساعته فعال');

      expect(byId['stock-31b']!.serverMarketOpen, isFalse);
      expect(byId['stock-31b']!.serverMarketState, 'CLOSED');
      expect(
        byId['stock-31b']!.serverMarketNextOpenFa,
        'دوشنبه تا جمعه ۱۷:۰۰ تا ۰۱:۰۰ به وقت تهران',
      );

      expect(byId['bourse-31b']!.serverMarketOpen, isNull);
      expect(byId['bourse-31b']!.serverMarketState, isNull);
      expect(byId['bourse-31b']!.serverMarketNextOpenFa, isNull);
    });

    test('refreshServerAlertStatuses updates serverMarket* fields and clears them when server returns null', () async {
      final repoDir = testDir.createTempSync('refresh_31b_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      ServerAlertService.registerLoadFailedProvider(() => true);

      await repo.saveRule(
        _baseRule(
          uuid: 'forex-31b',
          exchangeId: 'global_stocks',
          baseCurrency: 'EUR/USD',
          counterCurrency: 'USD',
          marketSymbol: 'EURUSD=X',
        ),
        syncToServer: false,
      );
      await repo.saveRule(
        _baseRule(
          uuid: 'unknown-31b',
          exchangeId: 'tsetmc',
          baseCurrency: 'اخزا',
          counterCurrency: 'IRR',
          marketSymbol: '9999999999',
          serverMarketOpen: true,
          serverMarketState: 'OPEN',
          serverMarketNextOpenFa: 'باز است',
        ),
        syncToServer: false,
      );

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode([
            {
              'id': 'forex-31b',
              'exchange': 'global_stocks',
              'market_open': false,
              'market_state': 'WEEKEND_CLOSED',
              'market_next_open_fa': 'دوشنبه ساعت ۰۰:۳۰ بامداد به وقت تهران',
            },
            {
              'id': 'unknown-31b',
              'exchange': 'tsetmc',
              'market_open': null,
              'market_state': null,
              'market_next_open_fa': null,
            },
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final updated = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'user_default',
        now: () => DateTime.utc(2026, 11, 29, 12, 0, 0),
      );
      expect(updated, 2);

      final byId = {for (final r in repo.allRules) r.uuid: r};

      expect(byId['forex-31b']!.serverMarketOpen, isFalse);
      expect(byId['forex-31b']!.serverMarketState, 'WEEKEND_CLOSED');
      expect(
        byId['forex-31b']!.serverMarketNextOpenFa,
        'دوشنبه ساعت ۰۰:۳۰ بامداد به وقت تهران',
      );

      expect(byId['unknown-31b']!.serverMarketOpen, isNull);
      expect(byId['unknown-31b']!.serverMarketState, isNull);
      expect(byId['unknown-31b']!.serverMarketNextOpenFa, isNull);
    });
  });
}
