import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

class _FakeAuthSecureStorage implements AuthSecureStorage {
  final Map<String, String> data = <String, String>{};

  @override
  Future<void> delete({required String key}) async {
    data.remove(key);
  }

  @override
  Future<String?> read({required String key}) async => data[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}

AlertRule _makeRule({
  required String uuid,
  String symbol = 'BTCUSDT',
  double targetPrice = 95000,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: symbol,
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: targetPrice,
    basePrice: targetPrice * 0.95,
    lastCheckedPrice: targetPrice * 0.95,
    soundEnabled: true,
    vibrationEnabled: true,
    flashEnabled: false,
    ttsEnabled: false,
    isActive: true,
    createdAt: DateTime.utc(2026, 12, 6, 0, 0, 0),
  );
}

bool _hasAuthHeader(Map<String, String> headers) {
  return headers.keys.any((k) => k.toLowerCase() == 'authorization');
}

String? _getAuthHeader(Map<String, String> headers) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == 'authorization') {
      return entry.value;
    }
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory rootTempDir;
  late Directory activeDocsDir;

  setUpAll(() {
    rootTempDir = Directory.systemTemp.createTempSync('ac5b_auth_header_');
    activeDocsDir = rootTempDir.createTempSync('docs_init_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return activeDocsDir.path;
      }
      return null;
    });
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    ServerAlertService.resetSyncStateForTesting();
    try {
      if (rootTempDir.existsSync()) {
        rootTempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    activeDocsDir = rootTempDir.createTempSync('case_');
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.setBaseUrlForTesting('https://test.aisocialfeed.com');
    ServerAlertService.setApiKeyForTesting('test_api_key_ac5b');
    ServerAlertService.registerLoadFailedProvider(() => false);
    FCMNotificationService.deleteTokenOverrideForTesting = null;
    FCMNotificationService.getTokenOverrideForTesting = null;
    FCMNotificationService.onTokenChanged = null;
    await FCMNotificationService.setCustomToken(
      'fcm_token_ac5b_guest_12345678901234567890',
    );
  });

  tearDown(() {
    ServerAlertService.resetSyncStateForTesting();
    FCMNotificationService.deleteTokenOverrideForTesting = null;
    FCMNotificationService.getTokenOverrideForTesting = null;
  });

  group('AC5b ServerAlertService Authorization header & 401/403 handling', () {
    test('guest requests omit Authorization header and route to user_default', () async {
      final auth = AuthService(storage: _FakeAuthSecureStorage());
      await auth.init();
      ServerAlertService.authServiceForTesting = auth;

      final captured = <http.Request>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        captured.add(req);
        if (req.url.path.endsWith('/api/alerts/sync')) {
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        if (req.url.path.endsWith('/api/alerts')) {
          return http.Response(jsonEncode({'status': 'ok'}), 201);
        }
        if (req.url.path.endsWith('/api/alerts/user_default')) {
          return http.Response(jsonEncode([]), 200);
        }
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      final rule = _makeRule(uuid: 'guest-rule-1');
      await repo.saveRule(rule, syncToServer: false);

      expect(await ServerAlertService.getEffectiveUserId(), 'user_default');
      expect(await ServerAlertService.syncAllRulesToServer(repo.allRules), isTrue);
      expect(
        await ServerAlertService.createAlertOnServer(
          ruleId: rule.uuid,
          userId: 'user_default',
          exchange: 'binance',
          symbol: 'BTCUSDT',
          targetPrice: 95000,
          condition: 'ABOVE',
          checkIntervalSeconds: 60,
        ),
        isTrue,
      );
      await ServerAlertService.refreshServerAlertStatuses(repo, force: true);
      await ServerAlertService.deleteAlertFromServer(rule.uuid);
      await ServerAlertService.get('/api/status');

      expect(captured.length, greaterThanOrEqualTo(5));
      for (final req in captured) {
        expect(
          _hasAuthHeader(req.headers),
          isFalse,
          reason: 'Guest request to ${req.url} must NOT send Authorization header',
        );
        expect(req.headers['x-api-key'] ?? req.headers['X-API-Key'], 'test_api_key_ac5b');
      }

      final syncReq = captured.firstWhere((r) => r.url.path.endsWith('/api/alerts/sync'));
      final syncBody = jsonDecode(syncReq.body) as Map<String, dynamic>;
      expect(syncBody['user_id'], 'user_default');
    });

    test('signed-in requests include Authorization Bearer header and real acctId', () async {
      final storage = _FakeAuthSecureStorage();
      final settingsService = SettingsService(activeDocsDir.path);
      await settingsService.load();

      final auth = AuthService(storage: storage, settingsService: settingsService);
      await auth.init();
      await auth.setSession(
        'session_secret_tok_987',
        'acct_deadbeef1234',
        const ['google'],
        emailMasked: 'f***@gmail.com',
      );
      ServerAlertService.authServiceForTesting = auth;

      final captured = <http.Request>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        captured.add(req);
        if (req.url.path.endsWith('/api/alerts/acct_deadbeef1234')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (req.url.path.endsWith('/api/alerts/claim')) {
          return http.Response(jsonEncode({'status': 'ok', 'claimed_count': 2}), 200);
        }
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      final rule = _makeRule(uuid: 'signedin-rule-1');
      await repo.saveRule(rule, syncToServer: false);

      // Even though SettingsService stores masked display email, effective user id must be acctId.
      expect(settingsService.settings.userEmail, 'f***@gmail.com');
      expect(await ServerAlertService.getEffectiveUserId(), 'acct_deadbeef1234');

      expect(await ServerAlertService.syncAllRulesToServer(repo.allRules), isTrue);
      expect(
        await ServerAlertService.createAlertOnServer(
          ruleId: rule.uuid,
          userId: 'acct_deadbeef1234',
          exchange: 'binance',
          symbol: 'BTCUSDT',
          targetPrice: 95000,
          condition: 'ABOVE',
          checkIntervalSeconds: 60,
        ),
        isTrue,
      );
      await ServerAlertService.refreshServerAlertStatuses(repo, force: true);
      expect(
        await ServerAlertService.claimGuestAlerts(userId: 'acct_deadbeef1234'),
        2,
      );
      await ServerAlertService.deleteAlertFromServer(rule.uuid);
      await ServerAlertService.post('/api/device/heartbeat', body: {'user_id': 'acct_deadbeef1234'});

      expect(captured.length, greaterThanOrEqualTo(6));
      for (final req in captured) {
        expect(
          _getAuthHeader(req.headers),
          'Bearer session_secret_tok_987',
          reason: 'Signed-in request to ${req.url} must include Bearer token',
        );
      }

      final syncReq = captured.firstWhere((r) => r.url.path.endsWith('/api/alerts/sync'));
      final syncBody = jsonDecode(syncReq.body) as Map<String, dynamic>;
      expect(syncBody['user_id'], 'acct_deadbeef1234');

      final statusReq = captured.firstWhere(
        (r) => r.method == 'GET' && r.url.path.endsWith('/api/alerts/acct_deadbeef1234'),
      );
      expect(statusReq.url.path, '/api/alerts/acct_deadbeef1234');
    });

    test('401 session_invalid reverts to guest, triggers notice, and preserves local alerts', () async {
      final storage = _FakeAuthSecureStorage();
      final settingsService = SettingsService(activeDocsDir.path);
      await settingsService.load();

      final auth = AuthService(storage: storage, settingsService: settingsService);
      await auth.init();
      await auth.setSession(
        'expired_session_tok',
        'acct_expired_1',
        const ['telegram'],
        telegramUsername: '@trader',
      );
      ServerAlertService.authServiceForTesting = auth;

      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.saveRule(_makeRule(uuid: 'keep-local-1'), syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'keep-local-2', symbol: 'ETHUSDT', targetPrice: 3200), syncToServer: false);

      var clearLocalCalled = false;
      ServerAlertService.registerClearLocalRulesHandler(() async {
        clearLocalCalled = true;
      });

      final notices = <bool>[];
      ServerAlertService.sessionExpiredNoticePending.addListener(() {
        notices.add(ServerAlertService.sessionExpiredNoticePending.value);
      });

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'detail': {'status': 'session_invalid'},
          }),
          401,
        );
      });

      final synced = await ServerAlertService.syncAllRulesToServer(repo.allRules);
      expect(synced, isFalse);

      // Reverted cleanly to guest; secure storage and display userEmail wiped.
      expect(auth.state.value.isGuest, isTrue);
      expect(auth.sessionToken, isNull);
      expect(storage.data, isEmpty);
      expect(settingsService.settings.userEmail, isNull);

      // ValueNotifier fired for "session expired" UI banner/dialog.
      expect(ServerAlertService.sessionExpiredNoticePending.value, isTrue);
      expect(notices, contains(true));

      // Local alerts MUST remain untouched; 409/transferred state MUST remain false.
      expect(clearLocalCalled, isFalse);
      expect(ServerAlertService.isDeviceTransferred, isFalse);
      expect(ServerAlertService.transferredNoticePending.value, isFalse);
      expect(repo.allRules.length, 2);

      // Reload from disk to verify alerts.json was not cleared.
      final reloadedRepo = JsonAlertRuleRepository(activeDocsDir.path);
      await reloadedRepo.load();
      expect(reloadedRepo.allRules.length, 2);

      ServerAlertService.markSessionExpiredNoticeConsumed();
      expect(ServerAlertService.sessionExpiredNoticePending.value, isFalse);
    });

    test('401 without session_invalid (e.g. API key error) does not clear session', () async {
      final storage = _FakeAuthSecureStorage();
      final auth = AuthService(storage: storage);
      await auth.init();
      await auth.setSession('valid_session_tok', 'acct_keep_1', const ['google']);
      ServerAlertService.authServiceForTesting = auth;

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        return http.Response(
          jsonEncode({'detail': 'Invalid or missing API key.'}),
          401,
        );
      });

      await ServerAlertService.deleteAlertFromServer('any-id');

      expect(auth.isSignedIn, isTrue);
      expect(auth.sessionToken, 'valid_session_tok');
      expect(ServerAlertService.sessionExpiredNoticePending.value, isFalse);
    });

    test('403 auth_required for guest logs and preserves guest behavior and local alerts', () async {
      final auth = AuthService(storage: _FakeAuthSecureStorage());
      await auth.init();
      ServerAlertService.authServiceForTesting = auth;

      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.saveRule(_makeRule(uuid: 'guest-keep-1'), syncToServer: false);

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'detail': {'status': 'auth_required'},
          }),
          403,
        );
      });

      final synced = await ServerAlertService.syncAllRulesToServer(repo.allRules);
      expect(synced, isFalse);
      expect(auth.state.value.isGuest, isTrue);
      expect(ServerAlertService.sessionExpiredNoticePending.value, isFalse);
      expect(ServerAlertService.isDeviceTransferred, isFalse);
      expect(repo.allRules.length, 1);

      final refreshed = await ServerAlertService.refreshServerAlertStatuses(repo, force: true);
      expect(refreshed, 0);
      expect(repo.allRules.length, 1);
    });

    test('409 transferred / X1 behavior remains unchanged', () async {
      final auth = AuthService(storage: _FakeAuthSecureStorage());
      await auth.init();
      await auth.setSession('tok_x1', 'acct_x1', const ['google']);
      ServerAlertService.authServiceForTesting = auth;

      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.saveRule(_makeRule(uuid: 'x1-rule-1'), syncToServer: false);

      var clearLocalCalled = false;
      ServerAlertService.registerClearLocalRulesHandler(() async {
        clearLocalCalled = true;
      });

      FCMNotificationService.deleteTokenOverrideForTesting = () async {};
      FCMNotificationService.getTokenOverrideForTesting =
          () async => 'fcm_rotated_after_409_zzzzzzzzzzzzzzzzzzzzzz';

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        return http.Response(jsonEncode({'status': 'transferred'}), 409);
      });

      final ok = await ServerAlertService.syncAllRulesToServer(repo.allRules);
      expect(ok, isFalse);
      expect(clearLocalCalled, isTrue);
      expect(ServerAlertService.transferredNoticePending.value, isTrue);
      expect(ServerAlertService.sessionExpiredNoticePending.value, isFalse);
      // Auth session itself wasn't cleared by 409 (re-login / guest logout happens explicitly in AC6d/AC6b).
      expect(auth.isSignedIn, isTrue);
    });
  });
}
