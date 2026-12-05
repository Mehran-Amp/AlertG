import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../../core/services/native_widget_sync_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../settings/models/app_settings.dart';
import '../models/market_event.dart';

/// Reactive, language-aware service for fetching live Market Catalysts & Events
/// from the backend `/api/market-events?lang=<lang>` endpoint.
class MarketEventsService extends ChangeNotifier {
  static final MarketEventsService instance = MarketEventsService._internal();
  MarketEventsService._internal();

  List<MarketEvent> _cachedEvents = [];
  DateTime? _lastFetchTime;
  String? _loadedLang;
  bool? _loadedIncludeIran;
  String _sourceMode = 'fallback'; // 'live' | 'cache' | 'fallback'
  String? _lastUpdatedIso;
  bool _isLoading = false;
  Future<List<MarketEvent>>? _inFlight;
  String? _inFlightLang;
  bool? _inFlightIncludeIran;

  List<MarketEvent> get cachedEvents => List.unmodifiable(_cachedEvents);
  bool get isLoading => _isLoading;
  String get sourceMode => _sourceMode;
  String? get loadedLang => _loadedLang;
  bool? get loadedIncludeIran => _loadedIncludeIran;
  String? get lastUpdatedIso => _lastUpdatedIso;
  DateTime? get lastFetchTime => _lastFetchTime;
  bool get hasLiveEvents => _cachedEvents.isNotEmpty && _sourceMode != 'fallback';

  /// Minimal offline placeholder used ONLY before the very first network response succeeds.
  static final List<MarketEvent> fallbackEvents = [
    const MarketEvent(
      id: 'macro_fomc_rate',
      category: 'macro',
      market: 'Forex & Global',
      title: 'US Fed Interest Rate Decision (FOMC)',
      summary: 'Federal Reserve monetary policy announcement & benchmark rate decision. High volatility expected.',
      impact: 'high',
      timeUtc: 'Wednesday 18:00 UTC',
      badgeColorHex: '#0284C7',
      symbol: 'USD',
    ),
    const MarketEvent(
      id: 'crypto_eth_upgrade',
      category: 'crypto',
      market: 'Ethereum Ecosystem',
      title: 'Ethereum Network Upgrade & Hard Fork',
      summary: 'Major Ethereum consensus and execution client upgrade activated across global validators.',
      impact: 'high',
      timeUtc: 'Friday 14:00 UTC',
      badgeColorHex: '#10B981',
      symbol: 'ETH',
    ),
    const MarketEvent(
      id: 'energy_eia_crude',
      category: 'energy',
      market: 'Crude Oil & Commodities',
      title: 'EIA US Crude Oil Inventories Report',
      summary: 'Weekly change in commercial crude oil barrels held by US firms. Key driver for WTI & Brent.',
      impact: 'high',
      timeUtc: 'Wednesday 14:30 UTC',
      badgeColorHex: '#F59E0B',
      symbol: 'WTI',
    ),
    const MarketEvent(
      id: 'stocks_nvda_earnings',
      category: 'stocks',
      market: 'NASDAQ / S&P 500',
      title: 'NVIDIA (NVDA) Quarterly Earnings Release',
      summary: 'Nvidia reports quarterly revenue, data center GPU sales, and AI infrastructure guidance.',
      impact: 'high',
      timeUtc: 'Thursday 20:00 UTC (AMC)',
      badgeColorHex: '#8B5CF6',
      symbol: 'NVDA',
    ),
  ];

  /// Ensures events are fetched for [lang] and [includeIran] if never fetched,
  /// preferences changed, or cache > 30 mins old.
  Future<List<MarketEvent>> ensureFreshForLanguage(
    String lang, {
    bool includeIran = false,
  }) {
    return fetchEvents(lang: lang, includeIran: includeIran, forceRefresh: false);
  }

  /// Fetches upcoming high-impact events from backend, translated to [lang] on the server.
  Future<List<MarketEvent>> fetchEvents({
    String lang = 'en',
    bool includeIran = false,
    bool forceRefresh = false,
  }) async {
    final normLang = lang.trim().isEmpty ? 'en' : lang.trim().toLowerCase();
    final effectiveIncludeIran = includeIran || normLang == 'fa';
    final now = DateTime.now();

    if (!forceRefresh &&
        _cachedEvents.isNotEmpty &&
        _loadedLang == normLang &&
        _loadedIncludeIran == effectiveIncludeIran &&
        _lastFetchTime != null &&
        now.difference(_lastFetchTime!).inMinutes < 30) {
      return _cachedEvents;
    }

    if (_inFlight != null &&
        _inFlightLang == normLang &&
        _inFlightIncludeIran == effectiveIncludeIran &&
        !forceRefresh) {
      return _inFlight!;
    }

    _inFlightLang = normLang;
    _inFlightIncludeIran = effectiveIncludeIran;
    final future = _doFetch(
      normLang,
      includeIran: effectiveIncludeIran,
      forceRefresh: forceRefresh,
    );
    _inFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
        _inFlightLang = null;
        _inFlightIncludeIran = null;
      }
    }
  }

  Future<List<MarketEvent>> _doFetch(
    String normLang, {
    required bool includeIran,
    required bool forceRefresh,
  }) async {
    _isLoading = true;
    notifyListeners();

    try {
      final encodedLang = Uri.encodeQueryComponent(normLang);
      final params = <String>['lang=$encodedLang'];
      if (includeIran) {
        params.add('include_iran=true');
      }
      if (forceRefresh) {
        params.add('refresh=true');
      }
      final endpoint = '/api/market-events?${params.join('&')}';
      final response = await ServerAlertService.get(endpoint);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final rawList = data['events'] as List<dynamic>? ?? [];
        final nowUtc = DateTime.now().toUtc();
        final parsed = rawList
            .whereType<Map<String, dynamic>>()
            .map(MarketEvent.fromJson)
            .where((ev) => !ev.isExpired(nowUtc))
            .toList()
          ..sort((a, b) {
            if (a.startUtc == null && b.startUtc == null) return 0;
            if (a.startUtc == null) return 1;
            if (b.startUtc == null) return -1;
            return a.startUtc!.compareTo(b.startUtc!);
          });

        if (parsed.isNotEmpty) {
          _cachedEvents = parsed;
          _lastFetchTime = DateTime.now();
          _loadedLang = normLang;
          _loadedIncludeIran = includeIran;
          _sourceMode = (data['source_mode'] as String?) ?? 'live';
          _lastUpdatedIso = data['last_updated'] as String?;
          NativeWidgetSyncService.syncUpcomingEvents();
          return _cachedEvents;
        }
      }
    } catch (e) {
      debugPrint('⚠️ [MarketEventsService] Fetch error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    if (_cachedEvents.isEmpty) {
      _cachedEvents = List.of(fallbackEvents);
      _sourceMode = 'fallback';
      notifyListeners();
      NativeWidgetSyncService.syncUpcomingEvents();
    }
    return _cachedEvents;
  }

  /// Test helper to inject mock events cleanly without real network calls.
  @visibleForTesting
  void setTestEvents(
    List<MarketEvent> events, {
    String lang = 'en',
    bool? includeIran,
    String sourceMode = 'live',
  }) {
    _cachedEvents = List.of(events);
    _loadedLang = lang;
    _loadedIncludeIran = includeIran ?? (lang == 'fa');
    _lastFetchTime = DateTime.now();
    _sourceMode = sourceMode;
    _isLoading = false;
    notifyListeners();
  }

  /// Test helper to reset singleton cache between tests.
  @visibleForTesting
  void resetForTest() {
    _cachedEvents = [];
    _loadedLang = null;
    _loadedIncludeIran = null;
    _lastFetchTime = null;
    _sourceMode = 'fallback';
    _lastUpdatedIso = null;
    _isLoading = false;
    _inFlight = null;
    _inFlightLang = null;
    _inFlightIncludeIran = null;
    notifyListeners();
  }

  List<MarketEvent> getFilteredEvents(AppSettings settings) {
    final nowUtc = DateTime.now().toUtc();
    final source = _cachedEvents.isNotEmpty ? _cachedEvents : fallbackEvents;
    return source.where((ev) {
      if (ev.isExpired(nowUtc)) return false;
      switch (ev.category) {
        case 'crypto':
          return settings.eventsCryptoEnabled;
        case 'macro':
          return settings.eventsMacroEnabled;
        case 'energy':
          return settings.eventsEnergyEnabled;
        case 'stocks':
          return settings.eventsStocksEnabled;
        case 'iran':
          return settings.showIranMarkets && settings.eventsIranEnabled;
        default:
          return true;
      }
    }).toList();
  }
}
