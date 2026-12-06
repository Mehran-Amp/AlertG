import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/subscription/models/subscription_tier.dart';
import 'package:bitcoin_checker/features/subscription/services/subscription_policy.dart';

const AuthState _kGuestAuth = AuthState.guest();

const AuthState _kSignedInAuth = AuthState(
  status: AuthStatus.signedIn,
  acctId: 'acct_ac6c_test_1',
  providers: <String>['telegram'],
  telegramUsername: 'farid_trader',
);

/// Evaluates a specific [PlanFeatureGate] scenario against [SubscriptionPolicy].
PlanGateDecision _evaluateGate(
  PlanFeatureGate gate, {
  required SubscriptionTier purchasedTier,
  required AuthState authState,
  bool? enforceOverride,
  int? activeAlertsOverride,
  int? reminderCountOverride,
}) {
  switch (gate) {
    case PlanFeatureGate.activeAlertLimit:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: activeAlertsOverride ?? 5,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.dualActiveChannel:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.dualActive,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.bourseQueueAlert:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: false,
        conditionType: AlertConditionType.queueBuy,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 900,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.volumeAlert:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.volumeAbove,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.macroAlert:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: false,
        isMacroIndicator: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 900,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.recurringAlert:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 300,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.cryptoIntervalTooFast:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 30,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.nonCryptoIntervalTooFast:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: false,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 180,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.customRingtone:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        customSound: 'sonar_ping',
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.dualRingtone:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        upperSound: 'alarm_siren',
        lowerSound: 'sonar_ping',
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.ttsVoice:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        ttsEnabled: true,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.sosFlash:
      return SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: purchasedTier,
        authState: authState,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        flashEnabled: true,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.telegramAlerts:
      return SubscriptionPolicy.checkTelegram(
        tier: purchasedTier,
        authState: authState,
        requiresAutoFallback: false,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.telegramFcmFallback:
      return SubscriptionPolicy.checkTelegram(
        tier: purchasedTier,
        authState: authState,
        requiresAutoFallback: true,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.eventReminderLimit:
      return SubscriptionPolicy.checkAddEventReminder(
        tier: purchasedTier,
        authState: authState,
        currentReminderCount: reminderCountOverride ?? 0,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.homeWidget:
      return SubscriptionPolicy.checkHomeWidget(
        purchasedTier,
        authState: authState,
        enforceOverride: enforceOverride,
      );
    case PlanFeatureGate.themePalette:
      return SubscriptionPolicy.checkThemePalette(
        purchasedTier,
        AppThemePalette.darkGold,
        authState: authState,
        enforceOverride: enforceOverride,
      );
  }
}

void main() {
  const Set<PlanFeatureGate> kPlusUnlockedGates = <PlanFeatureGate>{
    PlanFeatureGate.activeAlertLimit, // at 6th alert (<= 25)
    PlanFeatureGate.recurringAlert,
    PlanFeatureGate.cryptoIntervalTooFast, // at 30s
    PlanFeatureGate.nonCryptoIntervalTooFast, // at 180s
    PlanFeatureGate.customRingtone,
    PlanFeatureGate.dualRingtone,
    PlanFeatureGate.telegramAlerts,
    PlanFeatureGate.eventReminderLimit, // at 0 (< 3)
    PlanFeatureGate.homeWidget,
    PlanFeatureGate.themePalette,
  };

  const Set<PlanFeatureGate> kPremiumOnlyGates = <PlanFeatureGate>{
    PlanFeatureGate.dualActiveChannel,
    PlanFeatureGate.bourseQueueAlert,
    PlanFeatureGate.volumeAlert,
    PlanFeatureGate.macroAlert,
    PlanFeatureGate.ttsVoice,
    PlanFeatureGate.sosFlash,
    PlanFeatureGate.telegramFcmFallback,
  };

  group('AC6c SubscriptionPolicy account & plan rules', () {
    test('kSubscriptionPaywallEnforced stays false by default and A4 UI stays hidden', () {
      expect(kSubscriptionPaywallEnforced, isFalse);
      expect(SubscriptionPolicy.isSubscriptionUiEnabled(), isFalse);
      expect(
        SubscriptionPolicy.isSubscriptionUiEnabled(enforceOverride: true),
        isTrue,
      );
    });

    test('effectiveTier resolves guest -> free, signedIn without sub -> free, signedIn with sub -> tier', () {
      expect(SubscriptionPolicy.effectiveTier(_kGuestAuth, null), SubscriptionTier.free);
      expect(
        SubscriptionPolicy.effectiveTier(_kGuestAuth, SubscriptionTier.free),
        SubscriptionTier.free,
      );
      expect(
        SubscriptionPolicy.effectiveTier(_kGuestAuth, SubscriptionTier.plus),
        SubscriptionTier.free,
      );
      expect(
        SubscriptionPolicy.effectiveTier(_kGuestAuth, SubscriptionTier.premium),
        SubscriptionTier.free,
      );

      expect(
        SubscriptionPolicy.effectiveTier(_kSignedInAuth, null),
        SubscriptionTier.free,
      );
      expect(
        SubscriptionPolicy.effectiveTier(_kSignedInAuth, SubscriptionTier.free),
        SubscriptionTier.free,
      );
      expect(
        SubscriptionPolicy.effectiveTier(_kSignedInAuth, SubscriptionTier.plus),
        SubscriptionTier.plus,
      );
      expect(
        SubscriptionPolicy.effectiveTier(_kSignedInAuth, SubscriptionTier.premium),
        SubscriptionTier.premium,
      );
    });

    test(
      'Matrix: Guest across free/plus/premium x all 17 PlanFeatureGate capabilities -> denies with requiresLogin BEFORE requiresUpgrade when enforced',
      () {
        for (final purchasedTier in SubscriptionTier.values) {
          // 1. Free-baseline capabilities remain allowed for guests.
          final freeAlert = SubscriptionPolicy.checkCreateOrEnableAlert(
            tier: purchasedTier,
            authState: _kGuestAuth,
            currentActiveAlertCount: 2,
            isEditingActiveRule: false,
            isCrypto: true,
            conditionType: AlertConditionType.priceThreshold,
            direction: AlertDirection.above,
            bothWayBehavior: BothWayBehavior.oco,
            triggerMode: TriggerMode.oneShot,
            checkIntervalSeconds: 300,
            enforceOverride: true,
          );
          expect(freeAlert.allowed, isTrue);
          expect(freeAlert.requiresLogin, isFalse);
          expect(freeAlert.denyReason, isNull);

          final freeTheme = SubscriptionPolicy.checkThemePalette(
            purchasedTier,
            AppThemePalette.darkPurpleBlue,
            authState: _kGuestAuth,
            enforceOverride: true,
          );
          expect(freeTheme.allowed, isTrue);
          expect(freeTheme.requiresLogin, isFalse);

          // 2. Every capability above Free is denied with requiresLogin = true (priority over requiresUpgrade).
          for (final gate in PlanFeatureGate.values) {
            final decision = _evaluateGate(
              gate,
              purchasedTier: purchasedTier,
              authState: _kGuestAuth,
              enforceOverride: true,
            );
            expect(
              decision.allowed,
              isFalse,
              reason: 'Guest with purchasedTier=$purchasedTier must be denied on $gate',
            );
            final expectedGate = gate == PlanFeatureGate.telegramFcmFallback
                ? PlanFeatureGate.telegramAlerts
                : gate;
            expect(decision.gate, expectedGate);
            expect(
              decision.requiresLogin,
              isTrue,
              reason: 'Guest denial on $gate must set requiresLogin=true',
            );
            expect(
              decision.requiresUpgrade,
              isFalse,
              reason: 'requiresLogin must take priority over requiresUpgrade for guest on $gate',
            );
            expect(decision.denyReason, PlanDenyReason.requiresLogin);
          }
        }
      },
    );

    test(
      'Matrix: Signed-in x free/plus/premium x all 17 PlanFeatureGate capabilities -> requiresLogin is always false; denies use requiresUpgrade',
      () {
        // 1. Signed-in + Free: all 17 above-Free gates denied with requiresLogin=false, requiresUpgrade=true
        for (final gate in PlanFeatureGate.values) {
          final decision = _evaluateGate(
            gate,
            purchasedTier: SubscriptionTier.free,
            authState: _kSignedInAuth,
            enforceOverride: true,
          );
          expect(decision.allowed, isFalse, reason: 'Signed-in Free must deny $gate');
          expect(decision.requiresLogin, isFalse);
          expect(decision.requiresUpgrade, isTrue);
          expect(decision.denyReason, PlanDenyReason.requiresUpgrade);
        }

        // 2. Signed-in + Plus: Plus-unlocked gates are allowed; Premium-only gates are denied with requiresUpgrade
        for (final gate in kPlusUnlockedGates) {
          final decision = _evaluateGate(
            gate,
            purchasedTier: SubscriptionTier.plus,
            authState: _kSignedInAuth,
            enforceOverride: true,
          );
          expect(
            decision.allowed,
            isTrue,
            reason: 'Signed-in Plus must allow $gate',
          );
          expect(decision.requiresLogin, isFalse);
        }

        for (final gate in kPremiumOnlyGates) {
          final decision = _evaluateGate(
            gate,
            purchasedTier: SubscriptionTier.plus,
            authState: _kSignedInAuth,
            enforceOverride: true,
          );
          expect(
            decision.allowed,
            isFalse,
            reason: 'Signed-in Plus must deny Premium-only $gate',
          );
          expect(decision.gate, gate);
          expect(decision.requiredTier, SubscriptionTier.premium);
          expect(decision.requiresLogin, isFalse);
          expect(decision.requiresUpgrade, isTrue);
          expect(decision.denyReason, PlanDenyReason.requiresUpgrade);
        }

        // Plus quota limits (26th alert & 4th event reminder -> requiresUpgrade to Premium)
        final plusOverAlertQuota = _evaluateGate(
          PlanFeatureGate.activeAlertLimit,
          purchasedTier: SubscriptionTier.plus,
          authState: _kSignedInAuth,
          activeAlertsOverride: 25,
          enforceOverride: true,
        );
        expect(plusOverAlertQuota.allowed, isFalse);
        expect(plusOverAlertQuota.gate, PlanFeatureGate.activeAlertLimit);
        expect(plusOverAlertQuota.requiredTier, SubscriptionTier.premium);
        expect(plusOverAlertQuota.requiresLogin, isFalse);
        expect(plusOverAlertQuota.requiresUpgrade, isTrue);

        final plusOverReminderQuota = _evaluateGate(
          PlanFeatureGate.eventReminderLimit,
          purchasedTier: SubscriptionTier.plus,
          authState: _kSignedInAuth,
          reminderCountOverride: 3,
          enforceOverride: true,
        );
        expect(plusOverReminderQuota.allowed, isFalse);
        expect(plusOverReminderQuota.gate, PlanFeatureGate.eventReminderLimit);
        expect(plusOverReminderQuota.requiredTier, SubscriptionTier.premium);
        expect(plusOverReminderQuota.requiresLogin, isFalse);
        expect(plusOverReminderQuota.requiresUpgrade, isTrue);

        // 3. Signed-in + Premium: all 17 gates allowed within 50-alert quota
        for (final gate in PlanFeatureGate.values) {
          final decision = _evaluateGate(
            gate,
            purchasedTier: SubscriptionTier.premium,
            authState: _kSignedInAuth,
            enforceOverride: true,
          );
          expect(
            decision.allowed,
            isTrue,
            reason: 'Signed-in Premium must allow $gate',
          );
          expect(decision.requiresLogin, isFalse);
        }

        // Above 50 active alerts on Premium -> denied with requiresLogin=false
        final premiumOverQuota = _evaluateGate(
          PlanFeatureGate.activeAlertLimit,
          purchasedTier: SubscriptionTier.premium,
          authState: _kSignedInAuth,
          activeAlertsOverride: 50,
          enforceOverride: true,
        );
        expect(premiumOverQuota.allowed, isFalse);
        expect(premiumOverQuota.gate, PlanFeatureGate.activeAlertLimit);
        expect(premiumOverQuota.limitValue, 50);
        expect(premiumOverQuota.requiresLogin, isFalse);
        expect(premiumOverQuota.requiresUpgrade, isTrue);
      },
    );

    test(
      'Matrix: With enforceOverride=false (and default enforce), all guest/signedIn x free/plus/premium x all gates are allowed',
      () {
        for (final auth in const <AuthState>[_kGuestAuth, _kSignedInAuth]) {
          for (final tier in SubscriptionTier.values) {
            for (final gate in PlanFeatureGate.values) {
              final explicitOff = _evaluateGate(
                gate,
                purchasedTier: tier,
                authState: auth,
                activeAlertsOverride: 100,
                reminderCountOverride: 20,
                enforceOverride: false,
              );
              expect(explicitOff.allowed, isTrue);
              expect(explicitOff.requiresLogin, isFalse);

              final defaultOff = _evaluateGate(
                gate,
                purchasedTier: tier,
                authState: auth,
                activeAlertsOverride: 100,
                reminderCountOverride: 20,
              );
              expect(defaultOff.allowed, isTrue);
              expect(defaultOff.requiresLogin, isFalse);
            }
          }
        }
      },
    );

    test(
      'Subscription purchase guard routes guest to sign-in sheet first and allows signed-in user directly',
      () async {
        expect(SubscriptionPolicy.canPurchaseSubscription(_kGuestAuth), isFalse);
        expect(SubscriptionPolicy.canPurchaseSubscription(_kSignedInAuth), isTrue);

        // 1. Guest dismisses sign-in sheet -> purchase does NOT proceed
        var signInPromptCalls = 0;
        var purchaseCalls = 0;
        final dismissedResult =
            await SubscriptionPolicy.guardSubscriptionPurchase(
          authState: _kGuestAuth,
          onRequireSignIn: () async {
            signInPromptCalls++;
            return false;
          },
          onProceedToPurchase: () async {
            purchaseCalls++;
          },
        );
        expect(dismissedResult, isFalse);
        expect(signInPromptCalls, 1);
        expect(purchaseCalls, 0);

        // 2. Guest completes sign-in -> purchase proceeds
        final completedSignInResult =
            await SubscriptionPolicy.guardSubscriptionPurchase(
          authState: _kGuestAuth,
          onRequireSignIn: () async {
            signInPromptCalls++;
            return true;
          },
          onProceedToPurchase: () async {
            purchaseCalls++;
          },
        );
        expect(completedSignInResult, isTrue);
        expect(signInPromptCalls, 2);
        expect(purchaseCalls, 1);

        // 3. Already signed-in user -> sign-in sheet is NOT shown; purchase proceeds immediately
        final signedInResult =
            await SubscriptionPolicy.guardSubscriptionPurchase(
          authState: _kSignedInAuth,
          onRequireSignIn: () async {
            signInPromptCalls++;
            return true;
          },
          onProceedToPurchase: () async {
            purchaseCalls++;
          },
        );
        expect(signedInResult, isTrue);
        expect(signInPromptCalls, 2);
        expect(purchaseCalls, 2);
      },
    );
  });
}
