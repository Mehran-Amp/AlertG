import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:anipricealert/core/services/auth_service.dart';
import 'package:anipricealert/features/alert_engine/models/alert_rule.dart';
import 'package:anipricealert/features/settings/models/app_settings.dart';
import 'package:anipricealert/features/settings/pages/settings_page.dart';
import 'package:anipricealert/features/settings/services/settings_service.dart';
import 'package:anipricealert/features/subscription/models/subscription_tier.dart';
import 'package:anipricealert/features/subscription/pages/subscription_plans_page.dart';
import 'package:anipricealert/features/subscription/services/billing_adapter.dart';
import 'package:anipricealert/features/subscription/services/billing_verification_client.dart';
import 'package:anipricealert/features/subscription/services/subscription_policy.dart';

class _InMemoryAuthStorage implements AuthSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }
}

class _FakeBillingVerifier extends BillingVerificationClient {
  final BillingVerifyResult verifyResult;
  final BillingEntitlementResult entitlementResult;

  _FakeBillingVerifier({
    required this.verifyResult,
    required this.entitlementResult,
  });

  @override
  Future<BillingVerifyResult> verifyPurchase({
    required String sessionToken,
    required StoreChannel store,
    required String skuId,
    required String purchaseToken,
    String? orderId,
    String? productType,
  }) async =>
      verifyResult;

  @override
  Future<BillingEntitlementResult> fetchEntitlement({
    required String sessionToken,
  }) async =>
      entitlementResult;
}

AlertRule _makeRule({
  required String uuid,
  AlertConditionType conditionType = AlertConditionType.priceThreshold,
  AlertDirection direction = AlertDirection.above,
  BothWayBehavior bothWayBehavior = BothWayBehavior.oco,
  TriggerMode triggerMode = TriggerMode.oneShot,
  int checkIntervalSeconds = 300,
  bool isActive = true,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTC/USDT',
    exchangeId: 'binance',
    checkIntervalSeconds: checkIntervalSeconds,
    conditionType: conditionType,
    direction: direction,
    bothWayBehavior: bothWayBehavior,
    triggerMode: triggerMode,
    targetPrice: 100000,
    isActive: isActive,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

class _FakePurchasingAdapter implements BillingAdapter {
  @override
  final StoreChannel channel;

  final PurchaseOutcome purchaseOutcome;
  final RestoreOutcome restoreOutcome;
  final List<SubscriptionProduct> purchasedProducts = [];

  _FakePurchasingAdapter({
    required this.channel,
    required this.purchaseOutcome,
    required this.restoreOutcome,
  });

  @override
  bool get isConfigured => true;

  @override
  Future<List<SubscriptionProduct>> fetchProducts() async => const [
        SubscriptionProduct(
          skuId: SubscriptionProduct.skuPlusQuarterly,
          tier: SubscriptionTier.plus,
          period: BillingPeriod.quarterly,
          localizedPrice: r'$12.99 / 3 mo',
        ),
        SubscriptionProduct(
          skuId: SubscriptionProduct.skuPlusSemiannual,
          tier: SubscriptionTier.plus,
          period: BillingPeriod.semiannual,
          localizedPrice: r'$22.99 / 6 mo',
        ),
        SubscriptionProduct(
          skuId: SubscriptionProduct.skuPlusYearly,
          tier: SubscriptionTier.plus,
          period: BillingPeriod.yearly,
          localizedPrice: r'$39.99 / yr',
        ),
        SubscriptionProduct(
          skuId: SubscriptionProduct.skuPremiumQuarterly,
          tier: SubscriptionTier.premium,
          period: BillingPeriod.quarterly,
          localizedPrice: r'$24.99 / 3 mo',
        ),
        SubscriptionProduct(
          skuId: SubscriptionProduct.skuPremiumSemiannual,
          tier: SubscriptionTier.premium,
          period: BillingPeriod.semiannual,
          localizedPrice: r'$44.99 / 6 mo',
        ),
        SubscriptionProduct(
          skuId: SubscriptionProduct.skuPremiumYearly,
          tier: SubscriptionTier.premium,
          period: BillingPeriod.yearly,
          localizedPrice: r'$79.99 / yr',
        ),
      ];

  @override
  Future<PurchaseOutcome> purchase(
    SubscriptionProduct product, {
    String? developerPayload,
  }) async {
    purchasedProducts.add(product);
    return purchaseOutcome;
  }

  @override
  Future<RestoreOutcome> restorePurchases() async => restoreOutcome;

  @override
  Future<bool> consumePurchase(String purchaseToken) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlanEntitlements finalized Free / Plus / Premium matrix', () {
    test('Free tier matches exact approved limits', () {
      const free = PlanEntitlements.free;
      expect(free.maxActiveAlerts, 5);
      expect(free.allMarketsAccess, isTrue);
      expect(free.allowPriceThreshold, isTrue);
      expect(free.allowPercentChange, isTrue);
      expect(free.allowAbsoluteChange, isTrue);
      expect(free.allowTwoWayOco, isTrue);
      expect(free.allowDualActiveChannel, isFalse);
      expect(free.allowBourseQueueAlerts, isFalse);
      expect(free.allowVolumeAlerts, isFalse);
      expect(free.allowMacroAlerts, isFalse);
      expect(free.allowRecurring, isFalse);
      expect(free.minCryptoIntervalSeconds, 300); // 5 min
      expect(free.minNonCryptoIntervalSeconds, 900); // 15 min
      expect(free.allowCustomRingtone, isFalse);
      expect(free.allowDualRingtone, isFalse);
      expect(free.allowTtsVoice, isFalse);
      expect(free.allowSosFlash, isFalse);
      expect(free.allowTelegramAlerts, isTrue);
      expect(free.maxTelegramAlerts, 2);
      expect(free.hasUnlimitedTelegramAlerts, isFalse);
      expect(free.allowTelegramFcmFallback, isFalse);
      expect(free.allowEventCardShare, isTrue);
      expect(free.maxEventReminders, 0);
      expect(free.allowHomeWidget, isFalse);
      expect(free.allowedThemePalettes.length, 2);
      expect(free.allowsTheme(AppThemePalette.lightPurpleBlue), isTrue);
      expect(free.allowsTheme(AppThemePalette.darkPurpleBlue), isTrue);
      expect(free.allowsTheme(AppThemePalette.darkGold), isFalse);
    });

    test('Plus tier matches exact approved limits', () {
      final plus = PlanEntitlements.plus;
      expect(plus.maxActiveAlerts, 25);
      expect(plus.allMarketsAccess, isTrue);
      expect(plus.allowTwoWayOco, isTrue);
      expect(plus.allowDualActiveChannel, isFalse);
      expect(plus.allowBourseQueueAlerts, isFalse);
      expect(plus.allowVolumeAlerts, isFalse);
      expect(plus.allowMacroAlerts, isFalse);
      expect(plus.allowRecurring, isTrue);
      expect(plus.minCryptoIntervalSeconds, 30); // 30 sec
      expect(plus.minNonCryptoIntervalSeconds, 180); // 3 min
      expect(plus.allowCustomRingtone, isTrue);
      expect(plus.allowDualRingtone, isTrue);
      expect(plus.allowTtsVoice, isFalse);
      expect(plus.allowSosFlash, isFalse);
      expect(plus.allowTelegramAlerts, isTrue);
      expect(plus.maxTelegramAlerts, isNull);
      expect(plus.hasUnlimitedTelegramAlerts, isTrue);
      expect(plus.allowTelegramFcmFallback, isFalse);
      expect(plus.allowEventCardShare, isTrue);
      expect(plus.maxEventReminders, 3);
      expect(plus.allowHomeWidget, isTrue);
      expect(plus.allowedThemePalettes.length, AppThemePalette.values.length);
    });

    test('Premium tier matches exact approved limits', () {
      final premium = PlanEntitlements.premium;
      expect(premium.maxActiveAlerts, 50);
      expect(premium.allMarketsAccess, isTrue);
      expect(premium.allowDualActiveChannel, isTrue);
      expect(premium.allowBourseQueueAlerts, isTrue);
      expect(premium.allowVolumeAlerts, isTrue);
      expect(premium.allowMacroAlerts, isTrue);
      expect(premium.allowRecurring, isTrue);
      expect(premium.minCryptoIntervalSeconds, 2); // Instant / 2s WebSocket
      expect(premium.minNonCryptoIntervalSeconds, 180); // 3 min
      expect(premium.allowCustomRingtone, isTrue);
      expect(premium.allowDualRingtone, isTrue);
      expect(premium.allowTtsVoice, isTrue);
      expect(premium.allowSosFlash, isTrue);
      expect(premium.allowTelegramAlerts, isTrue);
      expect(premium.maxTelegramAlerts, isNull);
      expect(premium.hasUnlimitedTelegramAlerts, isTrue);
      expect(premium.allowTelegramFcmFallback, isTrue);
      expect(premium.allowEventCardShare, isTrue);
      expect(premium.maxEventReminders, isNull);
      expect(premium.hasUnlimitedEventReminders, isTrue);
      expect(premium.allowHomeWidget, isTrue);
      expect(premium.allowedThemePalettes.length, AppThemePalette.values.length);
    });
  });

  group('SubscriptionPolicy gating & enforcement flag', () {
    test('default compile flag keeps paywall non-blocking until store launch', () {
      expect(kSubscriptionPaywallEnforced, isFalse);
      final decision = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.free,
        currentActiveAlertCount: 10,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.queueBuy,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.dualActive,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 2,
        ttsEnabled: true,
        flashEnabled: true,
      );
      expect(decision.allowed, isTrue);
    });

    test('enforced Free tier blocks quota >5, recurring, fast intervals, custom ringtone, Telegram, widget, extra themes', () {
      // Active quota limit
      final overQuota = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.free,
        currentActiveAlertCount: 5,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        enforceOverride: true,
      );
      expect(overQuota.allowed, isFalse);
      expect(overQuota.gate, PlanFeatureGate.activeAlertLimit);
      expect(overQuota.requiredTier, SubscriptionTier.plus);
      expect(overQuota.limitValue, 5);

      // Editing an existing active rule at 5/5 is allowed
      final editExisting = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.free,
        currentActiveAlertCount: 5,
        isEditingActiveRule: true,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 300,
        enforceOverride: true,
      );
      expect(editExisting.allowed, isTrue);

      // Recurring denied -> Plus
      final recurring = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.free,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 300,
        enforceOverride: true,
      );
      expect(recurring.allowed, isFalse);
      expect(recurring.gate, PlanFeatureGate.recurringAlert);
      expect(recurring.requiredTier, SubscriptionTier.plus);

      // Crypto 30s denied for Free -> Plus; Crypto 2s denied for Plus -> Premium
      final fastCryptoFree = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.free,
        currentActiveAlertCount: 0,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 30,
        enforceOverride: true,
      );
      expect(fastCryptoFree.allowed, isFalse);
      expect(fastCryptoFree.gate, PlanFeatureGate.cryptoIntervalTooFast);
      expect(fastCryptoFree.requiredTier, SubscriptionTier.plus);

      final instantCryptoPlus = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 0,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 2,
        enforceOverride: true,
      );
      expect(instantCryptoPlus.allowed, isFalse);
      expect(instantCryptoPlus.gate, PlanFeatureGate.cryptoIntervalTooFast);
      expect(instantCryptoPlus.requiredTier, SubscriptionTier.premium);

      // Non-crypto 3m denied for Free, allowed for Plus
      final fastBourseFree = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.free,
        currentActiveAlertCount: 0,
        isEditingActiveRule: false,
        isCrypto: false,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 180,
        enforceOverride: true,
      );
      expect(fastBourseFree.allowed, isFalse);
      expect(fastBourseFree.gate, PlanFeatureGate.nonCryptoIntervalTooFast);

      // Telegram (Free allows up to 2 alerts; 3rd requires Plus), Widget, Reminders, Themes
      expect(
        SubscriptionPolicy.checkTelegram(
          tier: SubscriptionTier.free,
          currentTelegramAlertCount: 0,
          enforceOverride: true,
        ).allowed,
        isTrue,
      );
      expect(
        SubscriptionPolicy.checkTelegram(
          tier: SubscriptionTier.free,
          currentTelegramAlertCount: 1,
          enforceOverride: true,
        ).allowed,
        isTrue,
      );
      final freeTgDenied = SubscriptionPolicy.checkTelegram(
        tier: SubscriptionTier.free,
        currentTelegramAlertCount: 2,
        enforceOverride: true,
      );
      expect(freeTgDenied.allowed, isFalse);
      expect(freeTgDenied.gate, PlanFeatureGate.telegramAlerts);
      expect(freeTgDenied.limitValue, 2);
      expect(freeTgDenied.requiredTier, SubscriptionTier.plus);
      expect(
        SubscriptionPolicy.checkTelegram(
          tier: SubscriptionTier.plus,
          currentTelegramAlertCount: 20,
          enforceOverride: true,
        ).allowed,
        isTrue,
      );
      expect(
        SubscriptionPolicy.checkTelegram(
          tier: SubscriptionTier.plus,
          requiresAutoFallback: true,
          enforceOverride: true,
        ).gate,
        PlanFeatureGate.telegramFcmFallback,
      );
      expect(
        SubscriptionPolicy.checkTelegram(
          tier: SubscriptionTier.premium,
          requiresAutoFallback: true,
          enforceOverride: true,
        ).allowed,
        isTrue,
      );
      expect(
        SubscriptionPolicy.checkHomeWidget(SubscriptionTier.free, enforceOverride: true).allowed,
        isFalse,
      );
      expect(
        SubscriptionPolicy.checkHomeWidget(SubscriptionTier.plus, enforceOverride: true).allowed,
        isTrue,
      );
      expect(
        SubscriptionPolicy.checkAddEventReminder(
          tier: SubscriptionTier.free,
          currentReminderCount: 0,
          enforceOverride: true,
        ).allowed,
        isFalse,
      );
      expect(
        SubscriptionPolicy.checkAddEventReminder(
          tier: SubscriptionTier.plus,
          currentReminderCount: 2,
          enforceOverride: true,
        ).allowed,
        isTrue,
      );
      expect(
        SubscriptionPolicy.checkAddEventReminder(
          tier: SubscriptionTier.plus,
          currentReminderCount: 3,
          enforceOverride: true,
        ).requiredTier,
        SubscriptionTier.premium,
      );
      expect(
        SubscriptionPolicy.checkThemePalette(
          SubscriptionTier.free,
          AppThemePalette.darkGold,
          enforceOverride: true,
        ).allowed,
        isFalse,
      );
      expect(
        SubscriptionPolicy.checkThemePalette(
          SubscriptionTier.plus,
          AppThemePalette.darkGold,
          enforceOverride: true,
        ).allowed,
        isTrue,
      );
    });

    test('Premium-only conditions, TTS voice, and SOS flash require Premium', () {
      final queueOnPlus = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: false,
        conditionType: AlertConditionType.queueBuy,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 180,
        enforceOverride: true,
      );
      expect(queueOnPlus.gate, PlanFeatureGate.bourseQueueAlert);
      expect(queueOnPlus.requiredTier, SubscriptionTier.premium);

      final dualActiveOnPlus = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.dualActive,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 30,
        enforceOverride: true,
      );
      expect(dualActiveOnPlus.gate, PlanFeatureGate.dualActiveChannel);
      expect(dualActiveOnPlus.requiredTier, SubscriptionTier.premium);

      final ttsOnPlus = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 30,
        ttsEnabled: true,
        enforceOverride: true,
      );
      expect(ttsOnPlus.gate, PlanFeatureGate.ttsVoice);
      expect(ttsOnPlus.requiredTier, SubscriptionTier.premium);

      final flashOnPlus = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 1,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.oneShot,
        checkIntervalSeconds: 30,
        flashEnabled: true,
        enforceOverride: true,
      );
      expect(flashOnPlus.gate, PlanFeatureGate.sosFlash);
      expect(flashOnPlus.requiredTier, SubscriptionTier.premium);

      // All allowed on Premium
      final fullPremium = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.premium,
        currentActiveAlertCount: 49,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.volumeAbove,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.dualActive,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 2,
        customSound: 'custom_chime',
        upperSound: 'sound_up',
        lowerSound: 'sound_down',
        ttsEnabled: true,
        flashEnabled: true,
        enforceOverride: true,
      );
      expect(fullPremium.allowed, isTrue);
    });
  });

  group('Non-destructive downgrade auto-pause policy', () {
    test('downgrading from Plus (25 alerts) to Free pauses 20 excess alerts without deleting any', () {
      final rules = List.generate(
        25,
        (i) => _makeRule(uuid: 'rule_$i', triggerMode: TriggerMode.oneShot),
      );
      final result = SubscriptionPolicy.applyDowngradePolicy(rules, SubscriptionTier.free);

      expect(result.updatedRules.length, 25); // NEVER deletes alerts
      expect(result.keptActiveCount, 5);
      expect(result.pausedCount, 20);
      expect(result.updatedRules.where((r) => r.isActive).length, 5);
      expect(result.updatedRules.where((r) => !r.isActive).length, 20);
      expect(result.updatedRules.take(5).every((r) => r.isActive), isTrue);
    });

    test('downgrading from Premium to Plus pauses Queue, Volume, Macro, and Dual-Active while keeping Recurring', () {
      final rules = [
        _makeRule(uuid: 'r_recurring', triggerMode: TriggerMode.recurring),
        _makeRule(uuid: 'r_queue', conditionType: AlertConditionType.queueBuy),
        _makeRule(uuid: 'r_volume', conditionType: AlertConditionType.volumeAbove),
        _makeRule(
          uuid: 'r_dual_active',
          direction: AlertDirection.bothSides,
          bothWayBehavior: BothWayBehavior.dualActive,
          triggerMode: TriggerMode.recurring,
        ),
        _makeRule(uuid: 'r_macro'),
      ];

      final result = SubscriptionPolicy.applyDowngradePolicy(
        rules,
        SubscriptionTier.plus,
        macroRuleIds: const {'r_macro'},
      );

      expect(result.updatedRules.length, 5);
      expect(result.keptActiveCount, 1);
      expect(result.pausedRuleIds, containsAll(['r_queue', 'r_volume', 'r_dual_active', 'r_macro']));
      expect(result.updatedRules.firstWhere((r) => r.uuid == 'r_recurring').isActive, isTrue);
    });

    test('downgrading to Free pauses recurring alerts while preserving already-inactive ones', () {
      final rules = [
        _makeRule(uuid: 'r_rec', triggerMode: TriggerMode.recurring),
        _makeRule(uuid: 'r_one', triggerMode: TriggerMode.oneShot),
        _makeRule(uuid: 'r_paused', isActive: false),
      ];
      final result = SubscriptionPolicy.applyDowngradePolicy(rules, SubscriptionTier.free);
      expect(result.keptActiveCount, 1);
      expect(result.pausedRuleIds, ['r_rec']);
      expect(result.updatedRules.firstWhere((r) => r.uuid == 'r_one').isActive, isTrue);
      expect(result.updatedRules.firstWhere((r) => r.uuid == 'r_paused').isActive, isFalse);
    });
  });

  group('StoreBillingRegistry & AppSettings serialization', () {
    test('resolves all 4 target stores (CafeBazaar, Myket, Google Play, App Store)', () async {
      final bazaar = StoreBillingRegistry.adapterFor(StoreChannel.cafeBazaar);
      final myket = StoreBillingRegistry.adapterFor(StoreChannel.myket);
      final play = StoreBillingRegistry.adapterFor(StoreChannel.googlePlay);
      final appStore = StoreBillingRegistry.adapterFor(StoreChannel.appStore);

      expect(bazaar.channel.isIranDomesticStore, isTrue);
      expect(myket.channel.isIranDomesticStore, isTrue);
      expect(play.channel.isGlobalStore, isTrue);
      expect(appStore.channel.isGlobalStore, isTrue);

      final outcome = await bazaar.purchase(SubscriptionProduct.canonicalCatalog.first);
      expect(outcome.status, PurchaseStatus.unavailable);
      expect(bazaar.isConfigured, isFalse);
    });

    test('AppSettings serializes tier, expiry, store channel and preserves legacy isPremium', () {
      final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 30));
      final settings = AppSettings(
        subscriptionTier: SubscriptionTier.plus,
        subscriptionExpiresAtUtc: futureExpiry,
        subscriptionStoreChannel: StoreChannel.cafeBazaar,
        isPremium: true,
      );
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.subscriptionTier, SubscriptionTier.plus);
      expect(restored.effectiveSubscriptionTier, SubscriptionTier.plus);
      expect(restored.subscriptionStoreChannel, StoreChannel.cafeBazaar);
      expect(restored.planEntitlements.maxActiveAlerts, 25);

      // Expired Plus falls back cleanly to Free
      final expired = settings.copyWith(
        subscriptionExpiresAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
      );
      expect(expired.effectiveSubscriptionTier, SubscriptionTier.free);
      expect(expired.planEntitlements.maxActiveAlerts, 5);

      // Legacy JSON with only `isPremium: true` maps to Premium
      final legacy = AppSettings.fromJson(const {'isPremium': true});
      expect(legacy.effectiveSubscriptionTier, SubscriptionTier.premium);
      expect(legacy.planEntitlements.maxActiveAlerts, 50);
    });
  });

  group('SubscriptionPlansPage & SettingsPage integration', () {
    const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
    late Directory tempDir;

    setUpAll(() {
      tempDir = Directory.systemTemp.createTempSync('sub_plans_test_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, (call) async {
        if (call.method == 'checkPermissionStatus') return 0;
        return null;
      });
    });

    tearDownAll(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, null);
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('renders cleanly in Persian RTL dark mode on 360px phone without overflow', (tester) async {
      tester.view.physicalSize = const Size(360 * 2, 780 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('fa_dark_');
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: SubscriptionPlansPage(
              billingAdapter: StoreBillingRegistry.adapterFor(StoreChannel.cafeBazaar),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default selected tier for Free user is Plus
      expect(find.byKey(const Key('sub_tier_tab_free')), findsOneWidget);
      expect(find.byKey(const Key('sub_tier_tab_plus')), findsOneWidget);
      expect(find.byKey(const Key('sub_tier_tab_premium')), findsOneWidget);
      expect(find.byKey(const Key('sub_quick_compare_card')), findsOneWidget);
      expect(find.textContaining('کافه‌بازار'), findsWidgets);

      // Verify 3-segment period toggle (default quarterly) and switch periods
      expect(find.byKey(const Key('sub_period_quarterly_btn')), findsOneWidget);
      expect(find.byKey(const Key('sub_period_semiannual_btn')), findsOneWidget);
      expect(find.byKey(const Key('sub_period_yearly_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sub_period_semiannual_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sub_period_yearly_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sub_tier_tab_premium')));
      await tester.pumpAndSettle();

      // Tap CTA on unconfigured CafeBazaar adapter -> honest pending snackbar
      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);

      // Switch to Free tab (user's current tier) -> CTA disabled
      await tester.tap(find.byKey(const Key('sub_tier_tab_free')));
      await tester.pumpAndSettle();
      final btn = tester.widget<ElevatedButton>(find.byKey(const Key('sub_primary_cta_btn')));
      expect(btn.onPressed, isNull);
    });

    testWidgets('English LTR light mode purchases & restores via BillingAdapter and opens from SettingsPage', (tester) async {
      tester.view.physicalSize = const Size(360 * 2, 780 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('en_light_');
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() async {
        await settings.setLanguage('en');
        await settings.setPalette(AppThemePalette.lightPurpleBlue);
      });

      final authService = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await authService.setSession('sess_test_1', 'acct_test_1', const ['google']);
      });

      final plusExpiry = DateTime.now().toUtc().add(const Duration(days: 90));
      final premiumExpiry = DateTime.now().toUtc().add(const Duration(days: 365));

      final fakeAdapter = _FakePurchasingAdapter(
        channel: StoreChannel.googlePlay,
        purchaseOutcome: PurchaseOutcome(
          status: PurchaseStatus.pendingVerification,
          skuId: SubscriptionProduct.skuPlusQuarterly,
          receiptToken: 'tok_test_plus',
        ),
        restoreOutcome: RestoreOutcome(
          restored: false,
          tier: SubscriptionTier.free,
          pendingReceipts: const [],
        ),
      );

      final fakeVerifier = _FakeBillingVerifier(
        verifyResult: BillingVerifyResult(
          status: BillingVerifyStatus.verified,
          tier: SubscriptionTier.plus,
          expiresAtUtc: plusExpiry,
        ),
        entitlementResult: BillingEntitlementResult(
          ok: true,
          tier: SubscriptionTier.premium,
          expiresAtUtc: premiumExpiry,
          source: 'googleplay',
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: SubscriptionPlansPage(
              billingAdapter: fakeAdapter,
              authService: authService,
              billingVerifier: fakeVerifier,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> waitUntilNotBusy() async {
        for (int i = 0; i < 40; i++) {
          await tester.pump();
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
            break;
          }
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        }
        await tester.pumpAndSettle();
      }

      // Price loaded from adapter (default quarterly period)
      expect(find.text(r'$12.99 / 3 mo'), findsOneWidget);

      // Purchase Plus -> updates SettingsService (flush multi-step File.writeAsString I/O)
      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      await waitUntilNotBusy();
      expect(fakeAdapter.purchasedProducts.length, 1);
      expect(fakeAdapter.purchasedProducts.first.skuId, SubscriptionProduct.skuPlusQuarterly);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.plus);
      expect(settings.settings.subscriptionStoreChannel, StoreChannel.googlePlay);

      // Restore Purchases -> upgrades to Premium
      final restoreBtn = tester.widget<TextButton>(find.byKey(const Key('sub_restore_btn')));
      expect(restoreBtn.onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('sub_restore_btn')));
      await waitUntilNotBusy();
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.premium);
    });

    testWidgets('Phase A4 pin: SettingsPage hides Plans & Subscription entry when ENFORCE_SUBSCRIPTION is false (default)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      expect(kSubscriptionPaywallEnforced, isFalse);
      expect(SubscriptionPolicy.isSubscriptionUiEnabled(), isFalse);
      expect(SubscriptionPolicy.isSubscriptionUiEnabled(enforceOverride: true), isTrue);

      final runDir = tempDir.createTempSync('settings_hidden_');
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() => settings.setLanguage('fa'));

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: const SettingsPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('settings_nav_subscription')), findsNothing);
      expect(find.byType(SubscriptionPlansPage), findsNothing);
    });

    testWidgets('Phase A4 pin: SettingsPage restores Plans & Subscription entry and navigation when ENFORCE_SUBSCRIPTION=true', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('settings_link_');
      final settings = SettingsService(runDir.path);
      await tester.runAsync(() => settings.setLanguage('fa'));

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: const SettingsPage(subscriptionUiOverride: true),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('settings_nav_subscription')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings_nav_subscription')));
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionPlansPage), findsOneWidget);
    });
  });
}
