import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bitcoin_checker/core/config.dart';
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

class _FakeGoogleSignInClient implements GoogleSignInClient {
  GoogleSignInTokenPayload? nextResult;
  Object? nextError;
  String? capturedServerClientId;
  int signInCalls = 0;

  @override
  Future<GoogleSignInTokenPayload?> signIn({
    required String serverClientId,
  }) async {
    signInCalls++;
    capturedServerClientId = serverClientId;
    if (nextError != null) {
      throw nextError!;
    }
    return nextResult;
  }

  @override
  Future<void> signOut() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const kTestClientId = '1234567890-web.apps.googleusercontent.com';

  group('AC5c Google Sign-In flow in AuthService', () {
    test('default AppConfig.googleServerClientId is empty and returns notConfigured cleanly', () async {
      expect(AppConfig.googleServerClientId, isEmpty);
      expect(AuthService.isGoogleSignInConfigured(), isFalse);

      final fakeGoogle = _FakeGoogleSignInClient();
      var httpCalled = false;
      final auth = AuthService(
        storage: _FakeAuthSecureStorage(),
        googleClient: fakeGoogle,
        httpClient: MockClient((_) async {
          httpCalled = true;
          return http.Response('{}', 200);
        }),
        fcmTokenProvider: () async => 'fcm_tok_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_1',
        googleServerClientId: '',
      );
      await auth.init();

      expect(auth.isGoogleSignInEnabled, isFalse);
      final res = await auth.signInWithGoogle();
      expect(res.status, AuthResultStatus.notConfigured);
      expect(res.isOk, isFalse);
      expect(fakeGoogle.signInCalls, 0);
      expect(httpCalled, isFalse);
      expect(auth.state.value.isGuest, isTrue);
    });

    test('successful Google Sign-In exchanges idToken + fcm_token and persists session', () async {
      final storage = _FakeAuthSecureStorage();
      final fakeGoogle = _FakeGoogleSignInClient()
        ..nextResult = const GoogleSignInTokenPayload(
          idToken: 'google_id_token_valid_xyz',
          email: 'Farid.Trader@Gmail.com',
        );

      http.Request? capturedRequest;
      final auth = AuthService(
        storage: storage,
        googleClient: fakeGoogle,
        httpClient: MockClient((req) async {
          capturedRequest = req;
          return http.Response(
            jsonEncode({
              'session_token': 'server_session_tok_google_1',
              'acct_id': 'acct_google_999',
              'providers': ['google'],
              'created': true,
            }),
            200,
          );
        }),
        fcmTokenProvider: () async => 'fcm_device_token_abc',
        baseUrlProvider: () => 'https://test.aisocialfeed.com/',
        apiKeyProvider: () => 'api_key_ac5c',
        googleServerClientId: kTestClientId,
      );
      await auth.init();

      expect(auth.isGoogleSignInEnabled, isTrue);
      final res = await auth.signInWithGoogle();

      expect(res.status, AuthResultStatus.ok);
      expect(res.isOk, isTrue);
      expect(res.acctId, 'acct_google_999');
      expect(res.providers, ['google']);
      expect(res.created, isTrue);

      expect(fakeGoogle.capturedServerClientId, kTestClientId);
      expect(capturedRequest, isNotNull);
      expect(capturedRequest!.url.toString(), 'https://test.aisocialfeed.com/api/auth/google');
      expect(capturedRequest!.headers['X-API-Key'], 'api_key_ac5c');
      expect(capturedRequest!.headers.containsKey('Authorization'), isFalse);

      final body = jsonDecode(capturedRequest!.body) as Map<String, dynamic>;
      expect(body['id_token'], 'google_id_token_valid_xyz');
      expect(body['fcm_token'], 'fcm_device_token_abc');

      expect(auth.isSignedIn, isTrue);
      expect(auth.sessionToken, 'server_session_tok_google_1');
      expect(auth.state.value.acctId, 'acct_google_999');
      expect(auth.state.value.emailMasked, 'f***@gmail.com');
      expect(storage.data[AuthService.kSessionTokenKey], 'server_session_tok_google_1');
    });

    test('handles user cancellation (null account and PlatformException) gracefully', () async {
      final fakeGoogle = _FakeGoogleSignInClient()..nextResult = null;
      final auth = AuthService(
        storage: _FakeAuthSecureStorage(),
        googleClient: fakeGoogle,
        httpClient: MockClient((_) async => throw StateError('no HTTP expected')),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_1',
        googleServerClientId: kTestClientId,
      );
      await auth.init();

      final nullCancel = await auth.signInWithGoogle();
      expect(nullCancel.status, AuthResultStatus.cancelled);
      expect(nullCancel.isCancelled, isTrue);
      expect(auth.state.value.isGuest, isTrue);

      fakeGoogle.nextError = PlatformException(code: 'sign_in_canceled');
      final platformCancel = await auth.signInWithGoogle();
      expect(platformCancel.status, AuthResultStatus.cancelled);
      expect(platformCancel.isCancelled, isTrue);
      expect(auth.state.value.isGuest, isTrue);
    });

    test('handles invalid_token (401) and network exceptions without crashing', () async {
      final fakeGoogle = _FakeGoogleSignInClient()
        ..nextResult = const GoogleSignInTokenPayload(
          idToken: 'bad_google_id_token',
          email: 'user@example.com',
        );

      final auth401 = AuthService(
        storage: _FakeAuthSecureStorage(),
        googleClient: fakeGoogle,
        httpClient: MockClient((_) async {
          return http.Response(jsonEncode({'detail': 'invalid_token'}), 401);
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_1',
        googleServerClientId: kTestClientId,
      );
      await auth401.init();

      final invalidRes = await auth401.signInWithGoogle();
      expect(invalidRes.status, AuthResultStatus.invalidToken);
      expect(invalidRes.isOk, isFalse);
      expect(auth401.state.value.isGuest, isTrue);

      final authNet = AuthService(
        storage: _FakeAuthSecureStorage(),
        googleClient: fakeGoogle,
        httpClient: MockClient((_) async {
          throw const SocketException('Connection refused');
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_1',
        googleServerClientId: kTestClientId,
      );
      await authNet.init();

      final netRes = await authNet.signInWithGoogle();
      expect(netRes.status, AuthResultStatus.networkError);
      expect(netRes.isOk, isFalse);
      expect(authNet.state.value.isGuest, isTrue);
    });

    test('link mode sends Bearer header, preserves session/telegramUsername, and handles 409 already_linked', () async {
      final storage = _FakeAuthSecureStorage();
      final fakeGoogle = _FakeGoogleSignInClient()
        ..nextResult = const GoogleSignInTokenPayload(
          idToken: 'google_link_token',
          email: 'second@gmail.com',
        );

      http.Request? captured;
      final auth = AuthService(
        storage: storage,
        googleClient: fakeGoogle,
        httpClient: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({
              'status': 'linked',
              'acct_id': 'acct_existing_1',
              'providers': ['telegram', 'google'],
              'created': false,
            }),
            200,
          );
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_1',
        googleServerClientId: kTestClientId,
      );
      await auth.init();
      await auth.setSession(
        'existing_tg_session',
        'acct_existing_1',
        const ['telegram'],
        telegramUsername: '@ali_trader',
      );

      final linkRes = await auth.signInWithGoogle();
      expect(linkRes.status, AuthResultStatus.linked);
      expect(linkRes.isOk, isTrue);
      expect(linkRes.providers, ['telegram', 'google']);
      expect(captured?.headers['Authorization'], 'Bearer existing_tg_session');
      expect(auth.sessionToken, 'existing_tg_session');
      expect(auth.state.value.telegramUsername, '@ali_trader');
      expect(auth.state.value.emailMasked, 's***@gmail.com');

      // 409 already_linked leaves current session intact.
      final authConflict = AuthService(
        storage: _FakeAuthSecureStorage(),
        googleClient: fakeGoogle,
        httpClient: MockClient((_) async {
          return http.Response(jsonEncode({'status': 'already_linked'}), 409);
        }),
        fcmTokenProvider: () async => 'fcm_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key_1',
        googleServerClientId: kTestClientId,
      );
      await authConflict.init();
      await authConflict.setSession(
        'existing_tg_session_2',
        'acct_existing_2',
        const ['telegram'],
      );

      final conflictRes = await authConflict.signInWithGoogle();
      expect(conflictRes.status, AuthResultStatus.alreadyLinked);
      expect(authConflict.sessionToken, 'existing_tg_session_2');
      expect(authConflict.isSignedIn, isTrue);
    });
  });
}
