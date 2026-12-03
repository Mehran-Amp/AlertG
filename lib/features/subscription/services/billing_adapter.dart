import '../models/subscription_tier.dart';

/// Billing period options for Plus and Premium plans.
enum BillingPeriod { monthly, yearly }

/// Store-agnostic product catalog descriptor mapped to each store's SKU ID.
class SubscriptionProduct {
  final String skuId;
  final SubscriptionTier tier;
  final BillingPeriod period;
  final String? localizedPrice;

  const SubscriptionProduct({
    required this.skuId,
    required this.tier,
    required this.period,
    this.localizedPrice,
  });

  static const String skuPlusMonthly = 'alertg_plus_monthly';
  static const String skuPlusYearly = 'alertg_plus_yearly';
  static const String skuPremiumMonthly = 'alertg_premium_monthly';
  static const String skuPremiumYearly = 'alertg_premium_yearly';

  static const List<SubscriptionProduct> canonicalCatalog = [
    SubscriptionProduct(
      skuId: skuPlusMonthly,
      tier: SubscriptionTier.plus,
      period: BillingPeriod.monthly,
    ),
    SubscriptionProduct(
      skuId: skuPlusYearly,
      tier: SubscriptionTier.plus,
      period: BillingPeriod.yearly,
    ),
    SubscriptionProduct(
      skuId: skuPremiumMonthly,
      tier: SubscriptionTier.premium,
      period: BillingPeriod.monthly,
    ),
    SubscriptionProduct(
      skuId: skuPremiumYearly,
      tier: SubscriptionTier.premium,
      period: BillingPeriod.yearly,
    ),
  ];

  static SubscriptionProduct forSelection(SubscriptionTier tier, BillingPeriod period) {
    return canonicalCatalog.firstWhere(
      (p) => p.tier == tier && p.period == period,
      orElse: () => canonicalCatalog.first,
    );
  }
}

enum PurchaseStatus {
  purchased,
  pendingVerification,
  cancelled,
  unavailable,
  failed,
}

class PurchaseOutcome {
  final PurchaseStatus status;
  final SubscriptionTier? grantedTier;
  final DateTime? expiresAtUtc;
  final String? receiptToken;
  final String? message;

  const PurchaseOutcome({
    required this.status,
    this.grantedTier,
    this.expiresAtUtc,
    this.receiptToken,
    this.message,
  });
}

class RestoreOutcome {
  final bool restored;
  final SubscriptionTier tier;
  final DateTime? expiresAtUtc;
  final String? message;

  const RestoreOutcome({
    required this.restored,
    required this.tier,
    this.expiresAtUtc,
    this.message,
  });
}

/// Abstract billing gateway implemented per distribution store:
/// - Iran: [CafeBazaarBillingAdapter] (Poolakey) & [MyketBillingAdapter] (Myket IAB)
/// - Global: [GooglePlayBillingAdapter] & [AppStoreBillingAdapter] (StoreKit 2 / Play Billing)
///
/// Server-side receipt verification will consume `receiptToken` + `storeChannel.storageKey`
/// once the final billing providers are activated.
abstract class BillingAdapter {
  StoreChannel get channel;
  bool get isConfigured;

  Future<List<SubscriptionProduct>> fetchProducts();
  Future<PurchaseOutcome> purchase(SubscriptionProduct product);
  Future<RestoreOutcome> restorePurchases();
}

/// Base stub adapter for stores whose native billing SDK is not yet linked.
/// Returns honest `PurchaseStatus.unavailable` outcomes without faking purchases.
abstract class _PendingStoreBillingAdapter implements BillingAdapter {
  @override
  bool get isConfigured => false;

  @override
  Future<List<SubscriptionProduct>> fetchProducts() async =>
      SubscriptionProduct.canonicalCatalog;

  @override
  Future<PurchaseOutcome> purchase(SubscriptionProduct product) async {
    return PurchaseOutcome(
      status: PurchaseStatus.unavailable,
      message: 'Store billing SDK for ${channel.storageKey} is pending activation.',
    );
  }

  @override
  Future<RestoreOutcome> restorePurchases() async {
    return RestoreOutcome(
      restored: false,
      tier: SubscriptionTier.free,
      message: 'Store billing SDK for ${channel.storageKey} is pending activation.',
    );
  }
}

/// Iran Android store adapter — hook point for CafeBazaar Poolakey IAB SDK.
class CafeBazaarBillingAdapter extends _PendingStoreBillingAdapter {
  @override
  StoreChannel get channel => StoreChannel.cafeBazaar;
}

/// Iran Android store adapter — hook point for Myket IAB SDK.
class MyketBillingAdapter extends _PendingStoreBillingAdapter {
  @override
  StoreChannel get channel => StoreChannel.myket;
}

/// Global Android store adapter — hook point for Google Play Billing / RevenueCat.
class GooglePlayBillingAdapter extends _PendingStoreBillingAdapter {
  @override
  StoreChannel get channel => StoreChannel.googlePlay;
}

/// Global iOS store adapter — hook point for Apple StoreKit 2 / RevenueCat.
class AppStoreBillingAdapter extends _PendingStoreBillingAdapter {
  @override
  StoreChannel get channel => StoreChannel.appStore;
}

/// Direct / development fallback adapter.
class DirectBillingAdapter extends _PendingStoreBillingAdapter {
  @override
  StoreChannel get channel => StoreChannel.direct;
}

/// Resolves the active [BillingAdapter] for the current build flavor / store channel.
class StoreBillingRegistry {
  static BillingAdapter adapterFor(StoreChannel channel) {
    switch (channel) {
      case StoreChannel.cafeBazaar:
        return CafeBazaarBillingAdapter();
      case StoreChannel.myket:
        return MyketBillingAdapter();
      case StoreChannel.googlePlay:
        return GooglePlayBillingAdapter();
      case StoreChannel.appStore:
        return AppStoreBillingAdapter();
      case StoreChannel.direct:
        return DirectBillingAdapter();
    }
  }

  static BillingAdapter get activeAdapter =>
      adapterFor(StoreChannel.currentBuildChannel);
}
