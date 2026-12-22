import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/services/server_alert_service.dart';
import '../models/subscription_tier.dart';

/// Manages remote subscription plan entitlements (`GET /api/billing/plans`).
///
/// Design goals:
/// - **Instant startup & offline resilience:** loads `plans_config_cache.json` from
///   disk immediately and falls back safely to compiled [PlanEntitlements] defaults.
/// - **Zero app update required:** operators can edit `plans_config.json` on the
///   server (or call `PUT /api/billing/plans` with `X-Admin-Key`) and apps pick up
///   the new limits/features on next refresh.
/// - **Throttled & fail-safe:** network errors or malformed JSON never crash the app
///   or wipe previously cached valid overrides.
class PlanConfigService extends ChangeNotifier {
  static final PlanConfigService instance = PlanConfigService();

  static const String cacheFileName = 'plans_config_cache.json';
  static const Duration defaultTimeout = Duration(seconds: 8);
  static const Duration defaultRefreshInterval = Duration(minutes: 15);

  final http.Client? _httpClient;
  final String Function() _baseUrlProvider;
  final String Function() _apiKeyProvider;
  final Duration _timeout;
  final Duration _refreshInterval;
  final DateTime Function() _nowProvider;

  String? _cacheDirPath;
  int _activeVersion = 1;
  DateTime? _lastFetchAttemptUtc;
  bool _refreshInFlight = false;

  PlanConfigService({
    http.Client? httpClient,
    String Function()? baseUrlProvider,
    String Function()? apiKeyProvider,
    String? cacheDirPath,
    Duration timeout = defaultTimeout,
    Duration refreshInterval = defaultRefreshInterval,
    DateTime Function()? nowProvider,
  })  : _httpClient = httpClient,
        _baseUrlProvider =
            baseUrlProvider ?? (() => ServerAlertService.effectiveBaseUrl),
        _apiKeyProvider = apiKeyProvider ?? (() => ServerAlertService.apiKey),
        _cacheDirPath = cacheDirPath,
        _timeout = timeout,
        _refreshInterval = refreshInterval,
        _nowProvider = nowProvider ?? (() => DateTime.now().toUtc());

  int get activeVersion => _activeVersion;

  File? _cacheFile() {
    final dir = _cacheDirPath;
    if (dir == null || dir.trim().isEmpty) return null;
    return File('$dir/$cacheFileName');
  }

  /// Loads any cached remote config from disk and optionally kicks off a non-blocking refresh.
  Future<void> initialize(
    String storageDirPath, {
    bool refreshInBackground = true,
  }) async {
    _cacheDirPath = storageDirPath;
    await _loadCacheFromDisk();
    if (refreshInBackground) {
      unawaited(refreshFromServer());
    }
  }

  Future<void> _loadCacheFromDisk() async {
    final file = _cacheFile();
    if (file == null) return;
    try {
      if (!file.existsSync()) return;
      final rawText = file.readAsStringSync();
      final decoded = jsonDecode(rawText);
      if (decoded is Map) {
        _applyPayload(Map<String, dynamic>.from(decoded));
      }
    } catch (e) {
      debugPrint('⚠️ [PlanConfig] Failed to load local cache: $e');
    }
  }

  Future<void> _saveCacheToDisk(Map<String, dynamic> payload) async {
    final file = _cacheFile();
    if (file == null) return;
    try {
      final parent = file.parent;
      if (!parent.existsSync()) {
        parent.createSync(recursive: true);
      }
      final tmp = File('${file.path}.tmp');
      tmp.writeAsStringSync(jsonEncode(payload), flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('⚠️ [PlanConfig] Failed to persist cache: $e');
    }
  }

  bool _applyPayload(Map<String, dynamic> payload) {
    final rawPlans = payload['plans'];
    if (rawPlans is! Map) return false;

    final nextOverrides = <SubscriptionTier, PlanEntitlements>{};
    for (final tier in SubscriptionTier.values) {
      final rawTier = rawPlans[tier.storageKey];
      if (rawTier is Map) {
        nextOverrides[tier] = PlanEntitlements.fromJson(
          tier,
          Map<String, dynamic>.from(rawTier),
          fallback: PlanEntitlements.defaultForTier(tier),
        );
      }
    }
    if (nextOverrides.isEmpty) return false;

    final rawVersion = payload['version'];
    if (rawVersion is int && rawVersion >= 1) {
      _activeVersion = rawVersion;
    }
    PlanEntitlements.applyRemoteOverrides(nextOverrides);
    notifyListeners();
    return true;
  }

  String _cleanBaseUrl() {
    var base = _baseUrlProvider().trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  /// Fetches `GET /api/billing/plans` from the server and updates cached overrides.
  /// Returns `true` if fresh valid config was applied, `false` otherwise.
  Future<bool> refreshFromServer({bool force = false}) async {
    if (_refreshInFlight) return false;
    final now = _nowProvider().toUtc();
    if (!force &&
        _lastFetchAttemptUtc != null &&
        now.difference(_lastFetchAttemptUtc!) < _refreshInterval) {
      return false;
    }

    _refreshInFlight = true;
    _lastFetchAttemptUtc = now;
    try {
      final uri = Uri.parse('${_cleanBaseUrl()}/api/billing/plans');
      final apiKey = _apiKeyProvider().trim();
      final headers = <String, String>{
        'Accept': 'application/json',
        if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
      };
      final client = _httpClient;
      final resp = client != null
          ? await client.get(uri, headers: headers).timeout(_timeout)
          : await http.get(uri, headers: headers).timeout(_timeout);

      if (resp.statusCode != 200) {
        return false;
      }

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map) {
        return false;
      }
      final payload = Map<String, dynamic>.from(decoded);
      final applied = _applyPayload(payload);
      if (applied) {
        await _saveCacheToDisk(payload);
      }
      return applied;
    } catch (_) {
      return false;
    } finally {
      _refreshInFlight = false;
    }
  }

  /// Resets in-memory state and clears remote overrides (for tests).
  @visibleForTesting
  void resetForTesting() {
    _activeVersion = 1;
    _lastFetchAttemptUtc = null;
    _refreshInFlight = false;
    PlanEntitlements.clearRemoteOverrides();
  }
}
