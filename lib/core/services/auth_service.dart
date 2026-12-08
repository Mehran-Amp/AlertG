import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../features/settings/services/settings_service.dart';
import '../../features/subscription/models/subscription_tier.dart';
import '../../features/subscription/services/subscription_policy.dart';
import '../config.dart';
import '../utils/app_lifecycle_helper.dart';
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

/// Phases for an active Telegram deep-link login attempt (AC5d).
enum TelegramLoginPhase {
  idle,
  starting,
  waitingForBot,
}

/// Callback used to open external `https://t.me/...` deep links (AC5d).
typedef ExternalUrlLauncher = Future<bool> Function(Uri uri);

Future<bool> _defaultExternalUrlLauncher(Uri uri) =>
    launchTelegramExternalUri(uri);

/// Opens Telegram login links directly via the native Telegram protocol
/// (`tg://resolve?domain=...&start=...`) before falling back to the OS default
/// browser (`ACTION_VIEW` on `https://t.me/...`).
@visibleForTesting
Future<bool> launchTelegramExternalUri(
  Uri uri, {
  Future<bool> Function(Uri uri, {LaunchMode mode})? urlLauncherOverride,
}) async {
  final launcher = urlLauncherOverride ?? launchUrl;
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();

  String? botDomain;
  String? startParam;

  if (scheme == 'tg') {
    botDomain = uri.queryParameters['domain']?.trim().replaceFirst(RegExp(r'^@+'), '');
    startParam = uri.queryParameters['start']?.trim();
  } else if (host == 't.me' || host == 'www.t.me' || host == 'telegram.me') {
    final segments = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (segments.isNotEmpty) {
      botDomain = segments.first.trim().replaceFirst(RegExp(r'^@+'), '');
    }
    startParam = uri.queryParameters['start']?.trim();
  }

  if (botDomain != null && botDomain.isNotEmpty) {
    final nativeOpened = await AppLifecycleHelper.openTelegramBot(
      bot: botDomain,
      startParam: startParam,
    );
    if (nativeOpened) return true;

    final tgUri = Uri(
      scheme: 'tg',
      host: 'resolve',
      queryParameters: <String, String>{
        'domain': botDomain,
        if (startParam != null && startParam.isNotEmpty) 'start': startParam,
      },
    );
    try {
      if (await launcher(tgUri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {}
  }

  if (await AppLifecycleHelper.openExternalUrl(uri.toString())) {
    return true;
  }

  try {
    final launched = await launcher(uri, mode: LaunchMode.externalApplication);
    if (launched) return true;
  } catch (_) {}

  try {
    return await launcher(uri, mode: LaunchMode.platformDefault);
  } catch (_) {
    return false;
  }
}

class _ActiveTelegramAttempt {
  final String nonce;
  final String pollSecret;
  final String deepLink;
  final DateTime deadline;
  final String? linkingSessionToken;
  final Completer<AuthResult> completer;
  int consecutiveNetworkErrors = 0;
  bool pollInFlight = false;
  bool cancelled = false;

  _ActiveTelegramAttempt({
    required this.nonce,
    required this.pollSecret,
    required this.deepLink,
    required this.deadline,
    required this.linkingSessionToken,
    required this.completer,
  });
}

/// Outcome returned by [AuthService.signInWithGoogle] and [AuthService.signInWithTelegram].
class AuthResult {
  final AuthResultStatus status;
  final String? acctId;
  final List<String> providers;
  final bool created;
  final String? message;
  final String? telegramChatId;
  final bool telegramAlertsEnabled;

  const AuthResult({
    required this.status,
    this.acctId,
    this.providers = const <String>[],
    this.created = false,
    this.message,
    this.telegramChatId,
    this.telegramAlertsEnabled = false,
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

  static const Duration defaultTelegramPollInterval = Duration(seconds: 2);
  static const Duration defaultTelegramTimeout = Duration(minutes: 10);

  final AuthSecureStorage _storage;
  final GoogleSignInClient _googleClient;
  final ExternalUrlLauncher _urlLauncher;
  final http.Client? _httpClient;
  final Future<String> Function() _fcmTokenProvider;
  final String Function() _baseUrlProvider;
  final String Function() _apiKeyProvider;
  final String? _googleServerClientIdOverride;
  final DateTime Function() _nowProvider;
  final Duration _telegramPollInterval;
  final Duration? _telegramTimeoutOverride;
  final bool Function()? _telegramAlertsAllowedProvider;
  SettingsService? _settingsService;
  String? _sessionToken;
  _ActiveTelegramAttempt? _activeTelegram;
  Timer? _telegramPollTimer;

  /// Reactive authentication state (`guest` | `signedIn`).
  final ValueNotifier<AuthState> state = ValueNotifier<AuthState>(
    const AuthState.guest(),
  );

  /// Reactive status of an ongoing Telegram deep-link sign-in attempt (AC5d).
  final ValueNotifier<TelegramLoginPhase> telegramLoginPhase =
      ValueNotifier<TelegramLoginPhase>(TelegramLoginPhase.idle);

  AuthService({
    AuthSecureStorage? storage,
    SettingsService? settingsService,
    GoogleSignInClient? googleClient,
    ExternalUrlLauncher? urlLauncher,
    http.Client? httpClient,
    Future<String> Function()? fcmTokenProvider,
    String Function()? baseUrlProvider,
    String Function()? apiKeyProvider,
    String? googleServerClientId,
    DateTime Function()? nowProvider,
    Duration telegramPollInterval = defaultTelegramPollInterval,
    Duration? telegramTimeoutOverride,
    bool Function()? telegramAlertsAllowedProvider,
  })  : _storage = storage ?? const FlutterAuthSecureStorage(),
        _settingsService = settingsService,
        _googleClient = googleClient ?? const FlutterGoogleSignInClient(),
        _urlLauncher = urlLauncher ?? _defaultExternalUrlLauncher,
        _httpClient = httpClient,
        _fcmTokenProvider =
            fcmTokenProvider ?? FCMNotificationService.getFCMToken,
        _baseUrlProvider =
            baseUrlProvider ?? (() => ServerAlertService.effectiveBaseUrl),
        _apiKeyProvider = apiKeyProvider ?? (() => ServerAlertService.apiKey),
        _googleServerClientIdOverride = googleServerClientId,
        _nowProvider = nowProvider ?? DateTime.now,
        _telegramPollInterval = telegramPollInterval,
        _telegramTimeoutOverride = telegramTimeoutOverride,
        _telegramAlertsAllowedProvider = telegramAlertsAllowedProvider;

  /// Deep link of the currently active Telegram login attempt, if any.
  String? get activeTelegramDeepLink => _activeTelegram?.deepLink;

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
        await _runPostLoginClaimAndRestore(
          acctId: acct,
          fcmToken: fcmToken,
          sessionToken: newToken,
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

  /// Starts Telegram deep-link login (or links Telegram to the active session),
  /// launches the bot URL externally, and polls every 2s up to 10 minutes (AC5d).
  ///
  /// `poll_secret` stays strictly in memory (never written to disk or logs).
  Future<AuthResult> signInWithTelegram() async {
    if (_activeTelegram != null) {
      cancelTelegramSignIn();
    }

    telegramLoginPhase.value = TelegramLoginPhase.starting;

    final base = _resolveBaseUrl();
    final startUrl = Uri.parse('$base/api/auth/telegram/start');
    final apiKey = _apiKeyProvider().trim();
    final startHeaders = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
    };

    final http.Response startResponse;
    try {
      startResponse = await _postJson(
        startUrl,
        headers: startHeaders,
        body: const <String, dynamic>{},
      );
    } on SocketException {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.networkError,
        message: 'خطای اتصال به سرور.',
      );
    } on TimeoutException {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.networkError,
        message: 'پاسخ سرور دریافت نشد.',
      );
    } on http.ClientException {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.networkError,
        message: 'خطای شبکه در ارتباط با سرور.',
      );
    } catch (e) {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      debugPrint('⚠️ [AuthService] POST /api/auth/telegram/start failed: $e');
      return const AuthResult(
        status: AuthResultStatus.serverError,
        message: 'شروع ورود با تلگرام ناموفق بود.',
      );
    }

    if (startResponse.statusCode == 503) {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.notConfigured,
        message: 'ورود با تلگرام روی سرور فعال نیست.',
      );
    }
    if (startResponse.statusCode == 429) {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.rateLimited,
        message: 'تلاش‌های بیش از حد؛ کمی بعد دوباره امتحان کنید.',
      );
    }

    final decodedStart = _tryDecodeMap(startResponse.bodyBytes);
    if (startResponse.statusCode != 200 || decodedStart == null) {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.serverError,
        message: 'خطای سرور در شروع ورود تلگرام.',
      );
    }

    final nonce = (decodedStart['nonce'] as String?)?.trim() ?? '';
    final pollSecret = (decodedStart['poll_secret'] as String?)?.trim() ?? '';
    final deepLink = (decodedStart['deep_link'] as String?)?.trim() ?? '';
    final expiresInRaw = (decodedStart['expires_in'] as num?)?.toInt() ?? 600;
    final parsedUri = Uri.tryParse(deepLink);

    if (nonce.isEmpty ||
        pollSecret.isEmpty ||
        deepLink.isEmpty ||
        parsedUri == null ||
        !(parsedUri.scheme == 'https' ||
            parsedUri.scheme == 'http' ||
            parsedUri.scheme == 'tg')) {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return const AuthResult(
        status: AuthResultStatus.serverError,
        message: 'لینک ورود تلگرام نامعتبر بود.',
      );
    }

    final serverWindow = Duration(
      seconds: expiresInRaw > 0 ? expiresInRaw : 600,
    );
    final effectiveTimeout = _telegramTimeoutOverride ??
        (serverWindow < defaultTelegramTimeout
            ? serverWindow
            : defaultTelegramTimeout);
    final deadline = _nowProvider().add(effectiveTimeout);
    final linkingToken = _sessionToken?.trim();

    final attempt = _ActiveTelegramAttempt(
      nonce: nonce,
      pollSecret: pollSecret,
      deepLink: deepLink,
      deadline: deadline,
      linkingSessionToken:
          (linkingToken != null && linkingToken.isNotEmpty) ? linkingToken : null,
      completer: Completer<AuthResult>(),
    );
    _activeTelegram = attempt;
    telegramLoginPhase.value = TelegramLoginPhase.waitingForBot;

    var launched = false;
    try {
      launched = await _urlLauncher(parsedUri);
    } catch (_) {
      launched = false;
    }

    if (attempt.cancelled || !identical(_activeTelegram, attempt)) {
      return attempt.completer.future;
    }

    if (!launched) {
      _finishTelegramAttempt(
        attempt,
        const AuthResult(
          status: AuthResultStatus.serverError,
          message: 'باز کردن تلگرام یا مرورگر ناموفق بود.',
        ),
      );
      return attempt.completer.future;
    }

    _scheduleNextTelegramPoll(attempt);
    return attempt.completer.future;
  }

  /// Triggers an immediate Telegram poll when the user returns to the app and taps
  /// «بررسی دوباره» while still pending (AC5d).
  Future<AuthResult?> checkTelegramSignInNow() async {
    final attempt = _activeTelegram;
    if (attempt == null || attempt.cancelled) return null;
    attempt.consecutiveNetworkErrors = 0;
    return _pollTelegramOnce(attempt);
  }

  /// Cancels an active Telegram login attempt and cleans up its polling timer (AC5d).
  void cancelTelegramSignIn() {
    final attempt = _activeTelegram;
    _telegramPollTimer?.cancel();
    _telegramPollTimer = null;
    if (attempt == null) {
      telegramLoginPhase.value = TelegramLoginPhase.idle;
      return;
    }
    attempt.cancelled = true;
    _finishTelegramAttempt(
      attempt,
      const AuthResult(
        status: AuthResultStatus.cancelled,
        message: 'ورود با تلگرام لغو شد.',
      ),
    );
  }

  void _scheduleNextTelegramPoll(_ActiveTelegramAttempt attempt) {
    _telegramPollTimer?.cancel();
    if (attempt.cancelled ||
        attempt.completer.isCompleted ||
        !identical(_activeTelegram, attempt)) {
      return;
    }
    _telegramPollTimer = Timer(_telegramPollInterval, () async {
      if (attempt.cancelled ||
          attempt.completer.isCompleted ||
          !identical(_activeTelegram, attempt)) {
        return;
      }
      final result = await _pollTelegramOnce(attempt);
      if (result == null &&
          !attempt.cancelled &&
          !attempt.completer.isCompleted &&
          identical(_activeTelegram, attempt)) {
        _scheduleNextTelegramPoll(attempt);
      }
    });
  }

  Future<AuthResult?> _pollTelegramOnce(_ActiveTelegramAttempt attempt) async {
    if (attempt.cancelled ||
        attempt.completer.isCompleted ||
        !identical(_activeTelegram, attempt)) {
      return attempt.completer.isCompleted ? attempt.completer.future : null;
    }

    if (!_nowProvider().isBefore(attempt.deadline)) {
      const expired = AuthResult(
        status: AuthResultStatus.expired,
        message: 'مهلت ورود با تلگرام تمام شد؛ دوباره تلاش کنید.',
      );
      _finishTelegramAttempt(attempt, expired);
      return expired;
    }

    if (attempt.pollInFlight) {
      return null;
    }
    attempt.pollInFlight = true;

    try {
      String? fcmToken;
      try {
        final rawFcm = (await _fcmTokenProvider()).trim();
        if (rawFcm.isNotEmpty) {
          fcmToken = rawFcm;
        }
      } catch (_) {}

      final base = _resolveBaseUrl();
      final pollUrl = Uri.parse('$base/api/auth/telegram/poll');
      final apiKey = _apiKeyProvider().trim();
      final linkToken = attempt.linkingSessionToken;
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
        if (linkToken != null && linkToken.isNotEmpty)
          'Authorization': 'Bearer $linkToken',
      };

      final alertsAllowed = _resolveTelegramAlertsAllowed();

      final response = await _postJson(
        pollUrl,
        headers: headers,
        body: <String, dynamic>{
          'nonce': attempt.nonce,
          'poll_secret': attempt.pollSecret,
          'fcm_token': fcmToken,
          'telegram_alerts_allowed': alertsAllowed,
        },
      );

      if (attempt.cancelled || !identical(_activeTelegram, attempt)) {
        return null;
      }

      attempt.consecutiveNetworkErrors = 0;
      final decoded = _tryDecodeMap(response.bodyBytes);

      if (response.statusCode == 200 && decoded != null) {
        final statusTag = decoded['status']?.toString().trim() ?? '';
        if (statusTag == 'pending') {
          if (!_nowProvider().isBefore(attempt.deadline)) {
            const expired = AuthResult(
              status: AuthResultStatus.expired,
              message: 'مهلت ورود با تلگرام تمام شد؛ دوباره تلاش کنید.',
            );
            _finishTelegramAttempt(attempt, expired);
            return expired;
          }
          return null;
        }

        final acct = (decoded['acct_id'] as String?)?.trim() ?? '';
        final providers = _decodeDynamicStringList(decoded['providers']);
        final created = decoded['created'] == true;
        final isLinked = statusTag == 'linked';
        final tgChatId = (decoded['telegram_chat_id'] as String?)?.trim();
        final tgAlertsEnabled =
            alertsAllowed && decoded['telegram_alerts_enabled'] == true;

        if (isLinked &&
            acct.isNotEmpty &&
            linkToken != null &&
            linkToken.isNotEmpty) {
          await setSession(
            linkToken,
            acct,
            providers,
            emailMasked: state.value.emailMasked,
            telegramUsername: state.value.telegramUsername,
          );
          await _refreshAccountMetadataBestEffort(linkToken);
          await _settingsService?.syncTelegramAlertsFromAuth(
            chatId: tgChatId,
            alertsEnabled: tgAlertsEnabled,
            authState: state.value,
          );
          final linkedResult = AuthResult(
            status: AuthResultStatus.linked,
            acctId: acct,
            providers: providers,
            created: false,
            telegramChatId: tgChatId,
            telegramAlertsEnabled: tgAlertsEnabled,
          );
          _finishTelegramAttempt(attempt, linkedResult);
          return linkedResult;
        }

        final newToken = (decoded['session_token'] as String?)?.trim() ?? '';
        if (newToken.isNotEmpty && acct.isNotEmpty) {
          await setSession(newToken, acct, providers);
          await _refreshAccountMetadataBestEffort(newToken);
          await _settingsService?.syncTelegramAlertsFromAuth(
            chatId: tgChatId,
            alertsEnabled: tgAlertsEnabled,
            authState: state.value,
          );
          await _runPostLoginClaimAndRestore(
            acctId: acct,
            fcmToken: fcmToken,
            sessionToken: newToken,
          );
          final okResult = AuthResult(
            status: AuthResultStatus.ok,
            acctId: acct,
            providers: providers,
            created: created,
            telegramChatId: tgChatId,
            telegramAlertsEnabled: tgAlertsEnabled,
          );
          _finishTelegramAttempt(attempt, okResult);
          return okResult;
        }

        const badResp = AuthResult(
          status: AuthResultStatus.serverError,
          message: 'پاسخ سرور نامعتبر بود.',
        );
        _finishTelegramAttempt(attempt, badResp);
        return badResp;
      }

      if (response.statusCode == 401) {
        const invalidRes = AuthResult(
          status: AuthResultStatus.invalidToken,
          message: 'لینک ورود تلگرام منقضی یا نامعتبر است.',
        );
        _finishTelegramAttempt(attempt, invalidRes);
        return invalidRes;
      }

      if (response.statusCode == 409 &&
          decoded?['status']?.toString() == 'already_linked') {
        const conflictRes = AuthResult(
          status: AuthResultStatus.alreadyLinked,
          message: 'این حساب تلگرام قبلاً به حساب دیگری متصل شده است.',
        );
        _finishTelegramAttempt(attempt, conflictRes);
        return conflictRes;
      }

      if (response.statusCode == 429) {
        const rateRes = AuthResult(
          status: AuthResultStatus.rateLimited,
          message: 'تلاش‌های بیش از حد؛ کمی بعد دوباره امتحان کنید.',
        );
        _finishTelegramAttempt(attempt, rateRes);
        return rateRes;
      }

      const serverErr = AuthResult(
        status: AuthResultStatus.serverError,
        message: 'خطای سرور در ورود با تلگرام.',
      );
      _finishTelegramAttempt(attempt, serverErr);
      return serverErr;
    } on SocketException {
      return _handleTelegramPollNetworkError(attempt);
    } on TimeoutException {
      return _handleTelegramPollNetworkError(attempt);
    } on http.ClientException {
      return _handleTelegramPollNetworkError(attempt);
    } catch (e) {
      debugPrint('⚠️ [AuthService] POST /api/auth/telegram/poll error: $e');
      const errRes = AuthResult(
        status: AuthResultStatus.serverError,
        message: 'ورود با تلگرام ناموفق بود.',
      );
      _finishTelegramAttempt(attempt, errRes);
      return errRes;
    } finally {
      attempt.pollInFlight = false;
    }
  }

  AuthResult? _handleTelegramPollNetworkError(_ActiveTelegramAttempt attempt) {
    attempt.consecutiveNetworkErrors++;
    if (attempt.consecutiveNetworkErrors >= 5 ||
        !_nowProvider().isBefore(attempt.deadline)) {
      const netErr = AuthResult(
        status: AuthResultStatus.networkError,
        message: 'خطای اتصال به سرور.',
      );
      _finishTelegramAttempt(attempt, netErr);
      return netErr;
    }
    return null;
  }

  void _finishTelegramAttempt(
    _ActiveTelegramAttempt attempt,
    AuthResult result,
  ) {
    if (identical(_activeTelegram, attempt)) {
      _telegramPollTimer?.cancel();
      _telegramPollTimer = null;
      _activeTelegram = null;
      telegramLoginPhase.value = TelegramLoginPhase.idle;
    }
    if (!attempt.completer.isCompleted) {
      attempt.completer.complete(result);
    }
  }

  bool _resolveTelegramAlertsAllowed() {
    final provider = _telegramAlertsAllowedProvider;
    if (provider != null) {
      return provider();
    }
    final tier =
        _settingsService?.settings.effectiveSubscriptionTier ??
            SubscriptionTier.free;
    return SubscriptionPolicy.checkTelegram(tier: tier).allowed;
  }

  /// Refreshes connected providers, masked email, and Telegram username via `GET /api/account`.
  Future<AuthResult> refreshAccount() async {
    final token = _sessionToken?.trim();
    if (token == null || token.isEmpty) {
      return const AuthResult(status: AuthResultStatus.invalidToken);
    }

    final base = _resolveBaseUrl();
    final url = Uri.parse('$base/api/account');
    final apiKey = _apiKeyProvider().trim();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
    };

    try {
      final response = await _getWithHeaders(url, headers: headers);
      if (response.statusCode == 401) {
        if (token == _sessionToken) {
          await clear();
        }
        return const AuthResult(status: AuthResultStatus.invalidToken);
      }
      if (response.statusCode != 200) {
        return const AuthResult(status: AuthResultStatus.serverError);
      }

      final decoded = _tryDecodeMap(response.bodyBytes);
      if (decoded == null) {
        return const AuthResult(status: AuthResultStatus.serverError);
      }
      final acct = (decoded['acct_id'] as String?)?.trim() ?? acctId ?? '';
      if (acct.isEmpty) {
        return const AuthResult(status: AuthResultStatus.serverError);
      }

      final providersRaw = decoded['providers'];
      final providerNames = <String>[];
      String? emailMasked;
      String? tgUsername;

      if (providersRaw is List) {
        for (final item in providersRaw) {
          if (item is Map) {
            final name = (item['provider'] as String?)?.trim() ?? '';
            if (name.isNotEmpty && !providerNames.contains(name)) {
              providerNames.add(name);
            }
            final em = (item['email_masked'] as String?)?.trim();
            if (em != null && em.isNotEmpty) emailMasked = em;
            final un = (item['username'] as String?)?.trim();
            if (un != null && un.isNotEmpty) tgUsername = un;
          }
        }
      }

      final effectiveProviders =
          providerNames.isNotEmpty ? providerNames : state.value.providers;
      if (token == _sessionToken) {
        await setSession(
          token,
          acct,
          effectiveProviders,
          emailMasked: emailMasked ?? state.value.emailMasked,
          telegramUsername: tgUsername ?? state.value.telegramUsername,
        );
      }
      return AuthResult(
        status: AuthResultStatus.ok,
        acctId: acct,
        providers: effectiveProviders,
      );
    } on SocketException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } on TimeoutException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } on http.ClientException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } catch (_) {
      return const AuthResult(status: AuthResultStatus.serverError);
    }
  }

  /// Signs out of the active session via `POST /api/auth/logout` and always clears local session.
  ///
  /// Returns `true` if the server acknowledged logout (`200` or `401`), or `false` if offline
  /// (local session is still cleared so the user reliably returns to guest mode).
  Future<bool> logout() async {
    cancelTelegramSignIn();
    final token = _sessionToken?.trim();
    var serverAck = true;

    if (token != null && token.isNotEmpty) {
      final base = _resolveBaseUrl();
      final url = Uri.parse('$base/api/auth/logout');
      final apiKey = _apiKeyProvider().trim();
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
      };
      try {
        final response = await _postJson(
          url,
          headers: headers,
          body: const <String, dynamic>{},
        );
        serverAck = response.statusCode == 200 || response.statusCode == 401;
      } catch (e) {
        debugPrint('⚠️ [AuthService] POST /api/auth/logout failed (clearing locally): $e');
        serverAck = false;
      }
    }

    await clear();
    return serverAck;
  }

  /// Permanently deletes the signed-in account on the server (`DELETE /api/account`).
  ///
  /// Clears the local session ONLY after the server confirms deletion (`200`).
  /// If offline or on server error, local state is preserved so the caller can retry safely.
  Future<AuthResult> deleteAccount() async {
    cancelTelegramSignIn();
    final token = _sessionToken?.trim();
    if (token == null || token.isEmpty) {
      return const AuthResult(status: AuthResultStatus.invalidToken);
    }

    final base = _resolveBaseUrl();
    final url = Uri.parse('$base/api/account');
    final apiKey = _apiKeyProvider().trim();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
    };

    try {
      final response = await _deleteWithHeaders(url, headers: headers);
      if (response.statusCode == 200) {
        await clear();
        return const AuthResult(status: AuthResultStatus.ok);
      }
      if (response.statusCode == 401) {
        if (_isSessionInvalidResponse(response.bodyBytes)) {
          await clear();
        }
        return const AuthResult(status: AuthResultStatus.invalidToken);
      }
      if (response.statusCode == 429) {
        return const AuthResult(status: AuthResultStatus.rateLimited);
      }
      return const AuthResult(status: AuthResultStatus.serverError);
    } on SocketException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } on TimeoutException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } on http.ClientException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } catch (e) {
      debugPrint('⚠️ [AuthService] DELETE /api/account failed: $e');
      return const AuthResult(status: AuthResultStatus.serverError);
    }
  }

  static bool _isSessionInvalidResponse(Uint8List bytes) {
    final decoded = _tryDecodeMap(bytes);
    if (decoded == null) return false;
    final topStatus = decoded['status']?.toString().trim();
    if (topStatus == 'session_invalid') return true;
    final detail = decoded['detail'];
    if (detail is Map) {
      final detailStatus = detail['status']?.toString().trim();
      if (detailStatus == 'session_invalid') return true;
    } else if (detail is String && detail.trim() == 'session_invalid') {
      return true;
    }
    return false;
  }

  /// Attempts to unlink a secondary login provider.
  ///
  /// Always refuses locally when only one provider remains (last login method cannot be removed).
  Future<AuthResult> unlinkProvider(String provider) async {
    final cleanProvider = provider.trim().toLowerCase();
    final token = _sessionToken?.trim();
    if (token == null || token.isEmpty) {
      return const AuthResult(status: AuthResultStatus.invalidToken);
    }
    if (state.value.providers.length <= 1) {
      return const AuthResult(status: AuthResultStatus.serverError);
    }

    final base = _resolveBaseUrl();
    final url = Uri.parse('$base/api/account/providers/$cleanProvider');
    final apiKey = _apiKeyProvider().trim();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
    };

    try {
      final response = await _deleteWithHeaders(url, headers: headers);
      if (response.statusCode == 200) {
        final decoded = _tryDecodeMap(response.bodyBytes);
        final updatedProviders = _decodeDynamicStringList(decoded?['providers']);
        final nextProviders = updatedProviders.isNotEmpty
            ? updatedProviders
            : state.value.providers
                .where((p) => p.toLowerCase() != cleanProvider)
                .toList(growable: false);
        final acct = acctId ?? '';
        if (acct.isNotEmpty && token == _sessionToken) {
          await setSession(
            token,
            acct,
            nextProviders,
            emailMasked:
                cleanProvider == 'google' ? null : state.value.emailMasked,
            telegramUsername:
                cleanProvider == 'telegram' ? null : state.value.telegramUsername,
          );
        }
        return AuthResult(
          status: AuthResultStatus.ok,
          acctId: acct,
          providers: nextProviders,
        );
      }
      if (response.statusCode == 401) {
        return const AuthResult(status: AuthResultStatus.invalidToken);
      }
      if (response.statusCode == 404 ||
          response.statusCode == 405 ||
          response.statusCode == 501) {
        return const AuthResult(status: AuthResultStatus.notConfigured);
      }
      return const AuthResult(status: AuthResultStatus.serverError);
    } on SocketException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } on TimeoutException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } on http.ClientException {
      return const AuthResult(status: AuthResultStatus.networkError);
    } catch (e) {
      debugPrint('⚠️ [AuthService] DELETE /api/account/providers/$cleanProvider failed: $e');
      return const AuthResult(status: AuthResultStatus.serverError);
    }
  }

  Future<void> _refreshAccountMetadataBestEffort(String token) async {
    try {
      final base = _resolveBaseUrl();
      final url = Uri.parse('$base/api/account');
      final apiKey = _apiKeyProvider().trim();
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
      };
      final response = await _getWithHeaders(url, headers: headers);
      if (response.statusCode != 200) return;
      final decoded = _tryDecodeMap(response.bodyBytes);
      if (decoded == null) return;
      final acct = (decoded['acct_id'] as String?)?.trim() ?? acctId ?? '';
      if (acct.isEmpty) return;

      final providersRaw = decoded['providers'];
      if (providersRaw is! List) return;
      final providerNames = <String>[];
      String? emailMasked = state.value.emailMasked;
      String? tgUsername = state.value.telegramUsername;

      for (final item in providersRaw) {
        if (item is Map) {
          final name = (item['provider'] as String?)?.trim() ?? '';
          if (name.isNotEmpty && !providerNames.contains(name)) {
            providerNames.add(name);
          }
          final em = (item['email_masked'] as String?)?.trim();
          if (em != null && em.isNotEmpty) emailMasked = em;
          final un = (item['username'] as String?)?.trim();
          if (un != null && un.isNotEmpty) tgUsername = un;
        }
      }

      if (token == _sessionToken) {
        await setSession(
          token,
          acct,
          providerNames.isNotEmpty ? providerNames : state.value.providers,
          emailMasked: emailMasked,
          telegramUsername: tgUsername,
        );
      }
    } catch (_) {}
  }

  /// Phase AC6d: Runs post-login guest alert claim (`POST /api/alerts/claim`)
  /// followed by cloud restore (`GET /api/alerts/<acct_id>`) and sets
  /// [ServerAlertService.claimedAlertsNoticeCount] when `N > 0` alerts are claimed.
  ///
  /// When [AuthService] has an injected [_httpClient] in isolated auth-only unit
  /// tests and [ServerAlertService.httpClientForTesting] is `null`, skips live
  /// network calls to `ServerAlertService`.
  Future<void> _runPostLoginClaimAndRestore({
    required String acctId,
    required String? fcmToken,
    required String sessionToken,
  }) async {
    try {
      await ServerAlertService.claimAndRestoreOnLogin(
        acctId: acctId,
        fcmToken: fcmToken,
        sessionToken: sessionToken,
        baseUrl: _resolveBaseUrl(),
        apiKey: _apiKeyProvider().trim(),
        skipIfNoTestClient: _httpClient != null,
      );
    } catch (e) {
      debugPrint('⚠️ [AuthService] Post-login claim/restore error: $e');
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

  Future<http.Response> _getWithHeaders(
    Uri url, {
    required Map<String, String> headers,
  }) async {
    final injected = _httpClient ?? httpClientForTesting;
    if (injected != null) {
      return injected.get(url, headers: headers).timeout(const Duration(seconds: 10));
    }
    final owned = http.Client();
    try {
      return await owned.get(url, headers: headers).timeout(const Duration(seconds: 10));
    } finally {
      owned.close();
    }
  }

  Future<http.Response> _deleteWithHeaders(
    Uri url, {
    required Map<String, String> headers,
  }) async {
    final injected = _httpClient ?? httpClientForTesting;
    if (injected != null) {
      return injected.delete(url, headers: headers).timeout(const Duration(seconds: 15));
    }
    final owned = http.Client();
    try {
      return await owned.delete(url, headers: headers).timeout(const Duration(seconds: 15));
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
