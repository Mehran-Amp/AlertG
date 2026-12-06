import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/settings/services/settings_service.dart';

/// Authentication status for the client device (AC5a).
enum AuthStatus { guest, signedIn }

/// Immutable authentication state exposed by [AuthService.state].
class AuthState {
  final AuthStatus status;
  final String? acctId;
  final List<String> providers;
  final String? emailMasked;
  final String? telegramUsername;

  const AuthState._({
    required this.status,
    this.acctId,
    this.providers = const <String>[],
    this.emailMasked,
    this.telegramUsername,
  });

  /// Unauthenticated guest state (default on fresh install or after sign-out).
  const AuthState.guest() : this._(status: AuthStatus.guest);

  /// Authenticated state bound to a server `acct_id` and linked login methods.
  factory AuthState.signedIn({
    required String acctId,
    List<String> providers = const <String>[],
    String? emailMasked,
    String? telegramUsername,
  }) {
    final cleanAcct = acctId.trim();
    final cleanProviders = List<String>.unmodifiable(
      providers.map((p) => p.trim()).where((p) => p.isNotEmpty),
    );
    final cleanEmail = emailMasked?.trim();
    final cleanTg = telegramUsername?.trim();
    return AuthState._(
      status: AuthStatus.signedIn,
      acctId: cleanAcct,
      providers: cleanProviders,
      emailMasked: (cleanEmail != null && cleanEmail.isNotEmpty) ? cleanEmail : null,
      telegramUsername: (cleanTg != null && cleanTg.isNotEmpty) ? cleanTg : null,
    );
  }

  bool get isGuest => status == AuthStatus.guest;
  bool get isSignedIn => status == AuthStatus.signedIn;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuthState &&
        other.status == status &&
        other.acctId == acctId &&
        listEquals(other.providers, providers) &&
        other.emailMasked == emailMasked &&
        other.telegramUsername == telegramUsername;
  }

  @override
  int get hashCode => Object.hash(
        status,
        acctId,
        Object.hashAll(providers),
        emailMasked,
        telegramUsername,
      );
}

/// Minimal key-value interface for storing sensitive session tokens (AC5a).
/// Production uses [FlutterAuthSecureStorage]; tests inject an in-memory fake.
abstract class AuthSecureStorage {
  Future<String?> read({required String key});
  Future<void> write({required String key, required String? value});
  Future<void> delete({required String key});
}

/// Default [AuthSecureStorage] backed by `flutter_secure_storage`.
class FlutterAuthSecureStorage implements AuthSecureStorage {
  final FlutterSecureStorage _delegate;

  const FlutterAuthSecureStorage([
    this._delegate = const FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
    ),
  ]);

  @override
  Future<String?> read({required String key}) => _delegate.read(key: key);

  @override
  Future<void> write({required String key, required String? value}) =>
      _delegate.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _delegate.delete(key: key);
}

/// Manages session persistence and authentication state without network or UI (AC5a).
///
/// The raw `sessionToken` is held strictly in memory and [AuthSecureStorage],
/// never in `settings.json` or `SharedPreferences`.
class AuthService {
  static const String kSessionTokenKey = 'auth_session_token';
  static const String kAcctIdKey = 'auth_acct_id';
  static const String kProvidersKey = 'auth_providers';
  static const String kEmailMaskedKey = 'auth_email_masked';
  static const String kTelegramUsernameKey = 'auth_telegram_username';

  /// Default app-wide singleton instance.
  static final AuthService instance = AuthService();

  final AuthSecureStorage _storage;
  SettingsService? _settingsService;
  String? _sessionToken;

  /// Reactive authentication state (`guest` | `signedIn`).
  final ValueNotifier<AuthState> state = ValueNotifier<AuthState>(
    const AuthState.guest(),
  );

  AuthService({
    AuthSecureStorage? storage,
    SettingsService? settingsService,
  })  : _storage = storage ?? const FlutterAuthSecureStorage(),
        _settingsService = settingsService;

  /// Attaches a [SettingsService] so display-only `AppSettings.userEmail`
  /// mirrors signed-in account info without affecting session token security.
  void bindSettingsService(SettingsService? settingsService) {
    _settingsService = settingsService;
  }

  /// Active bearer session token, or `null` when guest.
  String? get sessionToken => _sessionToken;

  /// Convenience getter for the active `acct_id`, or `null` when guest.
  String? get acctId => state.value.acctId;

  /// Convenience getter whether a valid local session is loaded.
  bool get isSignedIn =>
      state.value.isSignedIn && (_sessionToken?.isNotEmpty ?? false);

  /// Restores any persisted session from secure storage, falling back to `guest`.
  Future<void> init() async {
    try {
      final token = (await _storage.read(key: kSessionTokenKey))?.trim();
      final acct = (await _storage.read(key: kAcctIdKey))?.trim();
      if (token == null || token.isEmpty || acct == null || acct.isEmpty) {
        _sessionToken = null;
        state.value = const AuthState.guest();
        await _syncDisplaySettings(null);
        return;
      }

      final rawProviders = await _storage.read(key: kProvidersKey);
      final providers = _decodeProviders(rawProviders);
      final emailMasked = (await _storage.read(key: kEmailMaskedKey))?.trim();
      final tgUsername =
          (await _storage.read(key: kTelegramUsernameKey))?.trim();

      final nextState = AuthState.signedIn(
        acctId: acct,
        providers: providers,
        emailMasked: emailMasked,
        telegramUsername: tgUsername,
      );
      _sessionToken = token;
      state.value = nextState;
      await _syncDisplaySettings(nextState);
    } catch (e) {
      debugPrint('⚠ [AuthService] init failed cleanly; falling back to guest: $e');
      _sessionToken = null;
      state.value = const AuthState.guest();
    }
  }

  /// Persists a new session strictly inside [AuthSecureStorage] and updates [state].
  Future<void> setSession(
    String token,
    String acctId,
    List<String> providers, {
    String? emailMasked,
    String? telegramUsername,
  }) async {
    final cleanToken = token.trim();
    final cleanAcct = acctId.trim();
    if (cleanToken.isEmpty) {
      throw ArgumentError.value(token, 'token', 'Session token must not be empty');
    }
    if (cleanAcct.isEmpty) {
      throw ArgumentError.value(acctId, 'acctId', 'Account id must not be empty');
    }

    final nextState = AuthState.signedIn(
      acctId: cleanAcct,
      providers: providers,
      emailMasked: emailMasked,
      telegramUsername: telegramUsername,
    );

    await _storage.write(key: kSessionTokenKey, value: cleanToken);
    await _storage.write(key: kAcctIdKey, value: cleanAcct);
    await _storage.write(
      key: kProvidersKey,
      value: jsonEncode(nextState.providers),
    );
    if (nextState.emailMasked != null) {
      await _storage.write(key: kEmailMaskedKey, value: nextState.emailMasked);
    } else {
      await _storage.delete(key: kEmailMaskedKey);
    }
    if (nextState.telegramUsername != null) {
      await _storage.write(
        key: kTelegramUsernameKey,
        value: nextState.telegramUsername,
      );
    } else {
      await _storage.delete(key: kTelegramUsernameKey);
    }

    _sessionToken = cleanToken;
    state.value = nextState;
    await _syncDisplaySettings(nextState);
  }

  /// Clears session token and account state, returning device to `guest`.
  Future<void> clear() async {
    _sessionToken = null;
    await _storage.delete(key: kSessionTokenKey);
    await _storage.delete(key: kAcctIdKey);
    await _storage.delete(key: kProvidersKey);
    await _storage.delete(key: kEmailMaskedKey);
    await _storage.delete(key: kTelegramUsernameKey);
    state.value = const AuthState.guest();
    await _syncDisplaySettings(null);
  }

  Future<void> _syncDisplaySettings(AuthState? nextState) async {
    final svc = _settingsService;
    if (svc == null) return;
    if (nextState == null || nextState.isGuest) {
      if (svc.settings.userEmail != null || svc.settings.accountType != 'guest') {
        await svc.update(svc.settings.copyWith(
          accountType: 'guest',
          userEmail: null,
        ));
      }
      return;
    }

    // AC5a: keep AppSettings.userEmail as display-only label when signed in,
    // without storing any token or modifying subscription/heartbeat logic.
    final displayValue =
        nextState.emailMasked ?? nextState.telegramUsername ?? nextState.acctId;
    if (svc.settings.userEmail != displayValue) {
      await svc.update(svc.settings.copyWith(userEmail: displayValue));
    }
  }

  static List<String> _decodeProviders(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    return const <String>[];
  }
}
