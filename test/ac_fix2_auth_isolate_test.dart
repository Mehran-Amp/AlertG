import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/core/services/device_health_service.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/notifications/background/background_service_manager.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

class _InMemoryAuthStorage implements AuthSecureStorage {
  final Map<String, String> store = <String, String>{};

  @override
  Future<void> delete({required String key}) async {
    store.remove(key);
  }

  @override
  Future<String?> read({required String key}) async => store[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }
}

AlertRule _sampleRule({String uuid = 'ac-fix2-rule-1'}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTCUSDT',
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 98000,
    basePrice: 95000,
    lastCheckedPrice: 95000,
    soundEnabled: true,
    vibrationEnabled: true,
    flashEnabled: false,
    ttsEnabled: false,
    isActive: true,
    createdAt: DateTime.utc(2026, 12, 8, 0, 0, 0),
  );
}

String? _authHeader(Map<String, String> headers) {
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

  late Directory rootDir;
  late Directory docsDir;

  setUpAll(() {
    rootDir = Directory.systemTemp.createTempSync('ac_fix2_test_');
    docsDir = rootDir.createTempSync('docs_init_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return docsDir.path;
      }
      return null;
    });
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    ServerAlertService.resetSyncStateForTesting();
    AuthService.instance.bindSettingsService(null);
    try {
      if (rootDir.existsSync()) {
        rootDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    docsDir = rootDir.createTempSync('case_');
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.setBaseUrlForTesting('https://test.aisocialfeed.com');
    ServerAlertService.setApiKeyForTesting('api_key_ac_fix2');
    ServerAlertService.registerLoadFailedProvider(() => false);
    DeviceHealthService.postOverride = null;
    DeviceHealthService.getOverride = null;
    FCMNotificationService.onTokenChanged = null;
    await FCMNotificationService.setCustomToken(
      'fcm_token_ac_fix2_device_12345678901234567890',
    );
  });

  tearDown(() {
    ServerAlertService.resetSyncStateForTesting();
    DeviceHealthService.postOverride = null;
    DeviceHealthService.getOverride = null;
    AuthService.instance.bindSettingsService(null);
  });

  group('AC-FIX2: Isolate auth init, guest user_default, and userEmail cleanup', () {
    test('(a) getEffectiveUserId returns user_default without session even when userEmail and deviceId are set', () async {
      final storage = _InMemoryAuthStorage();
      final settingsService = SettingsService(docsDir.path);
      await settingsService.load();
      await settingsService.update(
        settingsService.settings.copyWith(
          accountType: 'google',
          userEmail: 'legacy.user@gmail.com',
        ),
      );
      final settingsFile = File('${docsDir.path}/settings.json');
      final diskMap = jsonDecode(settingsFile.readAsStringSync()) as Map<String, dynamic>;
      diskMap['deviceId'] = 'dev_legacy_999';
      settingsFile.writeAsStringSync(jsonEncode(diskMap));
      expect(settingsService.settings.userEmail, 'legacy.user@gmail.com');

      final auth = AuthService(storage: storage);
      await auth.init();
      ServerAlertService.authServiceForTesting = auth;

      expect(auth.isSignedIn, isFalse);
      expect(await ServerAlertService.getEffectiveUserId(), 'user_default');
    });

    test('(a2) syncAllRulesToServer and createAlertOnServer stay guest user_default without session even if userEmail is on disk or passed in', () async {
      final storage = _InMemoryAuthStorage();
      final settingsService = SettingsService(docsDir.path);
      await settingsService.load();
      await settingsService.update(
        settingsService.settings.copyWith(
          accountType: 'google',
          userEmail: 'stale.masked@gmail.com',
        ),
      );

      final auth = AuthService(storage: storage);
      await auth.init();
      ServerAlertService.authServiceForTesting = auth;

      final captured = <http.Request>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        captured.add(req);
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      await ServerAlertService.syncAllRulesToServer(
        [_sampleRule()],
        userId: 'stale.masked@gmail.com',
      );
      await ServerAlertService.createAlertOnServer(
        ruleId: 'ac-fix2-create-guest',
        userId: 'stale.masked@gmail.com',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 99000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );

      expect(captured.length, 2);
      final syncBody = jsonDecode(captured[0].body) as Map<String, dynamic>;
      final createBody = jsonDecode(captured[1].body) as Map<String, dynamic>;
      expect(syncBody['user_id'], 'user_default');
      expect(createBody['user_id'], 'user_default');
      expect(_authHeader(captured[0].headers), isNull);
      expect(_authHeader(captured[1].headers), isNull);
    });

    test('(b) getEffectiveUserId returns acct_id when signed in (including background isolate initBackgroundAuth)', () async {
      final sharedStorage = _InMemoryAuthStorage();

      // UI isolate signs in and persists session to shared secure storage.
      final uiAuth = AuthService(storage: sharedStorage);
      await uiAuth.init();
      await uiAuth.setSession(
        'tok_bg_isolate_valid',
        'acct_bg_12345',
        const ['google'],
        emailMasked: 'f***@gmail.com',
      );

      // Simulate cold background isolate starting up with only storage + SettingsService.
      final bgSettings = SettingsService(docsDir.path);
      await bgSettings.load();
      final bgAuth = AuthService(storage: sharedStorage);
      await BackgroundServiceManager.initBackgroundAuth(
        bgSettings,
        authService: bgAuth,
      );
      ServerAlertService.authServiceForTesting = bgAuth;

      expect(bgAuth.isSignedIn, isTrue);
      expect(bgSettings.settings.userEmail, 'f***@gmail.com');
      expect(await ServerAlertService.getEffectiveUserId(), 'acct_bg_12345');
    });

    test('(c.1) signed-in heartbeat and sync include Authorization Bearer and acct_id, then revert to user_default and clear userEmail on logout', () async {
      final storage = _InMemoryAuthStorage();
      final settingsService = SettingsService(docsDir.path);
      await settingsService.load();

      late http.Request? logoutReq;
      final requests = <http.Request>[];
      final auth = AuthService(
        storage: storage,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/logout') {
            logoutReq = req;
            return http.Response(jsonEncode({'status': 'logged_out'}), 200);
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }),
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_ac_fix2',
      );
      await BackgroundServiceManager.initBackgroundAuth(
        settingsService,
        authService: auth,
      );
      await auth.setSession(
        'sess_tok_live_1',
        'acct_live_1',
        const ['google'],
        emailMasked: 'f***@gmail.com',
      );
      ServerAlertService.authServiceForTesting = auth;

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        requests.add(req);
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      // Signed-in heartbeat + sync
      final signedInUid = await ServerAlertService.getEffectiveUserId();
      expect(signedInUid, 'acct_live_1');
      expect(
        await DeviceHealthService.sendHeartbeat(
          userId: signedInUid,
          fgsRunning: true,
        ),
        isTrue,
      );
      expect(
        await ServerAlertService.syncAllRulesToServer([_sampleRule()]),
        isTrue,
      );

      final hbReq1 = requests[0];
      final syncReq1 = requests[1];
      expect(hbReq1.url.path, '/api/device/heartbeat');
      expect(_authHeader(hbReq1.headers), 'Bearer sess_tok_live_1');
      expect((jsonDecode(hbReq1.body) as Map)['user_id'], 'acct_live_1');

      expect(syncReq1.url.path, '/api/alerts/sync');
      expect(_authHeader(syncReq1.headers), 'Bearer sess_tok_live_1');
      expect((jsonDecode(syncReq1.body) as Map)['user_id'], 'acct_live_1');

      // Sign out
      expect(await auth.logout(), isTrue);
      expect(logoutReq, isNotNull);
      expect(auth.isSignedIn, isFalse);
      expect(settingsService.settings.userEmail, isNull);
      expect(settingsService.settings.accountType, 'guest');

      // Reload SettingsService from disk to ensure userEmail was cleared on disk too.
      final reloadedSettings = SettingsService(docsDir.path);
      await reloadedSettings.load();
      expect(reloadedSettings.settings.userEmail, isNull);
      expect(reloadedSettings.settings.accountType, 'guest');

      // Subsequent heartbeat + sync must be guest with no Authorization header.
      final guestUid = await ServerAlertService.getEffectiveUserId();
      expect(guestUid, 'user_default');
      expect(
        await DeviceHealthService.sendHeartbeat(
          userId: guestUid,
          fgsRunning: true,
        ),
        isTrue,
      );
      expect(
        await ServerAlertService.syncAllRulesToServer([_sampleRule()]),
        isTrue,
      );

      final hbReq2 = requests[2];
      final syncReq2 = requests[3];
      expect(_authHeader(hbReq2.headers), isNull);
      expect((jsonDecode(hbReq2.body) as Map)['user_id'], 'user_default');

      expect(_authHeader(syncReq2.headers), isNull);
      expect((jsonDecode(syncReq2.body) as Map)['user_id'], 'user_default');
    });

    test('(c.2) 401 session_invalid during heartbeat or sync clears settings.userEmail on disk and reverts subsequent calls to guest', () async {
      final storage = _InMemoryAuthStorage();
      final settingsService = SettingsService(docsDir.path);
      await settingsService.load();

      final auth = AuthService(storage: storage);
      await BackgroundServiceManager.initBackgroundAuth(
        settingsService,
        authService: auth,
      );
      await auth.setSession(
        'expired_bg_tok',
        'acct_bg_expired',
        const ['google'],
        emailMasked: 'm***@gmail.com',
      );
      ServerAlertService.authServiceForTesting = auth;
      expect(settingsService.settings.userEmail, 'm***@gmail.com');

      var return401 = true;
      final requests = <http.Request>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        requests.add(req);
        if (return401) {
          return http.Response(
            jsonEncode({
              'detail': {'status': 'session_invalid'},
            }),
            401,
          );
        }
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      // Heartbeat receives 401 session_invalid
      final uidBefore = await ServerAlertService.getEffectiveUserId();
      expect(uidBefore, 'acct_bg_expired');
      final hbOk = await DeviceHealthService.sendHeartbeat(
        userId: uidBefore,
        fgsRunning: true,
      );
      expect(hbOk, isFalse);

      expect(_authHeader(requests[0].headers), 'Bearer expired_bg_tok');
      expect((jsonDecode(requests[0].body) as Map)['user_id'], 'acct_bg_expired');

      // Auth & display userEmail cleared in memory and on disk
      expect(auth.isSignedIn, isFalse);
      expect(storage.store, isEmpty);
      expect(settingsService.settings.userEmail, isNull);
      expect(ServerAlertService.sessionExpiredNoticePending.value, isTrue);

      final diskSettings = SettingsService(docsDir.path);
      await diskSettings.load();
      expect(diskSettings.settings.userEmail, isNull);
      expect(diskSettings.settings.accountType, 'guest');

      // Subsequent heartbeat + sync become guest cleanly
      return401 = false;
      final uidAfter = await ServerAlertService.getEffectiveUserId();
      expect(uidAfter, 'user_default');
      expect(
        await DeviceHealthService.sendHeartbeat(
          userId: uidAfter,
          fgsRunning: true,
        ),
        isTrue,
      );
      expect(
        await ServerAlertService.syncAllRulesToServer([_sampleRule()]),
        isTrue,
      );

      expect(_authHeader(requests[1].headers), isNull);
      expect((jsonDecode(requests[1].body) as Map)['user_id'], 'user_default');
      expect(_authHeader(requests[2].headers), isNull);
      expect((jsonDecode(requests[2].body) as Map)['user_id'], 'user_default');
    });

    test('(c.3) deleteAccount (both 200 and 401 session_invalid) clears settings.userEmail and reverts to user_default', () async {
      // Case 1: 200 deleted
      final dir200 = Directory('${docsDir.path}/del200')..createSync(recursive: true);
      final storage200 = _InMemoryAuthStorage();
      final settings200 = SettingsService(dir200.path);
      await settings200.load();

      final auth200 = AuthService(
        storage: storage200,
        settingsService: settings200,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/account' && req.method == 'DELETE') {
            return http.Response(jsonEncode({'status': 'deleted'}), 200);
          }
          return http.Response('{}', 200);
        }),
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_ac_fix2',
      );
      await auth200.init();
      await auth200.setSession(
        'tok_del_200',
        'acct_del_200',
        const ['google'],
        emailMasked: 'd***@gmail.com',
      );
      ServerAlertService.authServiceForTesting = auth200;
      expect(settings200.settings.userEmail, 'd***@gmail.com');

      final delRes200 = await auth200.deleteAccount();
      expect(delRes200.isOk, isTrue);
      expect(auth200.isSignedIn, isFalse);
      expect(settings200.settings.userEmail, isNull);
      expect(await ServerAlertService.getEffectiveUserId(), 'user_default');

      // Case 2: 401 session_invalid during deleteAccount
      final dir401 = Directory('${docsDir.path}/del401')..createSync(recursive: true);
      final storage401 = _InMemoryAuthStorage();
      final settings401 = SettingsService(dir401.path);
      await settings401.load();

      final auth401 = AuthService(
        storage: storage401,
        settingsService: settings401,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/account' && req.method == 'DELETE') {
            return http.Response(
              jsonEncode({
                'detail': {'status': 'session_invalid'},
              }),
              401,
            );
          }
          return http.Response('{}', 200);
        }),
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_ac_fix2',
      );
      await auth401.init();
      await auth401.setSession(
        'tok_del_401',
        'acct_del_401',
        const ['google'],
        emailMasked: 'e***@gmail.com',
      );
      ServerAlertService.authServiceForTesting = auth401;
      expect(settings401.settings.userEmail, 'e***@gmail.com');

      final delRes401 = await auth401.deleteAccount();
      expect(delRes401.status, AuthResultStatus.invalidToken);
      expect(auth401.isSignedIn, isFalse);
      expect(settings401.settings.userEmail, isNull);
      expect(await ServerAlertService.getEffectiveUserId(), 'user_default');
    });
  });
}
