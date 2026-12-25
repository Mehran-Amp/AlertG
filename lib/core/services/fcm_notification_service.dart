import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../features/notifications/services/notification_service.dart';
import '../../features/notifications/background/background_service_manager.dart';
import '../../features/notifications/models/alert_dispatch_result.dart';
import '../../features/notifications/models/notification_log.dart';
import '../../features/notifications/repositories/notification_repository.dart';
import '../../features/notifications/utils/notification_banner_presenter.dart';
import '../../features/settings/models/app_settings.dart';
import 'auth_service.dart';
import 'delivery_ack_service.dart';
import 'server_alert_service.dart';
import 'service_logger.dart';
import 'tts_service.dart';

/// Stable Android notification id derived from the server alert id, so a
/// repeated push for the same rule REPLACES its banner instead of stacking.
/// Never collides with the foreground-service notification (777).
// ignore: unused_element
int _notificationIdFor(RemoteMessage m, String alertId) {
  final seed = alertId.isNotEmpty ? alertId : (m.messageId ?? m.hashCode.toString());
  final id = seed.hashCode & 0x7FFFFFFF;
  return id == 777 ? 778 : id;
}

bool _parseFcmBool(dynamic raw, {required bool defaultValue}) {
  if (raw == null) return defaultValue;
  if (raw is bool) return raw;
  final normalized = raw.toString().trim().toLowerCase();
  if (normalized.isEmpty) return defaultValue;
  if (normalized == 'false' ||
      normalized == '0' ||
      normalized == 'no' ||
      normalized == 'off') {
    return false;
  }
  if (normalized == 'true' ||
      normalized == '1' ||
      normalized == 'yes' ||
      normalized == 'on') {
    return true;
  }
  return defaultValue;
}

/// Builds clear Persian TTS speech for Iranian Bourse (`tsetmc`) pushes so queue,
/// volume, and price alerts speak the Persian symbol name and Rial/share unit instead
/// of spelling out the 17-digit instrument ID in dollars.
@visibleForTesting
String buildBourseAlertSpeech(
  Map<String, dynamic> d, {
  String? effectiveTitle,
  String? effectiveBody,
}) {
  final rawName = ((d['name'] as String?) ?? '').trim();
  final rawTicker = ((d['ticker'] as String?) ?? '').trim();
  final label = rawName.isNotEmpty
      ? rawName
      : (rawTicker.isNotEmpty ? rawTicker : 'نماد بورس');
  final ctype = ((d['condition_type'] as String?) ?? '').trim();
  final note = ((d['note'] as String?) ?? '').trim();
  final priceVal = double.tryParse(((d['price'] as String?) ?? '').trim());
  final priceText = (priceVal != null && priceVal > 0) ? '${priceVal.round()} ریال' : '';
  final volVal = double.tryParse(((d['volume'] as String?) ?? '').trim());
  final volText = (volVal != null && volVal > 0) ? '${volVal.round()} سهم' : '';

  final String base;
  if (ctype == 'queueBuy') {
    base = priceText.isNotEmpty
        ? 'هشدار صف خرید $label در قیمت $priceText'
        : 'هشدار صف خرید $label';
  } else if (ctype == 'queueSell') {
    base = priceText.isNotEmpty
        ? 'هشدار صف فروش $label در قیمت $priceText'
        : 'هشدار صف فروش $label';
  } else if (ctype == 'volumeAbove') {
    base = volText.isNotEmpty
        ? 'هشدار حجم معاملات $label به $volText رسید'
        : 'هشدار حجم معاملات $label فعال شد';
  } else if (priceText.isNotEmpty) {
    base = 'هشدار بورس $label در قیمت $priceText';
  } else if (effectiveTitle != null && effectiveTitle.trim().isNotEmpty) {
    base = effectiveTitle.trim();
  } else if (effectiveBody != null && effectiveBody.trim().isNotEmpty) {
    base = effectiveBody.trim();
  } else {
    base = 'هشدار بورس $label فعال شد';
  }

  return note.isNotEmpty ? '$base. $note' : base;
}

/// Shared central alert handling pipeline for both FCM push and WebSocket alerts.
/// Enforces cross-channel deduplication via [delivery_id] (Phase 4B-2).
Future<void> handleAlertDataMap(
    Map<String, dynamic> d, {
      String? title,
      String? body,
      required bool inApp,
      String source = 'fcm',
    }) async {
  final symbol = (d['symbol'] as String?) ?? '';
  final priceStr = (d['price'] as String?) ?? '';
  final alertId = (d['alert_id'] as String?) ?? '';
  final exchange = ((d['exchange'] as String?) ?? '').trim().toLowerCase();
  final effectiveTitle = title ?? (d['title'] as String?) ?? '';
  final effectiveBody = body ?? (d['body'] as String?) ?? '';
  final note = (d['note'] as String?) ?? '';
  final deliveryId = ((d['delivery_id'] as String?) ?? '').trim();

  await ServiceLogger.log(
    'alert.handle',
    'enter source=$source inApp=$inApp alert_id=$alertId delivery_id=$deliveryId symbol=$symbol tts_enabled=${d['tts_enabled']} sound_enabled=${d['sound_enabled']} vibration_enabled=${d['vibration_enabled']}',
  );

  // Reject ghost / empty pushes without real alert data.
  if (effectiveTitle.isEmpty && symbol.isEmpty && alertId.isEmpty) {
    debugPrint('ℹ️ [$source] Suppressed ghost alert without payload.');
    await ServiceLogger.log('alert.handle', 'suppressed ghost alert (no title/symbol/alert_id)');
    return;
  }

  // DEV-2: only update the FGS notification text when running in the UI
  // isolate (inApp=true). In the FCM background isolate `inApp` is false and
  // `FlutterBackgroundService()` is unavailable, so the call is skipped and
  // the FGS notification text is left as-is.
  if (inApp) {
    BackgroundServiceManager.updatePriceSource(isFromServer: true);
  }

  final double? parsedPrice = double.tryParse(priceStr);
  final String speechText;
  if (exchange == 'tsetmc') {
    speechText = buildBourseAlertSpeech(
      d,
      effectiveTitle: effectiveTitle,
      effectiveBody: effectiveBody,
    );
  } else if (symbol.isNotEmpty && parsedPrice != null && parsedPrice > 0) {
    speechText = TtsService.buildAlertSpeech(
      symbol: symbol,
      price: parsedPrice,
      customNote: note.isNotEmpty ? note : null,
    );
  } else {
    speechText = effectiveBody.isNotEmpty
        ? effectiveBody
        : (effectiveTitle.isNotEmpty ? effectiveTitle : 'هشدار قیمت دریافتی از سرور');
  }

  final ns = NotificationService();
  final bannerTitle = effectiveTitle.isNotEmpty ? effectiveTitle : '🚨 Price Alert';
  final incomingLog = _buildIncomingAlertLog(
    d,
    effectiveTitle: bannerTitle,
    effectiveBody: effectiveBody,
    parsedPrice: parsedPrice,
    source: source,
  );
  NotificationBannerPresenter.registerPendingLog(
    incomingLog,
    ruleUuid: alertId,
    rawTitle: bannerTitle,
  );
  debugPrint('🔍 [FCM] flash_enabled = ${d['flash_enabled']}');
  final masterSettingsMap = await loadMasterSettingsFromDisk();
  final masterSettings = AppSettings.fromJson(masterSettingsMap);
  final dirStr = (d['direction'] as String?)?.trim().toLowerCase();
  final ctype = (d['condition_type'] as String?)?.trim();
  final bool? trendIsUp = (dirStr == 'below' || ctype == 'queueSell')
      ? false
      : (dirStr == 'above' || ctype == 'queueBuy' ? true : null);
  final resolvedTrendSound = masterSettings.resolveTrendSound(isUpward: trendIsUp);

  final dispatch = await ns.enqueueCriticalAlert(
    // Use alert_id (stable per rule) for the notification id so repeated
    // pushes for the same alert REPLACE the banner instead of stacking.
    // delivery_id changes on every resend; using it would stack banners.
    id: alertId.isNotEmpty
        ? alertId.hashCode.abs()
        : (deliveryId.isNotEmpty ? deliveryId.hashCode.abs() : 7777),
    title: bannerTitle,
    body: effectiveBody,
    payload: alertId.isNotEmpty ? alertId : null,
    dedupeKey: deliveryId.isNotEmpty ? deliveryId : null,
    soundName: resolvedTrendSound,
    soundEnabled: _parseFcmBool(d['sound_enabled'], defaultValue: true),
    vibrationEnabled: _parseFcmBool(d['vibration_enabled'], defaultValue: true),
    flashEnabled: _parseFcmBool(d['flash_enabled'], defaultValue: false),
    ttsEnabled: _parseFcmBool(d['tts_enabled'], defaultValue: true),
    speechText: speechText,
    inAppFeedback: inApp,
    waitForSpeech: !inApp, // keep the background isolate alive while speaking
  );

  debugPrint('🔍 [FCM] flash_enabled = ${d['flash_enabled']}');
  await ServiceLogger.log(
    'alert.handle',
    'enqueueCriticalAlert done source=$source alert_id=$alertId delivery_id=$deliveryId result=$dispatch speechText="${speechText.length > 60 ? '${speechText.substring(0, 60)}...' : speechText}"',
  );

  // Phase 2 / 4 / NR1: ack the server only after the banner is really shown (or a
  // duplicate confirms it was already shown by another channel/isolate), and log
  // the real flush outcome (`acked`, `ack.timeout`, or `ack.deferred`).
  if ((dispatch == AlertDispatchResult.shown || dispatch == AlertDispatchResult.duplicate) &&
      deliveryId.isNotEmpty) {
    await FCMNotificationService.enqueueFlushAndLogAck(deliveryId, source: source);
  }

  // Persist shown server/push alerts into local Notification History so Bourse
  // (`tsetmc`), server crypto, and macro triggers appear alongside local alerts.
  if (dispatch == AlertDispatchResult.shown) {
    await _persistIncomingAlertToHistory(incomingLog);
  }
}

NotificationLog _buildIncomingAlertLog(
  Map<String, dynamic> d, {
  required String effectiveTitle,
  required String effectiveBody,
  required double? parsedPrice,
  required String source,
}) {
  final alertId = (d['alert_id'] as String?)?.trim() ?? '';
  final deliveryId = (d['delivery_id'] as String?)?.trim() ?? '';
  final exchange = (d['exchange'] as String?)?.trim() ?? '';
  final rawSymbol = ((d['market_symbol'] as String?)?.trim().isNotEmpty == true)
      ? (d['market_symbol'] as String).trim()
      : ((d['symbol'] as String?)?.trim() ?? '');
  final ticker = (d['ticker'] as String?)?.trim();
  final name = (d['name'] as String?)?.trim();
  final note = (d['note'] as String?)?.trim();
  final ctype = (d['condition_type'] as String?)?.trim();
  final unit = ((d['counter_currency'] as String?)?.trim().isNotEmpty == true)
      ? (d['counter_currency'] as String).trim()
      : (d['unit'] as String?)?.trim();
  final dirStr = (d['direction'] as String?)?.trim().toLowerCase();
  final bool? isUp = dirStr == 'above' ? true : (dirStr == 'below' ? false : null);

  final prevPrice = double.tryParse(((d['previous_price'] as String?) ?? '').trim());
  final basePrice = double.tryParse(((d['baseline_price'] as String?) ?? '').trim());
  final targetVal = double.tryParse(((d['target_value'] as String?) ?? '').trim()) ??
      double.tryParse(((d['delta_absolute'] as String?) ?? '').trim());
  final triggerPct = double.tryParse(((d['percent'] as String?) ?? '').trim());
  final volVal = double.tryParse(((d['volume'] as String?) ?? '').trim());

  return NotificationLog(
    uuid: deliveryId.isNotEmpty
        ? 'push_$deliveryId'
        : 'push_${alertId.isNotEmpty ? alertId : 'evt'}_${DateTime.now().microsecondsSinceEpoch}',
    ruleUuid: alertId,
    exchangeId: exchange.isNotEmpty ? exchange : ((d['nature'] == 'macro') ? 'macro' : 'server'),
    marketSymbol: rawSymbol,
    title: effectiveTitle,
    message: effectiveBody,
    triggeredPrice: parsedPrice ?? 0.0,
    previousPrice: prevPrice,
    customNote: (note != null && note.isNotEmpty) ? note : null,
    conditionType: (ctype != null && ctype.isNotEmpty) ? ctype : null,
    timestamp: DateTime.now(),
    displayName: (name != null && name.isNotEmpty) ? name : null,
    ticker: (ticker != null && ticker.isNotEmpty) ? ticker : null,
    counterCurrency: (unit != null && unit.isNotEmpty) ? unit : null,
    targetValue: targetVal,
    baselinePrice: basePrice,
    triggerPercent: triggerPct,
    triggeredVolume: volVal,
    isUpward: isUp,
    sourceChannel: source,
    deliveryId: deliveryId.isNotEmpty ? deliveryId : null,
  );
}

Future<void> _persistIncomingAlertToHistory(NotificationLog log) async {
  try {
    final sharedRepo = FCMNotificationService.sharedNotificationRepository;
    if (sharedRepo != null) {
      await sharedRepo.saveLog(log);
      return;
    }

    String? dirPath = FCMNotificationService._storageDir;
    if (dirPath == null || dirPath.isEmpty) {
      dirPath = (await getApplicationDocumentsDirectory()).path;
    }
    final repo = NotificationRepository(dirPath);
    await repo.saveLog(log);
  } catch (e, st) {
    await ServiceLogger.logError('alert.historySave', e, st);
  }
}

/// Shared by the background handler and the foreground listener.
/// [inApp] = true when the UI/service isolate is alive (extra sound/haptics ok).
Future<void> _handleIncomingAlert(RemoteMessage message, {required bool inApp}) async {
  await handleAlertDataMap(
    message.data,
    title: message.notification?.title,
    body: message.notification?.body,
    inApp: inApp,
    source: 'fcm',
  );
}

/// Top-level FCM background handler (runs in its own short-lived isolate).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('⚡ [FCM Background] ${message.messageId}');
  await ServiceLogger.log('fcm.bg', 'handler entered messageId=${message.messageId}');
  try {
    await Firebase.initializeApp();
    await ServiceLogger.log('fcm.bg', 'Firebase.initializeApp OK');
  } catch (e) {
    await ServiceLogger.log('fcm.bg', 'Firebase.initializeApp note: $e');
  }
  try {
    // Plugin + channels only. NO permissions, NO persistent notification 777.
    await NotificationService().initializeLight();
    await ServiceLogger.log('fcm.bg', 'initializeLight OK');
    try {
      await AuthService.instance.init();
    } catch (e, st) {
      await ServiceLogger.logError('fcm.bg.authInit', e, st);
    }
    try {
      await ServerAlertService.initialize();
    } catch (e, st) {
      await ServiceLogger.logError('fcm.bg.serverInit', e, st);
    }
    await _handleIncomingAlert(message, inApp: false);
  } catch (e, st) {
    debugPrint('⚠️ [FCM Background] handler error: $e');
    await ServiceLogger.logError('fcm.bg.handler', e, st);
  }
}

/// FCMNotificationService handles Firebase Cloud Messaging & device token.
class FCMNotificationService {
  static String? _cachedToken;
  static String? _storageDir;
  static bool _firebaseInitialized = false;
  static bool _handlersRegistered = false;
  static Timer? _retryTimer;
  static int _retryAttempts = 0;

  /// Returns true if the token is a genuine Google FCM token
  static bool isRealFCMToken(String? token) {
    if (token == null || token.trim().isEmpty) return false;
    final clean = token.trim();
    if (clean.startsWith('dev_') || clean.startsWith('device_token_')) return false;
    return clean.length >= 40;
  }

  /// Whether a verified Google FCM push token is actively available
  static bool get isRealFCMActive => isRealFCMToken(_cachedToken);

  /// Current cached token value (FCM or fallback)
  static String? get currentToken => _cachedToken;
  static String? get fcmToken => _cachedToken;

  /// Called whenever Google rotates or discovers a new token. Wire this to your alert sync so
  /// the server never keeps pushing to a dead token.
  static void Function(String token)? onTokenChanged;
  /// Shared NotificationRepository instance for the active isolate (UI or FGS)
  /// so incoming FCM/WebSocket triggers update listeners in real time.
  static NotificationRepository? sharedNotificationRepository;

  /// DEV-4c: test hook to bypass Firebase initialization in unit tests.
  @visibleForTesting
  static bool forceFirebaseInitializedForTesting = false;
  /// DEV-4c: test hook so tests can verify that onBackgroundMessage is
  /// actually registered (not just that initialize() does not throw).
  @visibleForTesting
  static Future<void> Function(Future<void> Function(RemoteMessage))? onBackgroundMessageRegisterOverride;
  /// NR1: Enqueues and flushes a delivery ACK using [DeliveryAckService.effectiveTimeout]
  /// and logs the real outcome (`acked`, `ack.timeout`, or `ack.deferred`). Never throws.
  @visibleForTesting
  static Future<DeliveryAckFlushResult> enqueueFlushAndLogAck(
    String deliveryId, {
    required String source,
  }) async {
    try {
      await DeliveryAckService.enqueueAck(deliveryId);
      final result = await DeliveryAckService.flush().timeout(
        DeliveryAckService.effectiveTimeout,
        onTimeout: () => const DeliveryAckFlushResult(
          sent: 0,
          remaining: 1,
          timedOut: true,
        ),
      );
      if (result.timedOut) {
        await ServiceLogger.log(
          'alert.ack',
          'ack.timeout delivery_id=$deliveryId source=$source sent=${result.sent} remaining=${result.remaining}',
        );
      } else if (result.allSent) {
        await ServiceLogger.log(
          'alert.ack',
          'acked delivery_id=$deliveryId source=$source sent=${result.sent}',
        );
      } else {
        await ServiceLogger.log(
          'alert.ack',
          'ack.deferred delivery_id=$deliveryId source=$source sent=${result.sent} remaining=${result.remaining}',
        );
      }
      return result;
    } catch (e, st) {
      await ServiceLogger.logError('alert.ack', e, st);
      await ServiceLogger.log(
        'alert.ack',
        'ack.deferred delivery_id=$deliveryId source=$source error=exception',
      );
      return const DeliveryAckFlushResult(sent: 0, remaining: 1);
    }
  }

  /// [requestPermission] must be false in the foreground-service isolate
  /// (no Activity there, and onBackgroundMessage cannot be called on background isolates).
  static Future<void> initialize({
    String? storageDirectoryPath,
    bool requestPermission = true,
    bool registerBackgroundHandler = true,
  }) async {
    _storageDir = storageDirectoryPath;
    if (_storageDir == null) {
      try {
        _storageDir = (await getApplicationDocumentsDirectory()).path;
      } catch (e, st) {
        await ServiceLogger.logError('fcm.initStorageDir', e, st);
      }
    }

    try {
      await Firebase.initializeApp();
      _firebaseInitialized = true;
    } catch (e) {
      _firebaseInitialized = Firebase.apps.isNotEmpty;
      debugPrint('ℹ️ Firebase Core init note: $e');
    }

    // DEV-4c: test hook to force _firebaseInitialized without a real Firebase app.
    if (forceFirebaseInitializedForTesting) {
      _firebaseInitialized = true;
    }

    if (_firebaseInitialized && !_handlersRegistered) {
      _handlersRegistered = true;

      // 1. onBackgroundMessage FIRST (does not require FirebaseMessaging.instance)
      // DEV-4b: register only in UI isolate; service isolate passes false.
      if (registerBackgroundHandler) {
        try {
          final register = onBackgroundMessageRegisterOverride ??
              FirebaseMessaging.onBackgroundMessage;
          register(firebaseMessagingBackgroundHandler);
        } catch (e) {
          debugPrint('⚠️ FCM onBackgroundMessage registration note: $e');
        }
      }

      // DEV-4c: in unit tests without a real Firebase app, skip the rest.
      if (forceFirebaseInitializedForTesting) {
        return;
      }

      final fcm = FirebaseMessaging.instance;

      try {
        await fcm.setAutoInitEnabled(true);
      } catch (e, st) {
        await ServiceLogger.logError('fcm.setAutoInitEnabled', e, st);
      }

      // 1. Listeners (onBackgroundMessage was already registered above):
      try {
        FirebaseMessaging.onMessage.listen((m) async {
          try {
            await _handleIncomingAlert(m, inApp: true);
          } catch (e) {
            debugPrint('⚠️ [FCM Foreground] handler error: $e');
          }
        });

        fcm.onTokenRefresh.listen((t) {
          _registerRefreshedToken(t);
          debugPrint('🔄 FCM token refreshed / discovered: ...${t.length > 6 ? t.substring(t.length - 6) : t}');
        });
      } catch (e) {
        debugPrint('⚠️ FCM listener registration error: $e');
      }

      // 2. Permission (UI isolate only)
      if (requestPermission) {
        try {
          await fcm.requestPermission(alert: true, badge: true, sound: true);
        } catch (e) {
          debugPrint('⚠️ FCM requestPermission error: $e');
        }
      }

      // 3. Token
      try {
        final token = await fcm.getToken().timeout(const Duration(seconds: 8));
        if (token != null && token.isNotEmpty) {
          await _registerRefreshedToken(token);
          debugPrint('✅ FCM Token successfully resolved: ...${token.length > 6 ? token.substring(token.length - 6) : token}');
          return;
        }
      } catch (e) {
        debugPrint('⚠️ Initial FCM token fetch failed, starting background retry: $e');
      }
    }

    // Fallback: cached token from disk or persistent device id
    if (_cachedToken == null) {
      final saved = await _loadTokenFromDisk();
      if (saved != null && saved.isNotEmpty) {
        _cachedToken = saved;
      } else {
        final newId = 'dev_${const Uuid().v4().replaceAll('-', '').substring(0, 16)}';
        _cachedToken = newId;
        await _saveTokenToDisk(newId);
      }
    }

    // If still on a fallback ID, keep retrying in the background until Google services respond!
    if (!isRealFCMToken(_cachedToken) && _firebaseInitialized) {
      _startBackgroundTokenRetry();
    }
  }

  /// Active retry loop to fetch real FCM token when Google Play Services reconnects
  static void _startBackgroundTokenRetry() {
    if (_retryTimer != null && _retryTimer!.isActive) return;
    _retryAttempts = 0;
    _retryTimer = Timer.periodic(const Duration(seconds: 12), (timer) async {
      _retryAttempts++;
      if (_retryAttempts > 25) {
        timer.cancel();
        return;
      }
      try {
        if (_firebaseInitialized) {
          final token = await FirebaseMessaging.instance
              .getToken()
              .timeout(const Duration(seconds: 6));
          if (token != null && token.isNotEmpty && isRealFCMToken(token)) {
            timer.cancel();
            await _registerRefreshedToken(token);
            debugPrint('🎯 [FCM Retry] Real token obtained after retry #$_retryAttempts: ...${token.substring(token.length - 6)}');
          }
        }
      } catch (e, st) {
        await ServiceLogger.logError('fcm.retryToken', e, st);
      }
    });
  }

  static void _stopBackgroundTokenRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  /// Shared registration path used by [FirebaseMessaging.onTokenRefresh],
  /// initial token resolution, and [rotateTokenAfterTransfer] (Phase X1).
  static Future<void> _registerRefreshedToken(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) return;
    _cachedToken = clean;
    await _saveTokenToDisk(clean);
    _stopBackgroundTokenRetry();
    onTokenChanged?.call(clean);
  }

  static Future<void> _saveTokenToDisk(String token) async {
    try {
      if (_storageDir != null) {
        File('$_storageDir/device_token.txt').writeAsStringSync(token, flush: true);
      }
    } catch (e, st) {
      await ServiceLogger.logError('fcm.saveTokenToDisk', e, st);
    }
  }

  static Future<String?> _loadTokenFromDisk() async {
    try {
      if (_storageDir != null) {
        final file = File('$_storageDir/device_token.txt');
        if (file.existsSync()) {
          final content = file.readAsStringSync().trim();
          if (content.isNotEmpty) return content;
        }
      }
    } catch (e, st) {
      await ServiceLogger.logError('fcm.loadTokenFromDisk', e, st);
    }
    return null;
  }

  /// Set or update real device FCM token manually.
  static Future<void> setCustomToken(String token) async {
    if (token.isNotEmpty) {
      _cachedToken = token.trim();
      await _saveTokenToDisk(_cachedToken!);
      if (isRealFCMToken(_cachedToken)) {
        _stopBackgroundTokenRetry();
        onTokenChanged?.call(_cachedToken!);
      }
    }
  }

  /// Current token (upgrades from `dev_` fallback to the real Google token,
  /// and syncs from `device_token.txt` if another isolate rotated the token).
  static Future<String> getFCMToken() async {
    final diskToken = await _loadTokenFromDisk();
    if (diskToken != null && diskToken.isNotEmpty && diskToken != _cachedToken) {
      _cachedToken = diskToken;
    }
    if (isRealFCMToken(_cachedToken)) {
      return _cachedToken!;
    }
    try {
      if (_firebaseInitialized) {
        final token = await FirebaseMessaging.instance
            .getToken()
            .timeout(const Duration(seconds: 4));
        if (token != null && token.isNotEmpty && isRealFCMToken(token)) {
          await _registerRefreshedToken(token);
          return token;
        }
      }
    } catch (e, st) {
      await ServiceLogger.logError('fcm.getFCMToken', e, st);
    }

    if (_cachedToken != null && _cachedToken!.isNotEmpty) return _cachedToken!;

    await initialize();
    return _cachedToken ?? 'dev_${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Phase X1: Test overrides for [rotateTokenAfterTransfer] so unit tests can
  /// verify `FirebaseMessaging.deleteToken()` and `FirebaseMessaging.getToken()`
  /// calls deterministically without a live Firebase app.
  @visibleForTesting
  static Future<void> Function()? deleteTokenOverrideForTesting;

  @visibleForTesting
  static Future<String?> Function()? getTokenOverrideForTesting;

  /// Phase X1: Invalidates the transferred FCM token on the source device
  /// (`FirebaseMessaging.deleteToken`), requests a fresh token (`getToken`),
  /// and registers it through the same [_registerRefreshedToken] path used by
  /// `onTokenRefresh`.
  static Future<String> rotateTokenAfterTransfer({
    String? storageDirectoryPath,
  }) async {
    _stopBackgroundTokenRetry();
    final previousToken = _cachedToken;
    final dirPath = storageDirectoryPath ?? _storageDir;
    if (dirPath != null) {
      _storageDir = dirPath;
      try {
        final f = File('$dirPath/device_token.txt');
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }

    String? freshToken;
    final hasTestingOverrides =
        deleteTokenOverrideForTesting != null || getTokenOverrideForTesting != null;
    if (hasTestingOverrides) {
      try {
        if (deleteTokenOverrideForTesting != null) {
          await deleteTokenOverrideForTesting!();
        }
        if (getTokenOverrideForTesting != null) {
          freshToken = await getTokenOverrideForTesting!();
        }
      } catch (e, st) {
        await ServiceLogger.logError('fcm.rotateTokenAfterTransfer.testHook', e, st);
      }
    } else if (_firebaseInitialized && !forceFirebaseInitializedForTesting) {
      try {
        final fcm = FirebaseMessaging.instance;
        await fcm.deleteToken().timeout(const Duration(seconds: 4));
        freshToken = await fcm.getToken().timeout(const Duration(seconds: 4));
      } catch (e, st) {
        await ServiceLogger.logError('fcm.rotateTokenAfterTransfer', e, st);
      }
    }

    if (freshToken == null ||
        freshToken.trim().isEmpty ||
        (!hasTestingOverrides && freshToken.trim() == previousToken)) {
      freshToken = 'dev_${const Uuid().v4().replaceAll('-', '').substring(0, 16)}';
    }
    final resolved = freshToken.trim();
    await _registerRefreshedToken(resolved);
    if (!isRealFCMToken(resolved) &&
        _firebaseInitialized &&
        !forceFirebaseInitializedForTesting) {
      _startBackgroundTokenRetry();
    }
    return resolved;
  }

  /// Phase D2: Resets the device FCM token on "Delete all my data":
  /// deletes the local `device_token.txt`, attempts `FirebaseMessaging.instance.deleteToken()`
  /// if Firebase is initialized, generates a fresh token, and saves it without triggering
  /// `onTokenChanged` sync of erased data.
  static Future<String> resetToken({String? storageDirectoryPath}) async {
    _stopBackgroundTokenRetry();
    final dirPath = storageDirectoryPath ?? _storageDir;
    if (dirPath != null) {
      _storageDir = dirPath;
      try {
        final f = File('$dirPath/device_token.txt');
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }

    String? freshToken;
    if (_firebaseInitialized && !forceFirebaseInitializedForTesting) {
      try {
        final fcm = FirebaseMessaging.instance;
        await fcm.deleteToken().timeout(const Duration(seconds: 4));
        freshToken = await fcm.getToken().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    if (freshToken == null || freshToken.trim().isEmpty) {
      freshToken = 'dev_${const Uuid().v4().replaceAll('-', '').substring(0, 16)}';
    }
    _cachedToken = freshToken.trim();
    await _saveTokenToDisk(_cachedToken!);
    return _cachedToken!;
  }

  /// Applies a token reset performed by another isolate (e.g. UI "Delete all my data")
  /// without firing [onTokenChanged] sync.
  static Future<void> applyExternalTokenReset([String? newToken]) async {
    _stopBackgroundTokenRetry();
    final trimmed = newToken?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      _cachedToken = trimmed;
      return;
    }
    _cachedToken = await _loadTokenFromDisk();
  }
}