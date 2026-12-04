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

/// Result of a subscription entitlement check.
class PlanGateDecision {
  final bool allowed;
  final PlanFeatureGate? gate;
  final SubscriptionTier? requiredTier;
  final int? limitValue;

  const PlanGateDecision.allow()
      : allowed = true,
        gate = null,
        requiredTier = null,
        limitValue = null;

  const PlanGateDecision.deny({
    required PlanFeatureGate this.gate,
    required SubscriptionTier this.requiredTier,
    this.limitValue,
  }) : allowed = false;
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

  /// Returns the minimum allowed check interval in seconds for [tier].
  static int minIntervalSecondsFor(
    SubscriptionTier tier, {
    required bool isCrypto,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) {
      return isCrypto ? 2 : 180;
    }
    final ent = PlanEntitlements.forTier(tier);
    return isCrypto ? ent.minCryptoIntervalSeconds : ent.minNonCryptoIntervalSeconds;
  }

  /// Validates whether creating or enabling an alert rule is allowed under [tier].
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
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final ent = PlanEntitlements.forTier(tier);

    // 1. Active alert quota (5 / 25 / 50)
    final projectedActive = isEditingActiveRule ? currentActiveAlertCount : currentActiveAlertCount + 1;
    if (projectedActive > ent.maxActiveAlerts) {
      final nextTier = tier == SubscriptionTier.free
          ? SubscriptionTier.plus
          : SubscriptionTier.premium;
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.activeAlertLimit,
        requiredTier: nextTier,
        limitValue: ent.maxActiveAlerts,
      );
    }

    // 2. Premium-only condition types
    if (isMacroIndicator && !ent.allowMacroAlerts) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.macroAlert,
        requiredTier: SubscriptionTier.premium,
      );
    }
    if ((conditionType == AlertConditionType.queueBuy ||
            conditionType == AlertConditionType.queueSell) &&
        !ent.allowBourseQueueAlerts) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.bourseQueueAlert,
        requiredTier: SubscriptionTier.premium,
      );
    }
    if ((conditionType == AlertConditionType.volumeAbove ||
            conditionType == AlertConditionType.volumeChange) &&
        !ent.allowVolumeAlerts) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.volumeAlert,
        requiredTier: SubscriptionTier.premium,
      );
    }
    if (direction == AlertDirection.bothSides &&
        bothWayBehavior == BothWayBehavior.dualActive &&
        !ent.allowDualActiveChannel) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.dualActiveChannel,
        requiredTier: SubscriptionTier.premium,
      );
    }

    // 3. Trigger mode (Free = One-Shot only)
    if (triggerMode == TriggerMode.recurring && !ent.allowRecurring) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.recurringAlert,
        requiredTier: SubscriptionTier.plus,
      );
    }

    // 4. Minimum check interval (Crypto: 5m / 30s / 2s; Non-Crypto: 15m / 3m / 3m)
    final minInterval = isCrypto ? ent.minCryptoIntervalSeconds : ent.minNonCryptoIntervalSeconds;
    if (checkIntervalSeconds < minInterval) {
      final SubscriptionTier requiredTier;
      if (isCrypto) {
        requiredTier = checkIntervalSeconds >= PlanEntitlements.plus.minCryptoIntervalSeconds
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
      );
    }

    // 5. Phone delivery perks (Custom/Dual ringtones -> Plus; TTS & SOS Flash -> Premium)
    final hasCustomSound = customSound != null &&
        customSound.trim().isNotEmpty &&
        customSound.trim() != kFreeDefaultRingtoneId;
    if (hasCustomSound && !ent.allowCustomRingtone) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.customRingtone,
        requiredTier: SubscriptionTier.plus,
      );
    }
    final hasDistinctDualSounds = direction == AlertDirection.bothSides &&
        upperSound != null &&
        lowerSound != null &&
        upperSound.trim().isNotEmpty &&
        lowerSound.trim().isNotEmpty &&
        upperSound.trim() != lowerSound.trim();
    if (hasDistinctDualSounds && !ent.allowDualRingtone) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.dualRingtone,
        requiredTier: SubscriptionTier.plus,
      );
    }
    if (ttsEnabled && !ent.allowTtsVoice) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.ttsVoice,
        requiredTier: SubscriptionTier.premium,
      );
    }
    if (flashEnabled && !ent.allowSosFlash) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.sosFlash,
        requiredTier: SubscriptionTier.premium,
      );
    }

    return const PlanGateDecision.allow();
  }

  /// Checks whether adding another economic event reminder is allowed under [tier].
  static PlanGateDecision checkAddEventReminder({
    required SubscriptionTier tier,
    required int currentReminderCount,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final ent = PlanEntitlements.forTier(tier);
    final limit = ent.maxEventReminders;
    if (limit == null) return const PlanGateDecision.allow();

    if (currentReminderCount >= limit) {
      return PlanGateDecision.deny(
        gate: PlanFeatureGate.eventReminderLimit,
        requiredTier: tier == SubscriptionTier.free
            ? SubscriptionTier.plus
            : SubscriptionTier.premium,
        limitValue: limit,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Checks Telegram alerting and auto-FCM-fallback entitlement.
  static PlanGateDecision checkTelegram({
    required SubscriptionTier tier,
    bool requiresAutoFallback = false,
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final ent = PlanEntitlements.forTier(tier);
    if (!ent.allowTelegramAlerts) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.telegramAlerts,
        requiredTier: SubscriptionTier.plus,
      );
    }
    if (requiresAutoFallback && !ent.allowTelegramFcmFallback) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.telegramFcmFallback,
        requiredTier: SubscriptionTier.premium,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Checks Home Screen live widget entitlement.
  static PlanGateDecision checkHomeWidget(
    SubscriptionTier tier, {
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final ent = PlanEntitlements.forTier(tier);
    if (!ent.allowHomeWidget) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.homeWidget,
        requiredTier: SubscriptionTier.plus,
      );
    }
    return const PlanGateDecision.allow();
  }

  /// Checks theme palette entitlement (Free = 2 base themes; Plus & Premium = all 10).
  static PlanGateDecision checkThemePalette(
    SubscriptionTier tier,
    AppThemePalette palette, {
    bool? enforceOverride,
  }) {
    final enforced = enforceOverride ?? kSubscriptionPaywallEnforced;
    if (!enforced) return const PlanGateDecision.allow();

    final ent = PlanEntitlements.forTier(tier);
    if (!ent.allowsTheme(palette)) {
      return const PlanGateDecision.deny(
        gate: PlanFeatureGate.themePalette,
        requiredTier: SubscriptionTier.plus,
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
