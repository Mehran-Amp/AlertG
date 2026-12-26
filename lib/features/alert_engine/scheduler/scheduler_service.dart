import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../exchanges/base/models/market_ticker.dart';
import '../../exchanges/registry/exchange_registry.dart';
import '../../notifications/models/notification_log.dart';
import '../../notifications/repositories/notification_repository.dart';
import '../../notifications/services/notification_service_interface.dart';
import '../../notifications/models/alert_dispatch_result.dart';
import '../../notifications/background/background_service_manager.dart';
import '../../notifications/utils/notification_banner_presenter.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/services/settings_service.dart';
import '../models/alert_rule.dart';
import '../repositories/json_alert_rule_repository.dart';
import 'condition_evaluator.dart';
import '../../../core/services/native_widget_sync_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/services/tts_service.dart';

/// Outcome of an on-demand manual check (`checkRuleNow`) (Phase 31d).
enum CheckOutcome {
  ok,
  marketClosed,
  serverManaged,
  unavailable,
  offline,
}

/// Personal Price-Alert Polling Scheduler Service.
/// Wakes up on a 1-second fine tick, checks which individual alert rules are due
/// based on each rule's specific `checkIntervalSeconds`, fetches prices via pure REST on demand,
/// evaluates conditions, triggers notifications, and updates baseline prices for recurring rules.
class SchedulerService {
  final JsonAlertRuleRepository _alertRuleRepository;
  final ExchangeRegistry _exchangeRegistry;
  final NotificationServiceInterface _notificationService;
  final NotificationRepository? _notificationRepository;
  final SettingsService? _settingsService;

  Timer? _tickTimer;
  final Set<String> _evaluatingRuleUuids = {};
  final Map<String, (MarketTicker, DateTime)> _recentTickers = {};

  final _triggeredController = StreamController<AlertRule>.broadcast();
  Stream<AlertRule> get onRuleTriggered => _triggeredController.stream;

  SchedulerService({
    required JsonAlertRuleRepository alertRuleRepository,
    required ExchangeRegistry exchangeRegistry,
    required NotificationServiceInterface notificationService,
    NotificationRepository? notificationRepository,
    SettingsService? settingsService,
  })  : _alertRuleRepository = alertRuleRepository,
        _exchangeRegistry = exchangeRegistry,
        _notificationService = notificationService,
        _notificationRepository = notificationRepository,
        _settingsService = settingsService;

  /// Starts the scheduler to periodically check due alert rules
  void start() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _runTick());
  }

  /// Evaluates all due alert rules against market prices
  Future<void> _runTick() async {
    final now = DateTime.now();
    final activeRules = _alertRuleRepository.allRules.where((r) => r.isActive).toList();

    for (final rule in activeRules) {
      // Iranian Bourse (tsetmc) rules are evaluated exclusively on the server against
      // live alert_eligible quotes, order book & daily band state (IB-17b).
      if (rule.exchangeId.toLowerCase() == 'tsetmc') continue;
      if (_evaluatingRuleUuids.contains(rule.uuid)) continue;
      if (rule.isInCooldown) continue;

      final lastTime = rule.lastCheckedAt ?? rule.createdAt;
      final elapsedSecs = now.difference(lastTime).inSeconds;

      if (elapsedSecs >= rule.checkIntervalSeconds) {
        _evaluatingRuleUuids.add(rule.uuid);
        _evaluateSingleRule(rule, now).whenComplete(() {
          _evaluatingRuleUuids.remove(rule.uuid);
        });
      }
    }
  }

  Future<MarketTicker?> _getLiveTicker(
    AlertRule rule,
    DateTime now, {
    bool rethrowNetworkErrors = false,
    bool bypassCache = false,
  }) async {
    final cacheKey = '${rule.exchangeId}:${rule.pair.marketSymbol}';
    if (!bypassCache) {
      final cached = _recentTickers[cacheKey];
      if (cached != null && now.difference(cached.$2).inSeconds < 2) {
        return cached.$1;
      }
    }

    final isNonCryptoMarket = rule.exchangeId == ExchangeRegistry.globalStocksId ||
        rule.exchangeId == ExchangeRegistry.iranMarketId;
    Object? caughtNetworkError;

    // 1. For non-crypto markets that prefer server proxy, try server proxy first.
    // (Registered crypto adapters already execute ServerPriceGateway server-first inside fetchTicker.)
    if (isNonCryptoMarket && rule.preferServerProxy) {
      try {
        final serverPrice = await ServerAlertService.fetchPriceViaServer(
          rule.exchangeId,
          rule.pair.marketSymbol,
          rethrowNetworkErrors: rethrowNetworkErrors,
        );
        if (serverPrice != null && serverPrice > 0) {
          BackgroundServiceManager.updatePriceSource(isFromServer: true);
          final t = MarketTicker(
            exchangeId: rule.exchangeId,
            pair: rule.pair,
            lastPrice: serverPrice,
            volume24h: 0.0,
            timestamp: now,
          );
          _recentTickers[cacheKey] = (t, now);
          return t;
        }
      } catch (e) {
        if (e is SocketException || e is TimeoutException) {
          caughtNetworkError = e;
        }
      }
    }

    // 2. Fetch via exchange adapter (server-first + direct fallback for crypto; direct for non-crypto)
    final exchange = _exchangeRegistry.get(rule.exchangeId);
    if (exchange != null) {
      try {
        final localTicker = await exchange.fetchTicker(rule.pair).timeout(const Duration(seconds: 8));
        if (_isUsableLiveTicker(localTicker)) {
          BackgroundServiceManager.updatePriceSource(isFromServer: !isNonCryptoMarket);
          _recentTickers[cacheKey] = (localTicker, now);
          return localTicker;
        }
      } catch (e) {
        // Adapter fetch failed or timed out
        if (e is SocketException || e is TimeoutException) {
          caughtNetworkError = e;
        }
      }
    }

    // 3. Fallback: Query server proxy for non-crypto (if not already tried) or if exchange wasn't in registry
    if (isNonCryptoMarket ? !rule.preferServerProxy : exchange == null) {
      try {
        final serverPrice = await ServerAlertService.fetchPriceViaServer(
          rule.exchangeId,
          rule.pair.marketSymbol,
          rethrowNetworkErrors: rethrowNetworkErrors && exchange == null,
        );
        if (serverPrice != null && serverPrice > 0) {
          BackgroundServiceManager.updatePriceSource(isFromServer: true);
          final t = MarketTicker(
            exchangeId: rule.exchangeId,
            pair: rule.pair,
            lastPrice: serverPrice,
            volume24h: 0.0,
            timestamp: now,
          );
          _recentTickers[cacheKey] = (t, now);
          return t;
        }
      } catch (e) {
        if (e is SocketException || e is TimeoutException) {
          caughtNetworkError ??= e;
        }
      }
    }

    if (rethrowNetworkErrors && caughtNetworkError != null) {
      if (caughtNetworkError is SocketException) throw caughtNetworkError;
      if (caughtNetworkError is TimeoutException) throw caughtNetworkError;
    }

    return null;
  }

  @visibleForTesting
  Future<bool> evaluateSingleRule(AlertRule rule, DateTime now) async {
    return _evaluateSingleRule(rule, now);
  }

  Future<bool> _evaluateSingleRule(AlertRule rule, DateTime now) async {
    // Never evaluate Iranian Bourse (tsetmc) locally: prevents duplicate notifications
    // alongside server FCM/WS and prevents closed-market false triggers (IB-17b).
    if (rule.exchangeId.toLowerCase() == 'tsetmc') return false;
    try {
      // 1. Fetch current price & volume via smart dual-route (Server proxy for filtered exchanges, local for domestic)
      final ticker = await _getLiveTicker(rule, now);

      // Never process non-positive or corrupted prices
      if (ticker == null || ticker.lastPrice <= 0) {
        await _alertRuleRepository.updateRule(
          rule.uuid,
          (current) => current.copyWith(lastCheckedAt: now),
          syncToServer: false,
        );
        return false;
      }

      return await _applyValidTickerToRule(rule, ticker, now);
    } catch (e, st) {
      // On offline / network failure: keep the last known valid price intact in repository.
      // Log so a silent failure does not hide a real problem.
      debugPrint('❌ [Scheduler] ${rule.uuid} (${rule.marketSymbol}): $e\n$st');
      return false;
    }
  }

  static bool _isUsableLiveTicker(MarketTicker? ticker) {
    if (ticker == null || ticker.lastPrice <= 0) return false;
    final st = ticker.state?.trim().toLowerCase();
    if (st == 'no_data' || st == 'offline' || st == 'stale' || st == 'error') {
      return false;
    }
    return true;
  }

  Future<bool> _applyValidTickerToRule(
    AlertRule rule,
    MarketTicker ticker,
    DateTime now,
  ) async {
    if (!_isUsableLiveTicker(ticker)) {
      return false;
    }
    // 2. Evaluate condition synchronously (pure functions, zero I/O)
    final result = ConditionEvaluator.evaluate(
      rule: rule,
      currentPrice: ticker.lastPrice,
      currentVolume: ticker.volume24h,
    );

    // 3. Prepare updated rule state with authentic live price and historical previous price
    final prevPrice = (rule.lastCheckedPrice != null &&
            (rule.lastCheckedPrice! - ticker.lastPrice).abs() > 1e-8)
        ? rule.lastCheckedPrice
        : (rule.previousPrice ?? rule.basePrice);

    var updatedRule = rule.copyWith(
      lastCheckedAt: now,
      lastCheckedPrice: ticker.lastPrice,
      previousPrice: prevPrice,
    );

    if (result.isTriggered) {
      // Dispatch Notification with custom note and custom sound
      final finalBody = result.message;

      // Master Settings Override Logic:
      // If master setting is OFF, it suppresses all alerts; if ON, individual alert preference is honored!
      final settings = _settingsService?.settings;
      final effectiveSound =
          (settings?.soundEnabled ?? true) && rule.soundEnabled;
      final effectiveVibration =
          (settings?.vibrationEnabled ?? true) && rule.vibrationEnabled;
      final effectiveTts = (settings?.ttsEnabled ?? true) && rule.ttsEnabled;
      final effectiveFlash = rule.flashEnabled;

      final speechText = effectiveTts
          ? TtsService.buildAlertSpeech(
              symbol: rule.pair.displayName,
              baseCurrency: rule.baseCurrency,
              counterCurrency: rule.counterCurrency,
              price: ticker.lastPrice,
              customNote: rule.note,
            )
          : null;

      final isUp = result.isUpward;
      final double? resolvedTarget;
      switch (rule.conditionType) {
        case AlertConditionType.priceThreshold:
          resolvedTarget = rule.direction == AlertDirection.bothSides
              ? (isUp == true ? rule.upperTargetPrice : rule.lowerTargetPrice)
              : rule.targetPrice;
          break;
        case AlertConditionType.percentChange:
          resolvedTarget = rule.percent;
          break;
        case AlertConditionType.absolutePriceChange:
          resolvedTarget = rule.deltaAbsolute;
          break;
        case AlertConditionType.volumeChange:
          resolvedTarget = rule.volumePercent;
          break;
        case AlertConditionType.volumeAbove:
          resolvedTarget = rule.targetPrice;
          break;
        case AlertConditionType.queueBuy:
        case AlertConditionType.queueSell:
          resolvedTarget = rule.minQueueVolume;
          break;
      }
      final resolvedNote = rule.direction == AlertDirection.bothSides
          ? ((isUp == true ? rule.upperNote : rule.lowerNote)?.trim().isNotEmpty == true
              ? (isUp == true ? rule.upperNote : rule.lowerNote)
              : rule.note)
          : rule.note;
      final effectiveVol = ticker.volume24h > 0
          ? ticker.volume24h
          : rule.currentVolume;

      final log = NotificationLog(
        uuid: '${rule.uuid}_${now.microsecondsSinceEpoch}',
        ruleUuid: rule.uuid,
        exchangeId: rule.exchangeId,
        marketSymbol: rule.marketSymbol,
        title: result.title,
        message: finalBody,
        triggeredPrice: ticker.lastPrice,
        previousPrice: prevPrice,
        customNote: resolvedNote,
        conditionType: rule.conditionType.name,
        timestamp: now,
        displayName: rule.pair.displayName,
        ticker: rule.baseCurrency,
        counterCurrency: rule.counterCurrency,
        targetValue: resolvedTarget,
        baselinePrice: rule.basePrice,
        triggeredVolume: effectiveVol,
        isUpward: isUp,
        sourceChannel: 'local',
      );
      NotificationBannerPresenter.registerPendingLog(
        log,
        ruleUuid: rule.uuid,
        rawTitle: result.title,
      );

      // Use sequential alert queue so notification + sound + vibration + voice run sequentially.
      // The result determines whether we are allowed to commit the triggered
      // state: if the banner could not be shown, the alert must stay active
      // so the next interval retries it.
      debugPrint(
          '🔍 [Scheduler] rule.flashEnabled = ${rule.flashEnabled}, effectiveFlash = $effectiveFlash');
      final dispatch = await _notificationService.enqueueCriticalAlert(
        id: rule.uuid.hashCode,
        title: result.title,
        body: finalBody,
        payload: rule.uuid,
        soundName: (settings ?? const AppSettings()).resolveTrendSound(
          isUpward: result.isUpward ?? (rule.direction != AlertDirection.below),
        ),
        volume: 1.0,
        soundEnabled: effectiveSound,
        vibrationEnabled: effectiveVibration,
        flashEnabled: effectiveFlash,
        ttsEnabled: effectiveTts,
        speechText: speechText,
      );

      if (dispatch == AlertDispatchResult.failed) {
        // Banner was not shown (OS notifications disabled or plugin error).
        // Retry soon (30s), not after a full checkInterval: a 1-hour alert
        // would otherwise be delayed by an hour. Do NOT write a
        // NotificationLog, do NOT deactivate, do NOT start cooldown.
        const retryDelay = Duration(seconds: 30);
        final retryLastCheckedAt = now.subtract(
          Duration(seconds: rule.checkIntervalSeconds) - retryDelay,
        );
        await _alertRuleRepository.updateRule(
          rule.uuid,
          (current) => current.copyWith(
            lastCheckedAt: retryLastCheckedAt,
            lastCheckedPrice: ticker.lastPrice,
            previousPrice: prevPrice,
          ),
          syncToServer: false,
        );
        NativeWidgetSyncService.syncAlerts(_alertRuleRepository.allRules);
        debugPrint(
            '🔁 [Scheduler] alert ${rule.uuid} not shown (failed); retry in ${retryDelay.inSeconds}s');
        return false;
      }

      // Save notification log
      if (_notificationRepository != null) {
        await _notificationRepository.saveLog(log);
      }

      // Update rule state per trigger mode
      updatedRule = updatedRule.copyWith(
        isActive: result.newIsActive,
        isTriggered: result.newIsTriggered,
        basePrice: result.newBasePrice,
        baseVolume: result.newBaseVolume,
        cooldownUntil: result.cooldownUntil,
        lastTriggeredAt: now,
        triggerCount: rule.triggerCount + 1,
      );

      _triggeredController.add(updatedRule);
    }

    // 4. Save updated rule via atomic updateRule (Phase 2D-1b)
    // Only scheduler-owned fields are mutated on the fresh disk copy!
    final committed = await _alertRuleRepository.updateRule(
      rule.uuid,
      (current) => current.copyWith(
        lastCheckedAt: now,
        lastCheckedPrice: ticker.lastPrice,
        previousPrice: prevPrice,
        isActive: result.isTriggered ? result.newIsActive : current.isActive,
        isTriggered:
            result.isTriggered ? result.newIsTriggered : current.isTriggered,
        cooldownUntil:
            result.isTriggered ? result.cooldownUntil : current.cooldownUntil,
        lastTriggeredAt: result.isTriggered ? now : current.lastTriggeredAt,
        triggerCount: result.isTriggered
            ? current.triggerCount + 1
            : current.triggerCount,
        basePrice: result.isTriggered ? result.newBasePrice : current.basePrice,
        baseVolume:
            result.isTriggered ? result.newBaseVolume : current.baseVolume,
      ),
      syncToServer: result.isTriggered,
    );
    if (committed) {
      NativeWidgetSyncService.syncAlerts(_alertRuleRepository.allRules);
    }
    return committed;
  }

  /// Trigger an immediate manual check for a specific rule (Phase 31d / 31e).
  ///
  /// 1. For Bourse (`tsetmc`): returns [CheckOutcome.serverManaged] without local
  ///    price evaluation (preserving IB-17b) and triggers a server status refresh.
  /// 2. If `rule.serverMarketOpen == false`: refreshes server alert statuses once
  ///    and re-reads the rule from the repository. If newly opened, proceeds to
  ///    fetch price; if still `false` (or refresh failed), returns
  ///    [CheckOutcome.marketClosed] without making any price request.
  /// 3. If a [SocketException] or [TimeoutException] occurs: returns [CheckOutcome.offline].
  /// 4. If price is `null` or `<= 0` without a network/timeout exception: returns
  ///    [CheckOutcome.unavailable].
  /// 5. If a valid positive price is fetched and evaluated: returns [CheckOutcome.ok].
  Future<CheckOutcome> checkRuleNow(
    AlertRule rule, {
    DateTime Function()? clock,
  }) async {
    if (rule.exchangeId.trim().toLowerCase() == 'tsetmc') {
      final statusUnknown = rule.serverMarketOpen == null &&
          (rule.serverMarketState == null || rule.serverMarketState!.trim().isEmpty);
      await ServerAlertService.refreshServerAlertStatuses(
        _alertRuleRepository,
        now: clock,
        force: statusUnknown,
      );
      return CheckOutcome.serverManaged;
    }

    var effectiveRule = rule;
    if (effectiveRule.serverMarketOpen == false) {
      await ServerAlertService.refreshServerAlertStatuses(
        _alertRuleRepository,
        now: clock,
      );
      for (final candidate in _alertRuleRepository.allRules) {
        if (candidate.uuid == effectiveRule.uuid) {
          effectiveRule = candidate;
          break;
        }
      }
      if (effectiveRule.serverMarketOpen == false) {
        return CheckOutcome.marketClosed;
      }
    }

    final now = (clock ?? DateTime.now)();
    final MarketTicker? ticker;
    try {
      ticker = await _getLiveTicker(
        effectiveRule,
        now,
        rethrowNetworkErrors: true,
        bypassCache: true,
      );
    } on SocketException {
      return CheckOutcome.offline;
    } on TimeoutException {
      return CheckOutcome.offline;
    } catch (e, st) {
      debugPrint('❌ [Scheduler.checkRuleNow] ${effectiveRule.uuid} (${effectiveRule.marketSymbol}): $e\n$st');
      return CheckOutcome.unavailable;
    }

    if (ticker == null || ticker.lastPrice <= 0) {
      await _alertRuleRepository.updateRule(
        effectiveRule.uuid,
        (current) => current.copyWith(lastCheckedAt: now),
        syncToServer: false,
      );
      return CheckOutcome.unavailable;
    }

    try {
      await _applyValidTickerToRule(effectiveRule, ticker, now);
    } catch (e, st) {
      debugPrint('❌ [Scheduler.checkRuleNow] apply error ${effectiveRule.uuid}: $e\n$st');
    }
    return CheckOutcome.ok;
  }

  /// Stops the scheduler
  void stop() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  void dispose() {
    stop();
    _triggeredController.close();
  }
}
