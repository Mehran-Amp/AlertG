import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

class _FakeAuthSecureStorage implements AuthSecureStorage {
  final Map<String, String> data = <String, String>{};

  @override
  Future<void> delete({required String key}) async {
    data.remove(key);
  }

  @override
  Future<String?> read({required String key}) async {
    return data[key];
  }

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

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async => '.');
  });

  group('AC5a AuthService & Secure Session Storage', () {
    test('init without stored session yields guest state', () async {
      final storage = _FakeAuthSecureStorage();
      final auth = AuthService(storage: storage);

      await auth.init();

      expect(auth.state.value.isGuest, isTrue);
      expect(auth.state.value.isSignedIn, isFalse);
      expect(auth.state.value.acctId, isNull);
      expect(auth.state.value.providers, isEmpty);
      expect(auth.sessionToken, isNull);
      expect(auth.isSignedIn, isFalse);
    });

    test('setSession stores token only in secure storage and updates ValueNotifier', () async {
      final tmpDir = await Directory.systemTemp.createTemp('ac5a_auth_test_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final storage = _FakeAuthSecureStorage();
      final settingsService = SettingsService(tmpDir.path);
      await settingsService.load();

      final auth = AuthService(
        storage: storage,
        settingsService: settingsService,
      );
      await auth.init();

      final transitions = <AuthStatus>[];
      auth.state.addListener(() => transitions.add(auth.state.value.status));

      const rawToken = 'secret_session_token_value_123456';
      await auth.setSession(
        rawToken,
        'acct_abc123',
        const ['google', 'telegram'],
        emailMasked: 'm***@gmail.com',
      );

      expect(auth.state.value.isSignedIn, isTrue);
      expect(auth.state.value.acctId, 'acct_abc123');
      expect(auth.state.value.providers, ['google', 'telegram']);
      expect(auth.state.value.emailMasked, 'm***@gmail.com');
      expect(auth.sessionToken, rawToken);
      expect(auth.isSignedIn, isTrue);
      expect(transitions, [AuthStatus.signedIn]);

      // Token is strictly inside secure storage, NEVER in settings.json.
      expect(storage.data[AuthService.kSessionTokenKey], rawToken);
      expect(settingsService.settings.userEmail, 'm***@gmail.com');
      final settingsFile = File('${tmpDir.path}/settings.json');
      expect(settingsFile.existsSync(), isTrue);
      final settingsRaw = settingsFile.readAsStringSync();
      expect(settingsRaw.contains(rawToken), isFalse);
      final decoded = jsonDecode(settingsRaw) as Map<String, dynamic>;
      expect(decoded['userEmail'], 'm***@gmail.com');
    });

    test('session restores across fresh AuthService instance (app restart)', () async {
      final storage = _FakeAuthSecureStorage();
      final firstBoot = AuthService(storage: storage);
      await firstBoot.init();

      await firstBoot.setSession(
        'restorable_token_xyz',
        'acct_restart_99',
        const ['telegram'],
        telegramUsername: '@trader_one',
      );

      // Simulate cold restart with new AuthService reading same secure storage.
      final secondBoot = AuthService(storage: storage);
      await secondBoot.init();

      expect(secondBoot.state.value.isSignedIn, isTrue);
      expect(secondBoot.state.value.acctId, 'acct_restart_99');
      expect(secondBoot.state.value.providers, ['telegram']);
      expect(secondBoot.state.value.telegramUsername, '@trader_one');
      expect(secondBoot.sessionToken, 'restorable_token_xyz');
    });

    test('clear wipes secure storage, resets state to guest, and clears display email', () async {
      final tmpDir = await Directory.systemTemp.createTemp('ac5a_auth_clear_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final storage = _FakeAuthSecureStorage();
      final settingsService = SettingsService(tmpDir.path);
      await settingsService.load();

      final auth = AuthService(
        storage: storage,
        settingsService: settingsService,
      );
      await auth.init();

      await auth.setSession(
        'token_to_clear',
        'acct_clear_1',
        const ['google'],
        emailMasked: 'a***@gmail.com',
      );
      expect(settingsService.settings.userEmail, 'a***@gmail.com');

      await auth.clear();

      expect(auth.state.value.isGuest, isTrue);
      expect(auth.state.value.acctId, isNull);
      expect(auth.state.value.providers, isEmpty);
      expect(auth.sessionToken, isNull);
      expect(storage.data, isEmpty);
      expect(settingsService.settings.userEmail, isNull);

      // Re-init after clear stays guest.
      final reboot = AuthService(storage: storage);
      await reboot.init();
      expect(reboot.state.value.isGuest, isTrue);
      expect(reboot.sessionToken, isNull);
    });
  });
}
