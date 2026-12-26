import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/services/delivery_ack_service.dart';
import '../../../core/services/device_health_service.dart';
import '../../../core/services/fcm_notification_service.dart';
import '../../../core/services/native_widget_sync_service.dart';
import '../../../core/utils/format_utils.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/services/service_logger.dart';
import '../../../core/services/websocket_client_service.dart';
import '../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../alert_engine/scheduler/scheduler_service.dart';
import '../../exchanges/registry/exchange_catalog.dart';
import '../../exchanges/registry/exchange_registry.dart';
import '../../notifications/repositories/notification_repository.dart';
import '../../notifications/services/notification_service.dart';
import '../../settings/services/settings_service.dart';
import '../../settings/utils/quiet_hours.dart';
import 'persistent_notification_text.dart';

/// Configures Android 14+ Foreground Service
/// using a persistent background task to keep market monitoring alive 24/7
/// even when the app UI is closed by the user.
@pragma('vm:entry-point')
class BackgroundServiceManager {
  static const String notificationChannelId = 'anipricealert_foreground_service';
  static const int notificationId = 777;
  static bool _lastPriceFromServer = false;
  // Permanent-notification date style & app language (kept in sync across UI & service isolates).
  static String _calendarPref = PersistentNotificationText.prefAuto;
  static int _hijriOffset = 0;
  static String _lastLang = 'fa';
  static bool _persianDigits = true;
  static int _activeAlertCount = 0;
  static bool _isSilentMode = false;
  static ServiceInstance? _currentServiceInstance;

  /// Posts a sleek, minimal 2-line Android 14+ ongoing status pill notification on ID 777
  /// (header: app name + short alert count badge; title: status dot + date; no 3rd body line).
  static void _postMinimalForegroundPill({
    required String titleText,
    required String subText,
    required bool isSilentMode,
    required bool isFromServer,
  }) {
    if (kIsWeb) return;
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final Color accentColor = isSilentMode
          ? const Color(0xFFF59E0B)
          : (isFromServer ? const Color(0xFF10B981) : const Color(0xFFF97316));
      final androidDetails = AndroidNotificationDetails(
        notificationChannelId,
        'ANI PriceAlert Service',
        channelDescription: 'Permanent background monitoring',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        showWhen: false,
        silent: true,
        playSound: false,
        enableVibration: false,
        showProgress: false,
        onlyAlertOnce: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.service,
        color: accentColor,
        subText: subText,
      );
      plugin
          .show(
            notificationId,
            titleText,
            null,
            NotificationDetails(android: androidDetails),
          )
          .ignore();
    } catch (_) {}
  }

  /// Applies the permanent notification (777) using the ultra-minimal 2-line layout
  /// in the user's selected app language and calendar.
  /// The 10-second service tick and settings listeners call this so language,
  /// active alert count, silent mode, and midnight date rollovers stay in sync.
  static void _applyNotificationInfo({
    required bool isFromServer,
    String? lang,
    int? activeAlertCount,
    bool? isSilentMode,
    bool? persianDigits,
  }) {
    if (lang != null && lang.trim().isNotEmpty) {
      _lastLang = lang.trim();
    }
    if (activeAlertCount != null) {
      _activeAlertCount = activeAlertCount;
    }
    if (isSilentMode != null) {
      _isSilentMode = isSilentMode;
    }
    if (persianDigits != null) {
      _persianDigits = persianDigits;
    }

    final now = DateTime.now();
    final calendar = PersistentNotificationText.resolveCalendar(_calendarPref, _lastLang);
    final titleText = PersistentNotificationText.compactStatusTitle(
      now,
      calendar: calendar,
      lang: _lastLang,
      isFromServer: isFromServer,
      isSilentMode: _isSilentMode,
      hijriOffsetDays: _hijriOffset,
      persianDigits: _persianDigits,
    );
    final headerBadge = PersistentNotificationText.compactHeaderBadge(
      lang: _lastLang,
      activeAlertCount: _activeAlertCount,
      persianDigits: _persianDigits,
    );

    final service = _currentServiceInstance;
    if (service is AndroidServiceInstance) {
      try {
        service.setForegroundNotificationInfo(
          title: titleText,
          content: '',
        );
        _postMinimalForegroundPill(
          titleText: titleText,
          subText: headerBadge,
          isSilentMode: _isSilentMode,
          isFromServer: isFromServer,
        );
        ServiceLogger.log(
          'bg.notification',
          'notification 777 minimal 2-line applied: lang=$_lastLang, isFromServer=$isFromServer, badge="$headerBadge", title="$titleText"',
        ).ignore();
      } catch (e, st) {
        ServiceLogger.logError('applyNotificationInfo', e, st).ignore();
      }
    } else {
      // Also update notification 777 directly from UI isolate so language/calendar changes reflect instantaneously
      _postMinimalForegroundPill(
        titleText: titleText,
        subText: headerBadge,
        isSilentMode: _isSilentMode,
        isFromServer: isFromServer,
      );
    }
  }

  /// Public helper to update foreground persistent notification text.
  static void setNotificationText(
    bool isFromServer, [
    String? lang,
    int? activeAlertCount,
    bool? isSilentMode,
    bool? persianDigits,
  ]) {
    _applyNotificationInfo(
      isFromServer: isFromServer,
      lang: lang ?? _lastLang,
      activeAlertCount: activeAlertCount,
      isSilentMode: isSilentMode,
      persianDigits: persianDigits,
    );
  }

  /// Updates foreground persistent notification text with current price source.
  static void updatePriceSource({required bool isFromServer, String? lang}) {
    _lastPriceFromServer = isFromServer;
    final effectiveLang = (lang != null && lang.trim().isNotEmpty) ? lang.trim() : _lastLang;

    // 1. Direct application if running inside the background service isolate
    if (_currentServiceInstance != null) {
      _applyNotificationInfo(isFromServer: isFromServer, lang: effectiveLang);
      return;
    }

    // 2. Inter-isolate event dispatch if called from main UI isolate
    try {
      final service = FlutterBackgroundService();
      service.invoke('updatePriceSource', {
        'source': isFromServer ? 'fcm' : 'local',
        if (lang != null && lang.trim().isNotEmpty) 'lang': lang.trim(),
      });
      ServiceLogger.log(
        'bg.notification',
        'updatePriceSource dispatched from UI isolate: isServer=$isFromServer',
      ).ignore();
    } catch (e, st) {
      ServiceLogger.logError('updatePriceSource', e, st).ignore();
    }
  }

  /// Called from the UI isolate when the user changes the notification calendar
  /// (or the Hijri day adjustment) in Settings.
  static void updateCalendarPref({
    required String calendar,
    required int hijriOffsetDays,
    String? lang,
  }) {
    final pref = PersistentNotificationText.sanitizePref(calendar);
    final offset = hijriOffsetDays.clamp(-1, 1).toInt();
    _calendarPref = pref;
    _hijriOffset = offset;
    if (lang != null && lang.trim().isNotEmpty) {
      _lastLang = lang.trim();
    }

    // Running inside the background-service isolate: apply directly.
    if (_currentServiceInstance != null) {
      _applyNotificationInfo(isFromServer: _lastPriceFromServer, lang: _lastLang);
      return;
    }

    // Update notification 777 immediately from UI isolate and notify service isolate.
    _applyNotificationInfo(isFromServer: _lastPriceFromServer, lang: _lastLang);
    try {
      FlutterBackgroundService().invoke('updateCalendarPref', {
        'calendar': pref,
        'hijriOffset': offset,
        'lang': _lastLang,
      });
    } catch (e, st) {
      ServiceLogger.logError('updateCalendarPref', e, st).ignore();
    }
  }

  /// Keeps the background service isolate's cached widget theme, plan lock, calendar, language & digit mode synchronized
  /// whenever the user changes Dark/Light palette, subscription plan, language, or Persian digits in the UI isolate.
  static void updateWidgetTheme({
    required bool isDark,
    bool? widgetLocked,
    bool? persianDigits,
    String? calendarPref,
    int? hijriOffsetDays,
    bool? showSecondaryCalendars,
    bool? showDateTime,
    String? lang,
    bool? isSilentMode,
  }) {
    if (calendarPref != null) {
      _calendarPref = PersistentNotificationText.sanitizePref(calendarPref);
    }
    if (hijriOffsetDays != null) {
      _hijriOffset = hijriOffsetDays.clamp(-1, 1).toInt();
    }
    if (lang != null && lang.trim().isNotEmpty) {
      _lastLang = lang.trim();
    }
    if (persianDigits != null) {
      _persianDigits = persianDigits;
    }
    if (isSilentMode != null) {
      _isSilentMode = isSilentMode;
    }

    if (_currentServiceInstance != null) {
      NativeWidgetSyncService.setCachedDarkTheme(isDark);
      if (widgetLocked != null) {
        NativeWidgetSyncService.setCachedWidgetLocked(widgetLocked);
      }
      if (persianDigits != null) {
        NativeWidgetSyncService.setCachedPersianPriceDigits(persianDigits);
        FormatUtils.configurePriceDigits(
          lang: lang ?? _lastLang,
          enabled: persianDigits,
        );
      }
      if (calendarPref != null ||
          hijriOffsetDays != null ||
          showSecondaryCalendars != null ||
          showDateTime != null ||
          lang != null) {
        NativeWidgetSyncService.setCachedCalendarPref(
          calendarPref ?? NativeWidgetSyncService.currentCalendarPref,
          hijriOffsetDays ?? NativeWidgetSyncService.currentHijriOffsetDays,
          showSecondaryCalendars: showSecondaryCalendars ??
              NativeWidgetSyncService.currentShowSecondaryCalendars,
          showDateTime:
              showDateTime ?? NativeWidgetSyncService.currentShowDateTime,
          lang: lang ?? _lastLang,
        );
      }
      _applyNotificationInfo(
        isFromServer: _lastPriceFromServer,
        lang: _lastLang,
        persianDigits: _persianDigits,
        isSilentMode: _isSilentMode,
      );
      return;
    }

    // Immediate UI-isolate update of persistent notification 777 so user sees the new language/calendar with zero delay
    _applyNotificationInfo(
      isFromServer: _lastPriceFromServer,
      lang: _lastLang,
      persianDigits: _persianDigits,
      isSilentMode: _isSilentMode,
    );
    try {
      FlutterBackgroundService().invoke('updateWidgetTheme', {
        'isDark': isDark,
        if (widgetLocked != null) 'widgetLocked': widgetLocked,
        if (persianDigits != null) 'persianDigits': persianDigits,
        if (calendarPref != null) 'calendarPref': calendarPref,
        if (hijriOffsetDays != null) 'hijriOffsetDays': hijriOffsetDays,
        if (showSecondaryCalendars != null)
          'showSecondaryCalendars': showSecondaryCalendars,
        if (showDateTime != null) 'showDateTime': showDateTime,
        if (lang != null) 'lang': lang,
        if (isSilentMode != null) 'isSilentMode': isSilentMode,
      });
    } catch (_) {}
  }

  /// Called from the UI isolate after "Delete All My Data" wipes local files
  /// and rotates the FCM token, so the separate background service isolate
  /// immediately drops stale in-memory alerts, logs, token, pending sync state,
  /// WebSocket connection, and native widget state without resurrecting them.
  static void notifyLocalDataWiped({String? newFcmToken}) {
    _lastPriceFromServer = false;
    _calendarPref = PersistentNotificationText.prefAuto;
    _hijriOffset = 0;
    _lastLang = 'fa';
    _persianDigits = true;
    _activeAlertCount = 0;
    _isSilentMode = false;

    if (_currentServiceInstance != null) {
      unawaited(ServerAlertService.clearPendingSyncStateForReset());
      unawaited(FCMNotificationService.applyExternalTokenReset(newFcmToken));
      WebSocketClientService.stop();
      return;
    }

    try {
      FlutterBackgroundService().invoke('resetAllData', {
        if (newFcmToken != null && newFcmToken.isNotEmpty) 'fcmToken': newFcmToken,
      });
      ServiceLogger.log(
        'bg.reset',
        'resetAllData dispatched from UI isolate',
      ).ignore();
    } catch (e, st) {
      ServiceLogger.logError('notifyLocalDataWiped', e, st).ignore();
    }
  }

  static Future<void> initializeService() async {
    if (kIsWeb) return;

    try {
      final service = FlutterBackgroundService();

      const AndroidNotificationChannel channel = AndroidNotificationChannel(
        notificationChannelId,
        'ANI PriceAlert Service',
        description: 'Permanent background monitoring',
        importance: Importance.low,
        playSound: false,
        enableVibration: false,
        showBadge: false,
      );

      final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
          FlutterLocalNotificationsPlugin();

      try {
        await flutterLocalNotificationsPlugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(channel);
      } catch (e, st) {
        await ServiceLogger.logError('initializeService.createChannel', e, st);
      }

      try {
        await service.configure(
          androidConfiguration: AndroidConfiguration(
            onStart: onBackgroundServiceStart,
            autoStart: true,
            autoStartOnBoot: true,
            isForegroundMode: true,
            notificationChannelId: notificationChannelId,
            // Replaced within moments by _applyNotificationInfo() once the
            // service isolate starts (no disk I/O is allowed before that).
            initialNotificationTitle: PersistentNotificationText.compactStatusTitle(
              DateTime.now(),
              calendar: NotificationCalendar.gregorian,
              lang: 'en',
              isFromServer: false,
            ),
            initialNotificationContent: '',
            foregroundServiceNotificationId: notificationId,
          ),
          iosConfiguration: IosConfiguration(
            autoStart: true,
            onForeground: onBackgroundServiceStart,
            onBackground: onIosBackground,
          ),
        );
      } catch (e, st) {
        await ServiceLogger.logError('initializeService.configure', e, st);
        return;
      }

      try {
        final isRunning = await service.isRunning();
        if (!isRunning) {
          await service.startService();
          await ServiceLogger.log('initializeService', 'service.startService() called');
        }
      } catch (e, st) {
        await ServiceLogger.logError('initializeService.startService', e, st);
      }
    } catch (e, st) {
      await ServiceLogger.logError('initializeService.outer', e, st);
    }
  }

  /// Initializes [AuthService.instance] in the background isolate and binds
  /// [settingsService] so sign-out / `401 session_invalid` clears display
  /// `settings.userEmail` on disk as well.
  @visibleForTesting
  static Future<void> initBackgroundAuth(
    SettingsService settingsService, {
    AuthService? authService,
  }) async {
    final target = authService ?? AuthService.instance;
    target.bindSettingsService(settingsService);
    await target.init();
  }

  @pragma('vm:entry-point')
  static Future<bool> onIosBackground(ServiceInstance service) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await AuthService.instance.init();
    } catch (_) {}
    return true;
  }

  @pragma('vm:entry-point')
  static void onBackgroundServiceStart(ServiceInstance service) async {
    DartPluginRegistrant.ensureInitialized();
    _currentServiceInstance = service;
    final serviceStartTime = DateTime.now();
    // FIX-6b: no disk I/O before setAsForegroundService(). The lifecycle log
    // is written after startForeground succeeds, without await.

    JsonAlertRuleRepository? resetAlertRepo;
    NotificationRepository? resetNotifRepo;
    SettingsService? resetSettingsService;
    bool pendingResetAfterInit = false;
    String? pendingResetToken;

    Future<void> applyIsolateDataReset(String? newFcmToken) async {
      await ServerAlertService.clearPendingSyncStateForReset();
      try {
        await AuthService.instance.clear();
      } catch (_) {}
      await resetAlertRepo?.clearInMemoryOnly();
      await resetNotifRepo?.load();
      await resetSettingsService?.load();
      final lang = resetSettingsService?.settings.language ?? 'fa';
      _calendarPref = PersistentNotificationText.sanitizePref(
        resetSettingsService?.settings.notificationCalendar ??
            PersistentNotificationText.prefAuto,
      );
      _hijriOffset =
          (resetSettingsService?.settings.hijriOffsetDays ?? 0).clamp(-1, 1).toInt();
      _lastPriceFromServer = false;
      _applyNotificationInfo(isFromServer: false, lang: lang);
      await FCMNotificationService.applyExternalTokenReset(newFcmToken);
      WebSocketClientService.stop();
      await NativeWidgetSyncService.syncAlerts(
        const [],
        themePalette: resetSettingsService?.settings.themePalette,
        subscriptionTier: resetSettingsService?.settings.effectiveSubscriptionTier,
        persianDigits: resetSettingsService?.settings.usePersianPriceDigits,
        calendarPref: resetSettingsService?.settings.notificationCalendar,
        hijriOffsetDays: resetSettingsService?.settings.hijriOffsetDays,
        lang: lang,
      );
    }

    service.on('resetAllData').listen((event) async {
      final token = event?['fcmToken'] as String?;
      if (resetAlertRepo == null ||
          resetNotifRepo == null ||
          resetSettingsService == null) {
        pendingResetAfterInit = true;
        pendingResetToken = token;
        await ServerAlertService.clearPendingSyncStateForReset();
        await FCMNotificationService.applyExternalTokenReset(token);
        WebSocketClientService.stop();
        return;
      }
      try {
        await applyIsolateDataReset(token);
        await ServiceLogger.log(
          'bg.reset',
          'background isolate wiped in-memory state after Delete All Data',
        );
      } catch (e, st) {
        await ServiceLogger.logError('bg.resetAllData', e, st);
      }
    });

    if (service is AndroidServiceInstance) {
      service.on('setAsForeground').listen((event) {
        try {
          service.setAsForegroundService();
        } catch (e, st) {
          ServiceLogger.logError('setAsForeground', e, st).ignore();
        }
      });

      service.on('setAsBackground').listen((event) {
        try {
          service.setAsBackgroundService();
        } catch (e, st) {
          ServiceLogger.logError('setAsBackground', e, st).ignore();
        }
      });

      service.on('updateCalendarPref').listen((event) {
        if (event != null) {
          _calendarPref = PersistentNotificationText.sanitizePref(event['calendar'] as String?);
          final off = event['hijriOffset'];
          _hijriOffset = off is num ? off.toInt().clamp(-1, 1).toInt() : 0;
          final eventLang = event['lang'] as String?;
          if (eventLang != null && eventLang.trim().isNotEmpty) {
            _lastLang = eventLang.trim();
          }
          NativeWidgetSyncService.setCachedCalendarPref(_calendarPref, _hijriOffset, lang: _lastLang);
          _applyNotificationInfo(isFromServer: _lastPriceFromServer, lang: _lastLang);
        }
      });

      service.on('updatePriceSource').listen((event) {
        if (event != null) {
          final isServer = event['source'] == 'fcm';
          final eventLang = event['lang'] as String?;
          if (eventLang != null && eventLang.trim().isNotEmpty) {
            _lastLang = eventLang.trim();
          }
          _lastPriceFromServer = isServer;
          _applyNotificationInfo(isFromServer: isServer, lang: _lastLang);
        }
      });

      service.on('updateWidgetTheme').listen((event) {
        if (event != null) {
          if (event['isDark'] is bool) {
            NativeWidgetSyncService.setCachedDarkTheme(event['isDark'] as bool);
          }
          if (event['widgetLocked'] is bool) {
            NativeWidgetSyncService.setCachedWidgetLocked(
              event['widgetLocked'] as bool,
            );
          }
          final eventLang = event['lang'] as String?;
          if (eventLang != null && eventLang.trim().isNotEmpty) {
            _lastLang = eventLang.trim();
          }
          if (event['persianDigits'] is bool) {
            final enabled = event['persianDigits'] as bool;
            _persianDigits = enabled;
            NativeWidgetSyncService.setCachedPersianPriceDigits(enabled);
            FormatUtils.configurePriceDigits(
              lang: _lastLang,
              enabled: enabled,
            );
          }
          if (event['calendarPref'] is String) {
            _calendarPref = PersistentNotificationText.sanitizePref(
              event['calendarPref'] as String?,
            );
          }
          if (event['hijriOffsetDays'] is num) {
            _hijriOffset = (event['hijriOffsetDays'] as num).toInt().clamp(-1, 1).toInt();
          }
          if (event['isSilentMode'] is bool) {
            _isSilentMode = event['isSilentMode'] as bool;
          }
          final showSecondary = event['showSecondaryCalendars'] is bool
              ? event['showSecondaryCalendars'] as bool
              : null;
          final showDateTime = event['showDateTime'] is bool
              ? event['showDateTime'] as bool
              : null;
          if (event['calendarPref'] is String ||
              event['hijriOffsetDays'] is num ||
              showSecondary != null ||
              showDateTime != null ||
              eventLang != null) {
            NativeWidgetSyncService.setCachedCalendarPref(
              _calendarPref,
              _hijriOffset,
              showSecondaryCalendars: showSecondary,
              showDateTime: showDateTime,
              lang: _lastLang,
            );
          }
          _applyNotificationInfo(
            isFromServer: _lastPriceFromServer,
            lang: _lastLang,
            persianDigits: _persianDigits,
            isSilentMode: _isSilentMode,
          );
        }
      });

      try {
        service.setAsForegroundService();
        _applyNotificationInfo(isFromServer: false, lang: _lastLang);
        // FIX-6b: log fgs.lifecycle (started + foreground OK) AFTER
        // startForeground succeeds, without await, so no disk I/O blocks
        // the Android FGS deadline.
        ServiceLogger.log(
          'fgs.lifecycle',
          'service started + setAsForegroundService OK '
              '(type: dataSync, started_at: ${serviceStartTime.toIso8601String()})',
        ).ignore();
      } catch (e, st) {
        ServiceLogger.log(
          'fgs.lifecycle',
          'setAsForegroundService() FAILED: $e',
        ).ignore();
        ServiceLogger.logError('onBackgroundServiceStart.foreground', e, st).ignore();
      }
      
    }

    // Each init step has its own try/catch and its own log line.
    // The scheduler MUST start even if FCM or ServerAlertService fail.
    final notificationService = NotificationService();
    try {
      await notificationService.initializeLight();
      await ServiceLogger.log('init', 'notificationService.initializeLight OK');
    } catch (e, st) {
      await ServiceLogger.logError('init.notificationService', e, st);
    }

    Directory? dir;
    try {
      dir = await getApplicationDocumentsDirectory();
      await ServiceLogger.log('init', 'documents dir: ${dir.path}');
    } catch (e, st) {
      await ServiceLogger.logError('init.documentsDir', e, st);
      return;
    }

    final alertRuleRepository = JsonAlertRuleRepository(dir.path);
    resetAlertRepo = alertRuleRepository;
    try {
      await alertRuleRepository.load();
      _activeAlertCount = alertRuleRepository.allRules.where((r) => r.isActive).length;
      await ServiceLogger.log(
          'init', 'alertRuleRepository.load OK (${alertRuleRepository.allRules.length} rules)');
    } catch (e, st) {
      await ServiceLogger.logError('init.alertRuleRepository', e, st);
    }

    final notificationRepository = NotificationRepository(dir.path);
    resetNotifRepo = notificationRepository;
    try {
      await notificationRepository.load();
      FCMNotificationService.sharedNotificationRepository ??= notificationRepository;
      await ServiceLogger.log('init', 'notificationRepository.load OK');
    } catch (e, st) {
      await ServiceLogger.logError('init.notificationRepository', e, st);
    }

    final settingsService = SettingsService(dir.path);
    resetSettingsService = settingsService;
    try {
      await settingsService.load();
      await ServiceLogger.log('init', 'settingsService.load OK');
      // Pick up the saved calendar style, language, and silent mode right away.
      _calendarPref = PersistentNotificationText.sanitizePref(
          settingsService.settings.notificationCalendar);
      _hijriOffset = settingsService.settings.hijriOffsetDays.clamp(-1, 1).toInt();
      _lastLang = settingsService.settings.language;
      _persianDigits = settingsService.settings.usePersianPriceDigits;
      _isSilentMode = isSilentNow(settingsService.settings, DateTime.now());
      _applyNotificationInfo(
        isFromServer: _lastPriceFromServer,
        lang: _lastLang,
        activeAlertCount: _activeAlertCount,
        isSilentMode: _isSilentMode,
        persianDigits: _persianDigits,
      );
    } catch (e, st) {
      await ServiceLogger.logError('init.settingsService', e, st);
    }

    try {
      await initBackgroundAuth(settingsService);
      await ServiceLogger.log(
        'init',
        'AuthService.instance.init OK (signedIn=${AuthService.instance.isSignedIn})',
      );
    } catch (e, st) {
      await ServiceLogger.logError('init.authService', e, st);
    }

    try {
      await ServerAlertService.initialize();
      await ServiceLogger.log('init', 'ServerAlertService.initialize OK');
    } catch (e, st) {
      await ServiceLogger.logError('init.serverAlertService', e, st);
    }

    try {
      FCMNotificationService.onTokenChanged = (newToken) async {
        if (alertRuleRepository.allRules.isNotEmpty) {
          try {
            await AuthService.instance.init();
          } catch (_) {}
          final uid = await ServerAlertService.getEffectiveUserId();
          await ServerAlertService.syncAllRulesToServer(
            alertRuleRepository.allRules,
            userId: uid,
          );
        }
      };
    } catch (e, st) {
      await ServiceLogger.logError('init.fcmOnTokenChanged', e, st);
    }

    try {
      await FCMNotificationService.initialize(
        storageDirectoryPath: dir.path,
        requestPermission: false,
        registerBackgroundHandler: false,  // DEV-4b: service isolate cannot register FCM background handler
      );
      await ServiceLogger.log('init', 'FCMNotificationService.initialize OK');
    } catch (e, st) {
      await ServiceLogger.logError('init.fcmNotificationService', e, st);
    }

    if (pendingResetAfterInit) {
      pendingResetAfterInit = false;
      try {
        await applyIsolateDataReset(pendingResetToken);
      } catch (e, st) {
        await ServiceLogger.logError('bg.pendingResetAfterInit', e, st);
      }
    }

    // Scheduler: ALWAYS started, even if everything above failed.
    try {
      final exchangeRegistry = ExchangeRegistry();
      for (final ex in ExchangeCatalog.buildAllExchanges()) {
        exchangeRegistry.register(ex);
      }

      final schedulerService = SchedulerService(
        alertRuleRepository: alertRuleRepository,
        exchangeRegistry: exchangeRegistry,
        notificationService: notificationService,
        notificationRepository: notificationRepository,
        settingsService: settingsService,
      );

      schedulerService.start();
      await ServiceLogger.log('init', 'schedulerService.start() called');
    } catch (e, st) {
      await ServiceLogger.logError('init.schedulerService', e, st);
    }

    Timer.periodic(const Duration(seconds: 10), (timer) async {
      try {
        await alertRuleRepository.load(syncToServer: false);
        await settingsService.load();
        _calendarPref = PersistentNotificationText.sanitizePref(
          settingsService.settings.notificationCalendar,
        );
        _hijriOffset = settingsService.settings.hijriOffsetDays.clamp(-1, 1).toInt();
        _lastLang = settingsService.settings.language;
        _persianDigits = settingsService.settings.usePersianPriceDigits;
        _activeAlertCount = alertRuleRepository.allRules.where((r) => r.isActive).length;
        _isSilentMode = isSilentNow(settingsService.settings, DateTime.now());
        if (service is AndroidServiceInstance) {
          final hasActiveServer = ServerAlertService.isServerAvailable &&
              FCMNotificationService.isRealFCMActive;
          setNotificationText(
            _lastPriceFromServer || hasActiveServer,
            _lastLang,
            _activeAlertCount,
            _isSilentMode,
            _persianDigits,
          );
        }
      } catch (e, st) {
        await ServiceLogger.logError('tick.reload', e, st);
      }
    });

    
    // Periodic ack flush and server sync every 60s from the service isolate.
    Timer.periodic(const Duration(seconds: 60), (timer) async {
      try {
        await AuthService.instance.init();
      } catch (e, st) {
        await ServiceLogger.logError('sync.periodicAuthInit', e, st);
      }

      try {
        await DeliveryAckService.flush();
      } catch (e, st) {
        await ServiceLogger.logError('ack.periodicFlush', e, st);
      }

      try {
        final pending = await ServerAlertService.refreshSyncPending();
        if (!pending) return;
        final provider = ServerAlertService.rulesProvider;
        if (provider == null) return;
        final ok = await ServerAlertService.syncAllRulesToServer(provider());
        await ServiceLogger.log(
          'sync',
          ok ? 'periodic sync OK' : 'periodic sync failed',
        );
      } catch (e, st) {
        await ServiceLogger.logError('sync.periodic', e, st);
      }
    });

    await ServiceLogger.log('service', 'service started');

    // Initial device health heartbeat upon startup (Phase 3A-2)
    try {
      final uid = await ServerAlertService.getEffectiveUserId();
      if (uid.isNotEmpty) {
        DeviceHealthService.sendHeartbeat(userId: uid, fgsRunning: true).ignore();
      }
    } catch (e, st) {
      ServiceLogger.logError('init.heartbeat', e, st).ignore();
    }

    // Periodic device health heartbeat every 15 minutes (Phase 3A-2)
    Timer.periodic(const Duration(minutes: 15), (timer) async {
      try {
        try {
          await AuthService.instance.init();
        } catch (_) {}
        final uid = await ServerAlertService.getEffectiveUserId();
        if (uid.isNotEmpty) {
          await DeviceHealthService.sendHeartbeat(userId: uid, fgsRunning: true);
        }
      } catch (e, st) {
        await ServiceLogger.logError('health.periodicHeartbeat', e, st);
      }
    });

    // Periodic FGS lifecycle diagnostics log (Phase 3B-1)
    Timer.periodic(const Duration(minutes: 30), (timer) async {
      try {
        final uptime = DateTime.now().difference(serviceStartTime).inMinutes;
        await ServiceLogger.log(
          'fgs.lifecycle',
          'service running heartbeat (uptime: ${uptime}m, type: dataSync)',
        );
      } catch (e, st) {
        await ServiceLogger.logError('fgs.lifecycle.timer', e, st);
      }
    });

    // WebSocket Client in Background Service Isolate (Phase 4B-1)
    try {
      final uid = await ServerAlertService.getEffectiveUserId();
      WebSocketClientService.start(userId: uid);
      await ServiceLogger.log('init', 'WebSocketClientService.start called (uid: "$uid")');
    } catch (e, st) {
      await ServiceLogger.logError('init.webSocketClient', e, st);
    }

    service.on('stopService').listen((event) async {
      final uptime = DateTime.now().difference(serviceStartTime).inMinutes;
      await ServiceLogger.log(
        'fgs.lifecycle',
        'service stop requested (reason: stopService event, uptime: ${uptime}m, payload: $event)',
      );
      try {
        WebSocketClientService.stop();
      } catch (e, st) {
        ServiceLogger.logError('stopService.webSocket', e, st).ignore();
      }
      service.stopSelf();
    });
  }
}