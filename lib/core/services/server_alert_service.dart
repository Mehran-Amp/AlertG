import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../features/alert_engine/models/alert_rule.dart';
import '../../features/alert_engine/repositories/json_alert_rule_repository.dart';
import '../../features/settings/models/app_settings.dart';
import '../../features/subscription/services/subscription_policy.dart';
import '../../features/watchlist/pages/create_alert_flow.dart' show CheckUnit;
import 'auth_service.dart';
import 'fcm_notification_service.dart';
import 'service_logger.dart';

/// Error categories for device-to-device alert transfer requests (Phase C3).
enum TransferErrorCode {
  none,
  invalidOrExpired,
  nothingToTransfer,
  rateLimited,
  offline,
  serverError,
}

/// Result of `POST /api/transfer/create`.
class TransferCreateResult {
  final bool ok;
  final String? code;
  final int expiresInSeconds;
  final TransferErrorCode errorCode;

  const TransferCreateResult({
    required this.ok,
    this.code,
    this.expiresInSeconds = 0,
    this.errorCode = TransferErrorCode.none,
  });
}

/// Result of `POST /api/transfer/redeem`.
class TransferRedeemResult {
  final bool ok;
  final int movedCount;
  final TransferErrorCode errorCode;

  const TransferRedeemResult({
    required this.ok,
    this.movedCount = 0,
    this.errorCode = TransferErrorCode.none,
  });
}

/// Result of `POST /api/device/erase` (Phase D2).
class DeviceEraseResult {
  final bool ok;
  final int alertsRemoved;
  final int outboxRemoved;
  final int journalRemoved;
  final int transferRecordsRemoved;
  final bool isNetworkError;
  final int? statusCode;

  const DeviceEraseResult({
    required this.ok,
    this.alertsRemoved = 0,
    this.outboxRemoved = 0,
    this.journalRemoved = 0,
    this.transferRecordsRemoved = 0,
    this.isNetworkError = false,
    this.statusCode,
  });
}

/// ServerAlertService handles communication with the Python Alert Engine backend
class ServerAlertService {
  // Configurable base URL for the Python server
  static String _baseUrl = const String.fromEnvironment('SERVER_URL', defaultValue: 'https://aisocialfeed.com');
  static String _apiKey = const String.fromEnvironment('API_KEY');
  static bool _initialized = false;
  static DateTime? _circuitBreakerUntil;
  
  /// Set to the last successful sync time (null if never).
  static DateTime? lastSyncOk;

  /// True when a sync is pending (either in flight or a flag file exists).
  static bool get syncPending => _syncPending;
  
  static bool _syncPending = false;
  static bool _syncInFlight = false;
  static bool _syncDirty = false;

  
  /// Last rules/userId passed to a call that arrived while a sync was in
  /// flight. Used to run the "dirty" sync once after the current one finishes.
  static List<AlertRule>? _pendingRules;
  static String? _pendingUserId;

  /// Injected HTTP client for tests. When null, `http.post` / `http.get` is used.
  @visibleForTesting
  static http.Client? httpClientForTesting;

  /// Injectable clock for tests (used by 60s server status refresh throttle).
  @visibleForTesting
  static DateTime Function()? clockForTesting;

  /// Minimum interval between two GET /api/alerts/{user_id} status refreshes (Phase 29c).
  static const Duration serverStatusRefreshMinInterval = Duration(seconds: 60);
  static DateTime? _lastServerStatusRefreshAt;
  static bool _serverStatusRefreshInFlight = false;

  /// Phase 39 / E2: in-memory clock offset in seconds (`serverNowUtc - deviceNowUtcSeconds`).
  static int _serverClockOffsetSeconds = 0;
  static bool _clockOffsetInitialized = false;

  /// Current in-memory clock offset in seconds (`serverNow - deviceNow`).
  static int get serverClockOffsetSeconds => _serverClockOffsetSeconds;

  /// Whether [updateServerClockOffset] has been called since app start / test reset.
  static bool get isClockOffsetInitialized => _clockOffsetInitialized;

  /// Updates the in-memory clock offset (`serverNow - deviceNow`) from a server UTC epoch timestamp.
  static void updateServerClockOffset(
    int? serverNowUtcSeconds, {
    DateTime? deviceNow,
  }) {
    if (serverNowUtcSeconds == null || serverNowUtcSeconds <= 0) return;
    final refNow = (deviceNow ?? (clockForTesting ?? DateTime.now)()).toUtc();
    final deviceNowSec = refNow.millisecondsSinceEpoch ~/ 1000;
    _serverClockOffsetSeconds = serverNowUtcSeconds - deviceNowSec;
    _clockOffsetInitialized = true;
  }

  /// Returns `deviceNow + clockOffset` in UTC.
  static DateTime adjustedNowUtc([DateTime? deviceNow, int? fallbackServerNowUtc]) {
    if (!_clockOffsetInitialized &&
        fallbackServerNowUtc != null &&
        fallbackServerNowUtc > 0) {
      updateServerClockOffset(fallbackServerNowUtc, deviceNow: deviceNow);
    }
    final refNow = (deviceNow ?? (clockForTesting ?? DateTime.now)()).toUtc();
    return refNow.add(Duration(seconds: _serverClockOffsetSeconds));
  }

  /// Read-only view of the retry backoff index (for tests).
  @visibleForTesting
  static int get retryIndexForTesting => _retryIndex;


  // Retry state (backoff 5s, 15s, 60s, 5m; cap 5m).
  static int _retryIndex = 0;
  static Timer? _retryTimer;
  static final List<Duration> _retryDelays = const [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 60),
    Duration(minutes: 5),
  ];

  /// The repository registers itself here so retries can send the latest rules.
  static List<AlertRule> Function()? _rulesProvider;
  static void registerRulesProvider(List<AlertRule> Function() provider) {
    _rulesProvider = provider;
  }

  
  /// Optional provider that tells us whether the local repository failed to
  /// load. When it returns true, sync is refused: pushing an empty/incomplete
  /// list to the server would make sync_user_alerts delete the user's alerts.
  static bool Function()? _loadFailedProvider;
  static void registerLoadFailedProvider(bool Function() provider) {
    _loadFailedProvider = provider;
  }

  /// Phase C3: handler invoked when the server confirms (`409 {"status":"transferred"}`)
  /// that this device's alerts were transferred to a new phone.
  static Future<void> Function()? _clearLocalRulesHandler;
  static void registerClearLocalRulesHandler(Future<void> Function() handler) {
    _clearLocalRulesHandler = handler;
  }

  static bool _deviceTransferred = false;
  static bool _transferredNoticeShown = false;
  static int _transferTokenRefreshAttempts = 0;
  static bool _handlingTransfer409 = false;
  static Future<void>? _transferHandlingInFlight;
  static String? _lastRotatedFromToken;
  static int _resetEpoch = 0;

  /// Phase X1: Maximum number of FCM token rotation attempts when the server
  /// returns `409 {"status":"transferred"}`:
  /// - Attempt 1: rotate away from the original transferred token.
  /// - Attempt 2: if the new token also receives 409, try only one more time.
  /// - On a 3rd 409: stop rotating, keep [isDeviceTransferred] = true, and log.
  static const int maxTransferTokenRefreshAttempts = 2;

  @visibleForTesting
  static int get transferTokenRefreshAttempts => _transferTokenRefreshAttempts;

  /// True when the server returned `409 {"status":"transferred"}` and either
  /// token rotation is currently in flight or the retry ceiling was reached.
  static bool get isDeviceTransferred => _deviceTransferred;

  /// Fires once (value becomes `true`) so the UI can display a one-time notice
  /// dialog explaining that alerts moved to the new phone.
  static final ValueNotifier<bool> transferredNoticePending = ValueNotifier<bool>(false);

  /// Marks the one-time transferred dialog notice as consumed so it never repeats.
  static void markTransferredNoticeConsumed() {
    _transferredNoticeShown = true;
    transferredNoticePending.value = false;
  }

  /// Phase AC5b: fires (`true`) when the server returns `401 session_invalid`
  /// and the device reverts from signed-in to guest without deleting local alerts.
  static final ValueNotifier<bool> sessionExpiredNoticePending = ValueNotifier<bool>(false);

  /// Marks the session-expired notice as consumed.
  static void markSessionExpiredNoticeConsumed() {
    sessionExpiredNoticePending.value = false;
  }

  /// Phase AC6d: fires with `N > 0` when guest alerts on this device are claimed
  /// into the newly signed-in account so [AppShell] can display the one-time
  /// localized SnackBar («N آلارم به حساب شما اضافه شد»).
  static final ValueNotifier<int?> claimedAlertsNoticeCount =
      ValueNotifier<int?>(null);

  /// Marks the claimed-alerts SnackBar notice as consumed.
  static void markClaimedAlertsNoticeConsumed() {
    claimedAlertsNoticeCount.value = null;
  }

  /// Phase AC6d: optional active [JsonAlertRuleRepository] reference so
  /// post-login cloud restore updates the live in-memory repository directly.
  static JsonAlertRuleRepository? repositoryForSync;

  /// Test-only hook: inject an [AuthService] instance (e.g. with fake storage).
  @visibleForTesting
  static AuthService? authServiceForTesting;

  static AuthService get _activeAuthService =>
      authServiceForTesting ?? AuthService.instance;

  /// Phase D2 fix: cancels any armed sync retry timer, invalidates in-flight syncs,
  /// and deletes pending-sync / baseline markers when the user erases all device data.
  static Future<void> clearPendingSyncStateForReset() async {
    _resetEpoch++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryIndex = 0;
    _syncDirty = false;
    _pendingRules = null;
    _pendingUserId = null;
    _syncPending = false;
    _deviceTransferred = false;
    _transferredNoticeShown = false;
    _transferTokenRefreshAttempts = 0;
    _handlingTransfer409 = false;
    _transferHandlingInFlight = null;
    _lastRotatedFromToken = null;
    transferredNoticePending.value = false;
    sessionExpiredNoticePending.value = false;
    claimedAlertsNoticeCount.value = null;
    await _clearSyncFlag();
    await deleteBaseline();
  }

  /// Public getter for the registered rules provider (used by the service
  /// isolate's 60s periodic sync and by the UI-resume sync).
  static List<AlertRule> Function()? get rulesProvider => _rulesProvider;


  static Future<File> _syncFlagFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/sync_pending.flag');
  }

    static Future<void> _writeSyncFlag() async {
    // Mark pending first so a path_provider failure (e.g. in tests) does not
    // leave _syncPending=false while a sync is actually in progress.
    _syncPending = true;
    try {
      final f = await _syncFlagFile();
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      f.writeAsStringSync(DateTime.now().toIso8601String(), flush: true);
    } catch (e) {
      debugPrint('⚠️ [Sync] write flag failed: $e');
    }
  }

  static Future<void> _clearSyncFlag() async {
    try {
      final f = await _syncFlagFile();
      if (f.existsSync()) f.deleteSync();
      _syncPending = false;
    } catch (e) {
      debugPrint('⚠️ [Sync] clear flag failed: $e');
    }
  }

  /// Centralized headers builder for internal Python server endpoints.
  /// AC5b: attaches `Authorization: Bearer <sessionToken>` when signed in;
  /// leaves guest requests without any `Authorization` header.
  static Map<String, String> _buildHeaders({Map<String, String>? extra}) {
    final map = <String, String>{
      'Content-Type': 'application/json',
    };
    if (_apiKey.isNotEmpty) {
      map['X-API-Key'] = _apiKey;
    }
    final sessionToken = _activeAuthService.sessionToken?.trim();
    if (sessionToken != null && sessionToken.isNotEmpty) {
      map['Authorization'] = 'Bearer $sessionToken';
    }
    if (extra != null) {
      map.addAll(extra);
    }
    return map;
  }

  static String? _extractResponseStatus(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) {
        final topStatus = decoded['status'];
        if (topStatus is String && topStatus.trim().isNotEmpty) {
          return topStatus.trim();
        }
        final detail = decoded['detail'];
        if (detail is Map) {
          final detailStatus = detail['status'];
          if (detailStatus is String && detailStatus.trim().isNotEmpty) {
            return detailStatus.trim();
          }
        } else if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
      }
    } catch (_) {}
    return null;
  }

  /// AC5b: handles `401 session_invalid` (reverts to guest without deleting
  /// local alerts and triggers [sessionExpiredNoticePending]) and logs unexpected
  /// `403 auth_required` without disrupting guest mode or 409/X1 handling.
  static Future<void> _handleAuthResponse(http.Response response) async {
    if (response.statusCode == 401) {
      final status = _extractResponseStatus(response);
      if (status == 'session_invalid') {
        final hadSession = _activeAuthService.isSignedIn ||
            (_activeAuthService.sessionToken?.isNotEmpty ?? false);
        await _activeAuthService.clear();
        sessionExpiredNoticePending.value = true;
        debugPrint(
          '⚠️ [Auth] Session expired/invalid (401 session_invalid); reverted to guest.',
        );
        ServiceLogger.log(
          'auth.session',
          '401 session_invalid (hadSession=$hadSession) -> cleared to guest',
        ).ignore();
      }
    } else if (response.statusCode == 403) {
      final status = _extractResponseStatus(response);
      if (status == 'auth_required') {
        final isGuest = !_activeAuthService.isSignedIn;
        debugPrint(
          '⚠️ [Auth] Unexpected 403 auth_required (isGuest=$isGuest); keeping guest behavior.',
        );
        ServiceLogger.log(
          'auth.guard',
          'unexpected 403 auth_required (isGuest=$isGuest)',
        ).ignore();
      }
    }
  }

  /// Resolves the actual effective base URL (supports web origin, local server, or configured URL)
  static String get effectiveBaseUrl {
    if (_baseUrl.trim().isNotEmpty) return _baseUrl.trim();
    if (kIsWeb) {
      try {
        final origin = Uri.base.origin;
        if (origin.isNotEmpty && origin != 'null') return origin;
      } catch (_) {}
    }
    return 'https://aisocialfeed.com';
  }

  /// Whether server calls should be attempted
    /// Test-only hook: force the circuit breaker open for ~2 minutes so tests
  /// can exercise the breaker path without a real network failure.
  @visibleForTesting
  static void tripCircuitBreakerForTesting() {
    _circuitBreakerUntil = DateTime.now().add(const Duration(minutes: 2));
  }

  /// Test-only hook: clear the circuit breaker.
  @visibleForTesting
  static void resetCircuitBreakerForTesting() {
    _circuitBreakerUntil = null;
  }

  /// Test-only hook: cancel pending retry timers and reset single-flight flags.
  @visibleForTesting
  static void resetSyncStateForTesting() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryIndex = 0;
    _syncInFlight = false;
    _syncDirty = false;
    _pendingRules = null;
    _pendingUserId = null;
    _syncPending = false;
    _circuitBreakerUntil = null;
    _rulesProvider = null;
    _loadFailedProvider = null;
    _clearLocalRulesHandler = null;
    _deviceTransferred = false;
    _transferredNoticeShown = false;
    _transferTokenRefreshAttempts = 0;
    _handlingTransfer409 = false;
    _transferHandlingInFlight = null;
    _lastRotatedFromToken = null;
    transferredNoticePending.value = false;
    sessionExpiredNoticePending.value = false;
    claimedAlertsNoticeCount.value = null;
    repositoryForSync = null;
    authServiceForTesting = null;
    httpClientForTesting = null;
    clockForTesting = null;
    _lastServerStatusRefreshAt = null;
    _serverStatusRefreshInFlight = false;
    _serverClockOffsetSeconds = 0;
    _clockOffsetInitialized = false;
  }

  /// Strips spaces and dashes and uppercases a transfer code.
  static String normalizeTransferCode(String raw) {
    return raw.replaceAll(RegExp(r'[\s\-]+'), '').toUpperCase();
  }

  /// Formats an 8-character transfer code as `XXXX-XXXX` for display.
  static String formatTransferCode(String raw) {
    final norm = normalizeTransferCode(raw);
    if (norm.length == 8) {
      return '${norm.substring(0, 4)}-${norm.substring(4)}';
    }
    return norm;
  }

  /// Returns true ONLY when the server explicitly answered HTTP 409 with
  /// JSON `{"status": "transferred"}`. Never matches network errors or other codes.
  static bool _isTransferredResponse(http.Response response) {
    if (response.statusCode != 409) return false;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map && decoded['status'] == 'transferred';
    } catch (_) {
      return false;
    }
  }

  /// Handles confirmed device transfer on the source phone (Phase C3 + Phase X1):
  /// 1. Clears local rules (never touching transferred alerts on the server),
  ///    deletes sync baseline, and triggers the one-time transferred notice.
  /// 2. Phase X1: Invalidates the old FCM token (`deleteToken` + `getToken`)
  ///    and registers the new token through the same `onTokenRefresh` path,
  ///    then resets in-memory skip flags so `sync` and `createAlert` work again.
  /// 3. Loop guard: if the new token also gets 409, tries only one more time
  ///    ([maxTransferTokenRefreshAttempts] = 2); after that, stops, logs, and
  ///    leaves [_deviceTransferred] = true.
  static Future<void> _handleDeviceTransferred({String? failedToken}) async {
    if (_transferHandlingInFlight != null) {
      await _transferHandlingInFlight;
      return;
    }
    if (failedToken != null &&
        failedToken.isNotEmpty &&
        failedToken == _lastRotatedFromToken &&
        FCMNotificationService.currentToken != failedToken) {
      // A concurrent in-flight request that was sent with the already-rotated
      // token arrived late; ignore so it does not consume a retry attempt.
      return;
    }

    final future = _doHandleDeviceTransferred(failedToken: failedToken);
    _transferHandlingInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_transferHandlingInFlight, future)) {
        _transferHandlingInFlight = null;
      }
    }
  }

  static Future<void> _doHandleDeviceTransferred({String? failedToken}) async {
    _deviceTransferred = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryIndex = 0;
    _syncDirty = false;
    _pendingRules = null;
    _pendingUserId = null;
    await _clearSyncFlag();

    final clearHandler = _clearLocalRulesHandler;
    if (clearHandler != null) {
      try {
        await clearHandler();
      } catch (e) {
        debugPrint('⚠️ [Transfer] Failed to clear local rules: $e');
      }
    }

    await deleteBaseline();

    // Phase AC6d + X1: When this phone's alerts were transferred to a new device
    // (including via account login on Phone B), revert any local signed-in session
    // to guest so this phone cleanly operates as a fresh guest device.
    if (repositoryForSync != null) {
      try {
        await _activeAuthService.clear();
      } catch (_) {}
    }

    if (!_transferredNoticeShown) {
      transferredNoticePending.value = true;
    }

    if (_transferTokenRefreshAttempts >= maxTransferTokenRefreshAttempts) {
      debugPrint(
        '🛑 [Transfer] Repeated 409 transferred after $_transferTokenRefreshAttempts token rotation attempt(s). Stopping further sync/createAlert.',
      );
      await ServiceLogger.log(
        'transfer.recovery',
        'stopped after repeated 409 transferred (attempts=$_transferTokenRefreshAttempts)',
      );
      return;
    }

    _transferTokenRefreshAttempts++;
    final attemptNum = _transferTokenRefreshAttempts;
    final tokenBeforeRotation = failedToken ?? FCMNotificationService.currentToken;
    _handlingTransfer409 = true;
    try {
      final newToken = await FCMNotificationService.rotateTokenAfterTransfer();
      if (newToken.trim().isNotEmpty) {
        _lastRotatedFromToken = tokenBeforeRotation;
        // Phase X1 Step 2: Reset in-memory skip flags after obtaining the new token
        // so subsequent syncAllRulesToServer and createAlertOnServer calls work.
        _deviceTransferred = false;
        _syncDirty = false;
        _pendingRules = null;
        _pendingUserId = null;
        _syncPending = false;
        _retryIndex = 0;
        final suffix = newToken.length > 6
            ? newToken.substring(newToken.length - 6)
            : newToken;
        debugPrint(
          '🔄 [Transfer] Rotated FCM token after 409 transferred (attempt $attemptNum/$maxTransferTokenRefreshAttempts -> ...$suffix); reset skip flags for fresh start.',
        );
        await ServiceLogger.log(
          'transfer.recovery',
          'rotated FCM token after 409 (attempt=$attemptNum/$maxTransferTokenRefreshAttempts tokenSuffix=$suffix)',
        );
      } else {
        debugPrint(
          '🛑 [Transfer] Failed to obtain new FCM token on attempt $attemptNum/$maxTransferTokenRefreshAttempts; keeping skip active.',
        );
        await ServiceLogger.log(
          'transfer.recovery',
          'empty token on attempt=$attemptNum; keeping skip active',
        );
      }
    } catch (e, st) {
      debugPrint('⚠️ [Transfer] Token rotation after 409 failed: $e');
      await ServiceLogger.logError('transfer.recovery', e, st);
    } finally {
      _handlingTransfer409 = false;
    }
  }

  /// Phase C3: Creates a single-use 8-char transfer code (10 min TTL) for this device's alerts.
  static Future<TransferCreateResult> createTransferCode({
    String? fcmTokenOverride,
  }) async {
    try {
      final token = (fcmTokenOverride ?? await FCMNotificationService.getFCMToken()).trim();
      if (token.isEmpty) {
        return const TransferCreateResult(
          ok: false,
          errorCode: TransferErrorCode.nothingToTransfer,
        );
      }

      final url = Uri.parse('$effectiveBaseUrl/api/transfer/create');
      final client = httpClientForTesting;
      final response = client != null
          ? await client
              .post(
                url,
                headers: _buildHeaders(),
                body: jsonEncode({'fcm_token': token}),
              )
              .timeout(const Duration(seconds: 15))
          : await http
              .post(
                url,
                headers: _buildHeaders(),
                body: jsonEncode({'fcm_token': token}),
              )
              .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map) {
          final code = (decoded['code'] as String?)?.trim() ?? '';
          final expiresIn = (decoded['expires_in'] as num?)?.toInt() ?? 600;
          if (code.isNotEmpty) {
            return TransferCreateResult(
              ok: true,
              code: code,
              expiresInSeconds: expiresIn > 0 ? expiresIn : 600,
            );
          }
        }
        return const TransferCreateResult(
          ok: false,
          errorCode: TransferErrorCode.serverError,
        );
      }
      if (response.statusCode == 404) {
        return const TransferCreateResult(
          ok: false,
          errorCode: TransferErrorCode.nothingToTransfer,
        );
      }
      if (response.statusCode == 429) {
        return const TransferCreateResult(
          ok: false,
          errorCode: TransferErrorCode.rateLimited,
        );
      }
      await _handleAuthResponse(response);
      return const TransferCreateResult(
        ok: false,
        errorCode: TransferErrorCode.serverError,
      );
    } on SocketException {
      return const TransferCreateResult(
        ok: false,
        errorCode: TransferErrorCode.offline,
      );
    } on TimeoutException {
      return const TransferCreateResult(
        ok: false,
        errorCode: TransferErrorCode.offline,
      );
    } on http.ClientException {
      return const TransferCreateResult(
        ok: false,
        errorCode: TransferErrorCode.offline,
      );
    } catch (e) {
      debugPrint('⚠️ [Transfer] createTransferCode error: $e');
      return const TransferCreateResult(
        ok: false,
        errorCode: TransferErrorCode.serverError,
      );
    }
  }

  /// Phase C3: Redeems an 8-char transfer code to move the old device's alerts to this device.
  static Future<TransferRedeemResult> redeemTransferCode(
    String rawCode, {
    String? fcmTokenOverride,
  }) async {
    final normalized = normalizeTransferCode(rawCode);
    if (normalized.isEmpty) {
      return const TransferRedeemResult(
        ok: false,
        errorCode: TransferErrorCode.invalidOrExpired,
      );
    }

    try {
      final token = (fcmTokenOverride ?? await FCMNotificationService.getFCMToken()).trim();
      if (token.isEmpty) {
        return const TransferRedeemResult(
          ok: false,
          errorCode: TransferErrorCode.serverError,
        );
      }

      final url = Uri.parse('$effectiveBaseUrl/api/transfer/redeem');
      final client = httpClientForTesting;
      final response = client != null
          ? await client
              .post(
                url,
                headers: _buildHeaders(),
                body: jsonEncode({
                  'code': normalized,
                  'new_fcm_token': token,
                }),
              )
              .timeout(const Duration(seconds: 15))
          : await http
              .post(
                url,
                headers: _buildHeaders(),
                body: jsonEncode({
                  'code': normalized,
                  'new_fcm_token': token,
                }),
              )
              .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        final movedCount = decoded is Map
            ? ((decoded['moved_count'] as num?)?.toInt() ?? 0)
            : 0;
        // This device is now an active recipient.
        _deviceTransferred = false;
        _transferTokenRefreshAttempts = 0;
        _lastRotatedFromToken = null;
        return TransferRedeemResult(
          ok: true,
          movedCount: movedCount,
        );
      }
      if (response.statusCode == 400 || response.statusCode == 404) {
        return const TransferRedeemResult(
          ok: false,
          errorCode: TransferErrorCode.invalidOrExpired,
        );
      }
      if (response.statusCode == 429) {
        return const TransferRedeemResult(
          ok: false,
          errorCode: TransferErrorCode.rateLimited,
        );
      }
      await _handleAuthResponse(response);
      return const TransferRedeemResult(
        ok: false,
        errorCode: TransferErrorCode.serverError,
      );
    } on SocketException {
      return const TransferRedeemResult(
        ok: false,
        errorCode: TransferErrorCode.offline,
      );
    } on TimeoutException {
      return const TransferRedeemResult(
        ok: false,
        errorCode: TransferErrorCode.offline,
      );
    } on http.ClientException {
      return const TransferRedeemResult(
        ok: false,
        errorCode: TransferErrorCode.offline,
      );
    } catch (e) {
      debugPrint('⚠️ [Transfer] redeemTransferCode error: $e');
      return const TransferRedeemResult(
        ok: false,
        errorCode: TransferErrorCode.serverError,
      );
    }
  }

  /// Phase D2: Calls token-scoped `POST /api/device/erase` `{fcm_token}` to remove all
  /// alerts, outbox/journal entries, and transfer records bound to this device's FCM token.
  /// Returns `ok: false` if the server is unreachable or returns a non-200 status.
  static Future<DeviceEraseResult> eraseDeviceDataOnServer({
    String? fcmTokenOverride,
  }) async {
    try {
      final token = (fcmTokenOverride ?? await FCMNotificationService.getFCMToken()).trim();
      if (token.isEmpty) {
        return const DeviceEraseResult(ok: false);
      }

      final url = Uri.parse('$effectiveBaseUrl/api/device/erase');
      final client = httpClientForTesting;
      final response = client != null
          ? await client
              .post(
                url,
                headers: _buildHeaders(),
                body: jsonEncode({'fcm_token': token}),
              )
              .timeout(const Duration(seconds: 15))
          : await http
              .post(
                url,
                headers: _buildHeaders(),
                body: jsonEncode({'fcm_token': token}),
              )
              .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        int alertsRemoved = 0;
        int outboxRemoved = 0;
        int journalRemoved = 0;
        int transferRemoved = 0;
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map) {
            alertsRemoved = (decoded['alerts_removed'] as num?)?.toInt() ?? 0;
            outboxRemoved = (decoded['outbox_removed'] as num?)?.toInt() ?? 0;
            journalRemoved = (decoded['journal_removed'] as num?)?.toInt() ?? 0;
            transferRemoved = (decoded['transfer_records_removed'] as num?)?.toInt() ?? 0;
          }
        } catch (_) {}
        return DeviceEraseResult(
          ok: true,
          alertsRemoved: alertsRemoved,
          outboxRemoved: outboxRemoved,
          journalRemoved: journalRemoved,
          transferRecordsRemoved: transferRemoved,
          statusCode: response.statusCode,
        );
      }
      await _handleAuthResponse(response);
      return DeviceEraseResult(
        ok: false,
        statusCode: response.statusCode,
      );
    } on SocketException {
      return const DeviceEraseResult(ok: false, isNetworkError: true);
    } on TimeoutException {
      return const DeviceEraseResult(ok: false, isNetworkError: true);
    } on http.ClientException {
      return const DeviceEraseResult(ok: false, isNetworkError: true);
    } catch (e) {
      debugPrint('⚠️ [DeviceErase] eraseDeviceDataOnServer error: $e');
      return const DeviceEraseResult(ok: false, isNetworkError: true);
    }
  }

  /// Test-only hook: reset 60s server status refresh throttle state.
  @visibleForTesting
  static void resetServerStatusRefreshForTesting() {
    _lastServerStatusRefreshAt = null;
    _serverStatusRefreshInFlight = false;
    clockForTesting = null;
    _serverClockOffsetSeconds = 0;
    _clockOffsetInitialized = false;
  }

  static bool? _parseServerNeedsAttention(Map<String, dynamic> item) {
    final raw = item['needs_attention'];
    return raw is bool ? raw : null;
  }

  static String? _parseServerNeedsAttentionReason(Map<String, dynamic> item) {
    final raw = item['needs_attention_reason'];
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static bool? _parseServerIsActive(Map<String, dynamic> item) {
    final raw = item['is_active'];
    return raw is bool ? raw : null;
  }

  /// Converts server `last_checked_at` epoch seconds to UTC [DateTime].
  /// `0` / `0.0` / negative / non-finite / null all mean "never checked" => `null`.
  static DateTime? _parseServerLastCheckedAt(dynamic raw) {
    if (raw is! num) return null;
    final secs = raw.toDouble();
    if (!secs.isFinite || secs <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      (secs * 1000).round(),
      isUtc: true,
    );
  }

  /// Converts server `last_triggered_at` epoch seconds to UTC [DateTime].
  /// `0` / `0.0` / negative / non-finite / null mean never triggered => `null`.
  static DateTime? _parseServerLastTriggeredAt(dynamic raw) =>
      _parseServerLastCheckedAt(raw);

  static bool? _parseServerMarketOpen(Map<String, dynamic> item) {
    final raw = item['market_open'];
    return raw is bool ? raw : null;
  }

  static String? _parseServerMarketState(Map<String, dynamic> item) {
    final raw = item['market_state'];
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _parseServerMarketNextOpenFa(Map<String, dynamic> item) {
    final raw = item['market_next_open_fa'];
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int? _parseServerMarketNextOpenUtc(Map<String, dynamic> item) {
    final raw = item['market_next_open_utc'];
    if (raw is! num) return null;
    final secs = raw.toDouble();
    if (!secs.isFinite || secs <= 0) return null;
    return secs.round();
  }

  static int? _parseServerNowUtc(Map<String, dynamic> item) {
    final raw = item['server_now_utc'];
    if (raw is! num) return null;
    final secs = raw.toDouble();
    if (!secs.isFinite || secs <= 0) return null;
    return secs.round();
  }



  static bool get isServerAvailable {
    if (_circuitBreakerUntil != null && DateTime.now().isBefore(_circuitBreakerUntil!)) {
      return false;
    }
    return true;
  }

  /// Load persisted server URL and API key from disk on startup
  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final dir = await getApplicationDocumentsDirectory();
      
      // Load saved server URL
      final file = File('${dir.path}/server_url.txt');
      if (await file.exists()) {
        final saved = (await file.readAsString()).trim();
        if (saved.isNotEmpty) {
          _baseUrl = saved.endsWith('/') ? saved.substring(0, saved.length - 1) : saved;
          debugPrint('🌐 Loaded persisted Server Base URL: $_baseUrl');
        }
      }

      // Load saved API key if modified dynamically
      final kFile = File('${dir.path}/api_key.txt');
      if (await kFile.exists()) {
        final savedKey = (await kFile.readAsString()).trim();
        if (savedKey.isNotEmpty) {
          _apiKey = savedKey;
          debugPrint('🔑 Loaded persisted API Key.');
        }
      }
    } catch (_) {}
  }

  /// Set or update the server base URL dynamically and persist to disk
  static Future<void> setBaseUrl(String url) async {
    if (url.trim().isNotEmpty) {
      final cleanUrl = url.trim().endsWith('/') ? url.trim().substring(0, url.trim().length - 1) : url.trim();
      _baseUrl = cleanUrl;
      _circuitBreakerUntil = null; // Reset circuit breaker
      debugPrint('🌐 ServerAlertService Base URL updated to: $_baseUrl');
      try {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/server_url.txt');
        await file.writeAsString(cleanUrl);
      } catch (_) {}
    }
  }

  /// Set or update the API Key dynamically and persist to disk
  static Future<void> setApiKey(String key) async {
    final cleanKey = key.trim();
    _apiKey = cleanKey;
    debugPrint('🔑 ServerAlertService API Key updated.');
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/api_key.txt');
      await file.writeAsString(cleanKey);
    } catch (_) {}
  }

  /// Get current base URL
  static String get baseUrl => _baseUrl;

  /// Get current API key
  static String get apiKey => _apiKey;

  @visibleForTesting
  static void setApiKeyForTesting(String key) {
    _apiKey = key;
  }

  @visibleForTesting
  static void setBaseUrlForTesting(String url) {
    _baseUrl = url;
  }

  /// Generic HTTP GET helper
  static Future<http.Response> get(String endpoint, {Map<String, String>? headers}) async {
    final base = effectiveBaseUrl;
    final url = Uri.parse('$base${endpoint.startsWith('/') ? endpoint : '/$endpoint'}');
    final client = httpClientForTesting;
    final response = await (client != null
            ? client.get(url, headers: _buildHeaders(extra: headers))
            : http.get(url, headers: _buildHeaders(extra: headers)))
        .timeout(const Duration(seconds: 10));
    await _handleAuthResponse(response);
    return response;
  }

  /// Generic HTTP POST helper
  static Future<http.Response> post(String endpoint, {Map<String, dynamic>? body, Map<String, String>? headers}) async {
    final base = effectiveBaseUrl;
    final url = Uri.parse('$base${endpoint.startsWith('/') ? endpoint : '/$endpoint'}');
    final client = httpClientForTesting;
    final response = await (client != null
            ? client.post(
                url,
                headers: _buildHeaders(extra: headers),
                body: body != null ? jsonEncode(body) : null,
              )
            : http.post(
                url,
                headers: _buildHeaders(extra: headers),
                body: body != null ? jsonEncode(body) : null,
              ))
        .timeout(const Duration(seconds: 10));
    await _handleAuthResponse(response);
    return response;
  }

  /// Helper to handle response status codes with friendly Iranian error messages
  static String _parseErrorMessage(http.Response response) {
    if (response.statusCode == 401) {
      if (_extractResponseStatus(response) == 'session_invalid') {
        return 'نشست شما منقضی شد (401)';
      }
      return 'کلید دسترسی API نامعتبر است (401)';
    } else if (response.statusCode == 503) {
      return 'سرویس سرور آلارم تنظیم نشده است (503)';
    } else if (response.statusCode == 400) {
      return 'پارامترهای درخواستی با فرمت سرور تطابق ندارد (400)';
    }
    return 'خطای پاسخ سرور (کد ${response.statusCode})';
  }

  /// Returns the effective user identifier (`acct_id` when signed in, else guest settings/`user_default`).
  static Future<String> getEffectiveUserId() async {
    final auth = _activeAuthService;
    if (auth.isSignedIn) {
      final acct = auth.acctId?.trim();
      if (acct != null && acct.isNotEmpty) {
        return acct;
      }
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      final sFile = File('${dir.path}/settings.json');
      if (sFile.existsSync()) {
        final sData = jsonDecode(sFile.readAsStringSync());
        final savedEmail = sData['userEmail'] as String?;
        if (savedEmail != null && savedEmail.trim().isNotEmpty) {
          return savedEmail.trim().toLowerCase();
        }
        final deviceId = sData['deviceId'] as String?;
        if (deviceId != null && deviceId.trim().isNotEmpty) {
          return deviceId.trim();
        }
      }
    } catch (e) {
      debugPrint('Error getting effective user id: $e');
    }
    // AUTH-OFF-1: no hardcoded account fallback. Guests (no userEmail and
    // no deviceId) are routed to the shared guest bucket `user_default`,
    // which the server already uses for anonymous users. Never fall back
    // to a specific person's email.
    return 'user_default';  }
  /// SYNC-2: baseline marker. If missing, the app sends sync_mode=merge
  /// (safe: never deletes server-side alerts). Written only after a
  /// successful restore or when the server returns 0 alerts for this user.
  static Future<File> _baselineFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/sync_baseline.json');
  }

  static Future<bool> hasBaseline() async {
    try {
      final f = await _baselineFile();
      return f.existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<void> _writeBaseline() async {
    try {
      final f = await _baselineFile();
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      f.writeAsStringSync(
        jsonEncode({'set_at': DateTime.now().toUtc().toIso8601String()}),
        flush: true,
      );
    } catch (e) {
      debugPrint('⚠️ [Sync] baseline write failed: $e');
    }
  }
  /// Bulk sync all local alert rules to Python server with real FCM Token.
  ///
  /// Single-flight: if a sync is already running, the second caller sets
  /// `_syncDirty` and returns immediately; when the in-flight sync finishes,
  /// it runs once more.
  ///
  /// A `sync_pending.flag` file is written before the request and deleted only
  /// on HTTP 2xx. If the process dies mid-sync, the flag survives so the next
  /// startup can retry.
    static Future<bool> syncAllRulesToServer(List<AlertRule> rules, {String? userId}) async {
    // Guard: if the local repository failed to load, do not push an empty or
    // incomplete list to the server. sync_user_alerts deletes alerts that are
    // absent from the payload, so this would silently wipe the user's alerts.
    final loadFailedProvider = _loadFailedProvider;
    if (loadFailedProvider != null && loadFailedProvider()) {
      debugPrint('⏸️ [Sync] skipped: local load failed');
      return false;
    }

    if (_deviceTransferred || _handlingTransfer409) {
      debugPrint('⏸️ [Sync] skipped: device alerts were transferred to another phone');
      return false;
    }

    // Single-flight: coalesce concurrent calls. The latest rules/userId from
    // the second caller are kept in _pendingRules/_pendingUserId and run once
    // after the current sync finishes (a while loop, not recursion).
    if (_syncInFlight) {
      _pendingRules = rules;
      _pendingUserId = userId;
      _syncDirty = true;
      return false;
    }
    _syncInFlight = true;
    try {
      var result = await _doSyncAllRulesToServer(rules, userId: userId);

      while (_syncDirty) {
        _syncDirty = false;
        final pendingRules = _pendingRules;
        final pendingUserId = _pendingUserId;
        _pendingRules = null;
        _pendingUserId = null;
        if (pendingRules == null) break;

        // Re-check the loadFailed guard before the dirty re-sync.
        final guard = _loadFailedProvider;
        if (guard != null && guard()) {
          debugPrint('⏸️ [Sync] skipped: local load failed');
          break;
        }

        result = await _doSyncAllRulesToServer(
          pendingRules,
          userId: pendingUserId,
        );
      }

      return result;
    } finally {
      _syncInFlight = false;
    }
  }

    static Future<void> _loadSyncFlag() async {
    try {
      final f = await _syncFlagFile();
      _syncPending = f.existsSync();
    } catch (_) {}
  }

  
  /// Public wrapper: re-read the sync_pending.flag from disk and return
  /// whether a sync is still pending. Used by the 60s service-isolate timer.
  static Future<bool> refreshSyncPending() async {
    await _loadSyncFlag();
    return _syncPending;
  }

  static void _scheduleRetry() {
    _retryTimer?.cancel();
    if (_retryIndex >= _retryDelays.length) {
      _retryIndex = _retryDelays.length - 1;
    }
    final delay = _retryDelays[_retryIndex];
    _retryIndex++;
    debugPrint('🔁 [Sync] retry in ${delay.inSeconds}s (attempt $_retryIndex)');
    _retryTimer = Timer(delay, () async {
      await _loadSyncFlag();
      if (!_syncPending) return;
      final provider = _rulesProvider;
      if (provider == null) {
        debugPrint('⚠️ [Sync] no rules provider registered; cannot retry');
        return;
      }
      await syncAllRulesToServer(provider());
    });
  }

  static Future<bool> _doSyncAllRulesToServer(List<AlertRule> rules, {String? userId}) async {
    final startEpoch = _resetEpoch;
    if (!isServerAvailable) {
      // Circuit breaker is open: still write the pending flag and schedule a
      // retry so the alert is not silently lost for the whole breaker window.
      await _writeSyncFlag();
      if (_resetEpoch != startEpoch) return false;
      _scheduleRetry();
      return false;
    }

    // Write the pending flag BEFORE the request.
    await _writeSyncFlag();
    if (_resetEpoch != startEpoch) return false;

    try {
      final fcmToken = await FCMNotificationService.getFCMToken();
      final activeRules = rules
          .where((r) =>
              r.isActive &&
              r.exchangeId.toLowerCase() != 'timer' &&
              r.exchangeId.toLowerCase() != 'local' &&
              r.exchangeId.toLowerCase() != 'coinex')
          .toList();

      // Retrieve acctId (when signed in) or guest settings & telegram_chat_id
      final auth = _activeAuthService;
      final signedInAcct = auth.isSignedIn ? auth.acctId?.trim() : null;
      String effectiveUserId = (signedInAcct != null && signedInAcct.isNotEmpty)
          ? signedInAcct
          : (userId ?? 'user_default');
      String? telegramChatId;
      try {
        final dir = await getApplicationDocumentsDirectory();
        final sFile = File('${dir.path}/settings.json');
        if (sFile.existsSync()) {
          final rawDecoded = jsonDecode(sFile.readAsStringSync());
          if (rawDecoded is Map<String, dynamic>) {
            final parsedSettings = AppSettings.fromJson(rawDecoded);
            final rawChat = parsedSettings.telegramChatId?.trim();
            final alertsOn = rawDecoded.containsKey('telegramAlertsEnabled')
                ? parsedSettings.telegramAlertsEnabled
                : true;
            final entitled = SubscriptionPolicy.checkTelegram(
              tier: parsedSettings.effectiveSubscriptionTier,
              authState: auth.state.value,
            ).allowed;
            if (rawChat != null && rawChat.isNotEmpty && alertsOn && entitled) {
              telegramChatId = rawChat;
            }
            if (signedInAcct == null || signedInAcct.isEmpty) {
              final savedEmail = parsedSettings.userEmail;
              if (savedEmail != null && savedEmail.trim().isNotEmpty) {
                effectiveUserId = savedEmail.trim().toLowerCase();
              }
            }
          }
        }
      } catch (_) {}

      final alertsPayload = activeRules.map((rule) {
        final double effectiveTarget = computeEffectiveTargetPrice(rule);
        final conditionStr = (rule.direction == AlertDirection.below)
            ? 'BELOW'
            : (rule.direction == AlertDirection.bothSides ? 'BOTHSIDES' : 'ABOVE');
        final trigMode = (rule.triggerMode == TriggerMode.recurring) ? 'recurring' : 'oneShot';
        return {
          'id': rule.uuid,
          'exchange': rule.exchangeId.toLowerCase(),
          'symbol': rule.marketSymbol.toUpperCase(),
          'target_price': effectiveTarget,
          'condition': conditionStr,
          'condition_type': rule.conditionType.name,
          'direction': rule.direction.name,
          'both_way_behavior': rule.bothWayBehavior.name,
          'percent': rule.percent,
          'upper_target_price': rule.upperTargetPrice,
          'upper_note': rule.upperNote,
          'lower_target_price': rule.lowerTargetPrice,
          'lower_note': rule.lowerNote,
          'delta_absolute': rule.deltaAbsolute,
          'volume_percent': rule.volumePercent,
          'base_price': rule.basePrice,
          'base_volume': rule.baseVolume,
          'base_currency': rule.baseCurrency,
          'counter_currency': rule.counterCurrency,
          'market_symbol': rule.marketSymbol,
          'check_interval_seconds': rule.checkIntervalSeconds,
          'note': rule.customNote ?? rule.upperNote ?? rule.lowerNote,
          'trigger_mode': trigMode,
          'sound_enabled': rule.soundEnabled,
          'vibration_enabled': rule.vibrationEnabled,
          'flash_enabled': rule.flashEnabled,
          'tts_enabled': rule.ttsEnabled,
          'sound': rule.customSound ?? 'alarm_siren',
          if (rule.upperSound != null) 'upper_sound': rule.upperSound,
          if (rule.lowerSound != null) 'lower_sound': rule.lowerSound,
          'language': rule.language ?? 'fa',
          'prefer_server_proxy': rule.preferServerProxy,
          'is_active': rule.isActive,
          'fcm_token': fcmToken,
          'raw_rule': rule.toJson(),
          if (telegramChatId != null && telegramChatId.isNotEmpty) 'telegram_chat_id': telegramChatId,
        };
      }).toList();

      final url = Uri.parse('$effectiveBaseUrl/api/alerts/sync');
      // SYNC-2: if no baseline yet, send merge (never delete server alerts).
      final syncMode = (await hasBaseline()) ? 'mirror' : 'merge';
      final payload = {
        'user_id': effectiveUserId,
        'fcm_token': fcmToken,
        'ack_supported': true,
        'alerts': alertsPayload,
        'sync_mode': syncMode,
      };

      final client = httpClientForTesting;
      final response = client != null
          ? await client
              .post(url, headers: _buildHeaders(), body: jsonEncode(payload))
              .timeout(const Duration(seconds: 30))
          : await http
              .post(url, headers: _buildHeaders(), body: jsonEncode(payload))
              .timeout(const Duration(seconds: 30));

      if (_resetEpoch != startEpoch) {
        return false;
      }

      if (response.statusCode == 200) {
        _circuitBreakerUntil = null;
        lastSyncOk = DateTime.now();
        _retryIndex = 0;
        _retryTimer?.cancel();
        _transferTokenRefreshAttempts = 0;
        _lastRotatedFromToken = null;
        await _clearSyncFlag();
        // FIX-BASELINE-1: baseline is only written when the payload is
        // non-empty. An empty merge sync (e.g. before restore from server)
        // must NOT create a baseline, otherwise the next sync will treat the
        // user as having no alerts and wipe the server-side list.
        if (alertsPayload.isNotEmpty) {
          await _writeBaseline();
        }
        debugPrint('✅ All alerts successfully synced to Python server for user $effectiveUserId (mode: $syncMode)');
        return true;
      } else if (_isTransferredResponse(response)) {
        debugPrint('ℹ️ [Sync] Server reported device alerts were transferred (409). Clearing local rules and rotating FCM token for fresh start.');
        await _handleDeviceTransferred(failedToken: fcmToken);
        return false;
      } else {
        await _handleAuthResponse(response);
        debugPrint('❌ Sync error: ${_parseErrorMessage(response)}');
        if (response.statusCode == 401 &&
            _extractResponseStatus(response) == 'session_invalid') {
          return false;
        }
        if (response.statusCode == 403 &&
            _extractResponseStatus(response) == 'auth_required') {
          return false;
        }
        _scheduleRetry();
      }
    } catch (e) {
      if (_resetEpoch != startEpoch) {
        return false;
      }
      debugPrint('⚠️ Network/Sync Exception: $e');
      _scheduleRetry();
    }
    return false;
  }

  @visibleForTesting
  static Future<void> writeBaselineForTesting() async {
    await _writeBaseline();
  }

  static Future<void> deleteBaseline() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/sync_baseline.json');
      if (f.existsSync()) {
        f.deleteSync();
      }
    } catch (e) {
      debugPrint('⚠ [Baseline] deleteBaseline failed: $e');
    }
  }

  /// Helper to sync all rules in context repository to server
  static Future<bool> syncWithServer(BuildContext context) async {
    try {
      final repo = context.read<JsonAlertRuleRepository>();
      return await syncAllRulesToServer(repo.allRules);
    } catch (e) {
      debugPrint('Sync with server error: $e');
      return false;
    }
  }

  /// Explicitly claims guest alerts belonging to 'user_default' for the logged-in user on this device.
  /// Resulting claimed_count is logged and returned. Any error is gracefully caught and never disrupts sign-in.
  static Future<int> claimGuestAlerts({
    required String userId,
    String? fcmToken,
    String? apiKey,
    String? sessionTokenOverride,
    String? baseUrlOverride,
    http.Client? client,
  }) async {
    final cleanUid = userId.trim().toLowerCase();
    if (cleanUid.isEmpty || cleanUid == 'user_default') return 0;
    if (fcmToken != null && fcmToken.trim().isEmpty) return 0;

    try {
      final token = (fcmToken != null && fcmToken.isNotEmpty)
          ? fcmToken
          : await FCMNotificationService.getFCMToken();

      if (token.isEmpty) {
        debugPrint('ℹ️ [ClaimAlerts] No device FCM token available to claim guest alerts.');
        return 0;
      }

      final base = (baseUrlOverride != null && baseUrlOverride.trim().isNotEmpty)
          ? baseUrlOverride.trim()
          : effectiveBaseUrl;
      final url = Uri.parse('$base/api/alerts/claim');
      final payload = jsonEncode({
        'user_id': cleanUid,
        'fcm_token': token,
      });

      final injectedClient = client ?? httpClientForTesting;
      final effectiveClient = injectedClient ?? http.Client();
      try {
        final cleanSession = sessionTokenOverride?.trim();
        final headers = _buildHeaders(extra: {
          if (apiKey != null && apiKey.isNotEmpty) 'X-API-Key': apiKey,
          if (cleanSession != null && cleanSession.isNotEmpty)
            'Authorization': 'Bearer $cleanSession',
        });
        final response = await effectiveClient.post(
          url,
          headers: headers,
          body: payload,
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          final dynamic data = jsonDecode(utf8.decode(response.bodyBytes));
          final claimedCount = (data is Map && data['claimed_count'] is num)
              ? (data['claimed_count'] as num).toInt()
              : 0;
          debugPrint('🎉 [ClaimAlerts] Claimed $claimedCount guest alert(s) for $cleanUid');
          return claimedCount;
        } else {
          await _handleAuthResponse(response);
          debugPrint('⚠️ [ClaimAlerts] Claim failed HTTP ${response.statusCode}: ${response.body}');
        }
      } finally {
        if (injectedClient == null) {
          effectiveClient.close();
        }
      }
    } catch (e) {
      debugPrint('⚠️ [ClaimAlerts] Non-fatal error claiming guest alerts: $e');
    }
    return 0;
  }

  /// Phase AC6d: Called immediately after `AuthService.setSession` on a new login
  /// (Google or Telegram).
  /// 1. Calls `POST /api/alerts/claim` with `fcm_token` (`claimGuestAlerts`).
  /// 2. Calls `restoreUserAlertsFromCloud` (respecting R2 `sync_pending.flag`)
  ///    and reloads the repository (`JsonAlertRuleRepository`).
  /// 3. If `claimedCount > 0`, sets [claimedAlertsNoticeCount] so [AppShell]
  ///    displays the localized SnackBar («N آلارم به حساب شما اضافه شد»).
  static Future<int> claimAndRestoreOnLogin({
    required String acctId,
    String? fcmToken,
    String? sessionToken,
    String? baseUrl,
    String? apiKey,
    JsonAlertRuleRepository? repository,
    http.Client? client,
    bool skipIfNoTestClient = false,
  }) async {
    if (skipIfNoTestClient && client == null && httpClientForTesting == null) {
      return 0;
    }
    final cleanAcct = acctId.trim().toLowerCase();
    if (cleanAcct.isEmpty || cleanAcct == 'user_default') return 0;

    final claimedCount = await claimGuestAlerts(
      userId: cleanAcct,
      fcmToken: fcmToken,
      apiKey: apiKey,
      sessionTokenOverride: sessionToken,
      baseUrlOverride: baseUrl,
      client: client,
    );

    await restoreUserAlertsFromCloud(
      userEmail: cleanAcct,
      repository: repository ?? repositoryForSync,
      fcmTokenOverride: fcmToken,
      apiKeyOverride: apiKey,
      sessionTokenOverride: sessionToken,
      baseUrlOverride: baseUrl,
      client: client,
    );

    if (claimedCount > 0) {
      claimedAlertsNoticeCount.value = claimedCount;
    }
    return claimedCount;
  }

  /// Restores user alerts from cloud server when signing in or reinstalling app
  static Future<int> restoreUserAlertsFromCloud({
    BuildContext? context,
    JsonAlertRuleRepository? repository,
    required String userEmail,
    String? fcmTokenOverride,
    String? apiKeyOverride,
    String? sessionTokenOverride,
    String? baseUrlOverride,
    http.Client? client,
  }) async {
    if (userEmail.trim().isEmpty) return 0;
    try {
      final fcmToken = (fcmTokenOverride != null && fcmTokenOverride.trim().isNotEmpty)
          ? fcmTokenOverride.trim()
          : await FCMNotificationService.getFCMToken();
      final cleanUser = userEmail.trim().toLowerCase();
      final base = (baseUrlOverride != null && baseUrlOverride.trim().isNotEmpty)
          ? baseUrlOverride.trim()
          : effectiveBaseUrl;
      final url = Uri.parse('$base/api/alerts/$cleanUser').replace(
        queryParameters: {
          if (fcmToken.isNotEmpty) 'fcm_token': fcmToken,
        },
      );
      final cleanSession = sessionTokenOverride?.trim();
      final headers = _buildHeaders(extra: {
        if (apiKeyOverride != null && apiKeyOverride.isNotEmpty)
          'X-API-Key': apiKeyOverride,
        if (cleanSession != null && cleanSession.isNotEmpty)
          'Authorization': 'Bearer $cleanSession',
      });
      final effectiveClient = client ?? httpClientForTesting;
      final response = await (effectiveClient != null
              ? effectiveClient.get(url, headers: headers)
              : http.get(url, headers: headers))
          .timeout(const Duration(seconds: 8));
      debugPrint('🔍 [Restore] GET $url');
      debugPrint('🔍 [Restore] status: ${response.statusCode}');
      debugPrint('🔍 [Restore] body: ${response.body.substring(0, response.body.length > 200 ? 200 : response.body.length)}');

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is List && decoded.isNotEmpty) {
          debugPrint('🔍 [Restore] decoded: ${decoded.length} alerts');
          JsonAlertRuleRepository? repo = repository ?? repositoryForSync;
          if (repo == null && context != null) {
            try {
              repo = context.read<JsonAlertRuleRepository>();
            } catch (_) {}
          }
          if (repo == null) {
            final dir = await getApplicationDocumentsDirectory();
            repo = JsonAlertRuleRepository(dir.path);
            await repo.load(syncToServer: false);
          }

          final bool hasSyncPending = await refreshSyncPending();
          final Set<String> localRuleIds = hasSyncPending
              ? repo.allRules.map((r) => r.uuid).toSet()
              : const <String>{};
          int preservedLocalCount = 0;

          int imported = 0;
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              try {
                final serverCurrentVol = (item['current_volume'] as num?)?.toDouble();
                final serverNeedsAttention = _parseServerNeedsAttention(item);
                final serverNeedsAttentionReason = _parseServerNeedsAttentionReason(item);
                final serverLastCheckedAt = _parseServerLastCheckedAt(item['last_checked_at']);
                final serverMarketOpen = _parseServerMarketOpen(item);
                final serverMarketState = _parseServerMarketState(item);
                final serverMarketNextOpenFa = _parseServerMarketNextOpenFa(item);
                final serverMarketNextOpenUtc = _parseServerMarketNextOpenUtc(item);
                final serverNowUtc = _parseServerNowUtc(item);
                if (serverNowUtc != null) {
                  updateServerClockOffset(serverNowUtc);
                }
                final itemId = (item['id'] as String?)?.trim() ?? '';
                if (item['raw_rule'] is Map) {
                  final rawMap = Map<String, dynamic>.from(item['raw_rule'] as Map);
                  var rule = AlertRule.fromJson(rawMap);
                  if (rule.exchangeId.trim().toLowerCase() == 'coinex') {
                    continue;
                  }
                  if (hasSyncPending &&
                      (localRuleIds.contains(rule.uuid) ||
                          (itemId.isNotEmpty && localRuleIds.contains(itemId)))) {
                    preservedLocalCount++;
                    continue;
                  }
                  rule = rule.copyWith(
                    currentVolume: (serverCurrentVol != null && serverCurrentVol >= 0)
                        ? serverCurrentVol
                        : null,
                    serverNeedsAttention: serverNeedsAttention,
                    clearServerNeedsAttention: serverNeedsAttention == null,
                    serverNeedsAttentionReason: serverNeedsAttentionReason,
                    clearServerNeedsAttentionReason: serverNeedsAttentionReason == null,
                    serverLastCheckedAt: serverLastCheckedAt,
                    clearServerLastCheckedAt: serverLastCheckedAt == null,
                    serverMarketOpen: serverMarketOpen,
                    clearServerMarketOpen: serverMarketOpen == null,
                    serverMarketState: serverMarketState,
                    clearServerMarketState: serverMarketState == null,
                    serverMarketNextOpenFa: serverMarketNextOpenFa,
                    clearServerMarketNextOpenFa: serverMarketNextOpenFa == null,
                    serverMarketNextOpenUtc: serverMarketNextOpenUtc,
                    clearServerMarketNextOpenUtc: serverMarketNextOpenUtc == null,
                    serverNowUtc: serverNowUtc,
                    clearServerNowUtc: serverNowUtc == null,
                  );
                  await repo.saveRule(rule, syncToServer: false);
                  imported++;
                  continue;
                }

                final symbol = item['symbol'] as String? ?? 'BTCUSDT';
                final exchange = item['exchange'] as String? ?? 'binance';
                if (exchange.trim().toLowerCase() == 'coinex') {
                  continue;
                }
                final target = (item['target_price'] as num?)?.toDouble() ?? 0.0;
                final condition = item['condition'] as String? ?? 'ABOVE';
                final note = item['note'] as String?;
                final interval = item['check_interval_seconds'] as int? ?? 180;
                final ruleId = item['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString();
                if (hasSyncPending && localRuleIds.contains(ruleId)) {
                  preservedLocalCount++;
                  continue;
                }
                final sound = item['sound'] as String? ?? 'alarm_siren';
                final soundEnabled = item['sound_enabled'] as bool? ?? true;
                final vibEnabled = item['vibration_enabled'] as bool? ?? true;
                final flashEnabled = item['flash_enabled'] as bool? ?? false;
                final ttsEnabled = item['tts_enabled'] as bool? ?? false;
                final isActive = item['is_active'] as bool? ?? true;

                final condTypeStr = item['condition_type'] as String? ?? 'priceThreshold';
                final condType = AlertConditionType.values.firstWhere(
                  (c) => c.name == condTypeStr,
                  orElse: () => AlertConditionType.priceThreshold,
                );

                final dirStr = item['direction'] as String? ?? (condition.toUpperCase() == 'BELOW' ? 'below' : (condition.toUpperCase() == 'BOTHSIDES' ? 'bothSides' : 'above'));
                final direction = AlertDirection.values.firstWhere(
                  (d) => d.name == dirStr,
                  orElse: () => (condition.toUpperCase() == 'BELOW' ? AlertDirection.below : AlertDirection.above),
                );

                final bothWayStr = item['both_way_behavior'] as String? ?? 'oco';
                final bothWay = BothWayBehavior.values.firstWhere(
                  (b) => b.name == bothWayStr,
                  orElse: () => BothWayBehavior.oco,
                );

                final trigModeStr = item['trigger_mode'] as String? ?? 'oneShot';
                final trigMode = TriggerMode.values.firstWhere(
                  (t) => t.name == trigModeStr,
                  orElse: () => TriggerMode.oneShot,
                );

                String base = item['base_currency'] as String? ?? 'BTC';
                String counter = item['counter_currency'] as String? ?? 'USDT';
                if (item['base_currency'] == null) {
                  if (symbol.contains('/')) {
                    final parts = symbol.split('/');
                    base = parts[0];
                    counter = parts.length > 1 ? parts[1] : 'USDT';
                  } else {
                    for (final q in ['USDT', 'USDC', 'BUSD', 'FDUSD', 'EUR', 'USD', 'TMN', 'IRT', 'BTC', 'ETH']) {
                      if (symbol.endsWith(q) && symbol.length > q.length) {
                        base = symbol.substring(0, symbol.length - q.length);
                        counter = q;
                        break;
                      }
                    }
                  }
                }

                final rule = AlertRule(
                  uuid: ruleId,
                  baseCurrency: base,
                  counterCurrency: counter,
                  marketSymbol: symbol,
                  exchangeId: exchange,
                  checkIntervalSeconds: interval,
                  conditionType: condType,
                  direction: direction,
                  bothWayBehavior: bothWay,
                  triggerMode: trigMode,
                  targetPrice: target > 0 ? target : null,
                  upperTargetPrice: (item['upper_target_price'] as num?)?.toDouble(),
                  upperNote: item['upper_note'] as String?,
                  lowerTargetPrice: (item['lower_target_price'] as num?)?.toDouble(),
                  lowerNote: item['lower_note'] as String?,
                  percent: (item['percent'] as num?)?.toDouble(),
                  deltaAbsolute: (item['delta_absolute'] as num?)?.toDouble(),
                  volumePercent: (item['volume_percent'] as num?)?.toDouble(),
                  basePrice: (item['base_price'] as num?)?.toDouble(),
                  baseVolume: (item['base_volume'] as num?)?.toDouble(),
                  currentVolume: serverCurrentVol,
                  customNote: note,
                  customSound: sound,
                  upperSound: item['upper_sound'] as String?,
                  lowerSound: item['lower_sound'] as String?,
                  language: item['language'] as String? ?? 'fa',
                  soundEnabled: soundEnabled,
                  vibrationEnabled: vibEnabled,
                  flashEnabled: flashEnabled,
                  ttsEnabled: ttsEnabled,
                  preferServerProxy: item['prefer_server_proxy'] as bool? ?? false,
                  isActive: isActive,
                  serverNeedsAttention: serverNeedsAttention,
                  serverNeedsAttentionReason: serverNeedsAttentionReason,
                  serverLastCheckedAt: serverLastCheckedAt,
                  serverMarketOpen: serverMarketOpen,
                  serverMarketState: serverMarketState,
                  serverMarketNextOpenFa: serverMarketNextOpenFa,
                  serverMarketNextOpenUtc: serverMarketNextOpenUtc,
                  serverNowUtc: serverNowUtc,
                  createdAt: DateTime.now(),
                );

                await repo.saveRule(rule, syncToServer: false);
                imported++;
              } catch (e) {
                debugPrint('⚠️ Error parsing cloud alert: $e');
              }
            }
          }
          // Extract any active Telegram Chat ID from restored alerts to maintain connection
          String? cloudChatId;
          for (final item in decoded) {
            if (item is Map && item['telegram_chat_id'] != null) {
              final c = item['telegram_chat_id'].toString().trim();
              if (c.isNotEmpty) {
                cloudChatId = c;
                break;
              }
            }
          }
          if (cloudChatId != null && cloudChatId.isNotEmpty) {
            try {
              final dir = await getApplicationDocumentsDirectory();
              final lastTgFile = File('${dir.path}/last_telegram_chat.txt');
              await lastTgFile.writeAsString(cloudChatId);

              final profFile = File('${dir.path}/account_profile_${cleanUser}.json');
              await profFile.writeAsString(jsonEncode({
                'email': cleanUser,
                'telegram_chat_id': cloudChatId,
                'is_connected': true,
                'last_updated': DateTime.now().toIso8601String(),
              }));
            } catch (_) {}
          }

          if (hasSyncPending) {
            debugPrint('🛡️ [Restore] sync_pending.flag active: preserved $preservedLocalCount local alert(s).');
          }
          if (imported > 0) {
            await repo.load(syncToServer: false);
            if (repositoryForSync != null && !identical(repo, repositoryForSync)) {
              await repositoryForSync!.load(syncToServer: false);
            }
          }
          // SYNC-2: write baseline after a successful restore (even 0 alerts).
          await _writeBaseline();
          debugPrint('☁️ Successfully restored $imported alert(s) from cloud for $cleanUser (Telegram Chat ID: $cloudChatId)');
          return imported;
        }
      } else {
        await _handleAuthResponse(response);
        debugPrint('⚠️ Restore alerts error: ${_parseErrorMessage(response)}');
      }
    } catch (e) {
      debugPrint('⚠️ Error restoring alerts from cloud: $e');
    }
    return 0;
  }

  /// Completely purge all alerts stored on the Python server
  static Future<bool> purgeAllServerAlerts() async {
    try {
      final url = Uri.parse('$effectiveBaseUrl/api/alerts');
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.delete(url, headers: _buildHeaders())
              : http.delete(url, headers: _buildHeaders()))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        await _handleAuthResponse(response);
      }
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Helper method to convert (unitValue, CheckUnit) into total seconds
  static int calculateIntervalInSeconds(int unitValue, CheckUnit unit) {
    final val = unitValue <= 0 ? 10 : unitValue;
    return switch (unit) {
      CheckUnit.seconds => val,
      CheckUnit.minutes => val * 60,
      CheckUnit.hours => val * 3600,
      CheckUnit.days => val * 86400,
    };
  }
  /// Create and register a new alert on the Python server
  static Future<bool> createAlertOnServer({
    String? ruleId,
    required String userId,
    required String exchange,
    required String symbol,
    required double targetPrice,
    required String condition, // 'ABOVE' or 'BELOW' or 'BOTHSIDES'
    required int checkIntervalSeconds,
    String? note,
    String triggerMode = 'oneShot',
    String? conditionType,
    String? direction,
    String? bothWayBehavior,
    double? percent,
    double? upperTargetPrice,
    String? upperNote,
    double? lowerTargetPrice,
    String? lowerNote,
    double? deltaAbsolute,
    double? volumePercent,
    double? basePrice,
    double? baseVolume,
    String? baseCurrency,
    String? counterCurrency,
    String? marketSymbol,
    String? language,
    bool preferServerProxy = false,
    Map<String, dynamic>? rawRule,
    bool soundEnabled = true,
    bool vibrationEnabled = true,
    bool flashEnabled = false,
    bool ttsEnabled = false,
    String sound = 'alarm_siren',
    String? upperSound,
    String? lowerSound,
  }) async {
    if (_deviceTransferred) {
      debugPrint('⏸️ [CreateAlert] skipped: device alerts were transferred to another phone');
      return false;
    }
    try {
      // Get the device's FCM token
      final fcmToken = await FCMNotificationService.getFCMToken();
      if (fcmToken.isEmpty) {
        debugPrint('⚠️ FCM Token not available yet. Using fallback token for registration.');
      }

      final auth = _activeAuthService;
      final signedInAcct = auth.isSignedIn ? auth.acctId?.trim() : null;
      final effectiveUserId = (signedInAcct != null && signedInAcct.isNotEmpty)
          ? signedInAcct
          : userId;

      // Retrieve telegram_chat_id only when enabled and permitted by subscription tier
      String? telegramChatId;
      try {
        final dir = await getApplicationDocumentsDirectory();
        final sFile = File('${dir.path}/settings.json');
        if (sFile.existsSync()) {
          final rawDecoded = jsonDecode(sFile.readAsStringSync());
          if (rawDecoded is Map<String, dynamic>) {
            final parsedSettings = AppSettings.fromJson(rawDecoded);
            final rawChat = parsedSettings.telegramChatId?.trim();
            final alertsOn = rawDecoded.containsKey('telegramAlertsEnabled')
                ? parsedSettings.telegramAlertsEnabled
                : true;
            final entitled = SubscriptionPolicy.checkTelegram(
              tier: parsedSettings.effectiveSubscriptionTier,
              authState: auth.state.value,
            ).allowed;
            if (rawChat != null && rawChat.isNotEmpty && alertsOn && entitled) {
              telegramChatId = rawChat;
            }
          }
        }
      } catch (_) {}

      final url = Uri.parse('$effectiveBaseUrl/api/alerts');
      final payload = {
        if (ruleId != null && ruleId.isNotEmpty) 'id': ruleId,
        'user_id': effectiveUserId,
        'exchange': exchange.toLowerCase(),
        'symbol': symbol.toUpperCase(),
        'target_price': targetPrice,
        'condition': condition.toUpperCase(),
        if (conditionType != null) 'condition_type': conditionType,
        if (direction != null) 'direction': direction,
        if (bothWayBehavior != null) 'both_way_behavior': bothWayBehavior,
        if (percent != null) 'percent': percent,
        if (upperTargetPrice != null) 'upper_target_price': upperTargetPrice,
        if (upperNote != null) 'upper_note': upperNote,
        if (lowerTargetPrice != null) 'lower_target_price': lowerTargetPrice,
        if (lowerNote != null) 'lower_note': lowerNote,
        if (deltaAbsolute != null) 'delta_absolute': deltaAbsolute,
        if (volumePercent != null) 'volume_percent': volumePercent,
        if (basePrice != null) 'base_price': basePrice,
        if (baseVolume != null) 'base_volume': baseVolume,
        if (baseCurrency != null) 'base_currency': baseCurrency,
        if (counterCurrency != null) 'counter_currency': counterCurrency,
        if (marketSymbol != null) 'market_symbol': marketSymbol,
        if (language != null) 'language': language,
        'prefer_server_proxy': preferServerProxy,
        if (rawRule != null) 'raw_rule': rawRule,
        'fcm_token': fcmToken.isNotEmpty ? fcmToken : 'device_token_pending',
        'check_interval_seconds': checkIntervalSeconds,
        'trigger_mode': triggerMode,
        'sound_enabled': soundEnabled,
        'vibration_enabled': vibrationEnabled,
        'flash_enabled': flashEnabled,
        'tts_enabled': ttsEnabled,
        'sound': sound,
        if (upperSound != null && upperSound.isNotEmpty) 'upper_sound': upperSound,
        if (lowerSound != null && lowerSound.isNotEmpty) 'lower_sound': lowerSound,
        if (note != null && note.isNotEmpty) 'note': note,
        if (telegramChatId != null && telegramChatId.isNotEmpty) 'telegram_chat_id': telegramChatId,
      };

      final client = httpClientForTesting;
      final response = client != null
          ? await client
              .post(url, headers: _buildHeaders(), body: jsonEncode(payload))
              .timeout(const Duration(seconds: 30))
          : await http
              .post(url, headers: _buildHeaders(), body: jsonEncode(payload))
              .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200 || response.statusCode == 201) {
        _transferTokenRefreshAttempts = 0;
        _lastRotatedFromToken = null;
        debugPrint('✅ Alert successfully created on Python server: ${utf8.decode(response.bodyBytes)}');
        return true;
      } else if (_isTransferredResponse(response)) {
        debugPrint('ℹ️ [CreateAlert] Server reported device alerts were transferred (409). Rotating FCM token for fresh start.');
        await _handleDeviceTransferred(failedToken: fcmToken);
        return false;
      } else {
        await _handleAuthResponse(response);
        debugPrint('❌ Failed to create alert on server: ${_parseErrorMessage(response)}');
      }
    } catch (e) {
      debugPrint('❌ Error connecting to Python Alert Server: $e');
    }
    return false;
  }

  /// Fetch all active alerts for a user from the Python server
  static Future<List<Map<String, dynamic>>> fetchUserAlerts(String userId) async {
    try {
      final url = Uri.parse('$effectiveBaseUrl/api/alerts/$userId');
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.get(url, headers: _buildHeaders())
              : http.get(url, headers: _buildHeaders()))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));
        return data.cast<Map<String, dynamic>>();
      } else {
        await _handleAuthResponse(response);
        debugPrint('❌ Fetch user alerts failed: ${_parseErrorMessage(response)}');
      }
    } catch (e) {
      debugPrint('❌ Error fetching alerts from Python server: $e');
    }
    return [];
  }

  /// Computes the server `target_price` payload consistently for both single
  /// alert creation (`POST /api/alerts`) and bulk sync (`POST /api/alerts/sync`).
  static double computeEffectiveTargetPrice(AlertRule rule) {
    if (rule.conditionType == AlertConditionType.absolutePriceChange &&
        rule.deltaAbsolute != null &&
        rule.deltaAbsolute! > 0 &&
        rule.basePrice != null &&
        rule.basePrice! > 0) {
      return rule.direction == AlertDirection.below
          ? ((rule.basePrice! - rule.deltaAbsolute!) > 0
              ? (rule.basePrice! - rule.deltaAbsolute!)
              : 0.0)
          : (rule.basePrice! + rule.deltaAbsolute!);
    }
    if (rule.conditionType == AlertConditionType.percentChange &&
        rule.percent != null &&
        rule.percent! > 0 &&
        rule.basePrice != null &&
        rule.basePrice! > 0) {
      return rule.direction == AlertDirection.below
          ? rule.basePrice! * (1.0 - (rule.percent! / 100.0))
          : rule.basePrice! * (1.0 + (rule.percent! / 100.0));
    }
    return rule.targetPrice ?? rule.upperTargetPrice ?? rule.lowerTargetPrice ?? 0.0;
  }

  /// Hydrates server status fields onto [rule] from a `POST /api/alerts` (`AlertPublic`)
  /// response payload without clearing existing cached fields if keys are omitted or null.
  static AlertRule applyServerAlertPublicFieldsFromCreate(
    AlertRule rule,
    Map<String, dynamic> item, {
    DateTime? deviceNow,
  }) {
    final serverNeedsAttention = _parseServerNeedsAttention(item);
    final serverNeedsAttentionReason = _parseServerNeedsAttentionReason(item);
    final serverLastCheckedAt = _parseServerLastCheckedAt(item['last_checked_at']);
    final serverMarketOpen = _parseServerMarketOpen(item);
    final serverMarketState = _parseServerMarketState(item);
    final serverMarketNextOpenFa = _parseServerMarketNextOpenFa(item);
    final serverMarketNextOpenUtc = _parseServerMarketNextOpenUtc(item);
    final serverNowUtc = _parseServerNowUtc(item);
    if (serverNowUtc != null) {
      updateServerClockOffset(serverNowUtc, deviceNow: deviceNow);
    }
    final isTsetmc = rule.exchangeId.toLowerCase() == 'tsetmc';
    final rawVol = isTsetmc ? (item['current_volume'] as num?)?.toDouble() : null;
    final liveVol = (rawVol != null && rawVol >= 0) ? rawVol : null;

    return rule.copyWith(
      currentVolume: liveVol,
      serverNeedsAttention: serverNeedsAttention,
      serverNeedsAttentionReason: serverNeedsAttentionReason,
      serverLastCheckedAt: serverLastCheckedAt,
      serverMarketOpen: serverMarketOpen,
      serverMarketState: serverMarketState,
      serverMarketNextOpenFa: serverMarketNextOpenFa,
      serverMarketNextOpenUtc: serverMarketNextOpenUtc,
      serverNowUtc: serverNowUtc,
    );
  }

  /// Refreshes server-side status metadata (`needs_attention`, `needs_attention_reason`,
  /// `last_checked_at`) for all markets and live `current_volume` (Phase 25) for
  /// Iran Bourse (`tsetmc`) rules from a single `GET /api/alerts/{userId}` call.
  ///
  /// Enforces a minimum 60-second interval between GET requests (unless [force] is true),
  /// never triggers local evaluation or server re-sync, and swallows all errors silently.
  static Future<int> refreshServerAlertStatuses(
    JsonAlertRuleRepository repository, {
    String? userId,
    DateTime Function()? now,
    bool force = false,
  }) async {
    final currentTime = (now ?? clockForTesting ?? DateTime.now)();
    if (_serverStatusRefreshInFlight) return 0;
    if (!force &&
        _lastServerStatusRefreshAt != null &&
        currentTime.difference(_lastServerStatusRefreshAt!) <
            serverStatusRefreshMinInterval) {
      return 0;
    }

    _serverStatusRefreshInFlight = true;
    try {
      final effUser = (userId ?? await getEffectiveUserId()).trim().toLowerCase();
      if (effUser.isEmpty) return 0;

      // Stamp before firing GET so rapid retries or failures still respect the 60s floor.
      _lastServerStatusRefreshAt = currentTime;

      final fcmToken = await FCMNotificationService.getFCMToken();
      final url = Uri.parse('$effectiveBaseUrl/api/alerts/$effUser').replace(
        queryParameters: {
          if (fcmToken.isNotEmpty) 'fcm_token': fcmToken,
        },
      );
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.get(url, headers: _buildHeaders())
              : http.get(url, headers: _buildHeaders()))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        await _handleAuthResponse(response);
        return 0;
      }
      final dynamic decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) return 0;

      final serverItemById = <String, Map<String, dynamic>>{};
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final id = item['id'] as String?;
          if (id != null && id.isNotEmpty) {
            serverItemById[id] = item;
          }
        }
      }
      if (serverItemById.isEmpty) return 0;

      int updated = 0;
      for (final rule in repository.allRules) {
        final item = serverItemById[rule.uuid];
        if (item == null) continue;

        final serverNeedsAttention = _parseServerNeedsAttention(item);
        final serverNeedsAttentionReason = _parseServerNeedsAttentionReason(item);
        final serverLastCheckedAt = _parseServerLastCheckedAt(item['last_checked_at']);
        final serverIsActive = _parseServerIsActive(item);
        final serverLastTriggeredAt = _parseServerLastTriggeredAt(item['last_triggered_at']);
        final serverMarketOpen = _parseServerMarketOpen(item);
        final serverMarketState = _parseServerMarketState(item);
        final serverMarketNextOpenFa = _parseServerMarketNextOpenFa(item);
        final serverMarketNextOpenUtc = _parseServerMarketNextOpenUtc(item);
        final serverNowUtc = _parseServerNowUtc(item);
        if (serverNowUtc != null) {
          updateServerClockOffset(serverNowUtc, deviceNow: currentTime);
        }
        final isTsetmc = rule.exchangeId.toLowerCase() == 'tsetmc';
        final rawVol = isTsetmc ? (item['current_volume'] as num?)?.toDouble() : null;
        final liveVol = (rawVol != null && rawVol >= 0) ? rawVol : null;
        final rawServerBase =
            rule.conditionType == AlertConditionType.absolutePriceChange &&
                    rule.triggerMode == TriggerMode.recurring
                ? (item['base_price'] as num?)?.toDouble()
                : null;
        final syncedBasePrice =
            (rawServerBase != null && rawServerBase.isFinite && rawServerBase > 0)
                ? rawServerBase
                : null;

        final shouldCloseFromServer =
            serverIsActive == false &&
            serverLastTriggeredAt != null &&
            rule.isActive;

        final nextRule = rule.copyWith(
          isActive: shouldCloseFromServer ? false : null,
          isTriggered: shouldCloseFromServer ? true : null,
          lastTriggeredAt: shouldCloseFromServer ? serverLastTriggeredAt : null,
          basePrice: syncedBasePrice,
          currentVolume: liveVol,
          serverNeedsAttention: serverNeedsAttention,
          clearServerNeedsAttention: serverNeedsAttention == null,
          serverNeedsAttentionReason: serverNeedsAttentionReason,
          clearServerNeedsAttentionReason: serverNeedsAttentionReason == null,
          serverLastCheckedAt: serverLastCheckedAt,
          clearServerLastCheckedAt: serverLastCheckedAt == null,
          serverMarketOpen: serverMarketOpen,
          clearServerMarketOpen: serverMarketOpen == null,
          serverMarketState: serverMarketState,
          clearServerMarketState: serverMarketState == null,
          serverMarketNextOpenFa: serverMarketNextOpenFa,
          clearServerMarketNextOpenFa: serverMarketNextOpenFa == null,
          serverMarketNextOpenUtc: serverMarketNextOpenUtc,
          clearServerMarketNextOpenUtc: serverMarketNextOpenUtc == null,
          serverNowUtc: serverNowUtc,
          clearServerNowUtc: serverNowUtc == null,
        );
        if (nextRule != rule) {
          final committed = await repository.updateRule(
            rule.uuid,
            (current) {
              final closeCurrent =
                  serverIsActive == false &&
                  serverLastTriggeredAt != null &&
                  current.isActive;
              return current.copyWith(
                isActive: closeCurrent ? false : null,
                isTriggered: closeCurrent ? true : null,
                lastTriggeredAt: closeCurrent ? serverLastTriggeredAt : null,
                basePrice: syncedBasePrice,
                currentVolume: liveVol,
                serverNeedsAttention: serverNeedsAttention,
                clearServerNeedsAttention: serverNeedsAttention == null,
                serverNeedsAttentionReason: serverNeedsAttentionReason,
                clearServerNeedsAttentionReason: serverNeedsAttentionReason == null,
                serverLastCheckedAt: serverLastCheckedAt,
                clearServerLastCheckedAt: serverLastCheckedAt == null,
                serverMarketOpen: serverMarketOpen,
                clearServerMarketOpen: serverMarketOpen == null,
                serverMarketState: serverMarketState,
                clearServerMarketState: serverMarketState == null,
                serverMarketNextOpenFa: serverMarketNextOpenFa,
                clearServerMarketNextOpenFa: serverMarketNextOpenFa == null,
                serverMarketNextOpenUtc: serverMarketNextOpenUtc,
                clearServerMarketNextOpenUtc: serverMarketNextOpenUtc == null,
                serverNowUtc: serverNowUtc,
                clearServerNowUtc: serverNowUtc == null,
              );
            },
            syncToServer: false,
          );
          if (committed) {
            updated++;
          }
        }
      }
      return updated;
    } catch (e) {
      debugPrint('⚠️ [Phase29c] Server alert status refresh failed: $e');
      return 0;
    } finally {
      _serverStatusRefreshInFlight = false;
    }
  }

  /// Backwards-compatible alias for [refreshServerAlertStatuses].
  static Future<int> refreshBourseAlertVolumes(
    JsonAlertRuleRepository repository, {
    String? userId,
  }) =>
      refreshServerAlertStatuses(repository, userId: userId);

  /// Delete an alert from the Python server by ID
  static Future<bool> deleteAlertFromServer(String alertId) async {
    try {
      final url = Uri.parse('$effectiveBaseUrl/api/alerts/$alertId');
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.delete(url, headers: _buildHeaders())
              : http.delete(url, headers: _buildHeaders()))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        debugPrint('✅ Alert $alertId deleted from Python server.');
        return true;
      } else {
        await _handleAuthResponse(response);
        debugPrint('❌ Delete alert failed: ${_parseErrorMessage(response)}');
      }
    } catch (e) {
      debugPrint('❌ Error deleting alert from Python server: $e');
    }
    return false;
  }

  /// Fetch live price via Python server proxy for filtered exchanges (Binance, MEXC, Yahoo Finance, etc.)
  static Future<double?> fetchPriceViaServer(
    String exchange,
    String symbol, {
    bool rethrowNetworkErrors = false,
  }) async {
    if (!isServerAvailable) return null;
    try {
      final sanitizedSym = symbol.replaceAll('/', '').replaceAll(' ', '');
      final url = Uri.parse('$effectiveBaseUrl/api/price/${exchange.toLowerCase()}/$sanitizedSym');
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.get(url, headers: _buildHeaders())
              : http.get(url, headers: _buildHeaders()))
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        _circuitBreakerUntil = null;
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map && data.containsKey('price') && data['price'] is num) {
          final p = (data['price'] as num).toDouble();
          if (p > 0) return p;
        }
      } else {
        await _handleAuthResponse(response);
      }
    } catch (e) {
      if (rethrowNetworkErrors && (e is SocketException || e is TimeoutException)) {
        rethrow;
      }
    }
    return null;
  }

  /// Fetch live price with granular diagnostics and reason breakdown via Python server proxy.
  ///
  /// Returns a Map containing:
  /// - `price`: double? (positive live price, or null if failed / nonpositive)
  /// - `httpStatus`: int? (HTTP response status code, or null on timeout/network error)
  /// - `reason`: String? (null on success, or one of: 'http_<code>', 'timeout', 'network', 'bad_body', 'nonpositive')
  /// - `ms`: int (elapsed request time in milliseconds)
  /// - `asOf`: int? (server epoch timestamp in seconds, if available)
  /// - `state`: String? (canonical market state e.g. 'LIVE', if available)
  /// - `source`: String? (upstream source e.g. 'binance', if available)
  static Future<Map<String, dynamic>> fetchPriceViaServerDetailed(
    String exchange,
    String symbol, {
    http.Client? client,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final sanitizedSym = symbol.replaceAll('/', '').replaceAll(' ', '');
      final url = Uri.parse('$effectiveBaseUrl/api/price/${exchange.toLowerCase()}/$sanitizedSym');
      final effectiveClient = client ?? httpClientForTesting;
      final response = effectiveClient != null
          ? await effectiveClient.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 8))
          : await http.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 8));

      sw.stop();
      final ms = sw.elapsedMilliseconds;

      if (response.statusCode != 200) {
        return {
          'price': null,
          'httpStatus': response.statusCode,
          'reason': 'http_${response.statusCode}',
          'ms': ms,
          'asOf': null,
          'state': null,
          'source': null,
        };
      }

      dynamic data;
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        return {
          'price': null,
          'httpStatus': response.statusCode,
          'reason': 'bad_body',
          'ms': ms,
          'asOf': null,
          'state': null,
          'source': null,
        };
      }

      if (data is! Map) {
        return {
          'price': null,
          'httpStatus': response.statusCode,
          'reason': 'bad_body',
          'ms': ms,
          'asOf': null,
          'state': null,
          'source': null,
        };
      }

      final asOfVal = data['asOf'];
      final int? asOf = (asOfVal is num)
          ? asOfVal.toInt()
          : (asOfVal is String ? int.tryParse(asOfVal) : null);
      final String? state = data['state']?.toString();
      final String? source = data['source']?.toString();

      final rawPrice = data['price'];
      if (rawPrice == null || rawPrice is! num) {
        return {
          'price': null,
          'httpStatus': response.statusCode,
          'reason': 'bad_body',
          'ms': ms,
          'asOf': asOf,
          'state': state,
          'source': source,
        };
      }

      final p = rawPrice.toDouble();
      if (p <= 0) {
        return {
          'price': null,
          'httpStatus': response.statusCode,
          'reason': 'nonpositive',
          'ms': ms,
          'asOf': asOf,
          'state': state,
          'source': source,
        };
      }

      return {
        'price': p,
        'httpStatus': 200,
        'reason': null,
        'ms': ms,
        'asOf': asOf,
        'state': state,
        'source': source,
      };
    } on TimeoutException {
      sw.stop();
      return {
        'price': null,
        'httpStatus': null,
        'reason': 'timeout',
        'ms': sw.elapsedMilliseconds,
        'asOf': null,
        'state': null,
        'source': null,
      };
    } catch (_) {
      sw.stop();
      return {
        'price': null,
        'httpStatus': null,
        'reason': 'network',
        'ms': sw.elapsedMilliseconds,
        'asOf': null,
        'state': null,
        'source': null,
      };
    }
  }

  /// Fetch full price details including market status, market_open, carried_over, etc.
  static Future<Map<String, dynamic>?> fetchPriceDetailsViaServer(String exchange, String symbol) async {
    if (!isServerAvailable) return null;
    try {
      final sanitizedSym = symbol.replaceAll('/', '').replaceAll(' ', '');
      final url = Uri.parse('$effectiveBaseUrl/api/price/${exchange.toLowerCase()}/$sanitizedSym');
      final response = await http.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        _circuitBreakerUntil = null;
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) {
          return data;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Fetch overall markets status (TSE schedule, open/closed, next_open, exchange_state_fa)
  static Future<Map<String, dynamic>?> fetchMarketsStatus() async {
    if (!isServerAvailable) return null;
    try {
      final url = Uri.parse('$effectiveBaseUrl/api/markets/status');
      final response = await http.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) {
          return data['markets'] as Map<String, dynamic>? ?? data;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Fetch complete market overview including TSE schedule and all items with states/prices
  static Future<Map<String, dynamic>?> fetchMarketsOverview() async {
    if (!isServerAvailable) return null;
    try {
      final url = Uri.parse('$effectiveBaseUrl/api/markets/status');
      final response = await http.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) {
          return data;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Run deep server-side diagnostics on a specific exchange & market symbol
  static Future<Map<String, dynamic>?> inspectMarketSource(String exchange, String symbol) async {
    try {
      final sanitizedSym = symbol.replaceAll('/', '').replaceAll(' ', '');
      final url = Uri.parse('$effectiveBaseUrl/api/debug/inspect/${exchange.toLowerCase()}/$sanitizedSym');
      final response = await http.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) return data;
      }
    } catch (e) {
      debugPrint('❌ Error running deep server inspection: $e');
    }
    return null;
  }

  /// Fetch recent server diagnostic logs
  static Future<List<Map<String, dynamic>>> fetchDebugLogs() async {
    try {
      final url = Uri.parse('$effectiveBaseUrl/api/debug/logs');
      final response = await http.get(url, headers: _buildHeaders()).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map && data.containsKey('logs') && data['logs'] is List) {
          return (data['logs'] as List).cast<Map<String, dynamic>>();
        }
      }
    } catch (e) {
      debugPrint('❌ Error fetching debug logs: $e');
    }
    return [];
  }

  /// Sends a test verification push notification from server to verify live mobile delivery
  static Future<Map<String, dynamic>> sendTestPush({String? customTitle, String? customBody}) async {
    try {
      final token = await FCMNotificationService.getFCMToken();
      final uri = Uri.parse('$effectiveBaseUrl/api/test/push').replace(
        queryParameters: {
          if (token.isNotEmpty) 'fcm_token': token,
          if (customTitle != null && customTitle.isNotEmpty) 'title': customTitle,
          if (customBody != null && customBody.isNotEmpty) 'body': customBody,
        },
      );
      final response = await http.get(uri, headers: _buildHeaders()).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) return data;
      }
      return {'success': false, 'error': _parseErrorMessage(response)};
    } catch (e) {
      debugPrint('❌ Error sending test push: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Dispatches a real test message to verify the user's Telegram Chat ID connection
  static Future<Map<String, dynamic>> sendTelegramTestAlert(String chatId) async {
    final cleanId = chatId.trim();
    if (cleanId.isEmpty) {
      debugPrint('⚠️ [Telegram Test] Chat ID is empty, aborted.');
      return {'success': false, 'error': 'شناسه چت آیدی خالی است (Chat ID is empty)'};
    }

    debugPrint('🚀 [Telegram Test] Initiating test alert for Chat ID: $cleanId');

    // 1. If server is available, try server endpoint first
    if (isServerAvailable) {
      try {
        final serverEndpoint = '$effectiveBaseUrl/api/telegram/test-message';
        debugPrint('🌐 [Telegram Test] Attempting via Python Server: $serverEndpoint');
        final response = await http.post(
          Uri.parse(serverEndpoint),
          headers: _buildHeaders(),
          body: jsonEncode({'chat_id': cleanId}),
        ).timeout(const Duration(seconds: 8));

        debugPrint('📥 [Telegram Test] Server response status: ${response.statusCode}, body: ${utf8.decode(response.bodyBytes)}');
        if (response.statusCode == 200) {
          try {
            final data = jsonDecode(utf8.decode(response.bodyBytes));
            if (data is Map && data['status'] == 'error') {
              final detail = data['detail'] ?? 'خطای تلگرام';


              debugPrint('⚠️ [Telegram Test] Server returned business error: $detail');
              return {'success': false, 'error': 'خطای سرور تلگرام: $detail'};
            }
          } catch (_) {}
          debugPrint('✅ [Telegram Test] Server successfully dispatched Telegram test message.');
          return {'success': true, 'message': 'پیام تست با موفقیت توسط سرور به تلگرام ارسال شد.'};
        } else {
          debugPrint('⚠️ [Telegram Test] Server returned error ${response.statusCode}: ${utf8.decode(response.bodyBytes)}');
          try {
            final data = jsonDecode(utf8.decode(response.bodyBytes));
            if (data is Map && data['detail'] != null) {
              return {'success': false, 'error': data['detail'].toString()};
            }
          } catch (_) {}
        }
      } catch (e) {
        debugPrint('⚠️ [Telegram Test] Python Server dispatch failed/timeout: $e');
      }
    } else {
      debugPrint('ℹ️ [Telegram Test] Server unavailable or circuit breaker active.');
    }

    return {'success': false, 'error': 'سرور در دسترس نیست؛ لطفاً بعداً دوباره تلاش کنید.'};
  }

  /// Persist user's Telegram Chat ID and connection state on the server
  static Future<bool> saveUserTelegramStatus({
    required String userId,
    required String? chatId,
    bool isConnected = true,
    String? language,
    bool? eventsNotificationEnabled,
    bool? eventsTelegramEnabled,
    bool? eventsCryptoEnabled,
    bool? eventsMacroEnabled,
    bool? eventsEnergyEnabled,
    bool? eventsStocksEnabled,
    bool? eventsIranEnabled,
    bool? iranMarketsEnabled,
  }) async {
    if (!isServerAvailable || userId.trim().isEmpty) return false;
    try {
      final cleanUser = userId.trim().toLowerCase();
      final url = Uri.parse('$effectiveBaseUrl/api/user/$cleanUser/telegram');
      final payload = <String, dynamic>{
        'is_connected': isConnected,
      };
      if (chatId != null) {
        payload['chat_id'] = chatId;
      }
      if (language != null && language.trim().isNotEmpty) {
        payload['language'] = language.trim().toLowerCase();
      }
      if (eventsNotificationEnabled != null) {
        payload['events_notification_enabled'] = eventsNotificationEnabled;
      }
      if (eventsTelegramEnabled != null) {
        payload['events_telegram_enabled'] = eventsTelegramEnabled;
      }
      if (eventsCryptoEnabled != null) {
        payload['events_crypto_enabled'] = eventsCryptoEnabled;
      }
      if (eventsMacroEnabled != null) {
        payload['events_macro_enabled'] = eventsMacroEnabled;
      }
      if (eventsEnergyEnabled != null) {
        payload['events_energy_enabled'] = eventsEnergyEnabled;
      }
      if (eventsStocksEnabled != null) {
        payload['events_stocks_enabled'] = eventsStocksEnabled;
      }
      if (eventsIranEnabled != null) {
        payload['events_iran_enabled'] = eventsIranEnabled;
      }
      if (iranMarketsEnabled != null) {
        payload['iran_markets_enabled'] = iranMarketsEnabled;
      }
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.post(url, headers: _buildHeaders(), body: jsonEncode(payload))
              : http.post(url, headers: _buildHeaders(), body: jsonEncode(payload)))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) {
        await _handleAuthResponse(response);
      }
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('⚠️ Error saving user Telegram status: $e');
      return false;
    }
  }

  /// Retrieve user's saved Telegram Chat ID and connection state from the server
  static Future<Map<String, dynamic>?> fetchUserTelegramStatus(String userId) async {
    if (!isServerAvailable || userId.trim().isEmpty) return null;
    try {
      final cleanUser = userId.trim().toLowerCase();
      final url = Uri.parse('$effectiveBaseUrl/api/user/$cleanUser/telegram');
      final client = httpClientForTesting;
      final response = await (client != null
              ? client.get(url, headers: _buildHeaders())
              : http.get(url, headers: _buildHeaders()))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) {
          return data;
        }
      } else {
        await _handleAuthResponse(response);
      }
    } catch (e) {
      debugPrint('⚠️ Error fetching user Telegram status: $e');
    }
    return null;
  }
}
