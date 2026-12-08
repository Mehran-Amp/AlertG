import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/services/fcm_notification_service.dart';
import '../../../../core/services/server_alert_service.dart';
import '../../../../core/theme/tokens.dart';
import '../../../alert_engine/bloc/alert_rules_bloc.dart';
import '../../../alert_engine/bloc/alert_rules_event.dart';
import '../../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../../auth/widgets/sign_in_sheet.dart';
import '../../../notifications/background/background_service_manager.dart';
import '../../../notifications/repositories/notification_repository.dart';
import '../../services/settings_service.dart';
import '../../widgets/first_launch_onboarding_wizard.dart';
import '../../widgets/settings_group_widgets.dart';
import 'device_transfer_page.dart';

/// Account management sub-page in Settings (AC6b).
///
/// - Guest mode: short explanation, Google/Telegram sign-in actions, and one-time
///   code transfer entry ([DeviceTransferPage]).
/// - Signed-in mode: connected providers (masked email / Telegram username),
///   add-another-method link flow, last-method removal guard, sign-out, and
///   two-step permanent account deletion with full D2 local data wipe.
class AccountPage extends StatefulWidget {
  final AuthService? authService;
  final bool? googleEnabledOverride;
  final bool autoRefreshOnInit;
  final Future<void> Function(BuildContext context)? onPostDeleteNavigate;

  const AccountPage({
    super.key,
    this.authService,
    this.googleEnabledOverride,
    this.autoRefreshOnInit = true,
    this.onPostDeleteNavigate,
  });

  /// Resolves the active [AuthService] from explicit override, Provider, or singleton.
  static AuthService resolveAuthService(
    BuildContext context, {
    AuthService? override,
  }) {
    if (override != null) return override;
    try {
      return Provider.of<AuthService>(context, listen: false);
    } catch (_) {}
    try {
      final provided = Provider.of<AuthService?>(context, listen: false);
      if (provided != null) return provided;
    } catch (_) {}
    return AuthService.instance;
  }

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late AuthService _authService;
  bool _initialized = false;
  bool _isGoogleBusy = false;
  bool _isActionBusy = false;
  bool _startedTelegramHere = false;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _authService = AccountPage.resolveAuthService(
        context,
        override: widget.authService,
      );
      if (widget.autoRefreshOnInit && _authService.isSignedIn) {
        _authService.refreshAccount();
      }
    }
  }

  @override
  void dispose() {
    if (_startedTelegramHere &&
        _authService.telegramLoginPhase.value != TelegramLoginPhase.idle) {
      _authService.cancelTelegramSignIn();
    }
    super.dispose();
  }

  Future<void> _handleGoogleAction(String lang, {required bool isLink}) async {
    if (_isGoogleBusy || _isActionBusy) return;
    setState(() {
      _isGoogleBusy = true;
      _errorMessage = null;
    });
    final res = await _authService.signInWithGoogle();
    if (!mounted) return;
    setState(() => _isGoogleBusy = false);

    if (res.isOk) {
      if (isLink || res.status == AuthResultStatus.linked) {
        _showSnackBar(
          key: const Key('account_method_linked_snackbar'),
          message: AppStrings.get('auth_account_method_linked', lang),
          backgroundColor: AppTokens.positive,
        );
      }
      return;
    }

    if (!res.isCancelled) {
      setState(() {
        _errorMessage = SignInSheet.localizedErrorMessage(res.status, lang);
      });
    }
  }

  Future<void> _handleTelegramAction(String lang, {required bool isLink}) async {
    if (_isGoogleBusy ||
        _isActionBusy ||
        _authService.telegramLoginPhase.value != TelegramLoginPhase.idle) {
      return;
    }
    setState(() {
      _startedTelegramHere = true;
      _errorMessage = null;
    });
    final res = await _authService.signInWithTelegram();
    _startedTelegramHere = false;
    if (!mounted) return;

    if (res.isOk) {
      if (isLink || res.status == AuthResultStatus.linked) {
        _showSnackBar(
          key: const Key('account_method_linked_snackbar'),
          message: AppStrings.get('auth_account_method_linked', lang),
          backgroundColor: AppTokens.positive,
        );
      }
      return;
    }

    if (!res.isCancelled) {
      setState(() {
        _errorMessage = SignInSheet.localizedErrorMessage(res.status, lang);
      });
    }
  }

  Future<void> _handleRecheckTelegram() async {
    await _authService.checkTelegramSignInNow();
  }

  void _handleCancelTelegram() {
    _startedTelegramHere = false;
    _authService.cancelTelegramSignIn();
  }

  Future<void> _handleUnlinkProvider(String provider, String lang) async {
    if (_isActionBusy || _isGoogleBusy) return;
    if (_authService.state.value.providers.length <= 1) return;

    setState(() {
      _isActionBusy = true;
      _errorMessage = null;
    });
    final res = await _authService.unlinkProvider(provider);
    if (!mounted) return;
    setState(() => _isActionBusy = false);

    if (res.isOk) {
      _showSnackBar(
        key: const Key('account_method_unlinked_snackbar'),
        message: AppStrings.get('auth_account_method_unlinked', lang),
        backgroundColor: AppTokens.positive,
      );
      return;
    }

    setState(() {
      _errorMessage = SignInSheet.localizedErrorMessage(res.status, lang);
    });
  }

  Future<void> _handleSignOut(String lang) async {
    if (_isActionBusy) return;
    setState(() {
      _isActionBusy = true;
      _errorMessage = null;
    });
    await _authService.logout();
    if (mounted) {
      try {
        final settingsService = context.read<SettingsService>();
        if (settingsService.settings.userEmail != null ||
            settingsService.settings.accountType != 'guest') {
          await settingsService.signOut();
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _isActionBusy = false);
    _showSnackBar(
      key: const Key('account_signed_out_snackbar'),
      message: AppStrings.get('auth_account_signed_out_msg', lang),
    );
  }

  Future<void> _handleDeleteAccount(
    BuildContext context,
    SettingsService settingsService,
    String lang,
  ) async {
    if (_isActionBusy) return;
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    final step1Confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          key: const Key('account_delete_step1_dialog'),
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            AppStrings.get('auth_account_delete_step1_title', lang),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: theme.colorScheme.onSurface,
            ),
          ),
          content: Text(
            AppStrings.get('auth_account_delete_step1_body', lang),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.82),
            ),
          ),
          actions: [
            TextButton(
              key: const Key('account_delete_step1_cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                AppStrings.get('cancel', lang),
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ),
            FilledButton(
              key: const Key('account_delete_step1_continue'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTokens.negative,
                foregroundColor: Colors.white,
              ),
              child: Text(
                AppStrings.get('delete_all_data_step1_continue', lang),
              ),
            ),
          ],
        ),
      ),
    );

    if (step1Confirmed != true || !context.mounted) return;

    final step2Confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          key: const Key('account_delete_step2_dialog'),
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            AppStrings.get('auth_account_delete_step2_title', lang),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: AppTokens.negative,
            ),
          ),
          content: Text(
            AppStrings.get('auth_account_delete_step2_body', lang),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
            ),
          ),
          actions: [
            TextButton(
              key: const Key('account_delete_step2_cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                AppStrings.get('cancel', lang),
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ),
            FilledButton(
              key: const Key('account_delete_step2_confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTokens.negative,
                foregroundColor: Colors.white,
              ),
              child: Text(
                AppStrings.get('auth_account_delete_confirm_btn', lang),
              ),
            ),
          ],
        ),
      ),
    );

    if (step2Confirmed != true || !context.mounted) return;

    setState(() {
      _isActionBusy = true;
      _errorMessage = null;
    });

    // 1. Delete account on server first; if offline/error, do NOT wipe local data.
    final deleteRes = await _authService.deleteAccount();
    if (!context.mounted) return;

    if (!deleteRes.isOk) {
      setState(() {
        _isActionBusy = false;
        _errorMessage = AppStrings.get('auth_account_delete_error', lang);
      });
      _showSnackBar(
        key: const Key('account_delete_error_snackbar'),
        message: AppStrings.get('auth_account_delete_error', lang),
        backgroundColor: AppTokens.negative,
        duration: const Duration(seconds: 4),
      );
      return;
    }

    // 2. Full D2 local data wipe after server confirmed deletion.
    await _wipeLocalDataAfterDelete(context, settingsService);
    if (!context.mounted) return;
    setState(() => _isActionBusy = false);

    _showSnackBar(
      key: const Key('account_delete_success_snackbar'),
      message: AppStrings.get('auth_account_delete_success', lang),
      backgroundColor: AppTokens.positive,
    );

    if (widget.onPostDeleteNavigate != null) {
      await widget.onPostDeleteNavigate!(context);
    } else {
      await FirstLaunchOnboardingWizard.showIfNeeded(context);
    }
  }

  Future<void> _wipeLocalDataAfterDelete(
    BuildContext context,
    SettingsService settingsService,
  ) async {
    await ServerAlertService.clearPendingSyncStateForReset();

    JsonAlertRuleRepository? ruleRepo;
    NotificationRepository? notifRepo;
    AlertRulesBloc? rulesBloc;
    if (context.mounted) {
      try {
        ruleRepo = context.read<JsonAlertRuleRepository>();
      } catch (_) {}
      try {
        notifRepo = context.read<NotificationRepository>();
      } catch (_) {}
      try {
        rulesBloc = context.read<AlertRulesBloc>();
      } catch (_) {}
    }

    if (ruleRepo != null) {
      await ruleRepo.clearLocalOnly();
    }
    if (notifRepo != null) {
      await notifRepo.clearAllLogs();
    }
    await ServerAlertService.deleteBaseline();

    String? docsPath;
    try {
      final dir = await getApplicationDocumentsDirectory();
      docsPath = dir.path;
      for (final name in const [
        'alerts.json',
        'alerts.json.bak',
        'notifications.json',
        'sync_baseline.json',
        'sync_pending.flag',
        'pending_acks.json',
        'last_telegram_chat.txt',
      ]) {
        final f = File('${dir.path}/$name');
        if (f.existsSync()) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
      for (final entity in dir.listSync()) {
        if (entity is File) {
          final baseName = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : '';
          if (baseName.startsWith('account_profile_') &&
              baseName.endsWith('.json')) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}

    final newToken =
        await FCMNotificationService.resetToken(storageDirectoryPath: docsPath);
    await settingsService.resetToFactoryDefaults();
    BackgroundServiceManager.notifyLocalDataWiped(newFcmToken: newToken);
    rulesBloc?.add(const LoadAlertRules());
  }

  void _showSnackBar({
    Key? key,
    required String message,
    Color? backgroundColor,
    Duration duration = const Duration(seconds: 3),
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: key,
        content: Text(message),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
        duration: duration,
      ),
    );
  }

  Widget _buildErrorBanner(ThemeData theme) {
    return Container(
      key: const Key('account_error_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.error.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTelegramWaitingBox(ThemeData theme, String lang) {
    return Container(
      key: const Key('account_telegram_waiting_box'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppStrings.get('auth_telegram_waiting_msg', lang),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  key: const Key('account_telegram_recheck_btn'),
                  onPressed: _handleRecheckTelegram,
                  child: Text(
                    AppStrings.get('auth_telegram_recheck_btn', lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                key: const Key('account_telegram_cancel_btn'),
                onPressed: _handleCancelTelegram,
                child: Text(
                  AppStrings.get('auth_telegram_cancel_btn', lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGuestBody(
    BuildContext context,
    ThemeData theme,
    String lang,
    bool googleVisible,
    TelegramLoginPhase tgPhase,
  ) {
    final isStartingTg = tgPhase == TelegramLoginPhase.starting;
    final isWaitingTg = tgPhase == TelegramLoginPhase.waitingForBot;
    final isBusy = _isGoogleBusy || _isActionBusy || isStartingTg || isWaitingTg;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          key: const Key('account_guest_card'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.85),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.person_outline_rounded,
                      color: theme.colorScheme.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                AppStrings.get('auth_account_guest_title', lang),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SettingsStatusChip(
                              label: AppStrings.get(
                                'auth_account_guest_badge',
                                lang,
                              ),
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.58),
                              showDot: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          AppStrings.get('auth_account_guest_desc', lang),
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
                const SizedBox(height: 12),
                _buildErrorBanner(theme),
              ],
              const SizedBox(height: 16),
              if (isWaitingTg)
                _buildTelegramWaitingBox(theme, lang)
              else ...[
                if (googleVisible) ...[
                  OutlinedButton.icon(
                    key: const Key('account_google_btn'),
                    onPressed: isBusy
                        ? null
                        : () => _handleGoogleAction(lang, isLink: false),
                    icon: _isGoogleBusy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.g_mobiledata_rounded, size: 22),
                    label: Text(
                      AppStrings.get('auth_signin_google_btn', lang),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      foregroundColor: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                ElevatedButton.icon(
                  key: const Key('account_telegram_btn'),
                  onPressed: isBusy
                      ? null
                      : () => _handleTelegramAction(lang, isLink: false),
                  icon: isStartingTg
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(
                    AppStrings.get('auth_signin_telegram_btn', lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        SettingsCardGroup(
          children: [
            SettingsNavRow(
              key: const Key('account_transfer_code_row'),
              icon: Icons.phonelink_setup_rounded,
              iconColor: theme.colorScheme.primary,
              title: AppStrings.get('auth_account_transfer_code_title', lang),
              subtitle: AppStrings.get('auth_account_transfer_code_desc', lang),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const DeviceTransferPage(),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSignedInBody(
    BuildContext context,
    SettingsService settingsService,
    ThemeData theme,
    String lang,
    AuthState authState,
    bool googleVisible,
    TelegramLoginPhase tgPhase,
  ) {
    final isStartingTg = tgPhase == TelegramLoginPhase.starting;
    final isWaitingTg = tgPhase == TelegramLoginPhase.waitingForBot;
    final isBusy = _isGoogleBusy || _isActionBusy || isStartingTg || isWaitingTg;

    final normalizedProviders = authState.providers
        .map((p) => p.trim().toLowerCase())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    final hasGoogle = normalizedProviders.contains('google');
    final hasTelegram = normalizedProviders.contains('telegram');
    final canAddGoogle = !hasGoogle && googleVisible;
    final canAddTelegram = !hasTelegram;
    final canUnlink = normalizedProviders.length > 1;

    final primarySubtitle = _primaryAccountLabel(authState, lang);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          key: const Key('account_signed_in_card'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppTokens.positive.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTokens.positive.withValues(alpha: 0.14),
                  border: Border.all(
                    color: AppTokens.positive.withValues(alpha: 0.55),
                    width: 1.2,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.verified_user_rounded,
                  color: AppTokens.positive,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            AppStrings.get('auth_account_title', lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        SettingsStatusChip(
                          label: AppStrings.get(
                            'auth_account_signed_in_badge',
                            lang,
                          ),
                          color: AppTokens.positive,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      primarySubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface
                            .withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildErrorBanner(theme),
        ],
        const SizedBox(height: 18),
        SettingsSectionTitle(
          title: AppStrings.get('auth_account_connected_methods', lang),
        ),
        SettingsCardGroup(
          children: [
            for (final provider in normalizedProviders)
              _buildConnectedProviderRow(
                theme: theme,
                lang: lang,
                provider: provider,
                authState: authState,
                canUnlink: canUnlink,
                isBusy: isBusy,
              ),
          ],
        ),
        if (!canUnlink) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              AppStrings.get('auth_account_last_method_hint', lang),
              key: const Key('account_last_method_hint'),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.56),
              ),
            ),
          ),
        ],
        if (canAddGoogle || canAddTelegram || isWaitingTg) ...[
          const SizedBox(height: 18),
          SettingsSectionTitle(
            title: AppStrings.get('auth_account_add_method_title', lang),
          ),
          if (isWaitingTg)
            _buildTelegramWaitingBox(theme, lang)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canAddGoogle) ...[
                  OutlinedButton.icon(
                    key: const Key('account_link_google_btn'),
                    onPressed: isBusy
                        ? null
                        : () => _handleGoogleAction(lang, isLink: true),
                    icon: _isGoogleBusy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.g_mobiledata_rounded, size: 22),
                    label: Text(
                      AppStrings.get('auth_account_add_google_btn', lang),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      foregroundColor: theme.colorScheme.onSurface,
                    ),
                  ),
                  if (canAddTelegram) const SizedBox(height: 10),
                ],
                if (canAddTelegram)
                  ElevatedButton.icon(
                    key: const Key('account_link_telegram_btn'),
                    onPressed: isBusy
                        ? null
                        : () => _handleTelegramAction(lang, isLink: true),
                    icon: isStartingTg
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      AppStrings.get('auth_account_add_telegram_btn', lang),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                    ),
                  ),
              ],
            ),
        ],
        const SizedBox(height: 22),
        SettingsCardGroup(
          children: [
            SettingsNavRow(
              key: const Key('account_sign_out_btn'),
              icon: Icons.logout_rounded,
              iconColor: AppTokens.warning,
              title: AppStrings.get('auth_account_sign_out_btn', lang),
              showChevron: false,
              onTap: () {
                if (!isBusy) {
                  _handleSignOut(lang);
                }
              },
            ),
            SettingsNavRow(
              key: const Key('account_delete_btn'),
              icon: Icons.delete_forever_rounded,
              iconColor: AppTokens.negative,
              title: AppStrings.get('auth_account_delete_btn', lang),
              subtitle: AppStrings.get('auth_account_delete_desc', lang),
              showChevron: false,
              onTap: () {
                if (!isBusy) {
                  _handleDeleteAccount(context, settingsService, lang);
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConnectedProviderRow({
    required ThemeData theme,
    required String lang,
    required String provider,
    required AuthState authState,
    required bool canUnlink,
    required bool isBusy,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final IconData icon;
    final Color iconColor;
    final String title;
    final String subtitle;

    if (provider == 'google') {
      icon = Icons.g_mobiledata_rounded;
      iconColor = const Color(0xFF4285F4);
      title = AppStrings.get('auth_account_provider_google', lang);
      subtitle = (authState.emailMasked != null &&
              authState.emailMasked!.trim().isNotEmpty)
          ? authState.emailMasked!.trim()
          : AppStrings.get('auth_account_connected_label', lang);
    } else if (provider == 'telegram') {
      icon = Icons.send_rounded;
      iconColor = const Color(0xFF229ED9);
      title = AppStrings.get('auth_account_provider_telegram', lang);
      final rawUser = authState.telegramUsername?.trim();
      subtitle = (rawUser != null && rawUser.isNotEmpty)
          ? (rawUser.startsWith('@') ? rawUser : '@$rawUser')
          : AppStrings.get('auth_account_connected_label', lang);
    } else {
      icon = Icons.vpn_key_rounded;
      iconColor = theme.colorScheme.primary;
      title = provider;
      subtitle = AppStrings.get('auth_account_connected_label', lang);
    }

    return Padding(
      key: Key('account_provider_row_$provider'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: isDark ? 0.16 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            key: Key('account_unlink_${provider}_btn'),
            tooltip: AppStrings.get('auth_account_remove_method', lang),
            onPressed: (canUnlink && !isBusy)
                ? () => _handleUnlinkProvider(provider, lang)
                : null,
            icon: Icon(
              Icons.link_off_rounded,
              size: 19,
              color: canUnlink
                  ? AppTokens.negative
                  : theme.colorScheme.onSurface.withValues(alpha: 0.28),
            ),
          ),
        ],
      ),
    );
  }

  String _primaryAccountLabel(AuthState authState, String lang) {
    final email = authState.emailMasked?.trim();
    if (email != null && email.isNotEmpty) return email;
    final rawTg = authState.telegramUsername?.trim();
    if (rawTg != null && rawTg.isNotEmpty) {
      return rawTg.startsWith('@') ? rawTg : '@$rawTg';
    }
    if (authState.providers.isNotEmpty) {
      return authState.providers.map((p) {
        final low = p.trim().toLowerCase();
        if (low == 'google') {
          return AppStrings.get('auth_account_provider_google', lang);
        }
        if (low == 'telegram') {
          return AppStrings.get('auth_account_provider_telegram', lang);
        }
        return p;
      }).join(' · ');
    }
    return AppStrings.get('auth_account_signed_in_badge', lang);
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final lang = settingsService.settings.language;
    final theme = Theme.of(context);
    final googleVisible =
        widget.googleEnabledOverride ?? _authService.isGoogleSignInEnabled;

    return SettingsSubPageScaffold(
      title: AppStrings.get('auth_account_title', lang),
      lang: lang,
      body: ValueListenableBuilder<AuthState>(
        valueListenable: _authService.state,
        builder: (context, authState, _) {
          return ValueListenableBuilder<TelegramLoginPhase>(
            valueListenable: _authService.telegramLoginPhase,
            builder: (context, tgPhase, _) {
              if (!authState.isSignedIn) {
                return _buildGuestBody(
                  context,
                  theme,
                  lang,
                  googleVisible,
                  tgPhase,
                );
              }
              return _buildSignedInBody(
                context,
                settingsService,
                theme,
                lang,
                authState,
                googleVisible,
                tgPhase,
              );
            },
          );
        },
      ),
    );
  }
}
