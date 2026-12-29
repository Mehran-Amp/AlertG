import '../../../core/services/auth_service.dart';
import '../../alert_engine/models/alert_rule.dart';
import '../../settings/models/app_settings.dart';
import '../models/subscription_tier.dart';

/// Master compile-time paywall enforcement flag.
///
/// Defaults to `false` until the target store billing SDKs (CafeBazaar, Myket,
/// Google Play, App Store) are activated in production. Pass
/// `--dart-define=ENFORCE_SUBSCRIPTION=true` to enable live gating.
const bool kSubscriptionPaywallEnforced =
    bool.fromEnvironment('ENFORCE_SUBSCRIPTION', defaultValue: false);

/// Canonical default ringtone ID allowed on the Free plan.
const String kFreeDefaultRingtoneId = 'alarm_siren';

/// Reason codes returned when a requested feature exceeds the user's current plan.
enum PlanFeatureGate {
  activeAlertLimit,
  dualActiveChannel,
  bourseQueueAlert,
  volumeAlert,
  macroAlert,
  recurringAlert,
  cryptoIntervalTooFast,
  nonCryptoIntervalTooFast,
  customRingtone,
  dualRingtone,
  ttsVoice,
  sosFlash,
  telegramAlerts,
  telegramFcmFallback,
  eventReminderLimit,
  homeWidget,
  themePalette,
}

/// Denial reason priority when a feature exceeds the current effective plan (AC6c).
enum PlanDenyReason {
  /// Requested feature is above Free and the user is a guest — must sign in first.
  requiresLogin,

  /// User is signed in (or auth was not provided) and must upgrade to [PlanGateDecision.requiredTier].
  requiresUpgrade,
}

/// Result of a subscription entitlement check.
class PlanGateDecision {
  final bool allowed;
  final PlanFeatureGate? gate;
  final SubscriptionTier? requiredTier;
  final int? limitValue;

  /// True when the requested capability is above [SubscriptionTier.free] and the user
  /// is currently a guest (`AuthState.isGuest`), taking precedence over plan upgrade (AC6c).
  final bool requiresLogin;

  const PlanGateDecision.allow()
      : allowed = true,
        gate = null,
        requiredTier = null,
        limitValue = null,
        requiresLogin = false;

  const PlanGateDecision.deny({
    required PlanFeatureGate this.gate,
    required SubscriptionTier this.requiredTier,
    this.limitValue,
    this.requiresLogin = false,
  }) : allowed = false;

  /// True when the feature is denied and the user only needs a plan upgrade
  /// (evaluated AFTER [requiresLogin]).
  bool get requiresUpgrade => !allowed && !requiresLogin;

  /// Priority-ordered denial reason (`requiresLogin` before `requiresUpgrade`).
  PlanDenyReason? get denyReason => allowed
      ? null
      : (requiresLogin
          ? PlanDenyReason.requiresLogin
          : PlanDenyReason.requiresUpgrade);

  /// Promotes a denied decision to [requiresLogin] when [authState] is a guest.
  PlanGateDecision withAuthState(AuthState? authState) {
    if (allowed || authState == null) return this;
    if (authState.isGuest && !requiresLogin) {
      return PlanGateDecision.deny(
        gate: gate!,
        requiredTier: requiredTier!,
        limitValue: limitValue,
        requiresLogin: true,
      );
    }
    return this;
  }
}

/// Outcome of applying a tier downgrade to a user's existing [AlertRule] list.
///
/// Downgrade NEVER deletes alerts — excess or higher-tier rules are cleanly
/// paused (`isActive = false`) so renewing restores them without data loss.
class SubscriptionDowngradeResult {
  final List<AlertRule> updatedRules;
  final List<String> pausedRuleIds;
  final int keptActiveCount;

  const SubscriptionDowngradeResult({
    required this.updatedRules,
    required this.pausedRuleIds,
    required this.keptActiveCount,
  });

  int get pausedCount => pausedRuleIds.length;
  bool get hadChanges => pausedRuleIds.isNotEmpty;
}

/// Pure, testable entitlement & downgrade policy engine for Free / Plus / Premium.
class SubscriptionPolicy {
  /// Whether the subscription plans UI (Settings entry, tier badge, and widget
  /// deep links) is reachable by users.
  ///
  /// Defaults to `false` (mirrors [kSubscriptionPaywallEnforced]) so store
  /// reviewers never encounter pricing / buy buttons while store billing is
  /// inactive. Pass `--dart-define=ENFORCE_SUBSCRIPTION=true` to expose it.
  static bool isSubscriptionUiEnabled({bool? enforceOverride}) {
    return enforceOverride ?? kSubscriptionPaywallEnforced;
  }

  /// Resolves the effective [SubscriptionTier] from [authState] and [purchasedTier] (AC6c):
  /// - Guest (`!authState.isSignedIn`) -> always [SubscriptionTier.free].
  /// - Signed-in without active subscription (`purchasedTier == null` or `free`) -> [SubscriptionTier.free].
  /// - Signed-in with active subscription (`plus` / `premium`) -> [purchasedTier].
  static SubscriptionTier effectiveTier(
    AuthState authState,
    SubscriptionTier? purchasedTier,
  ) {
    if (!authState.isSignedIn) {
      return SubscriptionTier.free;
    }
    return purchasedTier ?? SubscriptionTier.free;
  }

  /// Whether [authState] can initiate a subscription purchase directly without signing in first.
  static bool canPurchaseSubscription(AuthState authState) =>
      authState.isSignedIn;

  /// Guards the subscription purchase path (AC6c):
  /// If [authState] is a guest, routes to the sign-in sheet via [onRequireSignIn]
  /// before allowing purchase to proceed.
  static Future<bool> guardSubscriptionPurchase({
    required AuthState authState,
    required Future<bool?> Function() onRequireSignIn,
    Future<void> Function()? onProceedToPurchase,
  }) async {
    if (!authState.isSignedIn) {
      final signedIn = await onRequireSignIn();
      if (signedIn != true) {
        return false;
      }
    }
    if (onProceedToPurchase != null) {
      await onProceedToPurchase();
    }
    return true;
  }

  /// Returns the minimum allowed check interval in seconds for [tier].
  static int minIntervalSecondsFor(
    SubscriptionTier tier, {
    required bool isCrypto,
    AuthState? authState,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) {
      return isCrypto ? 2 : 180;
    }
    final resolvedTier =
        authState != null ? effectiveTier(authState, tier) : tier;
    final ent = PlanEntitlements.forTier(resolvedTier);
    return isCrypto ? ent.minCryptoIntervalSeconds : ent.minNonCryptoIntervalSeconds;
  }

  /// Validates whether creating or enabling an alert rule is allowed under [tier]
  /// (or [effectiveTier] when [authState] is provided).
  static PlanGateDecision checkCreateOrEnableAlert({
    required SubscriptionTier tier,
    required int currentActiveAlertCount,
    required bool isEditingActiveRule,
    required bool isCrypto,
    required AlertConditionType conditionType,
    required AlertDirection direction,
    required BothWayBehavior bothWayBehavior,
    required TriggerMode triggerMode,
    required int checkIntervalSeconds,
    bool isMacroIndicator = false,
    String? customSound,
    String? upperSound,
    String? lowerSound,
    bool ttsEnabled = false,
    bool flashEnabled = false,
    AuthState? authState,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final resolvedTier =
        authState != null ? effectiveTier(authState, tier) : tier;
    final requiresLoginOnDeny = authState != null && authState.isGuest;
    final ent = PlanEntitlements.forTier(resolvedTier);

    // 1. Active alert quota (5 / 25 / 50)
    final projectedActive = isEditingActiveRule ? currentActiveAlertCount : currentActiveAlertCount + 1;
    if (projectedActive > ent.maxActiveAlerts) {
      final nextTier = resolvedTier == SubscriptionTier.free
          ? SubscriptionTier.plus
          : SubscriptionTier.premium;
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.activeAlertLimit,
        requiredTier: nextTier,
        limitValue: ent.maxActiveAlerts,
        requiresLogin: requiresLoginOnDeny,
      );
    }

    // 2. Premium-only condition types
    if (isMacroIndicator && !ent.allowMacroAlerts) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.macroAlert,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if ((conditionType == AlertConditionType.queueBuy ||
            conditionType == AlertConditionType.queueSell) &&
        !ent.allowBourseQueueAlerts) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.bourseQueueAlert,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if ((conditionType == AlertConditionType.volumeAbove ||
            conditionType == AlertConditionType.volumeChange) &&
        !ent.allowVolumeAlerts) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.volumeAlert,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if (direction == AlertDirection.bothSides &&
        bothWayBehavior == BothWayBehavior.dualActive &&
        !ent.allowDualActiveChannel) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.dualActiveChannel,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }

    // 3. Trigger mode (Free = One-Shot only)
    if (triggerMode == TriggerMode.recurring && !ent.allowRecurring) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.recurringAlert,
        requiredTier: SubscriptionTier.plus,
        requiresLogin: requiresLoginOnDeny,
      );
    }

    // 4. Minimum check interval (Crypto: 5m / 30s / 2s; Non-Crypto: 15m / 3m / 3m)
    final minInterval = isCrypto ? ent.minCryptoIntervalSeconds : ent.minNonCryptoIntervalSeconds;
    if (checkIntervalSeconds < minInterval) {
      final SubscriptionTier requiredTier;
      if (isCrypto) {
        requiredTier = checkIntervalSeconds >= PlanEntitlements.forTier(SubscriptionTier.plus).minCryptoIntervalSeconds
            ? SubscriptionTier.plus
            : SubscriptionTier.premium;
      } else {
        requiredTier = SubscriptionTier.plus;
      }
      return PlanGateDecision.deny(
        gate: isCrypto
            ? PlanFeatureGate.cryptoIntervalTooFast
            : PlanFeatureGate.nonCryptoIntervalTooFast,
        requiredTier: requiredTier,
        limitValue: minInterval,
        requiresLogin: requiresLoginOnDeny,
      );
    }

    // 5. Phone delivery perks (Custom/Dual ringtones -> Plus; TTS & SOS Flash -> Premium)
    final hasCustomSound = customSound != null &&
        customSound.trim().isNotEmpty &&
        customSound.trim() != kFreeDefaultRingtoneId;
    if (hasCustomSound && !ent.allowCustomRingtone) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.customRingtone,
        requiredTier: SubscriptionTier.plus,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    final hasDistinctDualSounds = direction == AlertDirection.bothSides &&
        upperSound != null &&
        lowerSound != null &&
        upperSound.trim().isNotEmpty &&
        lowerSound.trim().isNotEmpty &&
        upperSound.trim() != lowerSound.trim();
    if (hasDistinctDualSounds && !ent.allowDualRingtone) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.dualRingtone,
        requiredTier: SubscriptionTier.plus,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if (ttsEnabled && !ent.allowTtsVoice) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.ttsVoice,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if (flashEnabled && !ent.allowSosFlash) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.sosFlash,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }

    return const PlanGateDecision.allow();
  }

  /// Checks whether adding another economic event reminder is allowed under [tier].
  static PlanGateDecision checkAddEventReminder({
    required SubscriptionTier tier,
    required int currentReminderCount,
    AuthState? authState,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final resolvedTier =
        authState != null ? effectiveTier(authState, tier) : tier;
    final requiresLoginOnDeny = authState != null && authState.isGuest;
    final ent = PlanEntitlements.forTier(resolvedTier);
    final limit = ent.maxEventReminders;
    if (limit == null) return const PlanGateDecision.allow();

    if (currentReminderCount >= limit) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.eventReminderLimit,
        requiredTier: resolvedTier == SubscriptionTier.free
            ? SubscriptionTier.plus
            : SubscriptionTier.premium,
        limitValue: limit,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Checks Telegram alerting quota and auto-FCM-fallback entitlement.
  static PlanGateDecision checkTelegram({
    required SubscriptionTier tier,
    bool requiresAutoFallback = false,
    int? currentTelegramAlertCount,
    AuthState? authState,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final resolvedTier =
        authState != null ? effectiveTier(authState, tier) : tier;
    final requiresLoginOnDeny = authState != null && authState.isGuest;
    final ent = PlanEntitlements.forTier(resolvedTier);
    if (!ent.allowTelegramAlerts) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.telegramAlerts,
        requiredTier: SubscriptionTier.plus,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if (ent.maxTelegramAlerts != null &&
        currentTelegramAlertCount != null &&
        currentTelegramAlertCount >= ent.maxTelegramAlerts!) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.telegramAlerts,
        requiredTier: SubscriptionTier.plus,
        limitValue: ent.maxTelegramAlerts,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    if (requiresAutoFallback && !ent.allowTelegramFcmFallback) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.telegramFcmFallback,
        requiredTier: SubscriptionTier.premium,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Checks Home Screen live widget entitlement.
  static PlanGateDecision checkHomeWidget(
    SubscriptionTier tier, {
    AuthState? authState,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final resolvedTier =
        authState != null ? effectiveTier(authState, tier) : tier;
    final requiresLoginOnDeny = authState != null && authState.isGuest;
    final ent = PlanEntitlements.forTier(resolvedTier);
    if (!ent.allowHomeWidget) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.homeWidget,
        requiredTier: SubscriptionTier.plus,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Checks theme palette entitlement (Free = 2 base themes; Plus & Premium = all 10).
  static PlanGateDecision checkThemePalette(
    SubscriptionTier tier,
    AppThemePalette palette, {
    AuthState? authState,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final resolvedTier =
        authState != null ? effectiveTier(authState, tier) : tier;
    final requiresLoginOnDeny = authState != null && authState.isGuest;
    final ent = PlanEntitlements.forTier(resolvedTier);
    if (!ent.allowsTheme(palette)) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.themePalette,
        requiredTier: SubscriptionTier.plus,
        requiresLogin: requiresLoginOnDeny,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Whether an existing rule's condition/mode is supported by [targetTier].
  static bool isRuleFeatureCompatible(
    AlertRule rule,
    SubscriptionTier targetTier, {
    bool isMacroIndicator = false,
  }) {
    final ent = PlanEntitlements.forTier(targetTier);
    if (isMacroIndicator && !ent.allowMacroAlerts) return false;
    if ((rule.conditionType == AlertConditionType.queueBuy ||
            rule.conditionType == AlertConditionType.queueSell) &&
        !ent.allowBourseQueueAlerts) {
      return false;
    }
    if ((rule.conditionType == AlertConditionType.volumeAbove ||
            rule.conditionType == AlertConditionType.volumeChange) &&
        !ent.allowVolumeAlerts) {
      return false;
    }
    if (rule.direction == AlertDirection.bothSides &&
        rule.bothWayBehavior == BothWayBehavior.dualActive &&
        !ent.allowDualActiveChannel) {
      return false;
    }
    if (rule.triggerMode == TriggerMode.recurring && !ent.allowRecurring) {
      return false;
    }
    return true;
  }

  /// Applies downgrade policy when a subscription expires or steps down to [targetTier].
  ///
  /// Rules are NEVER deleted:
  /// 1. Any active rule relying on a feature unavailable in [targetTier] is paused.
  /// 2. Among remaining active rules, the first [PlanEntitlements.maxActiveAlerts]
  ///    (preserving user list order) stay active; all excess active rules are paused.
  /// 3. Already-inactive rules are untouched.
  static SubscriptionDowngradeResult applyDowngradePolicy(
    List<AlertRule> rules,
    SubscriptionTier targetTier, {
    Set<String> macroRuleIds = const {},
  }) {
    final ent = PlanEntitlements.forTier(targetTier);
    final updated = <AlertRule>[];
    final pausedIds = <String>[];
    int activeKept = 0;

    for (final rule in rules) {
      if (!rule.isActive) {
        updated.add(rule);
        continue;
      }

      final compatible = isRuleFeatureCompatible(
        rule,
        targetTier,
        isMacroIndicator: macroRuleIds.contains(rule.uuid),
      );
      if (!compatible || activeKept >= ent.maxActiveAlerts) {
        updated.add(rule.copyWith(isActive: false));
        pausedIds.add(rule.uuid);
      } else {
        updated.add(rule);
        activeKept++;
      }
    }

    return SubscriptionDowngradeResult(
      updatedRules: updated,
      pausedRuleIds: pausedIds,
      keptActiveCount: activeKept,
    );
  }
}
