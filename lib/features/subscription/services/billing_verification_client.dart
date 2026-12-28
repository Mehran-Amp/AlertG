import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../core/services/server_alert_service.dart';
import '../models/subscription_tier.dart';

/// Outcome status of server-side purchase receipt verification.
enum BillingVerifyStatus {
  /// Server confirmed purchase and recorded entitlement.
  verified,

  /// Transient network / 503 error; keep receipt unconsumed and retry later.
  pendingVerification,

  /// Store or server rejected the receipt (invalid, expired, canceled, replay).
  rejected,

  /// Missing or expired user session (`401` / `403`).
  unauthorized,

  /// Higher tier is already active on the server (`409 lower_tier_active`).
  lowerTierActive,
}

/// Verified server response for `POST /api/billing/verify`.
class BillingVerifyResult {
  final BillingVerifyStatus status;
  final SubscriptionTier? tier;
  final DateTime? expiresAtUtc;
  final bool shouldConsume;
  final bool autoRenewing;
  final bool alreadyProcessed;
  final String? errorCode;
  final String? previousTier;
  final int? replacedDays;

  const BillingVerifyResult({
    required this.status,
    this.tier,
    this.expiresAtUtc,
    this.shouldConsume = false,
    this.autoRenewing = false,
    this.alreadyProcessed = false,
    this.errorCode,
    this.previousTier,
    this.replacedDays,
  });

  bool get isVerified =>
      status == BillingVerifyStatus.verified && tier != null;
}

/// Verified server response for `GET /api/billing/entitlement`.
class BillingEntitlementResult {
  final bool ok;
  final SubscriptionTier tier;
  final DateTime? expiresAtUtc;
  final bool expired;
  final bool autoRenewing;
  final String? source;
  final String? errorCode;

  const BillingEntitlementResult({
    required this.ok,
    required this.tier,
    this.expiresAtUtc,
    this.expired = false,
    this.autoRenewing = false,
    this.source,
    this.errorCode,
  });
}

/// Client for server-authoritative billing endpoints:
/// - `POST /api/billing/verify`
/// - `GET /api/billing/entitlement`
///
/// Never logs or persists raw purchase tokens or session tokens.
class BillingVerificationClient {
  static final BillingVerificationClient instance = BillingVerificationClient();

  static const Duration defaultTimeout = Duration(seconds: 12);

  final http.Client? _httpClient;
  final String Function() _baseUrlProvider;
  final String Function() _apiKeyProvider;
  final Duration _timeout;

  BillingVerificationClient({
    http.Client? httpClient,
    String Function()? baseUrlProvider,
    String Function()? apiKeyProvider,
    Duration timeout = defaultTimeout,
  })  : _httpClient = httpClient,
        _baseUrlProvider =
            baseUrlProvider ?? (() => ServerAlertService.effectiveBaseUrl),
        _apiKeyProvider = apiKeyProvider ?? (() => ServerAlertService.apiKey),
        _timeout = timeout;

  String _cleanBaseUrl() {
    var base = _baseUrlProvider().trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  Map<String, String> _headers(String sessionToken) {
    final apiKey = _apiKeyProvider().trim();
    return <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${sessionToken.trim()}',
      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
    };
  }

  DateTime? _parseIsoUtc(dynamic raw) {
    if (raw is! String) return null;
    final clean = raw.trim();
    if (clean.isEmpty) return null;
    return DateTime.tryParse(clean)?.toUtc();
  }

  Map<String, dynamic>? _decodeMap(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  String? _extractErrorCode(Map<String, dynamic>? decoded) {
    if (decoded == null) return null;
    final detail = decoded['detail'];
    if (detail is Map && detail['status'] != null) {
      return detail['status'].toString();
    }
    if (decoded['status'] != null) return decoded['status'].toString();
    return null;
  }

  String? _parseOptionalString(dynamic raw) {
    if (raw is! String) return null;
    final clean = raw.trim();
    return clean.isEmpty ? null : clean;
  }

  int? _parseOptionalInt(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  Future<BillingVerifyResult> verifyPurchase({
    required String sessionToken,
    required StoreChannel store,
    required String skuId,
    required String purchaseToken,
    String? orderId,
    String? productType,
  }) async {
    final cleanSession = sessionToken.trim();
    if (cleanSession.isEmpty) {
      return const BillingVerifyResult(
        status: BillingVerifyStatus.unauthorized,
        errorCode: 'session_invalid',
      );
    }
    final cleanPurchaseToken = purchaseToken.trim();
    if (cleanPurchaseToken.isEmpty) {
      return const BillingVerifyResult(
        status: BillingVerifyStatus.rejected,
        errorCode: 'invalid_token',
      );
    }

    final uri = Uri.parse('${_cleanBaseUrl()}/api/billing/verify');
    final body = jsonEncode(<String, dynamic>{
      'store': store.storageKey,
      'sku_id': skuId.trim(),
      'purchase_token': cleanPurchaseToken,
      if (orderId != null && orderId.trim().isNotEmpty)
        'order_id': orderId.trim(),
      if (productType != null && productType.trim().isNotEmpty)
        'product_type': productType.trim().toLowerCase(),
    });

    try {
      final client = _httpClient;
      final resp = client != null
          ? await client
              .post(uri, headers: _headers(cleanSession), body: body)
              .timeout(_timeout)
          : await http
              .post(uri, headers: _headers(cleanSession), body: body)
              .timeout(_timeout);

      final decoded = _decodeMap(resp.bodyBytes);
      if (resp.statusCode == 200 && decoded != null) {
        final verified = decoded['verified'] == true;
        final rawTier = decoded['tier']?.toString();
        if (!verified || rawTier == null) {
          return BillingVerifyResult(
            status: BillingVerifyStatus.rejected,
            errorCode: _extractErrorCode(decoded) ?? 'invalid_response',
          );
        }
        return BillingVerifyResult(
          status: BillingVerifyStatus.verified,
          tier: SubscriptionTier.fromStorage(rawTier),
          expiresAtUtc: _parseIsoUtc(decoded['expires_at']),
          shouldConsume: decoded['should_consume'] == true,
          autoRenewing: decoded['auto_renewing'] == true,
          alreadyProcessed: decoded['already_processed'] == true,
          previousTier: _parseOptionalString(decoded['previous_tier']),
          replacedDays: _parseOptionalInt(decoded['replaced_days']),
        );
      }
      final errorCode = _extractErrorCode(decoded);
      if (resp.statusCode == 409 && errorCode == 'lower_tier_active') {
        return const BillingVerifyResult(
          status: BillingVerifyStatus.lowerTierActive,
          errorCode: 'lower_tier_active',
        );
      }
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        return BillingVerifyResult(
          status: BillingVerifyStatus.unauthorized,
          errorCode: errorCode ?? 'unauthorized',
        );
      }
      if (resp.statusCode == 429 || resp.statusCode >= 500) {
        return BillingVerifyResult(
          status: BillingVerifyStatus.pendingVerification,
          errorCode: errorCode ?? 'store_unavailable',
        );
      }
      return BillingVerifyResult(
        status: BillingVerifyStatus.rejected,
        errorCode: errorCode ?? 'purchase_rejected',
      );
    } on SocketException {
      return const BillingVerifyResult(
        status: BillingVerifyStatus.pendingVerification,
        errorCode: 'network_error',
      );
    } on TimeoutException {
      return const BillingVerifyResult(
        status: BillingVerifyStatus.pendingVerification,
        errorCode: 'timeout',
      );
    } on http.ClientException {
      return const BillingVerifyResult(
        status: BillingVerifyStatus.pendingVerification,
        errorCode: 'network_error',
      );
    } catch (_) {
      return const BillingVerifyResult(
        status: BillingVerifyStatus.pendingVerification,
        errorCode: 'unexpected_error',
      );
    }
  }

  Future<BillingEntitlementResult> fetchEntitlement({
    required String sessionToken,
  }) async {
    final cleanSession = sessionToken.trim();
    if (cleanSession.isEmpty) {
      return const BillingEntitlementResult(
        ok: false,
        tier: SubscriptionTier.free,
        errorCode: 'session_invalid',
      );
    }

    final uri = Uri.parse('${_cleanBaseUrl()}/api/billing/entitlement');
    try {
      final client = _httpClient;
      final resp = client != null
          ? await client
              .get(uri, headers: _headers(cleanSession))
              .timeout(_timeout)
          : await http
              .get(uri, headers: _headers(cleanSession))
              .timeout(_timeout);

      final decoded = _decodeMap(resp.bodyBytes);
      if (resp.statusCode == 200 && decoded != null) {
        return BillingEntitlementResult(
          ok: true,
          tier: SubscriptionTier.fromStorage(decoded['tier']?.toString()),
          expiresAtUtc: _parseIsoUtc(decoded['expires_at']),
          expired: decoded['expired'] == true,
          autoRenewing: decoded['auto_renewing'] == true,
          source: decoded['source']?.toString(),
        );
      }
      return BillingEntitlementResult(
        ok: false,
        tier: SubscriptionTier.free,
        errorCode: _extractErrorCode(decoded) ?? 'http_${resp.statusCode}',
      );
    } on SocketException {
      return const BillingEntitlementResult(
        ok: false,
        tier: SubscriptionTier.free,
        errorCode: 'network_error',
      );
    } on TimeoutException {
      return const BillingEntitlementResult(
        ok: false,
        tier: SubscriptionTier.free,
        errorCode: 'timeout',
      );
    } on http.ClientException {
      return const BillingEntitlementResult(
        ok: false,
        tier: SubscriptionTier.free,
        errorCode: 'network_error',
      );
    } catch (_) {
      return const BillingEntitlementResult(
        ok: false,
        tier: SubscriptionTier.free,
        errorCode: 'unexpected_error',
      );
    }
  }
}
