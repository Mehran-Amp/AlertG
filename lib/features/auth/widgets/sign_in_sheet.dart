import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/services/auth_service.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/services/settings_service.dart';

/// Optional sign-in modal bottom sheet shown once on first alert creation (AC6a).
///
/// Alert creation is never blocked on sign-in. Dismissing saves the preference
/// in [SettingsService] and allows at most one reminder after
/// [kReminderCooldown] (7 days) or upon reaching alert #[kSecondPromptAlertCountThreshold] (3rd).
class SignInSheet extends StatefulWidget {
  /// Wait duration before offering one follow-up reminder after dismissal.
  static const Duration kReminderCooldown = Duration(days: 7);

  /// Alert count threshold at which one follow-up reminder is allowed.
  static const int kSecondPromptAlertCountThreshold = 3;

  /// Maximum number of automatic prompts across guest sessions (initial + 1 reminder).
  static const int kMaxAutomaticPrompts = 2;

  final AuthService authService;
  final SettingsService settingsService;
  final int totalAlertCount;
  final DateTime? nowUtc;
  final bool? googleEnabledOverride;
  final bool showNotNowButton;
  final bool recordDismissalOnNotNow;

  const SignInSheet({
    super.key,
    required this.authService,
    required this.settingsService,
    this.totalAlertCount = 1,
    this.nowUtc,
    this.googleEnabledOverride,
    this.showNotNowButton = true,
    this.recordDismissalOnNotNow = true,
  });

  static AuthService _resolveAuthService(
    BuildContext context,
    AuthService? override,
  ) {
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

  /// Evaluates whether the optional sign-in prompt should appear after creating a new alert.
  static bool shouldPromptOnAlertCreation({
    required AuthState authState,
    required AppSettings settings,
    required int totalAlertCount,
    DateTime? nowUtc,
  }) {
    if (authState.isSignedIn) return false;
    if (totalAlertCount < 1) return false;

    final dismissCount = settings.signInPromptDismissCount > 0
        ? settings.signInPromptDismissCount
        : (settings.signInPromptDismissedAtUtc != null ? 1 : 0);

    // Never dismissed before: prompt on first created alert.
    if (dismissCount == 0 && settings.signInPromptDismissedAtUtc == null) {
      return true;
    }

    // At most one follow-up reminder after the initial dismissal.
    if (dismissCount >= kMaxAutomaticPrompts) {
      return false;
    }

    final now = (nowUtc ?? DateTime.now()).toUtc();
    final dismissedAt = settings.signInPromptDismissedAtUtc?.toUtc();
    final cooldownElapsed = dismissedAt != null &&
        !now.isBefore(dismissedAt.add(kReminderCooldown));
    final reachedThirdAlert =
        totalAlertCount >= kSecondPromptAlertCountThreshold &&
            settings.signInPromptDismissedAtAlertCount <
                kSecondPromptAlertCountThreshold;

    return cooldownElapsed || reachedThirdAlert;
  }

  /// Shows [SignInSheet] only if [shouldPromptOnAlertCreation] returns `true`.
  static Future<bool?> maybePromptAfterAlertCreation(
    BuildContext context, {
    required SettingsService settingsService,
    required int totalAlertCount,
    AuthService? authService,
    DateTime? nowUtc,
    bool? googleEnabledOverride,
  }) async {
    final resolvedAuth = _resolveAuthService(context, authService);
    if (!shouldPromptOnAlertCreation(
      authState: resolvedAuth.state.value,
      settings: settingsService.settings,
      totalAlertCount: totalAlertCount,
      nowUtc: nowUtc,
    )) {
      return null;
    }
    if (!context.mounted) return null;

    return show(
      context,
      authService: resolvedAuth,
      settingsService: settingsService,
      totalAlertCount: totalAlertCount,
      nowUtc: nowUtc,
      googleEnabledOverride: googleEnabledOverride,
      recordDismissal: true,
    );
  }

  /// Presents the sign-in bottom sheet and optionally records dismissal if closed without login.
  static Future<bool?> show(
    BuildContext context, {
    AuthService? authService,
    SettingsService? settingsService,
    int totalAlertCount = 1,
    DateTime? nowUtc,
    bool? googleEnabledOverride,
    bool showNotNowButton = true,
    bool recordDismissal = true,
  }) async {
    final resolvedAuth = _resolveAuthService(context, authService);
    final resolvedSettings = settingsService ?? context.read<SettingsService>();

    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SignInSheet(
        authService: resolvedAuth,
        settingsService: resolvedSettings,
        totalAlertCount: totalAlertCount,
        nowUtc: nowUtc,
        googleEnabledOverride: googleEnabledOverride,
        showNotNowButton: showNotNowButton,
        recordDismissalOnNotNow: recordDismissal,
      ),
    );

    // Swipe-down or barrier tap returns null; persist dismissal once so it won't nag.
    if (res == null && recordDismissal && !resolvedAuth.isSignedIn) {
      await resolvedSettings.markSignInPromptDismissed(
        totalAlertCount: totalAlertCount,
        nowUtc: nowUtc,
      );
    }
    return res;
  }

  /// Localized user-facing message for an [AuthResultStatus].
  static String localizedErrorMessage(AuthResultStatus status, String lang) {
    switch (status) {
      case AuthResultStatus.ok:
      case AuthResultStatus.linked:
        return '';
      case AuthResultStatus.cancelled:
        return AppStrings.get('auth_err_cancelled', lang);
      case AuthResultStatus.notConfigured:
        return AppStrings.get('auth_err_not_configured', lang);
      case AuthResultStatus.invalidToken:
        return AppStrings.get('auth_err_invalid_token', lang);
      case AuthResultStatus.alreadyLinked:
        return AppStrings.get('auth_err_already_linked', lang);
      case AuthResultStatus.rateLimited:
        return AppStrings.get('auth_err_rate_limited', lang);
      case AuthResultStatus.expired:
        return AppStrings.get('auth_err_expired', lang);
      case AuthResultStatus.networkError:
        return AppStrings.get('auth_err_network', lang);
      case AuthResultStatus.serverError:
        return AppStrings.get('auth_err_generic', lang);
    }
  }

  @override
  State<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<SignInSheet> {
  bool _isGoogleBusy = false;
  bool _startedTelegramHere = false;
  String? _errorMessage;

  @override
  void dispose() {
    if (_startedTelegramHere &&
        widget.authService.telegramLoginPhase.value !=
            TelegramLoginPhase.idle) {
      widget.authService.cancelTelegramSignIn();
    }
    super.dispose();
  }

  Future<void> _handleGooglePressed(String lang) async {
    if (_isGoogleBusy) return;
    setState(() {
      _isGoogleBusy = true;
      _errorMessage = null;
    });
    final res = await widget.authService.signInWithGoogle();
    if (!mounted) return;
    setState(() => _isGoogleBusy = false);
    if (res.isOk) {
      Navigator.of(context).pop(true);
      return;
    }
    if (!res.isCancelled) {
      setState(() {
        _errorMessage = SignInSheet.localizedErrorMessage(res.status, lang);
      });
    }
  }

  Future<void> _handleTelegramPressed(String lang) async {
    if (_isGoogleBusy ||
        widget.authService.telegramLoginPhase.value !=
            TelegramLoginPhase.idle) {
      return;
    }
    setState(() {
      _startedTelegramHere = true;
      _errorMessage = null;
    });
    final res = await widget.authService.signInWithTelegram();
    _startedTelegramHere = false;
    if (!mounted) return;
    if (res.isOk) {
      Navigator.of(context).pop(true);
      return;
    }
    if (!res.isCancelled) {
      setState(() {
        _errorMessage = SignInSheet.localizedErrorMessage(res.status, lang);
      });
    }
  }

  Future<void> _handleRecheckTelegram() async {
    await widget.authService.checkTelegramSignInNow();
  }

  void _handleCancelTelegram() {
    _startedTelegramHere = false;
    widget.authService.cancelTelegramSignIn();
  }

  Future<void> _handleNotNow() async {
    if (_startedTelegramHere &&
        widget.authService.telegramLoginPhase.value !=
            TelegramLoginPhase.idle) {
      _startedTelegramHere = false;
      widget.authService.cancelTelegramSignIn();
    }
    if (widget.recordDismissalOnNotNow && !widget.authService.isSignedIn) {
      await widget.settingsService.markSignInPromptDismissed(
        totalAlertCount: widget.totalAlertCount,
        nowUtc: widget.nowUtc,
      );
    }
    if (mounted) {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lang = widget.settingsService.settings.language;
    final isRtl = AppStrings.isRtl(lang);
    final googleVisible =
        widget.googleEnabledOverride ?? widget.authService.isGoogleSignInEnabled;

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          key: const Key('sign_in_sheet'),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: ValueListenableBuilder<TelegramLoginPhase>(
            valueListenable: widget.authService.telegramLoginPhase,
            builder: (context, tgPhase, _) {
              final isStartingTg = tgPhase == TelegramLoginPhase.starting;
              final isWaitingTg = tgPhase == TelegramLoginPhase.waitingForBot;
              final isBusy = _isGoogleBusy || isStartingTg || isWaitingTg;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.dividerColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color:
                              theme.colorScheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.cloud_done_outlined,
                          color: theme.colorScheme.primary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.get('auth_signin_sheet_title', lang),
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppStrings.get('auth_signin_sheet_body', lang),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.78),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      key: const Key('sign_in_error_text'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.error.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              theme.colorScheme.error.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  if (isWaitingTg) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  AppStrings.get(
                                    'auth_telegram_waiting_msg',
                                    lang,
                                  ),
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
                                  key: const Key('sign_in_telegram_recheck_btn'),
                                  onPressed: _handleRecheckTelegram,
                                  child: Text(
                                    AppStrings.get(
                                      'auth_telegram_recheck_btn',
                                      lang,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton(
                                key: const Key('sign_in_telegram_cancel_btn'),
                                onPressed: _handleCancelTelegram,
                                child: Text(
                                  AppStrings.get(
                                    'auth_telegram_cancel_btn',
                                    lang,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 18),
                    if (googleVisible) ...[
                      OutlinedButton.icon(
                        key: const Key('sign_in_google_btn'),
                        onPressed:
                            isBusy ? null : () => _handleGooglePressed(lang),
                        icon: _isGoogleBusy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.g_mobiledata_rounded, size: 22),
                        label: Text(
                          AppStrings.get('auth_signin_google_btn', lang),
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
                      key: const Key('sign_in_telegram_btn'),
                      onPressed:
                          isBusy ? null : () => _handleTelegramPressed(lang),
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
                      ),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                    ),
                  ],
                  if (widget.showNotNowButton) ...[
                    const SizedBox(height: 10),
                    TextButton(
                      key: const Key('sign_in_not_now_btn'),
                      onPressed: _handleNotNow,
                      child: Text(
                        AppStrings.get('auth_signin_not_now_btn', lang),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
