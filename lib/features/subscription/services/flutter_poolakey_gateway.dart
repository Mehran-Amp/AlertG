import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_poolakey/flutter_poolakey.dart';

import 'billing_adapter.dart';

/// Concrete [PoolakeyGateway] backed by CafeBazaar's official `flutter_poolakey` SDK.
///
/// Security notes:
/// - Never logs or exposes `rsaPublicKey`, `purchaseToken`, `orderId`, or `payload`.
/// - Always lets [CafeBazaarBillingAdapter] treat purchases as pending until verified
///   server-side by `POST /api/billing/verify`.
class FlutterPoolakeyGateway implements PoolakeyGateway {
  static const Duration _connectTimeout = Duration(seconds: 15);

  bool _isConnected = false;

  @override
  Future<void> connect(String rsaPublicKey) async {
    final trimmedKey = rsaPublicKey.trim();
    if (trimmedKey.isEmpty) {
      throw const PoolakeyException('CafeBazaar RSA public key is missing.');
    }

    final completer = Completer<void>();

    void completeErrorOnce(String message) {
      if (!completer.isCompleted) {
        completer.completeError(PoolakeyException(message));
      }
    }

    try {
      await FlutterPoolakey.connect(
        trimmedKey,
        onSucceed: () {
          _isConnected = true;
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onFailed: () {
          _isConnected = false;
          completeErrorOnce('Could not connect to CafeBazaar billing service.');
        },
        onDisconnected: () {
          _isConnected = false;
          completeErrorOnce('Disconnected from CafeBazaar billing service.');
        },
      );
      if (!_isConnected) {
        await completer.future.timeout(
          _connectTimeout,
          onTimeout: () => throw const PoolakeyException(
            'Timed out connecting to CafeBazaar billing service.',
          ),
        );
      }
    } on PoolakeyException {
      rethrow;
    } on PlatformException catch (e) {
      _isConnected = false;
      throw PoolakeyException(
        e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'CafeBazaar connection error.',
      );
    } catch (_) {
      _isConnected = false;
      throw const PoolakeyException('CafeBazaar connection failed.');
    }
  }

  @override
  Future<void> disconnect() async {
    _isConnected = false;
    try {
      await FlutterPoolakey.disconnect();
    } catch (_) {
      // Ignore disconnect teardown errors when Bazaar is not installed/bound.
    }
  }

  @override
  Future<List<PoolakeySkuDetail>> getSkuDetails(
    List<String> skuIds, {
    required PoolakeyProductType productType,
  }) async {
    if (skuIds.isEmpty) return const <PoolakeySkuDetail>[];
    try {
      final raw = productType == PoolakeyProductType.subscription
          ? await FlutterPoolakey.getSubscriptionSkuDetails(skuIds)
          : await FlutterPoolakey.getInAppSkuDetails(skuIds);
      return raw
          .map(
            (item) => PoolakeySkuDetail(
              productId: item.sku,
              price: item.price,
            ),
          )
          .toList(growable: false);
    } catch (_) {
      throw const PoolakeyException('Failed to fetch CafeBazaar SKU details.');
    }
  }

  @override
  Future<PoolakeyPurchaseInfo> purchase(
    String productId, {
    String? payload,
  }) async {
    try {
      final info = await FlutterPoolakey.purchase(
        productId,
        payload: payload ?? '',
      );
      return _mapPurchaseInfo(info);
    } catch (e) {
      throw _translatePurchaseError(e, 'CafeBazaar purchase failed.');
    }
  }

  @override
  Future<PoolakeyPurchaseInfo> subscribe(
    String productId, {
    String? payload,
  }) async {
    try {
      final info = await FlutterPoolakey.subscribe(
        productId,
        payload: payload ?? '',
      );
      return _mapPurchaseInfo(info);
    } catch (e) {
      throw _translatePurchaseError(e, 'CafeBazaar subscription failed.');
    }
  }

  @override
  Future<bool> consume(String purchaseToken) async {
    try {
      final result = await FlutterPoolakey.consume(purchaseToken);
      return result == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<PoolakeyPurchaseInfo>> getAllPurchasedProducts() async {
    try {
      final raw = await FlutterPoolakey.getAllPurchasedProducts();
      return raw.map(_mapPurchaseInfo).toList(growable: false);
    } catch (_) {
      throw const PoolakeyException('Failed to query CafeBazaar purchases.');
    }
  }

  @override
  Future<List<PoolakeyPurchaseInfo>> getAllSubscribedProducts() async {
    try {
      final raw = await FlutterPoolakey.getAllSubscribedProducts();
      return raw.map(_mapPurchaseInfo).toList(growable: false);
    } catch (_) {
      throw const PoolakeyException('Failed to query CafeBazaar subscriptions.');
    }
  }

  PoolakeyPurchaseInfo _mapPurchaseInfo(PurchaseInfo info) {
    return PoolakeyPurchaseInfo(
      productId: info.productId,
      purchaseToken: info.purchaseToken,
      orderId: info.orderId,
      payload: info.payload,
    );
  }

  PoolakeyException _translatePurchaseError(Object error, String fallback) {
    if (error is PoolakeyException) return error;
    final raw = error.toString().toLowerCase();
    final isPlatformCancelled = error is PlatformException &&
        (error.code.toLowerCase().contains('cancel') ||
            (error.message?.toLowerCase().contains('cancel') ?? false));
    final isCancelled = isPlatformCancelled ||
        raw.contains('cancel') ||
        raw.contains('abort');
    return PoolakeyException(
      isCancelled ? 'Purchase cancelled by user.' : fallback,
      isCancelled: isCancelled,
    );
  }
}
