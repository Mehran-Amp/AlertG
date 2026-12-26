import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'app/navigation/app_shell.dart';
import 'core/localization/app_strings.dart';
import 'core/services/auth_service.dart';
import 'core/services/catalog_sync_service.dart';
import 'core/services/fcm_notification_service.dart';
import 'core/services/native_widget_sync_service.dart';
import 'core/services/server_alert_service.dart';
import 'features/alert_engine/bloc/alert_rules_bloc.dart';
import 'features/alert_engine/bloc/alert_rules_event.dart';
import 'features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'features/alert_engine/scheduler/scheduler_service.dart';
import 'features/exchanges/registry/exchange_catalog.dart';
import 'features/exchanges/registry/exchange_registry.dart';
import 'features/notifications/background/background_service_manager.dart';
import 'features/notifications/repositories/notification_repository.dart';
import 'features/notifications/services/notification_service.dart';
import 'features/settings/services/settings_service.dart';
import 'features/subscription/models/subscription_tier.dart';
import 'features/subscription/services/billing_adapter.dart';
import 'features/subscription/services/billing_verification_client.dart';
import 'features/subscription/services/flutter_poolakey_gateway.dart';
import 'features/subscription/services/plan_config_service.dart';

void main() async {
  // 1. Ensure Flutter engine and native bindings are fully initialized
  WidgetsFlutterBinding.ensureInitialized();

  // Register native CafeBazaar Poolakey gateway on Android CafeBazaar builds.
  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      StoreChannel.currentBuildChannel == StoreChannel.cafeBazaar) {
    StoreBillingRegistry.registerPoolakeyGateway(FlutterPoolakeyGateway());
  }

  // 2. Initialize System Notification Service & Background Foreground Service
  final notificationService = NotificationService();
  await notificationService.initialize();
  await BackgroundServiceManager.initializeService();

  // 3. Initialize Local-First Repositories (Alerts + Notification History + Settings)
  final dir = await getApplicationDocumentsDirectory();
  final alertRuleRepository = JsonAlertRuleRepository(dir.path);
  await alertRuleRepository.load();

  final notificationRepository = NotificationRepository(dir.path);
  await notificationRepository.load();
  FCMNotificationService.sharedNotificationRepository = notificationRepository;

  final settingsService = SettingsService(dir.path);
  await settingsService.load();
  AuthService.instance.bindSettingsService(settingsService);
  await AuthService.instance.init();
  // FIX-RESTORE: if the user is already logged in (valid Account session),
  // restore their alerts from the server BEFORE syncing — otherwise an empty
  // local list would wipe the server-side alerts (sync_user_alerts removes
  // absent alerts). Never fall back to settings.userEmail when signed out.
  final _signedInAcct = AuthService.instance.isSignedIn
      ? (AuthService.instance.acctId ?? '').trim()
      : '';
  final _startupUserId = _signedInAcct;
  debugPrint('🔍 [Main] _startupUserId = "$_startupUserId"');
  if (_startupUserId.isNotEmpty) {
    try {
      final _restored = await ServerAlertService.restoreUserAlertsFromCloud(
        repository: alertRuleRepository,
        userEmail: _startupUserId,
      );
      if (_restored > 0) {
        await alertRuleRepository.load();
        debugPrint('☁️ [Main] Restored $_restored alerts from cloud');
      }
    } catch (e) {
      debugPrint('⚠️ [Main] Restore alerts failed: $e');
    }
  }

  // SYNC-4: for guests (no account/email), restore guest alerts from server
  // under the `user_default` bucket (keyed by device fcm_token on the server).
  if (_startupUserId.isEmpty) {
    try {
      final _restoredGuest = await ServerAlertService.restoreUserAlertsFromCloud(
        repository: alertRuleRepository,
        userEmail: 'user_default',
      );
      if (_restoredGuest > 0) {
        await alertRuleRepository.load();
        debugPrint('☁ [Main] Restored $_restoredGuest guest alerts from cloud');
      }
    } catch (e) {
      debugPrint('⚠️ [Main] Restore guest alerts failed: $e');
    }
  }

  await ServerAlertService.initialize();
  await CatalogSyncService.instance.initialize(); // symbol catalog: disk cache + background delta sync
  try {
    await PlanConfigService.instance.initialize(dir.path); // plan limits: disk cache + background refresh
  } catch (e) {
    debugPrint('⚠️ [Main] PlanConfigService init failed: $e');
  }

  // Sync server-verified subscription entitlement for signed-in users without
  // blocking startup or downgrading on transient offline errors.
  final startupSessionToken = (AuthService.instance.sessionToken ?? '').trim();
  if (AuthService.instance.isSignedIn && startupSessionToken.isNotEmpty) {
    () async {
      try {
        final ent = await BillingVerificationClient.instance.fetchEntitlement(
          sessionToken: startupSessionToken,
        );
        if (!ent.ok) return;
        if (!AuthService.instance.isSignedIn ||
            (AuthService.instance.sessionToken ?? '').trim() != startupSessionToken) {
          return;
        }
        final cur = settingsService.settings;
        final resolvedStore = ent.source != null && ent.source!.trim().isNotEmpty
            ? StoreChannel.fromStorage(ent.source)
            : cur.subscriptionStoreChannel;
        final tierChanged = cur.effectiveSubscriptionTier != ent.tier;
        final expiryChanged = cur.subscriptionExpiresAtUtc != ent.expiresAtUtc;
        if (tierChanged || expiryChanged) {
          await settingsService.setSubscriptionTier(
            ent.tier,
            expiresAtUtc: ent.expiresAtUtc,
            storeChannel: resolvedStore,
          );
        }
      } catch (e) {
        debugPrint('⚠️ [Main] Entitlement refresh failed: $e');
      }
    }();
  }

  // Wire token rotation callback BEFORE initialization so any new token is synced immediately to server
  FCMNotificationService.onTokenChanged = (newToken) async {
    debugPrint('🔄 [FCM] Token rotated: ...${newToken.length > 6 ? newToken.substring(newToken.length - 6) : newToken}. Syncing rules to server...');
    BackgroundServiceManager.updatePriceSource(
      isFromServer: true,
      lang: settingsService.settings.language,
    );
    // FIX-EMPTY-SYNC: never push an empty list (would delete server-side alerts).
    if (alertRuleRepository.allRules.isNotEmpty) {
      final curUid = await ServerAlertService.getEffectiveUserId();
      await ServerAlertService.syncAllRulesToServer(
        alertRuleRepository.allRules,
        userId: curUid,
      );
    }
  };

  // DEV-4b: requestPermission:false avoids the getSystemService-null error
  // when the Activity is momentarily unavailable. registerBackgroundHandler:true
  // keeps FirebaseMessaging.onBackgroundMessage registered in the UI isolate,
  // which is required for background push delivery.
  await FCMNotificationService.initialize(
    storageDirectoryPath: dir.path,
    requestPermission: false,
    registerBackgroundHandler: true,
  );

  // Update initial price source state in persistent notification
  BackgroundServiceManager.updatePriceSource(
    isFromServer: FCMNotificationService.isRealFCMActive && ServerAlertService.isServerAvailable,
    lang: settingsService.settings.language,
  );

  // FIX-EMPTY-SYNC: never push an empty list.
  if (alertRuleRepository.allRules.isNotEmpty) {
    final curUid = await ServerAlertService.getEffectiveUserId();
    ServerAlertService.syncAllRulesToServer(
      alertRuleRepository.allRules,
      userId: curUid,
    );
  }

  // Sync initial widget state with loaded alerts, active theme, subscription tier, digit format, and calendar
  await NativeWidgetSyncService.syncAlerts(
    alertRuleRepository.allRules,
    themePalette: settingsService.settings.themePalette,
    subscriptionTier: settingsService.settings.effectiveSubscriptionTier,
    persianDigits: settingsService.settings.usePersianPriceDigits,
    calendarPref: settingsService.settings.notificationCalendar,
    hijriOffsetDays: settingsService.settings.hijriOffsetDays,
    showSecondaryCalendars: settingsService.settings.showSecondaryCalendarsInWidget,
    showDateTime: settingsService.settings.showDateTimeInWidget,
    lang: settingsService.settings.language,
  );

  // 4. Initialize Central Exchange Registry (inspired by ANI PriceAlert DataModule)
  final exchangeRegistry = ExchangeRegistry();
  for (final ex in ExchangeCatalog.buildAllExchanges()) {
    exchangeRegistry.register(ex);
  }

  // 5. Initialize & Start Periodic Polling Scheduler Service
  final schedulerService = SchedulerService(
    alertRuleRepository: alertRuleRepository,
    exchangeRegistry: exchangeRegistry,
    notificationService: notificationService,
    notificationRepository: notificationRepository,
    settingsService: settingsService,
  )..start();

  runApp(AniPriceAlertApp(
    exchangeRegistry: exchangeRegistry,
    alertRuleRepository: alertRuleRepository,
    notificationRepository: notificationRepository,
    settingsService: settingsService,
    schedulerService: schedulerService,
    notificationService: notificationService,
  ));
}

/// Root Application Widget with Global Repository & BLoC Dependency Injection
class AniPriceAlertApp extends StatelessWidget {
  final ExchangeRegistry exchangeRegistry;
  final JsonAlertRuleRepository alertRuleRepository;
  final NotificationRepository notificationRepository;
  final SettingsService settingsService;
  final SchedulerService schedulerService;
  final NotificationService notificationService;

  const AniPriceAlertApp({
    super.key,
    required this.exchangeRegistry,
    required this.alertRuleRepository,
    required this.notificationRepository,
    required this.settingsService,
    required this.schedulerService,
    required this.notificationService,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<SettingsService>.value(
      value: settingsService,
      child: MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ExchangeRegistry>.value(value: exchangeRegistry),
          RepositoryProvider<JsonAlertRuleRepository>.value(value: alertRuleRepository),
          RepositoryProvider<NotificationRepository>.value(value: notificationRepository),
          RepositoryProvider<SchedulerService>.value(value: schedulerService),
          RepositoryProvider<NotificationService>.value(value: notificationService),
        ],
        child: MultiBlocProvider(
          providers: [
            // AlertRulesBloc: Pure local CRUD manager talking directly to JSON repository
            BlocProvider<AlertRulesBloc>(
              create: (ctx) => AlertRulesBloc(
                repository: alertRuleRepository,
              )..add(const LoadAlertRules()),
            ),
          ],
          child: AnimatedBuilder(
            animation: settingsService,
            builder: (context, _) {
              final isLight = settingsService.settings.themePalette.name.startsWith('light');
              final lang = settingsService.settings.language;
              final isRtl = AppStrings.isRtl(lang);
              return MaterialApp(
                title: 'ANI PriceAlert',
                debugShowCheckedModeBanner: false,
                themeMode: isLight ? ThemeMode.light : ThemeMode.dark,
                theme: settingsService.settings.buildThemeData(),
                darkTheme: settingsService.settings.buildThemeData(),
                locale: Locale(lang),
                builder: (context, child) {
                  return Directionality(
                    textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                home: const AppShell(),
              );
            },
          ),
        ),
      ),
    );
  }
}
