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
  double? currentVolume,
  bool? serverNeedsAttention,
  String? serverNeedsAttentionReason,
  DateTime? serverLastCheckedAt,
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
    currentVolume: currentVolume,
    serverNeedsAttention: serverNeedsAttention,
    serverNeedsAttentionReason: serverNeedsAttentionReason,
    serverLastCheckedAt: serverLastCheckedAt,
    createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;

  setUpAll(() {
    testDir = Directory.systemTemp.createTempSync('phase29c_server_status_');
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

  group('Phase 29c-A — AlertRule optional server status JSON serialization', () {
    test('old JSON without server status keys parses with nulls and toJson omits null keys', () {
      final legacyJson = <String, dynamic>{
        'uuid': 'legacy-rule-1',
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
      expect(parsed.serverNeedsAttention, isNull);
      expect(parsed.serverNeedsAttentionReason, isNull);
      expect(parsed.serverLastCheckedAt, isNull);

      final encoded = parsed.toJson();
      expect(encoded.containsKey('serverNeedsAttention'), isFalse);
      expect(encoded.containsKey('serverNeedsAttentionReason'), isFalse);
      expect(encoded.containsKey('serverLastCheckedAt'), isFalse);
    });

    test('round-trip preserves serverNeedsAttention, reason, and serverLastCheckedAt', () {
      final checkedAt = DateTime.utc(2026, 11, 29, 10, 34, 30);
      final original = _baseRule(
        uuid: 'rt-rule-1',
        exchangeId: 'tsetmc',
        baseCurrency: 'اخزا2104',
        counterCurrency: 'IRR',
        marketSymbol: '12973600272011594',
        serverNeedsAttention: true,
        serverNeedsAttentionReason: 'unknown_symbol',
        serverLastCheckedAt: checkedAt,
      );

      final jsonMap = original.toJson();
      expect(jsonMap['serverNeedsAttention'], isTrue);
      expect(jsonMap['serverNeedsAttentionReason'], 'unknown_symbol');
      expect(jsonMap['serverLastCheckedAt'], checkedAt.toIso8601String());

      final decoded = AlertRule.fromJson(jsonMap);
      expect(decoded.serverNeedsAttention, isTrue);
      expect(decoded.serverNeedsAttentionReason, 'unknown_symbol');
      expect(decoded.serverLastCheckedAt, checkedAt);
      expect(decoded, original);
    });
  });

  group('Phase 29c-A — GET /api/alerts/{user_id} mapping in restore & refresh', () {
    test('restoreUserAlertsFromCloud populates server status fields across all markets and maps last_checked_at == 0 to null', () async {
      final repoDir = testDir.createTempSync('restore_29c_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      // Prevent repo.load() from firing unawaited background POST /api/alerts/sync during GET-only tests.
      ServerAlertService.registerLoadFailedProvider(() => true);

      final cryptoRaw = _baseRule(
        uuid: 'crypto-1',
        exchangeId: 'binance',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        targetPrice: 100000.0,
      ).toJson();

      final bourseRaw = _baseRule(
        uuid: 'bourse-1',
        exchangeId: 'tsetmc',
        baseCurrency: 'اخزا2104',
        counterCurrency: 'IRR',
        marketSymbol: '12973600272011594',
        targetPrice: 11000000.0,
      ).toJson();

      final payload = [
        {
          'id': 'crypto-1',
          'exchange': 'binance',
          'symbol': 'BTCUSDT',
          'raw_rule': cryptoRaw,
          'needs_attention': false,
          'needs_attention_reason': null,
          'last_checked_at': 1795948465.0,
          'current_volume': null,
        },
        {
          // No raw_rule (fallback branch), stock alert, last_checked_at == 0 => null
          'id': 'stock-1',
          'exchange': 'global_stocks',
          'symbol': 'AAPL',
          'base_currency': 'AAPL',
          'counter_currency': 'USD',
          'target_price': 240.0,
          'condition': 'ABOVE',
          'condition_type': 'priceThreshold',
          'direction': 'above',
          'needs_attention': null,
          'needs_attention_reason': null,
          'last_checked_at': 0.0,
        },
        {
          'id': 'bourse-1',
          'exchange': 'tsetmc',
          'symbol': '12973600272011594',
          'raw_rule': bourseRaw,
          'needs_attention': true,
          'needs_attention_reason': 'unknown_symbol',
          'last_checked_at': 1795948470.5,
          'current_volume': 3500000.0,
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

      expect(byId['crypto-1']!.serverNeedsAttention, isFalse);
      expect(byId['crypto-1']!.serverNeedsAttentionReason, isNull);
      expect(
        byId['crypto-1']!.serverLastCheckedAt,
        DateTime.fromMillisecondsSinceEpoch(1795948465000, isUtc: true),
      );

      expect(byId['stock-1']!.serverNeedsAttention, isNull);
      expect(byId['stock-1']!.serverNeedsAttentionReason, isNull);
      expect(byId['stock-1']!.serverLastCheckedAt, isNull);

      expect(byId['bourse-1']!.serverNeedsAttention, isTrue);
      expect(byId['bourse-1']!.serverNeedsAttentionReason, 'unknown_symbol');
      expect(
        byId['bourse-1']!.serverLastCheckedAt,
        DateTime.fromMillisecondsSinceEpoch(1795948470500, isUtc: true),
      );
      expect(byId['bourse-1']!.currentVolume, 3500000.0);
    });

    test('refreshServerAlertStatuses fills fields for all markets, keeps currentVolume tsetmc-only, and maps 0 => null', () async {
      final repoDir = testDir.createTempSync('refresh_29c_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      ServerAlertService.registerLoadFailedProvider(() => true);

      await repo.saveRule(
        _baseRule(
          uuid: 'crypto-r1',
          exchangeId: 'binance',
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
          currentVolume: 123.0,
        ),
        syncToServer: false,
      );
      await repo.saveRule(
        _baseRule(
          uuid: 'stock-r1',
          exchangeId: 'global_stocks',
          baseCurrency: 'AAPL',
          counterCurrency: 'USD',
          marketSymbol: 'AAPL',
          serverNeedsAttention: true,
          serverNeedsAttentionReason: 'stale_reason',
        ),
        syncToServer: false,
      );
      await repo.saveRule(
        _baseRule(
          uuid: 'bourse-r1',
          exchangeId: 'tsetmc',
          baseCurrency: 'توریل',
          counterCurrency: 'IRR',
          marketSymbol: '35425587644337450',
        ),
        syncToServer: false,
      );

      int getCalls = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        getCalls++;
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode([
            {
              'id': 'crypto-r1',
              'exchange': 'binance',
              'needs_attention': false,
              'needs_attention_reason': null,
              'last_checked_at': 1795948500,
              // Must be ignored for non-tsetmc rules
              'current_volume': 999999.0,
            },
            {
              'id': 'stock-r1',
              'exchange': 'global_stocks',
              'needs_attention': null,
              'needs_attention_reason': null,
              // 0 means never checked => null
              'last_checked_at': 0,
            },
            {
              'id': 'bourse-r1',
              'exchange': 'tsetmc',
              'needs_attention': true,
              'needs_attention_reason': 'unknown_symbol',
              'last_checked_at': 1795948510.0,
              'current_volume': 4200000.0,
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

      expect(getCalls, 1);
      expect(updated, 3);

      final byId = {for (final r in repo.allRules) r.uuid: r};

      // Crypto updated with server status, currentVolume untouched
      expect(byId['crypto-r1']!.serverNeedsAttention, isFalse);
      expect(byId['crypto-r1']!.serverNeedsAttentionReason, isNull);
      expect(
        byId['crypto-r1']!.serverLastCheckedAt,
        DateTime.fromMillisecondsSinceEpoch(1795948500000, isUtc: true),
      );
      expect(byId['crypto-r1']!.currentVolume, 123.0);

      // Stock cleared previous needs_attention & mapped 0 => null
      expect(byId['stock-r1']!.serverNeedsAttention, isNull);
      expect(byId['stock-r1']!.serverNeedsAttentionReason, isNull);
      expect(byId['stock-r1']!.serverLastCheckedAt, isNull);

      // Bourse updated with both server status AND live currentVolume
      expect(byId['bourse-r1']!.serverNeedsAttention, isTrue);
      expect(byId['bourse-r1']!.serverNeedsAttentionReason, 'unknown_symbol');
      expect(
        byId['bourse-r1']!.serverLastCheckedAt,
        DateTime.fromMillisecondsSinceEpoch(1795948510000, isUtc: true),
      );
      expect(byId['bourse-r1']!.currentVolume, 4200000.0);
    });

    test('two refreshes within 60 seconds issue only one GET; at >= 60s issues a second GET', () async {
      final repoDir = testDir.createTempSync('throttle_29c_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      ServerAlertService.registerLoadFailedProvider(() => true);

      await repo.saveRule(
        _baseRule(
          uuid: 'crypto-throttle',
          exchangeId: 'binance',
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
        ),
        syncToServer: false,
      );

      int getCalls = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        expect(request.method, 'GET');
        getCalls++;
        return http.Response(
          jsonEncode([
            {
              'id': 'crypto-throttle',
              'needs_attention': false,
              'needs_attention_reason': null,
              'last_checked_at': 1795948600 + getCalls,
            },
          ]),
          200,
        );
      });

      final t0 = DateTime.utc(2026, 11, 29, 12, 0, 0);
      final first = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'owner@example.com',
        now: () => t0,
      );
      expect(first, 1);
      expect(getCalls, 1);

      // 59 seconds later -> throttled, must NOT send another GET
      final second = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'owner@example.com',
        now: () => t0.add(const Duration(seconds: 59)),
      );
      expect(second, 0);
      expect(getCalls, 1);

      // Exactly 60 seconds later -> allowed, sends 2nd GET
      final third = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'owner@example.com',
        now: () => t0.add(const Duration(seconds: 60)),
      );
      expect(third, 1);
      expect(getCalls, 2);
    });

    test('refreshServerAlertStatuses fails silently on network or HTTP error', () async {
      final repoDir = testDir.createTempSync('error_29c_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      ServerAlertService.registerLoadFailedProvider(() => true);
      final originalChecked = DateTime.utc(2026, 11, 29, 11, 0, 0);

      await repo.saveRule(
        _baseRule(
          uuid: 'crypto-err',
          exchangeId: 'binance',
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
          serverLastCheckedAt: originalChecked,
        ),
        syncToServer: false,
      );

      int getCalls = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        getCalls++;
        throw Exception('simulated network failure');
      });

      final updated = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'owner@example.com',
        now: () => DateTime.utc(2026, 11, 29, 12, 0, 0),
      );
      expect(updated, 0);
      expect(getCalls, 1);
      expect(repo.allRules.single.serverLastCheckedAt, originalChecked);
    });
  });

  group('Phase R3 — refreshServerAlertStatuses active/triggered sync', () {
    test('does not re-enable locally inactive rule when server returns is_active=true', () async {
      final repoDir = testDir.createTempSync('r3_server_active_local_inactive_');
      final repo = JsonAlertRuleRepository(repoDir.path);

      await repo.saveRule(
        _baseRule(
          uuid: 'r3-local-paused',
          exchangeId: 'tsetmc',
          baseCurrency: 'فولاد',
          counterCurrency: 'IRR',
          marketSymbol: '46348559193224090',
        ).copyWith(
          isActive: false,
          isTriggered: false,
        ),
        syncToServer: false,
      );

      int getCalls = 0;
      int syncPostCalls = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          getCalls++;
          return http.Response(
            jsonEncode([
              {
                'id': 'r3-local-paused',
                'exchange': 'tsetmc',
                'is_active': true,
                'last_triggered_at': 0.0,
                'needs_attention': false,
                'needs_attention_reason': null,
                'last_checked_at': 1795948600.0,
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        syncPostCalls++;
        return http.Response('{"status":"synced"}', 200);
      });

      final updated = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'owner@example.com',
        now: () => DateTime.utc(2026, 12, 5, 12, 0, 0),
      );

      expect(getCalls, 1);
      expect(updated, 1);
      expect(syncPostCalls, 0);

      final after = repo.allRules.single;
      expect(after.isActive, isFalse);
      expect(after.isTriggered, isFalse);
      expect(after.lastTriggeredAt, isNull);
    });

    test('closes active local rule with server lastTriggeredAt when server returns is_active=false and last_triggered_at > 0 without syncing back', () async {
      final repoDir = testDir.createTempSync('r3_server_closed_');
      final repo = JsonAlertRuleRepository(repoDir.path);

      await repo.saveRule(
        _baseRule(
          uuid: 'r3-bourse-oneshot',
          exchangeId: 'tsetmc',
          baseCurrency: 'شستا',
          counterCurrency: 'IRR',
          marketSymbol: '2400322364771558',
        ),
        syncToServer: false,
      );
      await repo.saveRule(
        _baseRule(
          uuid: 'r3-active-recurring',
          exchangeId: 'tsetmc',
          baseCurrency: 'خودرو',
          counterCurrency: 'IRR',
          marketSymbol: '65883838195688438',
        ).copyWith(
          triggerMode: TriggerMode.recurring,
        ),
        syncToServer: false,
      );
      await repo.saveRule(
        _baseRule(
          uuid: 'r3-inactive-untriggered',
          exchangeId: 'binance',
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
        ),
        syncToServer: false,
      );

      int syncPostCalls = 0;
      const triggeredEpochSec = 1795948500.5;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'r3-bourse-oneshot',
                'exchange': 'tsetmc',
                'is_active': false,
                'last_triggered_at': triggeredEpochSec,
                'last_checked_at': 1795948510.0,
              },
              {
                'id': 'r3-active-recurring',
                'exchange': 'tsetmc',
                'is_active': true,
                'last_triggered_at': 1795948400.0,
                'last_checked_at': 1795948510.0,
              },
              {
                'id': 'r3-inactive-untriggered',
                'exchange': 'binance',
                'is_active': false,
                'last_triggered_at': 0.0,
                'last_checked_at': 1795948510.0,
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        syncPostCalls++;
        return http.Response('{"status":"synced"}', 200);
      });

      final updated = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'owner@example.com',
        now: () => DateTime.utc(2026, 12, 5, 12, 0, 0),
      );

      expect(updated, 3);
      expect(syncPostCalls, 0);

      final reloaded = JsonAlertRuleRepository(repoDir.path);
      await reloaded.load(syncToServer: false);
      final byId = {for (final r in reloaded.allRules) r.uuid: r};

      expect(byId['r3-bourse-oneshot']!.isActive, isFalse);
      expect(byId['r3-bourse-oneshot']!.isTriggered, isTrue);
      expect(
        byId['r3-bourse-oneshot']!.lastTriggeredAt,
        DateTime.fromMillisecondsSinceEpoch((triggeredEpochSec * 1000).round(), isUtc: true),
      );

      expect(byId['r3-active-recurring']!.isActive, isTrue);
      expect(byId['r3-active-recurring']!.isTriggered, isFalse);

      expect(byId['r3-inactive-untriggered']!.isActive, isTrue);
      expect(byId['r3-inactive-untriggered']!.isTriggered, isFalse);
    });
  });
}
