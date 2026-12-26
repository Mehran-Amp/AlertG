import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:provider/provider.dart';
import '../../core/localization/app_strings.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/delivery_ack_service.dart';
import '../../core/services/device_health_service.dart';
import '../../core/services/server_alert_service.dart';
import '../../core/services/service_logger.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_lifecycle_helper.dart';
import '../../features/alert_engine/repositories/json_alert_rule_repository.dart';
import '../../features/exchanges/registry/exchange_registry.dart';
import '../../features/market_events/services/market_events_service.dart';
import '../../features/notifications/pages/notification_history_page.dart';
import '../../features/settings/pages/settings_page.dart';
import '../../features/settings/services/settings_service.dart';
import '../../features/settings/widgets/app_update_sheet.dart';
import '../../features/settings/widgets/first_launch_onboarding_wizard.dart';
import '../../features/subscription/pages/subscription_plans_page.dart';
import '../../features/subscription/services/subscription_policy.dart';
import '../../features/watchlist/pages/create_alert_flow.dart';
import '../../features/watchlist/pages/watchlist_page.dart';

/// App-wide Navigation Shell with custom floating center tab.
/// Tab 0: History (تاریخچه)
/// Tab 1: Alerts (هشدارهای من - وسط، شناور و پیش‌فرض)
/// Tab 2: Settings (تنظیمات)
class AppShell extends StatefulWidget {
  /// Test-only override for [SubscriptionPolicy.isSubscriptionUiEnabled].
  final bool? subscriptionUiOverride;

  const AppShell({super.key, this.subscriptionUiOverride});

  /// Consumes any pending [ServerAlertService.claimedAlertsNoticeCount] (`N > 0`)
  /// and displays the one-time localized SnackBar («N آلارم به حساب شما اضافه شد»).
  static bool consumeAndShowClaimedAlertsNotice(
    BuildContext context, {
    required String lang,
  }) {
    final count = ServerAlertService.claimedAlertsNoticeCount.value;
    if (count == null || count <= 0) return false;
    ServerAlertService.markClaimedAlertsNoticeConsumed();

    final message = AppStrings.tr(
      'auth_alerts_claimed_notice',
      lang,
      <String, String>{'count': '$count'},
    );
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        key: const Key('auth_claimed_alerts_snackbar'),
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return true;
  }

  /// Consumes any pending [ServerAlertService.sessionExpiredNoticePending]
  /// and displays the one-time localized SnackBar.
  static bool consumeAndShowSessionExpiredNotice(
    BuildContext context, {
    required String lang,
  }) {
    if (!ServerAlertService.sessionExpiredNoticePending.value) return false;
    ServerAlertService.markSessionExpiredNoticeConsumed();

    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        key: const Key('auth_session_expired_snackbar'),
        content: Text(AppStrings.get('auth_session_expired_notice', lang)),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return true;
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const _widgetChannel = MethodChannel('com.faridamp.anipricealert/widget');
  bool _isOpeningCreateAlert = false;
  bool _isShowingTransferredDialog = false;

  int _currentIndex = 1;
  final List<int> _tabHistory = [1];

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      const NotificationHistoryPage(),
      const WatchlistPage(),
      SettingsPage(subscriptionUiOverride: widget.subscriptionUiOverride),
    ];
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb) {
      _widgetChannel.setMethodCallHandler((call) async {
        if (call.method == 'openCreateAlert') {
          _openCreateAlertFromWidget();
        } else if (call.method == 'openSubscriptionPlans') {
          _openSubscriptionPlansFromWidget();
        }
      });
    }
    ServerAlertService.transferredNoticePending.addListener(_onTransferredNoticeChanged);
    ServerAlertService.claimedAlertsNoticeCount.addListener(_onClaimedAlertsNoticeChanged);
    ServerAlertService.sessionExpiredNoticePending.addListener(_onSessionExpiredNoticeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final settingsService = context.read<SettingsService>();
        ServerAlertService.registerActiveLanguageProvider(
          () => settingsService.settings.language,
        );
        try {
          final repo = context.read<JsonAlertRuleRepository>();
          ServerAlertService.repositoryForSync = repo;
          SettingsService.registerRulesLanguageUpdater(
            repo.updateAllRulesLanguage,
          );
          repo.updateAllRulesLanguage(
            settingsService.settings.language,
            syncToServer: false,
          );
        } catch (_) {}
        FirstLaunchOnboardingWizard.showIfNeeded(context);
        _consumePendingWidgetAction();
        _onTransferredNoticeChanged();
        _onClaimedAlertsNoticeChanged();
        _onSessionExpiredNoticeChanged();
        final settings = settingsService.settings;
        MarketEventsService.instance.ensureFreshForLanguage(
          settings.language,
          includeIran: settings.showIranMarkets,
        );
        settingsService.syncLanguageToServer();
        _checkAppUpdateInBackground();
      }
    });
  }

  Future<void> _checkAppUpdateInBackground() async {
    try {
      final state = await AppUpdateService.instance.checkForUpdate();
      if (!mounted) return;
      if (state.isForceUpdate &&
          !AppUpdateService.instance.forceSheetShownForSession) {
        AppUpdateService.instance.markForceSheetShown();
        final lang = context.read<SettingsService>().settings.language;
        AppUpdateBottomSheet.show(
          context,
          lang: lang,
          isForceUpdate: true,
        );
      }
    } catch (_) {}
  }

  void _onClaimedAlertsNoticeChanged() {
    if (!mounted) return;
    final lang = context.read<SettingsService>().settings.language;
    AppShell.consumeAndShowClaimedAlertsNotice(context, lang: lang);
  }

  void _onSessionExpiredNoticeChanged() {
    if (!mounted) return;
    final lang = context.read<SettingsService>().settings.language;
    AppShell.consumeAndShowSessionExpiredNotice(context, lang: lang);
  }

  void _onTransferredNoticeChanged() {
    if (!mounted || _isShowingTransferredDialog) return;
    if (!ServerAlertService.transferredNoticePending.value) return;
    _isShowingTransferredDialog = true;
    ServerAlertService.markTransferredNoticeConsumed();

    final lang = context.read<SettingsService>().settings.language;
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        key: const Key('device_transferred_dialog'),
        title: Text(AppStrings.get('transfer_old_device_dialog_title', lang)),
        content: Text(AppStrings.get('transfer_old_device_dialog_body', lang)),
        actions: [
          FilledButton(
            key: const Key('device_transferred_dialog_ok'),
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(AppStrings.get('transfer_old_device_dialog_ok', lang)),
          ),
        ],
      ),
    ).whenComplete(() {
      _isShowingTransferredDialog = false;
    });
  }

  Future<void> _consumePendingWidgetAction() async {
    if (kIsWeb) return;
    try {
      final action = await _widgetChannel.invokeMethod<String>('consumePendingWidgetAction');
      if (!mounted) return;
      if (action == 'open_create_alert') {
        _openCreateAlertFromWidget();
      } else if (action == 'open_subscription_plans') {
        _openSubscriptionPlansFromWidget();
      }
    } catch (_) {}
  }

  Future<void> _openSubscriptionPlansFromWidget() async {
    if (!mounted) return;
    if (!SubscriptionPolicy.isSubscriptionUiEnabled(
      enforceOverride: widget.subscriptionUiOverride,
    )) {
      return;
    }
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const SubscriptionPlansPage(),
        ),
      );
    } catch (_) {}
  }

  Future<void> _openCreateAlertFromWidget() async {
    if (!mounted || _isOpeningCreateAlert) return;
    _isOpeningCreateAlert = true;
    try {
      if (_currentIndex != 1) {
        setState(() {
          _currentIndex = 1;
          _tabHistory.remove(1);
          _tabHistory.add(1);
        });
      }
      final registry = context.read<ExchangeRegistry>();
      final repository = context.read<JsonAlertRuleRepository>();
      await CreateAlertFlow.open(
        context,
        registry: registry,
        repository: repository,
      );
    } catch (_) {
    } finally {
      _isOpeningCreateAlert = false;
    }
  }

  @override
  void dispose() {
    ServerAlertService.transferredNoticePending.removeListener(_onTransferredNoticeChanged);
    ServerAlertService.claimedAlertsNoticeCount.removeListener(_onClaimedAlertsNoticeChanged);
    ServerAlertService.sessionExpiredNoticePending.removeListener(_onSessionExpiredNoticeChanged);
    if (!kIsWeb) {
      _widgetChannel.setMethodCallHandler(null);
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _retryServerSyncOnResume();
      _flushPendingAcksOnResume();
      _checkServiceAndHeartbeatOnResume();
      _consumePendingWidgetAction();
      if (mounted) {
        final settings = context.read<SettingsService>().settings;
        MarketEventsService.instance.ensureFreshForLanguage(
          settings.language,
          includeIran: settings.showIranMarkets,
        );
        _checkAppUpdateInBackground();
      }
    }
  }

  Future<void> _checkServiceAndHeartbeatOnResume() async {
    try {
      final uid = await ServerAlertService.getEffectiveUserId();
      if (uid.isNotEmpty) {
        DeviceHealthService.sendHeartbeat(userId: uid).ignore();
      }
    } catch (e, st) {
      ServiceLogger.logError('health.resumeHeartbeat', e, st).ignore();
    }

    if (!kIsWeb) {
      try {
        final isRunning = await FlutterBackgroundService().isRunning();
        if (!isRunning) {
          await FlutterBackgroundService().startService();
          await ServiceLogger.log('service', 'restarted on app resume');
        }
      } catch (e, st) {
        ServiceLogger.logError('service.resumeRestart', e, st).ignore();
      }
    }
  }

  Future<void> _flushPendingAcksOnResume() async {
    try {
      await DeliveryAckService.flush();
    } catch (e, st) {
      await ServiceLogger.logError('ack.resumeFlush', e, st);
    }
  }

  Future<void> _retryServerSyncOnResume() async {
    try {
      final provider = ServerAlertService.rulesProvider;
      if (provider == null) return;
      // Always push on resume: covers both the pending-flag case and the
      // "user edited rules while offline" case.
      await ServerAlertService.syncAllRulesToServer(provider());
    } catch (e) {
      debugPrint('⚠️ [Sync] resume retry failed: $e');
    }
  }

  void _onTabSelected(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _tabHistory.remove(index);
      _tabHistory.add(index);
      _currentIndex = index;
    });
  }

  Future<void> _handlePop() async {
    // 0. If a modal, dialog, or pushed subpage is open in Navigator, pop it first!
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }

    // 1. If we have previous tabs in history, go back step-by-step
    if (_tabHistory.length > 1) {
      setState(() {
        _tabHistory.removeLast();
        _currentIndex = _tabHistory.last;
      });
      return;
    }

    // 2. If we are not on the default root tab (Tab 1: Alerts), return to home tab
    if (_currentIndex != 1) {
      setState(() {
        _currentIndex = 1;
        _tabHistory.clear();
        _tabHistory.add(1);
      });
      return;
    }

    // 3. We are on the root Home screen. Send app safely to background (don't terminate process)
    await AppLifecycleHelper.moveToBackground();
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final lang = settingsService.settings.language;
    final theme = Theme.of(context);
    final unselectedColor = theme.colorScheme.onSurface.withValues(alpha: 0.55);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _handlePop();
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: IndexedStack(
          index: _currentIndex,
          children: _pages,
        ),
        bottomNavigationBar: Container(
          height: 72,
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(color: theme.dividerColor, width: 1.0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, -3),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              // 1. History Tab
              _buildNavItem(
                index: 0,
                icon: Icons.notifications_none_rounded,
                activeIcon: Icons.notifications_active_rounded,
                label: AppStrings.get('history', lang),
                activeColor: theme.colorScheme.primary,
                unselectedColor: unselectedColor,
              ),

              // 2. Middle Floating Alerts Tab
              _buildCenterAlertsButton(
                label: AppStrings.get('my_alerts', lang),
                primaryColor: theme.colorScheme.primary,
                surfaceElevated: theme.colorScheme.surfaceContainerHighest,
                borderColor: theme.dividerColor,
                unselectedColor: unselectedColor,
              ),

              // 3. Settings Tab (with live update indicator dot when a newer build exists)
              ValueListenableBuilder<AppUpdateState>(
                valueListenable: AppUpdateService.instance.state,
                builder: (context, updateState, _) {
                  return _buildNavItem(
                    index: 2,
                    icon: Icons.settings_outlined,
                    activeIcon: Icons.settings_rounded,
                    label: AppStrings.get('settings', lang),
                    activeColor: theme.colorScheme.primary,
                    unselectedColor: unselectedColor,
                    showUpdateBadge: updateState.hasUpdate,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required Color activeColor,
    required Color unselectedColor,
    bool showUpdateBadge = false,
  }) {
    final isSelected = _currentIndex == index;
    return InkWell(
      onTap: () => _onTabSelected(index),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  isSelected ? activeIcon : icon,
                  size: 24,
                  color: isSelected ? activeColor : unselectedColor,
                ),
                if (showUpdateBadge)
                  PositionedDirectional(
                    top: -1,
                    end: -3,
                    child: Container(
                      key: const Key('app_shell_settings_update_dot'),
                      width: 8.5,
                      height: 8.5,
                      decoration: BoxDecoration(
                        color: AppTokens.positive,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.surface,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? activeColor : unselectedColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterAlertsButton({
    required String label,
    required Color primaryColor,
    required Color surfaceElevated,
    required Color borderColor,
    required Color unselectedColor,
  }) {
    final isSelected = _currentIndex == 1;
    return GestureDetector(
      onTap: () => _onTabSelected(1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.translate(
            offset: const Offset(0, -10),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: isSelected ? primaryColor : surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? primaryColor : borderColor,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: isSelected
                        ? primaryColor.withValues(alpha: 0.35)
                        : Colors.black.withValues(alpha: 0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(
                isSelected ? Icons.alarm_on_rounded : Icons.alarm_outlined,
                color: isSelected ? Colors.white : unselectedColor,
                size: 26,
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? primaryColor : unselectedColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
