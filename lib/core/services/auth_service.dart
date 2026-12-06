import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../../features/settings/services/settings_service.dart';
import '../config.dart';
import 'fcm_notification_service.dart';
import 'server_alert_service.dart';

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

/// Result categories for interactive authentication actions (AC5c / AC5d).
enum AuthResultStatus {
  ok,
  linked,
  cancelled,
  notConfigured,
  invalidToken,
  alreadyLinked,
  rateLimited,
  expired,
  networkError,
  serverError,
}

/// Outcome returned by [AuthService.signInWithGoogle] and future auth flows.
class AuthResult {
  final AuthResultStatus status;
  final String? acctId;
  final List<String> providers;
  final bool created;
  final String? message;

  const AuthResult({
    required this.status,
    this.acctId,
    this.providers = const <String>[],
    this.created = false,
    this.message,
  });

  bool get isOk =>
      status == AuthResultStatus.ok || status == AuthResultStatus.linked;
  bool get isCancelled => status == AuthResultStatus.cancelled;
}

/// Token + display metadata returned by [GoogleSignInClient].
class GoogleSignInTokenPayload {
  final String idToken;
  final String? email;

  const GoogleSignInTokenPayload({
    required this.idToken,
    this.email,
  });
}

/// Injectable Google Sign-In adapter so production uses `google_sign_in`
/// and unit tests can supply a fake client without platform channels (AC5c).
abstract class GoogleSignInClient {
  Future<GoogleSignInTokenPayload?> signIn({required String serverClientId});
  Future<void> signOut();
}

/// Production [GoogleSignInClient] backed by `package:google_sign_in`.
class FlutterGoogleSignInClient implements GoogleSignInClient {
  const FlutterGoogleSignInClient();

  @override
  Future<GoogleSignInTokenPayload?> signIn({
    required String serverClientId,
  }) async {
    final googleSignIn = GoogleSignIn(
      serverClientId: serverClientId,
      scopes: const <String>['email'],
    );
    final account = await googleSignIn.signIn();
    if (account == null) return null;
    final authentication = await account.authentication;
    final token = (authentication.idToken ?? '').trim();
    return GoogleSignInTokenPayload(
      idToken: token,
      email: account.email,
    );
  }

  @override
  Future<void> signOut() async {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
  }
}

/// Manages session persistence and authentication flows (AC5a / AC5c).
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

  /// Test-only HTTP client fallback when constructing via [instance].
  @visibleForTesting
  static http.Client? httpClientForTesting;

  final AuthSecureStorage _storage;
  final GoogleSignInClient _googleClient;
  final http.Client? _httpClient;
  final Future<String> Function() _fcmTokenProvider;
  final String Function() _baseUrlProvider;
  final String Function() _apiKeyProvider;
  final String? _googleServerClientIdOverride;
  SettingsService? _settingsService;
  String? _sessionToken;

  /// Reactive authentication state (`guest` | `signedIn`).
  final ValueNotifier<AuthState> state = ValueNotifier<AuthState>(
    const AuthState.guest(),
  );

  AuthService({
    AuthSecureStorage? storage,
    SettingsService? settingsService,
    GoogleSignInClient? googleClient,
    http.Client? httpClient,
    Future<String> Function()? fcmTokenProvider,
    String Function()? baseUrlProvider,
    String Function()? apiKeyProvider,
    String? googleServerClientId,
  })  : _storage = storage ?? const FlutterAuthSecureStorage(),
        _settingsService = settingsService,
        _googleClient = googleClient ?? const FlutterGoogleSignInClient(),
        _httpClient = httpClient,
        _fcmTokenProvider =
            fcmTokenProvider ?? FCMNotificationService.getFCMToken,
        _baseUrlProvider =
            baseUrlProvider ?? (() => ServerAlertService.effectiveBaseUrl),
        _apiKeyProvider = apiKeyProvider ?? (() => ServerAlertService.apiKey),
        _googleServerClientIdOverride = googleServerClientId;

  /// Attaches a [SettingsService] so display-only `AppSettings.userEmail`
  /// mirrors signed-in account info without affecting session token security.
  void bindSettingsService(SettingsService? settingsService) {
    _settingsService = settingsService;
  }

  /// Whether Google Sign-In has a non-empty OAuth Web Server Client ID.
  /// UI callers should hide the Google button when this returns `false`.
  static bool isGoogleSignInConfigured({String? serverClientId}) {
    return (serverClientId ?? AppConfig.googleServerClientId)
        .trim()
        .isNotEmpty;
  }

  /// Instance convenience check whether Google Sign-In is configured.
  bool get isGoogleSignInEnabled =>
      isGoogleSignInConfigured(serverClientId: _googleServerClientIdOverride);

  /// Masks an email address for UI display (matches server `mask_email`).
  static String? maskEmail(String? email) {
    if (email == null) return null;
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final atIndex = clean.indexOf('@');
    if (atIndex < 0) return '***';
    final local = clean.substring(0, atIndex);
    final domain = clean.substring(atIndex + 1);
    if (local.length <= 1) return '***@$domain';
    return '${local[0]}***@$domain';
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

  /// Signs in (or links Google to the active session) using `google_sign_in`
  /// and `POST /api/auth/google` (AC5c).
  Future<AuthResult> signInWithGoogle() async {
    final serverClientId =
        (_googleServerClientIdOverride ?? AppConfig.googleServerClientId)
            .trim();
    if (serverClientId.isEmpty) {
      return const AuthResult(
        status: AuthResultStatus.notConfigured,
        message: 'ورود با گوگل هنوز فعال نشده است.',
      );
    }

    final GoogleSignInTokenPayload? googlePayload;
    try {
      googlePayload = await _googleClient.signIn(
        serverClientId: serverClientId,
      );
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      if (code.contains('cancel')) {
        return const AuthResult(
          status: AuthResultStatus.cancelled,
          message: 'ورود با گوگل لغو شد.',
        );
      }
      debugPrint('⚠️ [AuthService] Google Sign-In platform error: ${e.code}');
      return AuthResult(
        status: code.contains('network')
            ? AuthResultStatus.networkError
            : AuthResultStatus.serverError,
        message: code.contains('network')
            ? 'خطای اتصال به گوگل؛ اینترنت را بررسی کنید.'
            : 'ورود با گوگل ناموفق بود.',
      );
    } catch (e) {
      debugPrint('⚠️ [AuthService] Google Sign-In error: $e');
      return const AuthResult(
        status: AuthResultStatus.serverError,
        message: 'ورود با گوگل ناموفق بود.',
      );
    }

    if (googlePayload == null) {
      return const AuthResult(
        status: AuthResultStatus.cancelled,
        message: 'ورود با گوگل لغو شد.',
      );
    }

    final idToken = googlePayload.idToken.trim();
    if (idToken.isEmpty) {
      return const AuthResult(
        status: AuthResultStatus.invalidToken,
        message: 'توکن تایید گوگل دریافت نشد.',
      );
    }

    String? fcmToken;
    try {
      final rawFcm = (await _fcmTokenProvider()).trim();
      if (rawFcm.isNotEmpty) {
        fcmToken = rawFcm;
      }
    } catch (_) {}

    final base = _resolveBaseUrl();
    final url = Uri.parse('$base/api/auth/google');
    final apiKey = _apiKeyProvider().trim();
    final existingToken = _sessionToken?.trim();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
      if (existingToken != null && existingToken.isNotEmpty)
        'Authorization': 'Bearer $existingToken',
    };

    try {
      final response = await _postJson(
        url,
        headers: headers,
        body: <String, dynamic>{
          'id_token': idToken,
          'fcm_token': fcmToken,
        },
      );

      final decoded = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200 && decoded != null) {
        final acct = (decoded['acct_id'] as String?)?.trim() ?? '';
        final providers = _decodeDynamicStringList(decoded['providers']);
        final created = decoded['created'] == true;
        final isLinked = decoded['status'] == 'linked';
        final masked = maskEmail(googlePayload.email) ?? state.value.emailMasked;

        if (isLinked &&
            acct.isNotEmpty &&
            existingToken != null &&
            existingToken.isNotEmpty) {
          await setSession(
            existingToken,
            acct,
            providers,
            emailMasked: masked,
            telegramUsername: state.value.telegramUsername,
          );
          return AuthResult(
            status: AuthResultStatus.linked,
            acctId: acct,
            providers: providers,
            created: false,
          );
        }

        final newToken = (decoded['session_token'] as String?)?.trim() ?? '';
        if (newToken.isEmpty || acct.isEmpty) {
          return const AuthResult(
            status: AuthResultStatus.serverError,
            message: 'پاسخ سرور نامعتبر بود.',
          );
        }

        await setSession(
          newToken,
          acct,
          providers,
          emailMasked: masked,
        );
        return AuthResult(
          status: AuthResultStatus.ok,
          acctId: acct,
          providers: providers,
          created: created,
        );
      }

      if (response.statusCode == 409) {
        final statusTag = decoded?['status']?.toString();
        if (statusTag == 'already_linked') {
          return const AuthResult(
            status: AuthResultStatus.alreadyLinked,
            message: 'این حساب گوگل قبلاً به حساب دیگری متصل شده است.',
          );
        }
      }
      if (response.statusCode == 401) {
        return const AuthResult(
          status: AuthResultStatus.invalidToken,
          message: 'تایید حساب گوگل ناموفق بود.',
        );
      }
      if (response.statusCode == 429) {
        return const AuthResult(
          status: AuthResultStatus.rateLimited,
          message: 'تلاش‌های بیش از حد؛ کمی بعد دوباره امتحان کنید.',
        );
      }
      if (response.statusCode == 503) {
        return const AuthResult(
          status: AuthResultStatus.notConfigured,
          message: 'ورود با گوگل روی سرور پیکربندی نشده است.',
        );
      }
      return const AuthResult(
        status: AuthResultStatus.serverError,
        message: 'خطای سرور در ورود با گوگل.',
      );
    } on SocketException {
      return const AuthResult(
        status: AuthResultStatus.networkError,
        message: 'خطای اتصال به سرور.',
      );
    } on TimeoutException {
      return const AuthResult(
        status: AuthResultStatus.networkError,
        message: 'پاسخ سرور دریافت نشد.',
      );
    } on http.ClientException {
      return const AuthResult(
        status: AuthResultStatus.networkError,
        message: 'خطای شبکه در ارتباط با سرور.',
      );
    } catch (e) {
      debugPrint('⚠️ [AuthService] POST /api/auth/google failed: $e');
      return const AuthResult(
        status: AuthResultStatus.serverError,
        message: 'ورود با گوگل ناموفق بود.',
      );
    }
  }

  String _resolveBaseUrl() {
    var base = _baseUrlProvider().trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base.isEmpty ? 'https://aisocialfeed.com' : base;
  }

  Future<http.Response> _postJson(
    Uri url, {
    required Map<String, String> headers,
    required Map<String, dynamic> body,
  }) async {
    final injected = _httpClient ?? httpClientForTesting;
    if (injected != null) {
      return injected
          .post(url, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
    }
    final owned = http.Client();
    try {
      return await owned
          .post(url, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
    } finally {
      owned.close();
    }
  }

  static Map<String, dynamic>? _tryDecodeMap(Uint8List bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static List<String> _decodeDynamicStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    }
    return const <String>[];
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
