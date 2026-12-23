import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bitcoin_checker/core/services/auth_service.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AC5d Telegram deep-link login flow in AuthService', () {
    test('pending -> pending -> ok launches deep link, persists session, hydrates username, and keeps poll_secret in RAM only', () async {
      final storage = _FakeAuthSecureStorage();
      final launchedUris = <Uri>[];
      final phasesObserved = <TelegramLoginPhase>[];
      var pollCount = 0;
      Map<String, dynamic>? capturedPollBody;
      http.Request? capturedStartReq;
      http.Request? capturedPollReq;

      late final AuthService auth;
      auth = AuthService(
        storage: storage,
        urlLauncher: (uri) async {
          launchedUris.add(uri);
          expect(auth.activeTelegramDeepLink, uri.toString());
          return true;
        },
        httpClient: MockClient((req) async {
          final path = req.url.path;
          if (path == '/api/auth/telegram/start') {
            capturedStartReq = req;
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_ac5d_1',
                'poll_secret': 'poll_secret_ram_only_xyz',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_ac5d_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (path == '/api/auth/telegram/poll') {
            pollCount++;
            capturedPollReq = req;
            capturedPollBody = jsonDecode(req.body) as Map<String, dynamic>;
            if (pollCount < 3) {
              return http.Response(jsonEncode({'status': 'pending'}), 200);
            }
            return http.Response(
              jsonEncode({
                'status': 'ok',
                'session_token': 'tg_session_token_999',
                'acct_id': 'acct_tg_999',
                'providers': ['telegram'],
                'created': true,
              }),
              200,
            );
          }
          if (path == '/api/account') {
            expect(req.headers['Authorization'], 'Bearer tg_session_token_999');
            return http.Response(
              jsonEncode({
                'acct_id': 'acct_tg_999',
                'providers': [
                  {
                    'provider': 'telegram',
                    'username': '@farid_tg',
                    'linked_at': 1765000000,
                  }
                ],
                'created_at': 1765000000,
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
        fcmTokenProvider: () async => 'fcm_tg_device_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com/',
        apiKeyProvider: () => 'api_key_ac5d',
        telegramPollInterval: const Duration(milliseconds: 5),
      );
      await auth.init();

      void onPhase() => phasesObserved.add(auth.telegramLoginPhase.value);
      auth.telegramLoginPhase.addListener(onPhase);
      addTearDown(() => auth.telegramLoginPhase.removeListener(onPhase));

      final res = await auth.signInWithTelegram();

      expect(res.status, AuthResultStatus.ok);
      expect(res.isOk, isTrue);
      expect(res.acctId, 'acct_tg_999');
      expect(res.providers, ['telegram']);
      expect(res.created, isTrue);
      expect(pollCount, 3);

      expect(capturedStartReq?.headers['X-API-Key'], 'api_key_ac5d');
      expect(capturedPollReq?.headers['X-API-Key'], 'api_key_ac5d');
      expect(capturedPollReq?.headers.containsKey('Authorization'), isFalse);
      expect(capturedPollBody?['nonce'], 'nonce_ac5d_1');
      expect(capturedPollBody?['poll_secret'], 'poll_secret_ram_only_xyz');
      expect(capturedPollBody?['fcm_token'], 'fcm_tg_device_1');

      expect(launchedUris, [
        Uri.parse('https://t.me/ANIPriceAlertTestBot?start=login_nonce_ac5d_1'),
      ]);
      expect(
        phasesObserved,
        containsAllInOrder([
          TelegramLoginPhase.starting,
          TelegramLoginPhase.waitingForBot,
          TelegramLoginPhase.idle,
        ]),
      );
      expect(auth.activeTelegramDeepLink, isNull);
      expect(auth.isSignedIn, isTrue);
      expect(auth.sessionToken, 'tg_session_token_999');
      expect(auth.state.value.telegramUsername, '@farid_tg');

      // poll_secret must never be persisted to storage.
      expect(storage.data[AuthService.kSessionTokenKey], 'tg_session_token_999');
      expect(
        storage.data.values.any((v) => v.contains('poll_secret_ram_only_xyz')),
        isFalse,
      );
    });

    test('checkTelegramSignInNow triggers immediate poll ("بررسی دوباره") before timer tick', () async {
      final storage = _FakeAuthSecureStorage();
      var pollCount = 0;

      late final AuthService auth;
      auth = AuthService(
        storage: storage,
        urlLauncher: (_) async => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_now_1',
                'poll_secret': 'secret_now_1',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_now_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (req.url.path == '/api/auth/telegram/poll') {
            pollCount++;
            return http.Response(
              jsonEncode({
                'status': 'ok',
                'session_token': 'tg_now_session',
                'acct_id': 'acct_now_1',
                'providers': ['telegram'],
                'created': false,
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
        fcmTokenProvider: () async => 'fcm_now',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        telegramPollInterval: const Duration(minutes: 5),
      );
      await auth.init();

      final pendingFuture = auth.signInWithTelegram();
      // Wait until waitingForBot is entered (timer won't fire for 5 minutes).
      var spins = 0;
      while (auth.telegramLoginPhase.value != TelegramLoginPhase.waitingForBot &&
          spins++ < 100) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(auth.telegramLoginPhase.value, TelegramLoginPhase.waitingForBot);
      expect(pollCount, 0);

      final checkResult = await auth.checkTelegramSignInNow();
      expect(checkResult?.status, AuthResultStatus.ok);
      expect(pollCount, 1);

      final finalRes = await pendingFuture;
      expect(finalRes.status, AuthResultStatus.ok);
      expect(auth.isSignedIn, isTrue);
      expect(auth.telegramLoginPhase.value, TelegramLoginPhase.idle);
    });

    test('returns expired when deadline elapses while pending and stays guest', () async {
      var now = DateTime.utc(2026, 12, 6, 12, 0, 0);
      var pollCount = 0;

      final auth = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        nowProvider: () => now,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_exp_1',
                'poll_secret': 'secret_exp_1',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_exp_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          pollCount++;
          now = now.add(const Duration(minutes: 10, seconds: 1));
          return http.Response(jsonEncode({'status': 'pending'}), 200);
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        telegramPollInterval: const Duration(milliseconds: 5),
      );
      await auth.init();

      final res = await auth.signInWithTelegram();
      expect(res.status, AuthResultStatus.expired);
      expect(res.isOk, isFalse);
      expect(pollCount, 1);
      expect(auth.isSignedIn, isFalse);
      expect(auth.state.value.isGuest, isTrue);
      expect(auth.telegramLoginPhase.value, TelegramLoginPhase.idle);
    });

    test('cancelTelegramSignIn stops polling cleanly with cancelled status and stays guest', () async {
      var pollCount = 0;
      late final AuthService auth;
      auth = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_cancel_1',
                'poll_secret': 'secret_cancel_1',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_cancel_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          pollCount++;
          return http.Response(jsonEncode({'status': 'pending'}), 200);
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        telegramPollInterval: const Duration(milliseconds: 5),
      );
      await auth.init();

      final future = auth.signInWithTelegram();
      var spins = 0;
      while (pollCount < 1 && spins++ < 100) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(pollCount, greaterThanOrEqualTo(1));
      auth.cancelTelegramSignIn();

      final res = await future;
      expect(res.status, AuthResultStatus.cancelled);
      expect(res.isCancelled, isTrue);
      expect(auth.isSignedIn, isFalse);
      expect(auth.telegramLoginPhase.value, TelegramLoginPhase.idle);
      expect(auth.activeTelegramDeepLink, isNull);
    });

    test('handles 401 invalid, 503 notConfigured, url launch failure, and network failure safely', () async {
      // 1) 401 invalid on /poll
      final auth401 = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_401',
                'poll_secret': 'secret_401',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_401',
                'expires_in': 600,
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'detail': 'invalid'}), 401);
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        telegramPollInterval: const Duration(milliseconds: 5),
      );
      await auth401.init();
      final res401 = await auth401.signInWithTelegram();
      expect(res401.status, AuthResultStatus.invalidToken);
      expect(auth401.state.value.isGuest, isTrue);
      expect(auth401.telegramLoginPhase.value, TelegramLoginPhase.idle);

      // 2) 503 notConfigured on /start
      final auth503 = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        httpClient: MockClient((_) async => http.Response('{"detail":"disabled"}', 503)),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
      );
      await auth503.init();
      final res503 = await auth503.signInWithTelegram();
      expect(res503.status, AuthResultStatus.notConfigured);
      expect(auth503.telegramLoginPhase.value, TelegramLoginPhase.idle);

      // 3) urlLauncher fails
      final authLaunchFail = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => false,
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'nonce': 'nonce_lf',
              'poll_secret': 'secret_lf',
              'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_lf',
              'expires_in': 600,
            }),
            200,
          );
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
      );
      await authLaunchFail.init();
      final resLaunchFail = await authLaunchFail.signInWithTelegram();
      expect(resLaunchFail.status, AuthResultStatus.serverError);
      expect(authLaunchFail.telegramLoginPhase.value, TelegramLoginPhase.idle);

      // 4) SocketException on /start
      final authNetFail = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        httpClient: MockClient((_) async => throw const SocketException('offline')),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
      );
      await authNetFail.init();
      final resNet = await authNetFail.signInWithTelegram();
      expect(resNet.status, AuthResultStatus.networkError);
      expect(authNetFail.telegramLoginPhase.value, TelegramLoginPhase.idle);
    });

    test('link mode sends Bearer header on poll, preserves session/emailMasked, and handles 409 already_linked', () async {
      final storage = _FakeAuthSecureStorage();
      http.Request? capturedPollReq;

      final auth = AuthService(
        storage: storage,
        urlLauncher: (_) async => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_link_1',
                'poll_secret': 'secret_link_1',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_link_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (req.url.path == '/api/auth/telegram/poll') {
            capturedPollReq = req;
            return http.Response(
              jsonEncode({
                'status': 'linked',
                'acct_id': 'acct_google_1',
                'providers': ['google', 'telegram'],
                'created': false,
              }),
              200,
            );
          }
          if (req.url.path == '/api/account') {
            return http.Response(
              jsonEncode({
                'acct_id': 'acct_google_1',
                'providers': [
                  {'provider': 'google', 'email_masked': 'f***@gmail.com'},
                  {'provider': 'telegram', 'username': '@farid_linked'},
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
        fcmTokenProvider: () async => 'fcm_link_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        telegramPollInterval: const Duration(milliseconds: 5),
      );
      await auth.init();
      await auth.setSession(
        'existing_google_session',
        'acct_google_1',
        const ['google'],
        emailMasked: 'f***@gmail.com',
      );

      final linkRes = await auth.signInWithTelegram();
      expect(linkRes.status, AuthResultStatus.linked);
      expect(linkRes.isOk, isTrue);
      expect(linkRes.providers, ['google', 'telegram']);
      expect(
        capturedPollReq?.headers['Authorization'],
        'Bearer existing_google_session',
      );
      expect(auth.sessionToken, 'existing_google_session');
      expect(auth.state.value.emailMasked, 'f***@gmail.com');
      expect(auth.state.value.telegramUsername, '@farid_linked');

      // 409 already_linked leaves existing session intact.
      final authConflict = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_conflict_1',
                'poll_secret': 'secret_conflict_1',
                'deep_link': 'https://t.me/ANIPriceAlertTestBot?start=login_nonce_conflict_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'status': 'already_linked'}), 409);
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        telegramPollInterval: const Duration(milliseconds: 5),
      );
      await authConflict.init();
      await authConflict.setSession(
        'existing_google_session_2',
        'acct_google_2',
        const ['google'],
      );

      final conflictRes = await authConflict.signInWithTelegram();
      expect(conflictRes.status, AuthResultStatus.alreadyLinked);
      expect(authConflict.sessionToken, 'existing_google_session_2');
      expect(authConflict.isSignedIn, isTrue);
    });
  });
}
