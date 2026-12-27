import '../models/subscription_tier.dart';

/// Billing period options for Plus and Premium prepaid plans.
enum BillingPeriod {
  quarterly,
  semiannual,
  yearly;

  int get durationDays {
    switch (this) {
      case BillingPeriod.quarterly:
        return 90;
      case BillingPeriod.semiannual:
        return 180;
      case BillingPeriod.yearly:
        return 365;
    }
  }
}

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

  int get durationDays => period.durationDays;

  static const String skuPlusQuarterly = 'anipricealert_plus_quarterly';
  static const String skuPlusSemiannual = 'anipricealert_plus_semiannual';
  static const String skuPlusYearly = 'anipricealert_plus_yearly';
  static const String skuPremiumQuarterly = 'anipricealert_premium_quarterly';
  static const String skuPremiumSemiannual = 'anipricealert_premium_semiannual';
  static const String skuPremiumYearly = 'anipricealert_premium_yearly';

  static const List<SubscriptionProduct> canonicalCatalog = [
    SubscriptionProduct(
      skuId: skuPlusQuarterly,
      tier: SubscriptionTier.plus,
      period: BillingPeriod.quarterly,
    ),
    SubscriptionProduct(
      skuId: skuPlusSemiannual,
      tier: SubscriptionTier.plus,
      period: BillingPeriod.semiannual,
    ),
    SubscriptionProduct(
      skuId: skuPlusYearly,
      tier: SubscriptionTier.plus,
      period: BillingPeriod.yearly,
    ),
    SubscriptionProduct(
      skuId: skuPremiumQuarterly,
      tier: SubscriptionTier.premium,
      period: BillingPeriod.quarterly,
    ),
    SubscriptionProduct(
      skuId: skuPremiumSemiannual,
      tier: SubscriptionTier.premium,
      period: BillingPeriod.semiannual,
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
  final String? orderId;
  final String? skuId;
  final String? productType;
  final String? message;

  const PurchaseOutcome({
    required this.status,
    this.grantedTier,
    this.expiresAtUtc,
    this.receiptToken,
    this.orderId,
    this.skuId,
    this.productType,
    this.message,
  });
}

class RestoreOutcome {
  final bool restored;
  final SubscriptionTier tier;
  final DateTime? expiresAtUtc;
  final List<PurchaseOutcome> pendingReceipts;
  final String? message;

  const RestoreOutcome({
    required this.restored,
    required this.tier,
    this.expiresAtUtc,
    this.pendingReceipts = const <PurchaseOutcome>[],
    this.message,
  });
}

/// Product mode configured in CafeBazaar Pishkhan panel.
///
/// Select at build time via `--dart-define=BAZAAR_PRODUCT_TYPE=subscription|consumable`.
enum PoolakeyProductType {
  subscription,
  consumable;

  String get apiKey => name;

  static PoolakeyProductType fromEnv(String? raw) {
    return raw?.trim().toLowerCase() == 'consumable'
        ? PoolakeyProductType.consumable
        : PoolakeyProductType.subscription;
  }

  static PoolakeyProductType get currentBuildType => fromEnv(
        const String.fromEnvironment(
          'BAZAAR_PRODUCT_TYPE',
          defaultValue: 'subscription',
        ),
      );
}

/// Minimal SKU metadata returned by Poolakey `getInAppSkuDetails` / `getSubscriptionSkuDetails`.
class PoolakeySkuDetail {
  final String productId;
  final String price;

  const PoolakeySkuDetail({
    required this.productId,
    required this.price,
  });
}

/// Minimal purchase record returned by Poolakey `purchase` / `subscribe` / `getAll*`.
class PoolakeyPurchaseInfo {
  final String productId;
  final String purchaseToken;
  final String? orderId;
  final String? payload;

  const PoolakeyPurchaseInfo({
    required this.productId,
    required this.purchaseToken,
    this.orderId,
    this.payload,
  });
}

/// Structured exception thrown by a [PoolakeyGateway] implementation.
class PoolakeyException implements Exception {
  final String message;
  final bool isCancelled;

  const PoolakeyException(this.message, {this.isCancelled = false});

  @override
  String toString() => 'PoolakeyException($message)';
}

/// Injectable bridge matching the official `flutter_poolakey` API surface.
///
/// Once the owner approves adding `flutter_poolakey: ^2.2.0+1.0.0` to PR-gated
/// `pubspec.yaml`, JitPack to `android/build.gradle`, and
/// `com.farsitel.bazaar.permission.PAY_THROUGH_BAZAAR` to `AndroidManifest.xml`,
/// supply the thin `FlutterPoolakey` implementation here without changing billing logic.
abstract class PoolakeyGateway {
  Future<void> connect(String rsaPublicKey);
  Future<void> disconnect();
  Future<List<PoolakeySkuDetail>> getSkuDetails(
    List<String> skuIds, {
    required PoolakeyProductType productType,
  });
  Future<PoolakeyPurchaseInfo> purchase(
    String productId, {
    String? payload,
  });
  Future<PoolakeyPurchaseInfo> subscribe(
    String productId, {
    String? payload,
  });
  Future<bool> consume(String purchaseToken);
  Future<List<PoolakeyPurchaseInfo>> getAllPurchasedProducts();
  Future<List<PoolakeyPurchaseInfo>> getAllSubscribedProducts();
}

/// Abstract billing gateway implemented per distribution store:
/// - Iran: [CafeBazaarBillingAdapter] (Poolakey) & [MyketBillingAdapter] (Myket IAB)
/// - Global: [GooglePlayBillingAdapter] & [AppStoreBillingAdapter] (StoreKit 2 / Play Billing)
///
/// Server-side receipt verification consumes `receiptToken` + `channel.storageKey`
/// and is the sole authority for granting tiers.
abstract class BillingAdapter {
  StoreChannel get channel;
  bool get isConfigured;

  Future<List<SubscriptionProduct>> fetchProducts();
  Future<PurchaseOutcome> purchase(
    SubscriptionProduct product, {
    String? developerPayload,
  });
  Future<RestoreOutcome> restorePurchases();

  /// Consumes a verified consumable purchase token (no-op for subscriptions/stubs).
  Future<bool> consumePurchase(String purchaseToken) async => false;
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
  Future<PurchaseOutcome> purchase(
    SubscriptionProduct product, {
    String? developerPayload,
  }) async {
    return PurchaseOutcome(
      status: PurchaseStatus.unavailable,
      skuId: product.skuId,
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

  @override
  Future<bool> consumePurchase(String purchaseToken) async => false;
}

/// Iran Android store adapter backed by CafeBazaar Poolakey IAB SDK.
///
/// Fails safe (`isConfigured == false`, `PurchaseStatus.unavailable`) whenever
/// `BAZAAR_RSA_KEY` is missing or the native [PoolakeyGateway] is not yet linked.
/// Never grants subscription tiers client-side — receipts are always returned as
/// [PurchaseStatus.pendingVerification] for server-side verification via
/// `POST /api/billing/verify`.
class CafeBazaarBillingAdapter implements BillingAdapter {
  static const String _envRsaKey = String.fromEnvironment('BAZAAR_RSA_KEY');

  final String _rsaPublicKey;
  final PoolakeyProductType productType;
  final PoolakeyGateway? _gateway;

  CafeBazaarBillingAdapter({
    String? rsaPublicKey,
    PoolakeyProductType? productType,
    PoolakeyGateway? gateway,
  })  : _rsaPublicKey = (rsaPublicKey ?? _envRsaKey).trim(),
        productType = productType ?? PoolakeyProductType.currentBuildType,
        _gateway = gateway;

  @override
  StoreChannel get channel => StoreChannel.cafeBazaar;

  @override
  bool get isConfigured => _rsaPublicKey.isNotEmpty && _gateway != null;

  @override
  Future<List<SubscriptionProduct>> fetchProducts() async {
    final gateway = _gateway;
    if (!isConfigured || gateway == null) {
      return SubscriptionProduct.canonicalCatalog;
    }

    try {
      await gateway.connect(_rsaPublicKey);
      final ids = SubscriptionProduct.canonicalCatalog
          .map((p) => p.skuId)
          .toList(growable: false);
      final details = await gateway.getSkuDetails(ids, productType: productType);
      final priceMap = <String, String>{
        for (final d in details)
          if (d.productId.trim().isNotEmpty && d.price.trim().isNotEmpty)
            d.productId.trim(): d.price.trim(),
      };
      return SubscriptionProduct.canonicalCatalog
          .map(
            (p) => SubscriptionProduct(
              skuId: p.skuId,
              tier: p.tier,
              period: p.period,
              localizedPrice: priceMap[p.skuId],
            ),
          )
          .toList(growable: false);
    } catch (_) {
      return SubscriptionProduct.canonicalCatalog;
    } finally {
      try {
        await gateway.disconnect();
      } catch (_) {}
    }
  }

  @override
  Future<PurchaseOutcome> purchase(
    SubscriptionProduct product, {
    String? developerPayload,
  }) async {
    final gateway = _gateway;
    if (!isConfigured || gateway == null) {
      return PurchaseOutcome(
        status: PurchaseStatus.unavailable,
        skuId: product.skuId,
        productType: productType.apiKey,
        message: 'CafeBazaar Poolakey billing is awaiting RSA key and SDK activation.',
      );
    }

    try {
      await gateway.connect(_rsaPublicKey);
      final info = productType == PoolakeyProductType.subscription
          ? await gateway.subscribe(product.skuId, payload: developerPayload)
          : await gateway.purchase(product.skuId, payload: developerPayload);

      final token = info.purchaseToken.trim();
      if (token.isEmpty) {
        return PurchaseOutcome(
          status: PurchaseStatus.failed,
          skuId: product.skuId,
          productType: productType.apiKey,
          message: 'CafeBazaar returned an empty purchase token.',
        );
      }

      return PurchaseOutcome(
        status: PurchaseStatus.pendingVerification,
        receiptToken: token,
        orderId: info.orderId,
        skuId: info.productId.trim().isNotEmpty ? info.productId.trim() : product.skuId,
        productType: productType.apiKey,
      );
    } on PoolakeyException catch (e) {
      return PurchaseOutcome(
        status: e.isCancelled ? PurchaseStatus.cancelled : PurchaseStatus.failed,
        skuId: product.skuId,
        productType: productType.apiKey,
        message: e.message,
      );
    } catch (e) {
      final msg = e.toString().toLowerCase();
      final cancelled = msg.contains('cancel');
      return PurchaseOutcome(
        status: cancelled ? PurchaseStatus.cancelled : PurchaseStatus.failed,
        skuId: product.skuId,
        productType: productType.apiKey,
        message: 'CafeBazaar purchase failed.',
      );
    } finally {
      try {
        await gateway.disconnect();
      } catch (_) {}
    }
  }

  @override
  Future<RestoreOutcome> restorePurchases() async {
    final gateway = _gateway;
    if (!isConfigured || gateway == null) {
      return const RestoreOutcome(
        restored: false,
        tier: SubscriptionTier.free,
        message: 'CafeBazaar Poolakey billing is awaiting RSA key and SDK activation.',
      );
    }

    try {
      await gateway.connect(_rsaPublicKey);
      final items = productType == PoolakeyProductType.subscription
          ? await gateway.getAllSubscribedProducts()
          : await gateway.getAllPurchasedProducts();

      final pending = items
          .where((item) => item.purchaseToken.trim().isNotEmpty)
          .map(
            (item) => PurchaseOutcome(
              status: PurchaseStatus.pendingVerification,
              receiptToken: item.purchaseToken.trim(),
              orderId: item.orderId,
              skuId: item.productId.trim(),
              productType: productType.apiKey,
            ),
          )
          .toList(growable: false);

      return RestoreOutcome(
        restored: false,
        tier: SubscriptionTier.free,
        pendingReceipts: pending,
      );
    } catch (_) {
      return const RestoreOutcome(
        restored: false,
        tier: SubscriptionTier.free,
        message: 'Could not query CafeBazaar purchases.',
      );
    } finally {
      try {
        await gateway.disconnect();
      } catch (_) {}
    }
  }

  @override
  Future<bool> consumePurchase(String purchaseToken) async {
    final gateway = _gateway;
    final cleanToken = purchaseToken.trim();
    if (!isConfigured || gateway == null || cleanToken.isEmpty) {
      return false;
    }
    try {
      await gateway.connect(_rsaPublicKey);
      return await gateway.consume(cleanToken);
    } catch (_) {
      return false;
    } finally {
      try {
        await gateway.disconnect();
      } catch (_) {}
    }
  }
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
  static PoolakeyGateway? _poolakeyGateway;

  /// Registers the native [PoolakeyGateway] once `flutter_poolakey` is linked.
  static void registerPoolakeyGateway(PoolakeyGateway? gateway) {
    _poolakeyGateway = gateway;
  }

  static BillingAdapter adapterFor(StoreChannel channel) {
    switch (channel) {
      case StoreChannel.cafeBazaar:
        return CafeBazaarBillingAdapter(gateway: _poolakeyGateway);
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
