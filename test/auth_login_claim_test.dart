import 'dart:convert';
import 'dart:io';

import 'package:bitcoin_checker/app/navigation/app_shell.dart';
import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeAuthSecureStorage implements AuthSecureStorage {
  final Map<String, String> data = <String, String>{};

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

  @override
  Future<void> delete({required String key}) async {
    data.remove(key);
  }
}

class _FakeGoogleSignInClient implements GoogleSignInClient {
  GoogleSignInTokenPayload? nextPayload;

  @override
  Future<GoogleSignInTokenPayload?> signIn({
    required String serverClientId,
  }) async {
    return nextPayload;
  }

  @override
  Future<void> signOut() async {}
}

AlertRule _makeRule({
  required String uuid,
  double targetPrice = 65000.0,
  String symbol = 'BTCUSDT',
  DateTime? createdAt,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: symbol,
    exchangeId: 'binance',
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: targetPrice,
    createdAt: createdAt ?? DateTime.utc(2026, 6, 1, 12, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');

  late Directory rootTempDir;
  late Directory activeDocsDir;

  setUpAll(() {
    rootTempDir = Directory.systemTemp.createTempSync('ac6d_login_claim_test_');
    activeDocsDir = rootTempDir;

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      switch (call.method) {
        case 'getApplicationDocumentsDirectory':
        case 'getApplicationSupportDirectory':
        case 'getTemporaryDirectory':
          return activeDocsDir.path;
      }
      return activeDocsDir.path;
    });
    messenger.setMockMethodCallHandler(widgetChannel, (call) async => null);
  });

  tearDownAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(widgetChannel, null);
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
    FCMNotificationService.deleteTokenOverrideForTesting = null;
    FCMNotificationService.getTokenOverrideForTesting = null;
    await FCMNotificationService.setCustomToken(
      'fcm_guest_phone_token_1111111111',
    );
  });

  tearDown(() {
    FCMNotificationService.deleteTokenOverrideForTesting = null;
    FCMNotificationService.getTokenOverrideForTesting = null;
    ServerAlertService.httpClientForTesting = null;
    ServerAlertService.resetSyncStateForTesting();
  });

  group('AC6d post-login guest alert claim, cloud restore & notices', () {
    testWidgets(
      'Guest with 2 local alerts signing in claims both into account, reloads repository, and shows SnackBar once',
      (tester) async {
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await tester.runAsync(() async {
          await ruleRepo.load(syncToServer: false);
          await ruleRepo.saveRule(
            _makeRule(uuid: 'guest_rule_1', targetPrice: 61000.0),
            syncToServer: false,
          );
          await ruleRepo.saveRule(
            _makeRule(uuid: 'guest_rule_2', targetPrice: 62000.0),
            syncToServer: false,
          );
        });
        ServerAlertService.repositoryForSync = ruleRepo;

        final settings = SettingsService(activeDocsDir.path);
        await tester.runAsync(() async {
          await settings.load();
          await settings.setLanguage('fa');
        });

        final requestSequence = <String>[];
        String? claimAuthHeader;
        Map<String, dynamic>? claimPayload;
        String? restoreAuthHeader;
        String? restoreFcmQuery;

        final mockClient = MockClient((req) async {
          requestSequence.add('${req.method} ${req.url.path}');
          if (req.method == 'POST' && req.url.path == '/api/auth/google') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'session_token': 'sess_tok_ac6d_claim_2',
                'acct_id': 'acct_claimed_user_01',
                'providers': <String>['google'],
                'created': true,
              }),
              200,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/alerts/claim') {
            claimAuthHeader = req.headers['Authorization'];
            claimPayload =
                jsonDecode(req.body) as Map<String, dynamic>?;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': 'ok',
                'claimed_count': 2,
              }),
              200,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          if (req.method == 'GET' &&
              req.url.path == '/api/alerts/acct_claimed_user_01') {
            restoreAuthHeader = req.headers['Authorization'];
            restoreFcmQuery = req.url.queryParameters['fcm_token'];
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'guest_rule_1',
                  'exchange': 'binance',
                  'symbol': 'BTCUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'guest_rule_1',
                    targetPrice: 61000.0,
                  ).toJson(),
                },
                <String, dynamic>{
                  'id': 'guest_rule_2',
                  'exchange': 'binance',
                  'symbol': 'BTCUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'guest_rule_2',
                    targetPrice: 62000.0,
                  ).toJson(),
                },
              ]),
              200,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response(jsonEncode(<String, dynamic>{'status': 'ok'}), 200);
        });

        ServerAlertService.httpClientForTesting = mockClient;
        final fakeGoogle = _FakeGoogleSignInClient()
          ..nextPayload = const GoogleSignInTokenPayload(
            idToken: 'valid_google_id_token_ac6d',
            email: 'farid@example.com',
          );

        final auth = AuthService(
          storage: _FakeAuthSecureStorage(),
          settingsService: settings,
          googleClient: fakeGoogle,
          httpClient: mockClient,
          fcmTokenProvider: () async => 'fcm_guest_phone_token_1111111111',
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6d',
          googleServerClientId:
              '123456-ac6d.apps.googleusercontent.com',
        );
        await tester.runAsync(() => auth.init());
        ServerAlertService.authServiceForTesting = auth;

        late BuildContext hostContext;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<int?>(
                valueListenable: ServerAlertService.claimedAlertsNoticeCount,
                builder: (ctx, count, _) {
                  hostContext = ctx;
                  if (count != null && count > 0) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      AppShell.consumeAndShowClaimedAlertsNotice(
                        ctx,
                        lang: 'fa',
                      );
                    });
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        final res = await tester.runAsync(() => auth.signInWithGoogle());
        expect(res?.status, AuthResultStatus.ok);
        expect(auth.isSignedIn, isTrue);

        // Verify strict call order after setSession:
        // 1) POST /api/auth/google -> 2) POST /api/alerts/claim -> 3) GET /api/alerts/<acct_id>
        expect(
          requestSequence,
          equals(<String>[
            'POST /api/auth/google',
            'POST /api/alerts/claim',
            'GET /api/alerts/acct_claimed_user_01',
          ]),
        );
        expect(claimAuthHeader, 'Bearer sess_tok_ac6d_claim_2');
        expect(claimPayload?['fcm_token'], 'fcm_guest_phone_token_1111111111');
        expect(claimPayload?['user_id'], 'acct_claimed_user_01');
        expect(restoreAuthHeader, 'Bearer sess_tok_ac6d_claim_2');
        expect(restoreFcmQuery, 'fcm_guest_phone_token_1111111111');

        expect(
          ruleRepo.allRules.map((r) => r.uuid).toList(),
          equals(<String>['guest_rule_1', 'guest_rule_2']),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('auth_claimed_alerts_snackbar')),
          findsOneWidget,
        );
        expect(find.text('2 آلارم به حساب شما اضافه شد'), findsOneWidget);
        expect(ServerAlertService.claimedAlertsNoticeCount.value, isNull);

        // Calling consumeAndShowClaimedAlertsNotice again does not show a duplicate notice.
        expect(
          AppShell.consumeAndShowClaimedAlertsNotice(hostContext, lang: 'fa'),
          isFalse,
        );
      },
    );

    test(
      'Signing into an account that already has cloud alerts merges local and cloud alerts by UUID without deletion or duplicates',
      () async {
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load(syncToServer: false);
        await ruleRepo.saveRule(
          _makeRule(uuid: 'local_only_guest_rule', targetPrice: 60000.0),
          syncToServer: false,
        );
        await ruleRepo.saveRule(
          _makeRule(uuid: 'shared_uuid_rule', targetPrice: 61000.0),
          syncToServer: false,
        );
        ServerAlertService.repositoryForSync = ruleRepo;

        final mockClient = MockClient((req) async {
          if (req.method == 'POST' && req.url.path == '/api/auth/google') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'session_token': 'sess_tok_merge_1',
                'acct_id': 'acct_existing_99',
                'providers': <String>['google'],
                'created': false,
              }),
              200,
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/alerts/claim') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': 'ok',
                'claimed_count': 1,
              }),
              200,
            );
          }
          if (req.method == 'GET' &&
              req.url.path == '/api/alerts/acct_existing_99') {
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'shared_uuid_rule',
                  'exchange': 'binance',
                  'symbol': 'BTCUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'shared_uuid_rule',
                    targetPrice: 61500.0,
                  ).toJson(),
                },
                <String, dynamic>{
                  'id': 'cloud_account_rule_1',
                  'exchange': 'binance',
                  'symbol': 'ETHUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'cloud_account_rule_1',
                    symbol: 'ETHUSDT',
                    targetPrice: 3400.0,
                  ).toJson(),
                },
                <String, dynamic>{
                  'id': 'cloud_account_rule_2',
                  'exchange': 'binance',
                  'symbol': 'SOLUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'cloud_account_rule_2',
                    symbol: 'SOLUSDT',
                    targetPrice: 185.0,
                  ).toJson(),
                },
              ]),
              200,
            );
          }
          return http.Response(jsonEncode(<String, dynamic>{'status': 'ok'}), 200);
        });

        ServerAlertService.httpClientForTesting = mockClient;
        final fakeGoogle = _FakeGoogleSignInClient()
          ..nextPayload = const GoogleSignInTokenPayload(
            idToken: 'google_tok_merge',
            email: 'merged@example.com',
          );
        final auth = AuthService(
          storage: _FakeAuthSecureStorage(),
          googleClient: fakeGoogle,
          httpClient: mockClient,
          fcmTokenProvider: () async => 'fcm_merge_phone_tok',
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6d',
          googleServerClientId: '123456-ac6d.apps.googleusercontent.com',
        );
        await auth.init();
        ServerAlertService.authServiceForTesting = auth;

        final res = await auth.signInWithGoogle();
        expect(res.isOk, isTrue);

        // All 4 unique UUIDs exist (no local rule deleted, no duplicate UUID created).
        final rules = ruleRepo.allRules;
        expect(rules.length, 4);
        expect(
          rules.map((r) => r.uuid).toSet(),
          equals(<String>{
            'local_only_guest_rule',
            'shared_uuid_rule',
            'cloud_account_rule_1',
            'cloud_account_rule_2',
          }),
        );
        expect(ServerAlertService.claimedAlertsNoticeCount.value, 1);
      },
    );

    test(
      'R2 compliance on login: when sync_pending.flag is active, newer local rule is NOT overwritten by older cloud copy',
      () async {
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load(syncToServer: false);

        final localNewerRule = _makeRule(
          uuid: 'r2_protected_uuid',
          targetPrice: 98500.0,
          createdAt: DateTime.utc(2026, 12, 5, 10, 0),
        );
        await ruleRepo.saveRule(localNewerRule, syncToServer: false);
        ServerAlertService.repositoryForSync = ruleRepo;

        final syncFlag = File('${activeDocsDir.path}/sync_pending.flag');
        syncFlag.writeAsStringSync(
          DateTime.utc(2026, 12, 5, 10, 0).toIso8601String(),
          flush: true,
        );
        expect(await ServerAlertService.refreshSyncPending(), isTrue);

        final mockClient = MockClient((req) async {
          if (req.method == 'POST' && req.url.path == '/api/auth/google') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'session_token': 'sess_tok_r2',
                'acct_id': 'acct_r2_user',
                'providers': <String>['google'],
                'created': false,
              }),
              200,
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/alerts/claim') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': 'ok',
                'claimed_count': 0,
              }),
              200,
            );
          }
          if (req.method == 'GET' &&
              req.url.path == '/api/alerts/acct_r2_user') {
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'r2_protected_uuid',
                  'exchange': 'binance',
                  'symbol': 'BTCUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'r2_protected_uuid',
                    targetPrice: 42000.0, // Stale cloud price
                    createdAt: DateTime.utc(2026, 11, 1, 8, 0),
                  ).toJson(),
                },
                <String, dynamic>{
                  'id': 'other_cloud_uuid',
                  'exchange': 'binance',
                  'symbol': 'ETHUSDT',
                  'raw_rule': _makeRule(
                    uuid: 'other_cloud_uuid',
                    symbol: 'ETHUSDT',
                    targetPrice: 3600.0,
                  ).toJson(),
                },
              ]),
              200,
            );
          }
          return http.Response(jsonEncode(<String, dynamic>{'status': 'ok'}), 200);
        });

        ServerAlertService.httpClientForTesting = mockClient;
        final fakeGoogle = _FakeGoogleSignInClient()
          ..nextPayload = const GoogleSignInTokenPayload(
            idToken: 'google_tok_r2',
            email: 'r2@example.com',
          );
        final auth = AuthService(
          storage: _FakeAuthSecureStorage(),
          googleClient: fakeGoogle,
          httpClient: mockClient,
          fcmTokenProvider: () async => 'fcm_r2_token',
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6d',
          googleServerClientId: '123456-ac6d.apps.googleusercontent.com',
        );
        await auth.init();
        ServerAlertService.authServiceForTesting = auth;

        final res = await auth.signInWithGoogle();
        expect(res.isOk, isTrue);

        final protectedAfter = ruleRepo.allRules.firstWhere(
          (r) => r.uuid == 'r2_protected_uuid',
        );
        expect(
          protectedAfter.targetPrice,
          equals(98500.0),
          reason:
              'R2: sync_pending.flag must protect newer local rule from being overwritten by stale cloud restore on login',
        );
        expect(
          ruleRepo.allRules.any((r) => r.uuid == 'other_cloud_uuid'),
          isTrue,
        );
        // Zero claimed alerts -> no claimed-alerts notice queued.
        expect(ServerAlertService.claimedAlertsNoticeCount.value, isNull);
      },
    );

    test(
      'New Phone B login restores account alerts; old Phone A after 409 transferred becomes guest (X1) and gets alerts back on re-login',
      () async {
        // --- Part 1: New Phone B signs in with Telegram and receives account alerts ---
        final phoneBDir = activeDocsDir.createTempSync('phone_b_');
        final phoneBRepo = JsonAlertRuleRepository(phoneBDir.path);
        await phoneBRepo.load(syncToServer: false);
        ServerAlertService.repositoryForSync = phoneBRepo;

        final accountCloudAlerts = <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'acct_shared_rule_1',
            'exchange': 'binance',
            'symbol': 'BTCUSDT',
            'raw_rule': _makeRule(
              uuid: 'acct_shared_rule_1',
              targetPrice: 71000.0,
            ).toJson(),
          },
          <String, dynamic>{
            'id': 'acct_shared_rule_2',
            'exchange': 'binance',
            'symbol': 'ETHUSDT',
            'raw_rule': _makeRule(
              uuid: 'acct_shared_rule_2',
              symbol: 'ETHUSDT',
              targetPrice: 3900.0,
            ).toJson(),
          },
        ];

        final phoneBMock = MockClient((req) async {
          if (req.method == 'POST' &&
              req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'nonce': 'nonce_phone_b',
                'poll_secret': 'secret_phone_b_123456',
                'deep_link': 'https://t.me/ANIPriceAlert_bot?start=login_nonce_phone_b',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (req.method == 'POST' &&
              req.url.path == '/api/auth/telegram/poll') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': 'ok',
                'session_token': 'sess_phone_b_tok',
                'acct_id': 'acct_shared_777',
                'providers': <String>['telegram'],
                'created': false,
              }),
              200,
            );
          }
          if (req.method == 'GET' && req.url.path == '/api/account') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'acct_id': 'acct_shared_777',
                'providers': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'provider': 'telegram',
                    'username': 'farid_trader',
                  },
                ],
              }),
              200,
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/alerts/claim') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': 'ok',
                'claimed_count': 0,
              }),
              200,
            );
          }
          if (req.method == 'GET' &&
              req.url.path == '/api/alerts/acct_shared_777') {
            return http.Response(jsonEncode(accountCloudAlerts), 200);
          }
          return http.Response(jsonEncode(<String, dynamic>{'status': 'ok'}), 200);
        });

        ServerAlertService.httpClientForTesting = phoneBMock;
        final phoneBAuth = AuthService(
          storage: _FakeAuthSecureStorage(),
          urlLauncher: (_) async => true,
          httpClient: phoneBMock,
          fcmTokenProvider: () async => 'fcm_phone_b_new_token',
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6d',
          telegramPollInterval: const Duration(milliseconds: 10),
        );
        await phoneBAuth.init();
        ServerAlertService.authServiceForTesting = phoneBAuth;

        final loginB = await phoneBAuth.signInWithTelegram();
        expect(loginB.isOk, isTrue);
        expect(phoneBAuth.isSignedIn, isTrue);
        expect(
          phoneBRepo.allRules.map((r) => r.uuid).toList(),
          equals(<String>['acct_shared_rule_1', 'acct_shared_rule_2']),
        );

        // --- Part 2: Old Phone A gets 409 {"status":"transferred"} on next sync ---
        final phoneADir = activeDocsDir.createTempSync('phone_a_');
        final phoneARepo = JsonAlertRuleRepository(phoneADir.path);
        await phoneARepo.load(syncToServer: false);
        await phoneARepo.saveRule(
          _makeRule(uuid: 'acct_shared_rule_1', targetPrice: 71000.0),
          syncToServer: false,
        );
        await phoneARepo.saveRule(
          _makeRule(uuid: 'acct_shared_rule_2', targetPrice: 3900.0),
          syncToServer: false,
        );
        // Reload so phoneARepo registers its clearLocalOnly handler with ServerAlertService.
        await phoneARepo.load(syncToServer: false);
        ServerAlertService.repositoryForSync = phoneARepo;

        await FCMNotificationService.setCustomToken('fcm_phone_a_old_token');
        FCMNotificationService.deleteTokenOverrideForTesting = () async {};
        FCMNotificationService.getTokenOverrideForTesting = () async =>
            'fcm_phone_a_rotated_token';

        final phoneAStorage = _FakeAuthSecureStorage();
        final fakeGoogleA = _FakeGoogleSignInClient()
          ..nextPayload = const GoogleSignInTokenPayload(
            idToken: 'google_relogin_phone_a',
            email: 'farid@example.com',
          );

        var phoneATransferred409Returned = false;
        final phoneAMock = MockClient((req) async {
          if (req.method == 'POST' &&
              req.url.path == '/api/alerts/sync' &&
              !phoneATransferred409Returned) {
            phoneATransferred409Returned = true;
            return http.Response(
              jsonEncode(<String, dynamic>{'status': 'transferred'}),
              409,
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/auth/google') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'session_token': 'sess_phone_a_relogin_tok',
                'acct_id': 'acct_shared_777',
                'providers': <String>['telegram', 'google'],
                'created': false,
              }),
              200,
            );
          }
          if (req.method == 'POST' && req.url.path == '/api/alerts/claim') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': 'ok',
                'claimed_count': 0,
              }),
              200,
            );
          }
          if (req.method == 'GET' &&
              req.url.path == '/api/alerts/acct_shared_777') {
            return http.Response(jsonEncode(accountCloudAlerts), 200);
          }
          return http.Response(jsonEncode(<String, dynamic>{'status': 'ok'}), 200);
        });

        ServerAlertService.httpClientForTesting = phoneAMock;
        final phoneAAuth = AuthService(
          storage: phoneAStorage,
          googleClient: fakeGoogleA,
          httpClient: phoneAMock,
          fcmTokenProvider: () => FCMNotificationService.getFCMToken(),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6d',
          googleServerClientId: '123456-ac6d.apps.googleusercontent.com',
        );
        await phoneAAuth.init();
        await phoneAAuth.setSession(
          'sess_phone_a_old_tok',
          'acct_shared_777',
          const <String>['telegram', 'google'],
        );
        ServerAlertService.authServiceForTesting = phoneAAuth;
        expect(phoneAAuth.isSignedIn, isTrue);

        // Phone A attempts a sync with its old transferred token -> gets 409 transferred.
        final syncOk = await ServerAlertService.syncAllRulesToServer(
          phoneARepo.allRules,
          userId: 'acct_shared_777',
        );
        expect(syncOk, isFalse);

        // Per X1 + AC6d: Phone A clears local rules, rotates FCM token, and becomes guest!
        expect(phoneARepo.allRules, isEmpty);
        expect(phoneAAuth.state.value.isGuest, isTrue);
        expect(phoneAAuth.sessionToken, isNull);
        expect(
          await FCMNotificationService.getFCMToken(),
          'fcm_phone_a_rotated_token',
        );
        expect(ServerAlertService.transferredNoticePending.value, isTrue);

        // --- Part 3: User signs back in on Phone A -> alerts return cleanly ---
        final reloginA = await phoneAAuth.signInWithGoogle();
        expect(reloginA.isOk, isTrue);
        expect(phoneAAuth.isSignedIn, isTrue);
        expect(
          phoneARepo.allRules.map((r) => r.uuid).toList(),
          equals(<String>['acct_shared_rule_1', 'acct_shared_rule_2']),
        );
      },
    );

    testWidgets(
      'Session expired notice (401 session_invalid) renders localized SnackBar once and clears flag',
      (tester) async {
        ServerAlertService.sessionExpiredNoticePending.value = true;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    AppShell.consumeAndShowSessionExpiredNotice(
                      ctx,
                      lang: 'fa',
                    );
                  });
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('auth_session_expired_snackbar')),
          findsOneWidget,
        );
        expect(
          find.text('نشست حساب منقضی شد؛ در حالت مهمان ادامه می‌دهید.'),
          findsOneWidget,
        );
        expect(ServerAlertService.sessionExpiredNoticePending.value, isFalse);
      },
    );
  });
}
