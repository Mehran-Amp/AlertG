import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/tokens.dart';
import '../../auth/widgets/sign_in_sheet.dart';
import '../../settings/services/settings_service.dart';
import '../models/subscription_tier.dart';
import '../services/billing_adapter.dart';
import '../services/billing_verification_client.dart';
import '../services/plan_config_service.dart';
import '../services/subscription_policy.dart';

/// Clean, store-agnostic Free / Plus / Premium plan comparison and upgrade page.
///
/// Supports CafeBazaar, Myket, Google Play, and App Store via [BillingAdapter]
/// without hardcoding prices or faking purchases before store SDK activation.
class SubscriptionPlansPage extends StatefulWidget {
  final BillingAdapter? billingAdapter;
  final SubscriptionTier? initialSelectedTier;
  final AuthService? authService;
  final BillingVerificationClient? billingVerifier;
  final PlanConfigService? planConfigService;

  const SubscriptionPlansPage({
    super.key,
    this.billingAdapter,
    this.initialSelectedTier,
    this.authService,
    this.billingVerifier,
    this.planConfigService,
  });

  @override
  State<SubscriptionPlansPage> createState() => _SubscriptionPlansPageState();
}

class _SubscriptionPlansPageState extends State<SubscriptionPlansPage> {
  late BillingAdapter _adapter;
  late BillingVerificationClient _verifier;
  late PlanConfigService _planConfigService;
  late SubscriptionTier _selectedTier;
  BillingPeriod _selectedPeriod = BillingPeriod.quarterly;
  List<SubscriptionProduct> _products = SubscriptionProduct.canonicalCatalog;
  bool _busy = false;
  bool _initializedTier = false;

  void _onPlanConfigChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _adapter = widget.billingAdapter ?? StoreBillingRegistry.activeAdapter;
    _verifier = widget.billingVerifier ?? BillingVerificationClient.instance;
    _planConfigService = widget.planConfigService ?? PlanConfigService.instance;
    _planConfigService.addListener(_onPlanConfigChanged);
    _selectedTier = widget.initialSelectedTier ?? SubscriptionTier.plus;
    _loadCatalog();
    if (widget.planConfigService != null || widget.billingAdapter == null) {
      _planConfigService.refreshFromServer();
    }
  }

  @override
  void dispose() {
    _planConfigService.removeListener(_onPlanConfigChanged);
    super.dispose();
  }

  AuthService _resolveAuthService() {
    if (widget.authService != null) return widget.authService!;
    try {
      return Provider.of<AuthService>(context, listen: false);
    } catch (_) {}
    return AuthService.instance;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedTier && widget.initialSelectedTier == null) {
      final current = context.read<SettingsService>().settings.effectiveSubscriptionTier;
      _selectedTier = current == SubscriptionTier.free ? SubscriptionTier.plus : current;
      _initializedTier = true;
    }
  }

  Future<void> _loadCatalog() async {
    try {
      final list = await _adapter.fetchProducts();
      if (!mounted) return;
      if (list.isNotEmpty) {
        setState(() => _products = list);
      }
    } catch (_) {
      // Fallback safely to canonical catalog if store query fails.
    }
  }

  String _storeDisplayName(StoreChannel channel, String lang) {
    final isFa = lang == 'fa';
    switch (channel) {
      case StoreChannel.cafeBazaar:
        return isFa ? 'کافه‌بازار' : 'CafeBazaar';
      case StoreChannel.myket:
        return isFa ? 'مایکت' : 'Myket';
      case StoreChannel.googlePlay:
        return isFa ? 'گوگل‌پلی' : 'Google Play';
      case StoreChannel.appStore:
        return isFa ? 'اپ‌استور' : 'App Store';
      case StoreChannel.direct:
        return isFa ? 'استور رسمی' : 'Official Store';
    }
  }

  String _tierLabel(SubscriptionTier tier, String lang) {
    switch (tier) {
      case SubscriptionTier.free:
        return AppStrings.get('sub_tier_free', lang);
      case SubscriptionTier.plus:
        return AppStrings.get('sub_tier_plus', lang);
      case SubscriptionTier.premium:
        return AppStrings.get('sub_tier_premium', lang);
    }
  }

  Color _tierAccent(SubscriptionTier tier, ThemeData theme) {
    switch (tier) {
      case SubscriptionTier.free:
        return theme.colorScheme.onSurface.withValues(alpha: 0.65);
      case SubscriptionTier.plus:
        return theme.colorScheme.primary;
      case SubscriptionTier.premium:
        return AppTokens.warning;
    }
  }

  IconData _tierIcon(SubscriptionTier tier) {
    switch (tier) {
      case SubscriptionTier.free:
        return Icons.bolt_outlined;
      case SubscriptionTier.plus:
        return Icons.auto_awesome_rounded;
      case SubscriptionTier.premium:
        return Icons.workspace_premium_rounded;
    }
  }

  SubscriptionProduct? _productFor(SubscriptionTier tier, BillingPeriod period) {
    if (tier == SubscriptionTier.free) return null;
    for (final p in _products) {
      if (p.tier == tier && p.period == period) return p;
    }
    return SubscriptionProduct.forSelection(tier, period);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  int _remainingDays(DateTime? expiresAtUtc) {
    if (expiresAtUtc == null) return 0;
    final diff = expiresAtUtc.toUtc().difference(DateTime.now().toUtc());
    if (diff.isNegative || diff == Duration.zero) return 0;
    const dayMicros = Duration.microsecondsPerDay;
    return (diff.inMicroseconds + dayMicros - 1) ~/ dayMicros;
  }

  Future<bool> _showUpgradeConfirmDialog(
    String lang,
    SubscriptionTier currentTier,
    int remainingDays,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        bool confirmed = false;
        return Directionality(
          textDirection:
              AppStrings.isRtl(lang) ? TextDirection.rtl : TextDirection.ltr,
          child: StatefulBuilder(
            builder: (ctx, setDialogState) {
              return AlertDialog(
                key: const Key('sub_upgrade_confirm_dialog'),
                title: Text(AppStrings.get('sub_upgrade_confirm_title', lang)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppStrings.tr('sub_upgrade_confirm_body', lang, {
                        'days': remainingDays.toString(),
                        'tier': _tierLabel(currentTier, lang),
                      }),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      key: const Key('sub_upgrade_confirm_checkbox'),
                      value: confirmed,
                      onChanged: (val) =>
                          setDialogState(() => confirmed = val ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        AppStrings.get('sub_upgrade_confirm_checkbox', lang),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    key: const Key('sub_upgrade_confirm_cancel_btn'),
                    onPressed: () => Navigator.of(dialogCtx).pop(false),
                    child: Text(
                      AppStrings.get('sub_upgrade_confirm_cancel', lang),
                    ),
                  ),
                  ElevatedButton(
                    key: const Key('sub_upgrade_confirm_continue_btn'),
                    onPressed: confirmed
                        ? () => Navigator.of(dialogCtx).pop(true)
                        : null,
                    child: Text(
                      AppStrings.get('sub_upgrade_confirm_continue', lang),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
    return result == true;
  }

  Future<bool> _verifyAndApplyReceipt({
    required AuthService authService,
    required SettingsService settingsService,
    required PurchaseOutcome outcome,
    required String fallbackSkuId,
    required String lang,
    bool showFeedback = true,
  }) async {
    final sessionToken = authService.sessionToken;
    final receiptToken = outcome.receiptToken?.trim() ?? '';
    if (!authService.isSignedIn ||
        sessionToken == null ||
        sessionToken.trim().isEmpty ||
        receiptToken.isEmpty) {
      if (showFeedback) {
        _showSnack(AppStrings.get('sub_login_required_snack', lang));
      }
      return false;
    }

    final verifyResult = await _verifier.verifyPurchase(
      sessionToken: sessionToken,
      store: _adapter.channel,
      skuId: (outcome.skuId?.trim().isNotEmpty ?? false)
          ? outcome.skuId!.trim()
          : fallbackSkuId,
      purchaseToken: receiptToken,
      orderId: outcome.orderId,
      productType: outcome.productType,
    );
    if (!mounted) return false;

    if (verifyResult.isVerified && verifyResult.tier != null) {
      await settingsService.setSubscriptionTier(
        verifyResult.tier!,
        expiresAtUtc: verifyResult.expiresAtUtc,
        storeChannel: _adapter.channel,
      );
      if (verifyResult.shouldConsume) {
        // Consume strictly AFTER server confirmation so retries remain safe.
        await _adapter.consumePurchase(receiptToken);
      }
      if (showFeedback) {
        _showSnack(
          '${AppStrings.get('sub_badge_current', lang)}: ${_tierLabel(verifyResult.tier!, lang)}',
        );
      }
      return true;
    }

    if (showFeedback) {
      if (verifyResult.status == BillingVerifyStatus.pendingVerification) {
        _showSnack(AppStrings.get('sub_verify_pending_snack', lang));
      } else if (verifyResult.status == BillingVerifyStatus.lowerTierActive) {
        _showSnack(AppStrings.get('sub_lower_tier_active_snack', lang));
      } else if (verifyResult.status == BillingVerifyStatus.unauthorized) {
        _showSnack(AppStrings.get('sub_login_required_snack', lang));
      } else {
        _showSnack(AppStrings.get('sub_verify_failed_snack', lang));
      }
    }
    return false;
  }

  Future<void> _handlePurchase(String lang) async {
    if (_busy || _selectedTier == SubscriptionTier.free) return;
    final settingsService = context.read<SettingsService>();
    final initialTier = settingsService.settings.effectiveSubscriptionTier;
    if (initialTier != SubscriptionTier.free &&
        _selectedTier.rank < initialTier.rank) {
      _showSnack(AppStrings.get('sub_downgrade_blocked_desc', lang));
      return;
    }

    final product = _productFor(_selectedTier, _selectedPeriod);
    if (product == null) return;

    // Show honest pending message immediately when the store SDK is not activated yet.
    if (!_adapter.isConfigured) {
      final storeName = _storeDisplayName(_adapter.channel, lang);
      _showSnack(AppStrings.tr('sub_store_pending_snack', lang, {'store': storeName}));
      return;
    }

    final authService = _resolveAuthService();

    final allowed = await SubscriptionPolicy.guardSubscriptionPurchase(
      authState: authService.state.value,
      onRequireSignIn: () => SignInSheet.show(
        context,
        authService: authService,
        settingsService: settingsService,
        recordDismissal: false,
      ),
    );
    if (!mounted) return;
    if (!allowed || !authService.isSignedIn) {
      _showSnack(AppStrings.get('sub_login_required_snack', lang));
      return;
    }

    final currentSettings = settingsService.settings;
    final currentTier = currentSettings.effectiveSubscriptionTier;
    if (currentTier != SubscriptionTier.free &&
        _selectedTier.rank < currentTier.rank) {
      _showSnack(AppStrings.get('sub_downgrade_blocked_desc', lang));
      return;
    }
    if (currentTier != SubscriptionTier.free &&
        _selectedTier.rank > currentTier.rank) {
      final remainingDays =
          _remainingDays(currentSettings.subscriptionExpiresAtUtc);
      final confirmed =
          await _showUpgradeConfirmDialog(lang, currentTier, remainingDays);
      if (!mounted || !confirmed) return;
    }

    setState(() => _busy = true);
    try {
      final outcome = await _adapter.purchase(
        product,
        developerPayload: authService.acctId,
      );
      if (!mounted) return;

      if (outcome.status == PurchaseStatus.unavailable) {
        final storeName = _storeDisplayName(_adapter.channel, lang);
        _showSnack(AppStrings.tr('sub_store_pending_snack', lang, {'store': storeName}));
        return;
      }
      if (outcome.status == PurchaseStatus.cancelled) {
        return;
      }
      if (outcome.status == PurchaseStatus.failed) {
        _showSnack(AppStrings.get('sub_verify_failed_snack', lang));
        return;
      }

      if (outcome.receiptToken != null && outcome.receiptToken!.trim().isNotEmpty) {
        await _verifyAndApplyReceipt(
          authService: authService,
          settingsService: settingsService,
          outcome: outcome,
          fallbackSkuId: product.skuId,
          lang: lang,
        );
      } else {
        _showSnack(AppStrings.get('sub_verify_failed_snack', lang));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleRestore(String lang) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final authService = _resolveAuthService();
      final settingsService = context.read<SettingsService>();
      SubscriptionTier bestTier = SubscriptionTier.free;
      DateTime? bestExpiry;
      bool sawPending = false;
      bool sawLowerTierActive = false;

      // 1. Pull server-authoritative entitlement first (handles cross-device restores).
      if (authService.isSignedIn && (authService.sessionToken?.isNotEmpty ?? false)) {
        final ent = await _verifier.fetchEntitlement(
          sessionToken: authService.sessionToken!,
        );
        if (!mounted) return;
        if (ent.ok && ent.tier != SubscriptionTier.free) {
          bestTier = ent.tier;
          bestExpiry = ent.expiresAtUtc;
        }
      }

      // 2. Query local store inventory for any unverified / unconsumed receipts.
      final outcome = await _adapter.restorePurchases();
      if (!mounted) return;

      if (outcome.pendingReceipts.isNotEmpty) {
        if (!authService.isSignedIn || (authService.sessionToken?.isEmpty ?? true)) {
          _showSnack(AppStrings.get('sub_login_required_snack', lang));
          return;
        }
        final seenTokens = <String>{};
        for (final receipt in outcome.pendingReceipts) {
          final token = receipt.receiptToken?.trim() ?? '';
          if (token.isEmpty || !seenTokens.add(token)) continue;
          final verifyRes = await _verifier.verifyPurchase(
            sessionToken: authService.sessionToken!,
            store: _adapter.channel,
            skuId: receipt.skuId ?? '',
            purchaseToken: token,
            orderId: receipt.orderId,
            productType: receipt.productType,
          );
          if (!mounted) return;
          if (verifyRes.isVerified && verifyRes.tier != null) {
            if (verifyRes.shouldConsume) {
              await _adapter.consumePurchase(token);
            }
            if (verifyRes.tier!.rank >= bestTier.rank) {
              bestTier = verifyRes.tier!;
              bestExpiry = verifyRes.expiresAtUtc;
            }
          } else if (verifyRes.status == BillingVerifyStatus.pendingVerification) {
            sawPending = true;
          } else if (verifyRes.status == BillingVerifyStatus.lowerTierActive) {
            sawLowerTierActive = true;
          }
        }
      }

      if (bestTier != SubscriptionTier.free) {
        await settingsService.setSubscriptionTier(
          bestTier,
          expiresAtUtc: bestExpiry,
          storeChannel: _adapter.channel,
        );
        if (sawLowerTierActive) {
          _showSnack(AppStrings.get('sub_lower_tier_active_snack', lang));
        } else {
          _showSnack('${AppStrings.get('sub_badge_current', lang)}: ${_tierLabel(bestTier, lang)}');
        }
      } else if (sawLowerTierActive) {
        _showSnack(AppStrings.get('sub_lower_tier_active_snack', lang));
      } else if (sawPending) {
        _showSnack(AppStrings.get('sub_verify_pending_snack', lang));
      } else {
        _showSnack(AppStrings.get('sub_restore_none_snack', lang));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatIntervalLabel(int seconds, String lang, {bool isCrypto = true}) {
    if (isCrypto) {
      if (seconds == 2) return AppStrings.get('sub_val_speed_2s', lang);
      if (seconds == 30) return AppStrings.get('sub_val_speed_30s', lang);
      if (seconds == 300) return AppStrings.get('sub_val_speed_5m', lang);
    } else {
      if (seconds == 180) return AppStrings.get('sub_val_speed_3m', lang);
      if (seconds == 900) return AppStrings.get('sub_val_speed_15m', lang);
    }
    return seconds >= 60 && seconds % 60 == 0
        ? '${seconds ~/ 60}m'
        : '${seconds}s';
  }

  List<_PlanFeatureSpec> _buildFeatureSpecs(SubscriptionTier tier, String lang) {
    final ent = PlanEntitlements.forTier(tier);
    final isPlusOrHigher = tier.isAtLeast(SubscriptionTier.plus);
    final hasAdvancedConditions = ent.allowDualActiveChannel ||
        ent.allowBourseQueueAlerts ||
        ent.allowVolumeAlerts ||
        ent.allowMacroAlerts;
    final hasPremiumPhonePerks = ent.allowTtsVoice || ent.allowSosFlash;
    final hasPlusPhonePerks = ent.allowCustomRingtone || ent.allowDualRingtone;
    final hasAllThemes = ent.allowedThemePalettes.length >
        PlanEntitlements.freeBaseThemes.length;

    final String triggerModeLabel;
    if (ent.allowRecurring && ent.allowDualActiveChannel) {
      triggerModeLabel = AppStrings.get('sub_val_mode_premium', lang);
    } else if (ent.allowRecurring) {
      triggerModeLabel = AppStrings.get('sub_val_mode_recurring', lang);
    } else {
      triggerModeLabel = AppStrings.get('sub_val_mode_oneshot', lang);
    }

    final String phoneLabel;
    if (hasPremiumPhonePerks) {
      phoneLabel = AppStrings.get('sub_val_phone_premium', lang);
    } else if (hasPlusPhonePerks) {
      phoneLabel = AppStrings.get('sub_val_phone_plus', lang);
    } else {
      phoneLabel = AppStrings.get('sub_val_phone_free', lang);
    }

    final String telegramLabel;
    if (!ent.allowTelegramAlerts || ent.maxTelegramAlerts == 0) {
      telegramLabel = AppStrings.get('sub_val_none', lang);
    } else if (ent.allowTelegramFcmFallback) {
      telegramLabel = AppStrings.get('sub_val_tg_premium', lang);
    } else if (ent.maxTelegramAlerts != null) {
      telegramLabel = AppStrings.tr(
        'sub_val_tg_free',
        lang,
        {'count': '${ent.maxTelegramAlerts}'},
      );
    } else {
      telegramLabel = AppStrings.get('sub_val_tg_plus', lang);
    }

    final String eventsLabel;
    final reminders = ent.maxEventReminders;
    if (reminders == null) {
      eventsLabel = AppStrings.get('sub_val_events_premium', lang);
    } else if (reminders == 0) {
      eventsLabel = AppStrings.get('sub_val_events_free', lang);
    } else if (reminders == 3) {
      eventsLabel = AppStrings.get('sub_val_events_plus', lang);
    } else {
      eventsLabel = '+ $reminders';
    }

    return [
      _PlanFeatureSpec(
        icon: Icons.notifications_active_outlined,
        label: AppStrings.get('sub_feat_active_alerts', lang),
        value: AppStrings.tr('sub_val_alerts_count', lang, {'count': '${ent.maxActiveAlerts}'}),
        included: true,
        highlight: isPlusOrHigher,
      ),
      _PlanFeatureSpec(
        icon: Icons.public_rounded,
        label: AppStrings.get('sub_feat_markets', lang),
        value: AppStrings.get('sub_val_all_markets', lang),
        included: ent.allMarketsAccess,
      ),
      _PlanFeatureSpec(
        icon: Icons.tune_rounded,
        label: AppStrings.get('sub_feat_conditions', lang),
        value: hasAdvancedConditions
            ? AppStrings.get('sub_val_cond_premium', lang)
            : AppStrings.get('sub_val_cond_core', lang),
        included: true,
        highlight: hasAdvancedConditions,
      ),
      _PlanFeatureSpec(
        icon: Icons.repeat_rounded,
        label: AppStrings.get('sub_feat_trigger_mode', lang),
        value: triggerModeLabel,
        included: true,
        highlight: ent.allowRecurring,
      ),
      _PlanFeatureSpec(
        icon: Icons.speed_rounded,
        label: AppStrings.get('sub_feat_crypto_speed', lang),
        value: _formatIntervalLabel(ent.minCryptoIntervalSeconds, lang, isCrypto: true),
        included: true,
        highlight: ent.minCryptoIntervalSeconds < PlanEntitlements.free.minCryptoIntervalSeconds,
      ),
      _PlanFeatureSpec(
        icon: Icons.schedule_rounded,
        label: AppStrings.get('sub_feat_market_speed', lang),
        value: _formatIntervalLabel(ent.minNonCryptoIntervalSeconds, lang, isCrypto: false),
        included: true,
        highlight: ent.minNonCryptoIntervalSeconds < PlanEntitlements.free.minNonCryptoIntervalSeconds,
      ),
      _PlanFeatureSpec(
        icon: Icons.campaign_outlined,
        label: AppStrings.get('sub_feat_phone_delivery', lang),
        value: phoneLabel,
        included: true,
        highlight: hasPlusPhonePerks || hasPremiumPhonePerks,
      ),
      _PlanFeatureSpec(
        icon: Icons.send_rounded,
        label: AppStrings.get('sub_feat_telegram', lang),
        value: telegramLabel,
        included: ent.allowTelegramAlerts && ent.maxTelegramAlerts != 0,
        highlight: ent.allowTelegramFcmFallback,
      ),
      _PlanFeatureSpec(
        icon: Icons.event_available_rounded,
        label: AppStrings.get('sub_feat_events', lang),
        value: eventsLabel,
        included: true,
        highlight: reminders == null || reminders > 0,
      ),
      _PlanFeatureSpec(
        icon: Icons.widgets_outlined,
        label: AppStrings.get('sub_feat_widget', lang),
        value: ent.allowHomeWidget
            ? AppStrings.get('sub_val_widget_live', lang)
            : AppStrings.get('sub_val_locked', lang),
        included: ent.allowHomeWidget,
        highlight: ent.allowHomeWidget,
      ),
      _PlanFeatureSpec(
        icon: Icons.palette_outlined,
        label: AppStrings.get('sub_feat_themes', lang),
        value: hasAllThemes
            ? AppStrings.get('sub_val_themes_all', lang)
            : AppStrings.get('sub_val_themes_free', lang),
        included: true,
        highlight: hasAllThemes,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isRtl = AppStrings.isRtl(lang);
    final theme = Theme.of(context);
    final currentTier = settings.effectiveSubscriptionTier;
    final selectedAccent = _tierAccent(_selectedTier, theme);
    final selectedProduct = _productFor(_selectedTier, _selectedPeriod);
    final specs = _buildFeatureSpecs(_selectedTier, lang);
    final storeName = _storeDisplayName(_adapter.channel, lang);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: theme.colorScheme.surface,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          title: Text(
            AppStrings.get('sub_plans_title', lang),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    AppStrings.tr('sub_store_channel_label', lang, {'store': storeName}),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          children: [
            Text(
              AppStrings.get('sub_plans_subtitle', lang),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
              ),
            ),
            const SizedBox(height: 14),

            // Quarterly / Semiannual / Yearly toggle
            _buildBillingPeriodToggle(theme, lang),
            const SizedBox(height: 14),

            // 3-tier selector bar (Free / Plus / Premium)
            _buildTierSelectorRow(theme, lang, currentTier),
            const SizedBox(height: 12),

            // Compact Plus vs Premium quick comparison summary card
            _buildQuickCompareCard(theme, lang),
            const SizedBox(height: 14),

            // Selected tier hero summary card
            _buildSelectedTierHero(
              theme: theme,
              lang: lang,
              tier: _selectedTier,
              isCurrent: _selectedTier == currentTier,
              accent: selectedAccent,
              product: selectedProduct,
            ),
            const SizedBox(height: 14),

            // Complete 11-row feature matrix card
            _buildFeatureSpecsCard(
              theme: theme,
              specs: specs,
              accent: selectedAccent,
            ),
            const SizedBox(height: 12),

            // Non-destructive downgrade guarantee banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.8),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: AppTokens.positive,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      AppStrings.get('sub_downgrade_notice', lang),
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _buildBottomBar(
          theme: theme,
          lang: lang,
          currentTier: currentTier,
          accent: selectedAccent,
        ),
      ),
    );
  }

  Widget _buildBillingPeriodToggle(ThemeData theme, String lang) {
    Widget buildSegment(BillingPeriod period, String label, Key key) {
      final selected = _selectedPeriod == period;
      return Expanded(
        child: GestureDetector(
          key: key,
          onTap: () => setState(() => _selectedPeriod = period),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? theme.colorScheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.0,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.85)),
      ),
      child: Row(
        children: [
          buildSegment(
            BillingPeriod.quarterly,
            AppStrings.get('sub_period_quarterly', lang),
            const Key('sub_period_quarterly_btn'),
          ),
          buildSegment(
            BillingPeriod.semiannual,
            AppStrings.get('sub_period_semiannual', lang),
            const Key('sub_period_semiannual_btn'),
          ),
          buildSegment(
            BillingPeriod.yearly,
            AppStrings.get('sub_period_yearly', lang),
            const Key('sub_period_yearly_btn'),
          ),
        ],
      ),
    );
  }

  Widget _buildTierSelectorRow(
    ThemeData theme,
    String lang,
    SubscriptionTier currentTier,
  ) {
    return Row(
      children: SubscriptionTier.values.map((tier) {
        final isSelected = _selectedTier == tier;
        final isCurrent = currentTier == tier;
        final accent = _tierAccent(tier, theme);
        final ent = PlanEntitlements.forTier(tier);
        final isPlus = tier == SubscriptionTier.plus;

        return Expanded(
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              end: tier == SubscriptionTier.premium ? 0 : 8,
            ),
            child: InkWell(
              key: Key('sub_tier_tab_${tier.name}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _selectedTier = tier),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
                decoration: BoxDecoration(
                  color: isSelected
                      ? accent.withValues(alpha: theme.brightness == Brightness.dark ? 0.16 : 0.10)
                      : theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected
                        ? accent
                        : theme.dividerColor.withValues(alpha: 0.85),
                    width: isSelected ? 1.6 : 1.0,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _tierIcon(tier),
                          size: 16,
                          color: isSelected
                              ? accent
                              : theme.colorScheme.onSurface.withValues(alpha: 0.65),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _tierLabel(tier, lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: isSelected
                                  ? accent
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      AppStrings.tr('sub_val_alerts_count', lang, {
                        'count': '${ent.maxActiveAlerts}',
                      }),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? AppTokens.positive.withValues(alpha: 0.14)
                            : isPlus
                                ? theme.colorScheme.primary.withValues(alpha: 0.12)
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isCurrent
                            ? AppStrings.get('sub_badge_current', lang)
                            : isPlus
                                ? AppStrings.get('sub_badge_popular', lang)
                                : ' ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: isCurrent
                              ? AppTokens.positive
                              : theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildQuickCompareCard(ThemeData theme, String lang) {
    final plusEnt = PlanEntitlements.forTier(SubscriptionTier.plus);
    final premiumEnt = PlanEntitlements.forTier(SubscriptionTier.premium);
    final plusAccent = _tierAccent(SubscriptionTier.plus, theme);
    final premiumAccent = _tierAccent(SubscriptionTier.premium, theme);

    String fmtSpeed(int sec) {
      if (sec >= 60 && sec % 60 == 0) {
        return '${sec ~/ 60}m';
      }
      return '${sec}s';
    }

    Widget buildBoolCell(bool allowed) {
      return Icon(
        allowed ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
        size: 16,
        color: allowed
            ? AppTokens.positive
            : theme.colorScheme.onSurface.withValues(alpha: 0.35),
      );
    }

    Widget buildTextCell(String text, Color color) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      );
    }

    Widget buildRow({
      required String label,
      required Widget plusCell,
      required Widget premiumCell,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
            ),
            Expanded(flex: 2, child: Center(child: plusCell)),
            Expanded(flex: 2, child: Center(child: premiumCell)),
          ],
        ),
      );
    }

    return Container(
      key: const Key('sub_quick_compare_card'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 5,
                child: Text(
                  AppStrings.get('sub_cmp_title', lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  _tierLabel(SubscriptionTier.plus, lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: plusAccent,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  _tierLabel(SubscriptionTier.premium, lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: premiumAccent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
          buildRow(
            label: AppStrings.get('sub_cmp_alerts', lang),
            plusCell: buildTextCell('${plusEnt.maxActiveAlerts}', plusAccent),
            premiumCell: buildTextCell('${premiumEnt.maxActiveAlerts}', premiumAccent),
          ),
          buildRow(
            label: AppStrings.get('sub_cmp_bourse_queue', lang),
            plusCell: buildBoolCell(plusEnt.allowBourseQueueAlerts),
            premiumCell: buildBoolCell(premiumEnt.allowBourseQueueAlerts),
          ),
          buildRow(
            label: AppStrings.get('sub_cmp_crypto_speed', lang),
            plusCell: buildTextCell(fmtSpeed(plusEnt.minCryptoIntervalSeconds), plusAccent),
            premiumCell: buildTextCell(fmtSpeed(premiumEnt.minCryptoIntervalSeconds), premiumAccent),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedTierHero({
    required ThemeData theme,
    required String lang,
    required SubscriptionTier tier,
    required bool isCurrent,
    required Color accent,
    required SubscriptionProduct? product,
  }) {
    final ent = PlanEntitlements.forTier(tier);
    final priceText = tier == SubscriptionTier.free
        ? AppStrings.get('sub_price_free', lang)
        : (product?.localizedPrice ?? AppStrings.get('sub_price_store_pending', lang));
    final cryptoSec = ent.minCryptoIntervalSeconds;
    final speedBadge = cryptoSec >= 60 && cryptoSec % 60 == 0
        ? '${cryptoSec ~/ 60}m'
        : '${cryptoSec}s';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Icon(_tierIcon(tier), size: 20, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _tierLabel(tier, lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTokens.positive.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              AppStrings.get('sub_badge_current', lang),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppTokens.positive,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      priceText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 3 concise scannable metrics
          Row(
            children: [
              _buildMetricPill(
                theme: theme,
                accent: accent,
                value: '${ent.maxActiveAlerts}',
                label: AppStrings.get('sub_feat_active_alerts', lang),
              ),
              const SizedBox(width: 8),
              _buildMetricPill(
                theme: theme,
                accent: accent,
                value: speedBadge,
                label: AppStrings.get('sub_feat_crypto_speed', lang),
              ),
              const SizedBox(width: 8),
              _buildMetricPill(
                theme: theme,
                accent: accent,
                value: '${ent.allowedThemePalettes.length}',
                label: AppStrings.get('sub_feat_themes', lang),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricPill({
    required ThemeData theme,
    required Color accent,
    required String value,
    required String label,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureSpecsCard({
    required ThemeData theme,
    required List<_PlanFeatureSpec> specs,
    required Color accent,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.85)),
      ),
      child: Column(
        children: [
          for (int i = 0; i < specs.length; i++) ...[
            _buildFeatureRow(theme, specs[i], accent),
            if (i < specs.length - 1)
              Divider(
                height: 1,
                indent: 54,
                endIndent: 14,
                color: theme.dividerColor.withValues(alpha: 0.45),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeatureRow(
    ThemeData theme,
    _PlanFeatureSpec spec,
    Color accent,
  ) {
    final statusColor = spec.included
        ? (spec.highlight ? accent : AppTokens.positive)
        : theme.colorScheme.onSurface.withValues(alpha: 0.35);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: spec.included
                  ? statusColor.withValues(alpha: 0.12)
                  : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Icon(
              spec.icon,
              size: 15,
              color: spec.included
                  ? statusColor
                  : theme.colorScheme.onSurface.withValues(alpha: 0.42),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  spec.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  spec.value,
                  style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: spec.included ? FontWeight.w700 : FontWeight.w500,
                    color: spec.included
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            spec.included ? Icons.check_circle_rounded : Icons.lock_outline_rounded,
            size: 17,
            color: statusColor,
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar({
    required ThemeData theme,
    required String lang,
    required SubscriptionTier currentTier,
    required Color accent,
  }) {
    final isCurrent = _selectedTier == currentTier;
    final isFreeSelected = _selectedTier == SubscriptionTier.free;
    final isDowngrade = currentTier != SubscriptionTier.free &&
        !isFreeSelected &&
        _selectedTier.rank < currentTier.rank;
    final isRenewal = currentTier != SubscriptionTier.free && isCurrent;
    final canTapCta = !isFreeSelected && !isDowngrade;
    final ctaLabel = isFreeSelected
        ? (isCurrent
            ? AppStrings.get('sub_cta_current', lang)
            : _tierLabel(SubscriptionTier.free, lang))
        : isRenewal
            ? AppStrings.tr('sub_cta_renew', lang, {
                'tier': _tierLabel(_selectedTier, lang),
              })
            : isDowngrade
                ? _tierLabel(_selectedTier, lang)
                : AppStrings.tr('sub_cta_upgrade', lang, {
                    'tier': _tierLabel(_selectedTier, lang),
                  });

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.8)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isDowngrade) ...[
                Text(
                  AppStrings.get('sub_downgrade_blocked_desc', lang),
                  key: const Key('sub_downgrade_blocked_text'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  key: const Key('sub_primary_cta_btn'),
                  onPressed: (canTapCta && !_busy) ? () => _handlePurchase(lang) : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canTapCta
                        ? accent
                        : theme.colorScheme.surfaceContainerHighest,
                    foregroundColor: canTapCta
                        ? (_selectedTier == SubscriptionTier.premium
                            ? Colors.black
                            : theme.colorScheme.onPrimary)
                        : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    disabledBackgroundColor:
                        theme.colorScheme.surfaceContainerHighest,
                    disabledForegroundColor:
                        theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          ctaLabel,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const Key('sub_restore_btn'),
                onPressed: _busy ? null : () => _handleRestore(lang),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
                child: Text(
                  AppStrings.get('sub_cta_restore', lang),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanFeatureSpec {
  final IconData icon;
  final String label;
  final String value;
  final bool included;
  final bool highlight;

  const _PlanFeatureSpec({
    required this.icon,
    required this.label,
    required this.value,
    required this.included,
    this.highlight = false,
  });
}
