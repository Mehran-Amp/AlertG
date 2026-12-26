import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/utils/format_utils.dart';
import '../../exchanges/stocks/iran_domestic_exchange.dart';
import '../models/notification_log.dart';
import 'history_log_presenter.dart';

/// Resolved presentation model for a rich Android/iOS OS notification banner.
class NotificationBannerPresentation {
  final String cleanTitle;
  final String collapsedBody;
  final String expandedBody;
  final String summarySubText;
  final String tickerSymbol;
  final bool isUpward;
  final bool isDownward;
  final Color accentColor;
  final Uint8List avatarPngBytes;

  const NotificationBannerPresentation({
    required this.cleanTitle,
    required this.collapsedBody,
    required this.expandedBody,
    required this.summarySubText,
    required this.tickerSymbol,
    required this.isUpward,
    required this.isDownward,
    required this.accentColor,
    required this.avatarPngBytes,
  });
}

/// Resolved presentation model for the Android/iOS Unified Smart Stack summary card (ID 776).
class NotificationGroupSummaryPresentation {
  final String summaryTitle;
  final String summarySubtitle;
  final List<String> inboxLines;
  final int activeCount;
  final Color accentColor;

  const NotificationGroupSummaryPresentation({
    required this.summaryTitle,
    required this.summarySubtitle,
    required this.inboxLines,
    required this.activeCount,
    required this.accentColor,
  });
}

class _GroupedAlertEntry {
  final int notificationId;
  final String cleanTitle;
  final String marketLabel;
  final bool isUpward;
  final bool isDownward;
  final DateTime timestamp;

  const _GroupedAlertEntry({
    required this.notificationId,
    required this.cleanTitle,
    required this.marketLabel,
    required this.isUpward,
    required this.isDownward,
    required this.timestamp,
  });
}

/// Pure-Dart, zero-latency notification formatter and circular symbol avatar generator.
/// Safe to execute in any isolate (UI, BackgroundService, FCM background, and unit tests)
/// with zero network calls and zero GPU/raster thread dependencies.
class NotificationBannerPresenter {
  NotificationBannerPresenter._();

  /// Unified Android groupKey & iOS threadIdentifier for price alerts (never used by ID 777).
  static const String alertGroupKey = 'anipricealert_price_alerts_group';

  /// Stable notification ID for the silent Android InboxStyle group summary card.
  static const int alertGroupSummaryId = 776;

  static const Color emeraldUp = Color(0xFF10B981);
  static const Color coralDown = Color(0xFFF43F5E);
  static const Color skyNeutral = Color(0xFF0284C7);

  static final Map<String, Uint8List> _avatarCache = <String, Uint8List>{};
  static final Map<String, NotificationLog> _pendingLogsByKey =
      <String, NotificationLog>{};
  static final Map<int, _GroupedAlertEntry> _activeGroupAlerts =
      <int, _GroupedAlertEntry>{};

  /// Direct concise Persian <-> English asset name aliases (with and without parenthetical suffixes).
  static const Map<String, String> _shortFaToEnAssetNames = {
    'طلای ۱۸ عیار (هر گرم)': '18K Gold',
    'طلای ۱۸ عیار': '18K Gold',
    'طلای 18 عیار': '18K Gold',
    'طلای ۲۴ عیار (هر گرم، محاسبه‌ای)': '24K Gold',
    'طلای ۲۴ عیار': '24K Gold',
    'طلای 24 عیار': '24K Gold',
    'مثقال طلا (مظنه بازار تهران)': 'Mithqal Gold',
    'مثقال طلا': 'Mithqal Gold',
    'طلای دست دوم': 'Second-hand Gold',
    'آبشده نقدی بنکداری': 'Melted Gold',
    'آبشده نقدی': 'Melted Gold',
    'سکه امامی (طرح جدید)': 'Emami Coin',
    'سکه امامی': 'Emami Coin',
    'سکه تمام بهار آزادی (طرح قدیم)': 'Bahar Azadi Coin',
    'سکه بهار آزادی': 'Bahar Azadi Coin',
    'نیم سکه بهار آزادی': 'Half Coin',
    'نیم سکه': 'Half Coin',
    'ربع سکه بهار آزادی': 'Quarter Coin',
    'ربع سکه': 'Quarter Coin',
    'سکه گرمی': '1-Gram Coin',
    'دلار آمریکا (بازار آزاد تهران)': 'US Dollar',
    'دلار آزاد': 'US Dollar',
    'دلار تهران': 'US Dollar',
    'یورو اروپا': 'Euro',
    'یورو آزاد': 'Euro',
    'درهم امارات': 'UAE Dirham',
    'پوند انگلیس': 'British Pound',
    'لیر ترکیه': 'Turkish Lira',
    'تتر': 'Tether (USDT)',
    'انس جهانی طلا': 'Gold Ounce',
    'انس طلا': 'Gold Ounce',
  };

  static final Map<String, Map<String, dynamic>> _iranAssetsByFaName = () {
    final map = <String, Map<String, dynamic>>{};
    for (final item in IranDomesticExchange.predefinedAssets) {
      final rawFa = (item['nameFa'] as String?)?.trim() ?? '';
      if (rawFa.isNotEmpty) {
        map[rawFa] = item;
        final shortFa = rawFa.split('(').first.trim();
        if (shortFa.isNotEmpty) {
          map[shortFa] = item;
        }
      }
    }
    return map;
  }();

  static final Map<String, Map<String, dynamic>> _iranAssetsByEnName = () {
    final map = <String, Map<String, dynamic>>{};
    for (final item in IranDomesticExchange.predefinedAssets) {
      final rawEn = (item['name'] as String?)?.trim() ?? '';
      if (rawEn.isNotEmpty) {
        map[rawEn.toLowerCase()] = item;
        final shortEn = rawEn.split('(').first.trim().toLowerCase();
        if (shortEn.isNotEmpty) {
          map[shortEn] = item;
        }
      }
    }
    return map;
  }();

  static final Map<String, Map<String, dynamic>> _iranAssetsBySymbol = {
    for (final item in IranDomesticExchange.predefinedAssets)
      if ((item['symbol'] as String?)?.trim().isNotEmpty == true)
        (item['symbol'] as String).trim().toUpperCase(): item,
  };

  /// Clears the in-memory active group summary list (used by tests or when all notifications are dismissed).
  static void clearGroupSummaryHistory() {
    _activeGroupAlerts.clear();
  }

  /// Records a shown alert banner into the Unified Smart Stack group tracker.
  /// - If the same [notificationId] (same rule) triggers again, its entry is updated in-place.
  /// - When 2 or more distinct alerts are active in the stack, returns a localized
  ///   [NotificationGroupSummaryPresentation] for the silent summary notification (ID 776).
  /// - When only 1 alert is active, returns `null` so the single card stands alone.
  static NotificationGroupSummaryPresentation? recordAlertForGroupSummary({
    required int notificationId,
    required NotificationBannerPresentation banner,
    String lang = 'fa',
    bool? persianDigits,
  }) {
    final code = lang.trim().toLowerCase();
    final isFa = code == 'fa';
    final useFaDigits = persianDigits ?? isFa;

    // Remove existing entry for the same rule ID so re-insertion moves it to newest
    _activeGroupAlerts.remove(notificationId);
    _activeGroupAlerts[notificationId] = _GroupedAlertEntry(
      notificationId: notificationId,
      cleanTitle: banner.cleanTitle,
      marketLabel: banner.summarySubText,
      isUpward: banner.isUpward,
      isDownward: banner.isDownward,
      timestamp: DateTime.now(),
    );

    // Cap tracked stack to the 8 most recent distinct rule notifications
    while (_activeGroupAlerts.length > 8) {
      _activeGroupAlerts.remove(_activeGroupAlerts.keys.first);
    }

    if (_activeGroupAlerts.length < 2) {
      return null;
    }

    final entriesNewestFirst = _activeGroupAlerts.values.toList().reversed.toList();
    final inboxLines = entriesNewestFirst
        .take(5)
        .map((e) => e.cleanTitle)
        .toList();

    final count = _activeGroupAlerts.length;
    final countStr = useFaDigits
        ? FormatUtils.toPersianDigits('$count')
        : '$count';

    final summaryTitle = _buildGroupSummaryTitle(code, count, countStr);

    final uniqueMarkets = <String>[];
    for (final e in entriesNewestFirst) {
      if (e.marketLabel.isNotEmpty && !uniqueMarkets.contains(e.marketLabel)) {
        uniqueMarkets.add(e.marketLabel);
      }
      if (uniqueMarkets.length >= 3) break;
    }
    final summarySubtitle = uniqueMarkets.isNotEmpty
        ? uniqueMarkets.join(' \u00b7 ')
        : _defaultHeaderName(code);

    final newest = entriesNewestFirst.first;
    final accentColor = newest.isUpward
        ? emeraldUp
        : (newest.isDownward ? coralDown : skyNeutral);

    return NotificationGroupSummaryPresentation(
      summaryTitle: summaryTitle,
      summarySubtitle: summarySubtitle,
      inboxLines: inboxLines,
      activeCount: count,
      accentColor: accentColor,
    );
  }

  static String _buildGroupSummaryTitle(String lang, int count, String countStr) {
    switch (lang) {
      case 'fa':
        return '🔔 $countStr هشدار جدید قیمت';
      case 'ar':
        return '🔔 $countStr تنبيهات أسعار جديدة';
      case 'ckb':
        return '🔔 $countStr ئاگادارکردنەوەی نوێی نرخ';
      case 'tr':
        return '🔔 $countStr Yeni Fiyat Alarmı';
      case 'de':
        return '🔔 $countStr neue Preisalarme';
      case 'fr':
        return '🔔 $countStr nouvelles alertes de prix';
      case 'es':
        return '🔔 $countStr nuevas alertas de precio';
      case 'ru':
        return '🔔 $countStr новых ценовых алерта';
      case 'zh':
        return '🔔 $countStr 条新价格提醒';
      case 'en':
      default:
        return '🔔 $countStr Active Price Alerts';
    }
  }

  /// Registers a structured [NotificationLog] right before `enqueueCriticalAlert`
  /// so `showCriticalAlert` can render 100% localized, structured target/previous/condition
  /// details even when the raw `title`/`body` came from a fixed-language template.
  static void registerPendingLog(
    NotificationLog log, {
    String? ruleUuid,
    String? rawTitle,
  }) {
    if (_pendingLogsByKey.length > 64) {
      _pendingLogsByKey.clear();
    }
    final cleanRuleId = (ruleUuid ?? log.ruleUuid).trim();
    if (cleanRuleId.isNotEmpty) {
      _pendingLogsByKey['id:$cleanRuleId'] = log;
    }
    final cleanTitle = (rawTitle ?? log.title).trim();
    if (cleanTitle.isNotEmpty) {
      _pendingLogsByKey['title:$cleanTitle'] = log;
    }
  }

  /// Formats raw alert `title` and `body` into a clean terminal-grade OS notification
  /// localized to [lang] (`fa`, `en`, `ar`, `ckb`, `tr`, `de`, `fr`, `es`, `ru`, `zh`),
  /// and generates an offline circular symbol avatar PNG for Android `largeIcon`.
  static NotificationBannerPresentation present({
    required String title,
    required String body,
    String lang = 'fa',
    bool? persianDigits,
    String? payload,
    NotificationLog? log,
    Map<String, dynamic>? ruleJson,
  }) {
    final code = lang.trim().toLowerCase();
    final isFa = code == 'fa';
    final useFaDigits = persianDigits ?? isFa;

    final resolvedLog = log ??
        _lookupPendingLog(payload: payload, rawTitle: title) ??
        _buildLogFromRuleJson(
          ruleJson: ruleJson,
          rawTitle: title,
          rawBody: body,
          payload: payload,
        );

    final HistoryLogViewModel? vm = resolvedLog != null
        ? HistoryLogPresenter.present(
            resolvedLog,
            lang: code,
            persianDigits: useFaDigits,
          )
        : null;

    final combined = '$title\n$body';
    final isUpward = vm?.isUpward ?? _detectUpward(combined);
    final isDownward = vm?.isDownward ?? (!isUpward && _detectDownward(combined));

    final Color accentColor = isUpward
        ? emeraldUp
        : (isDownward ? coralDown : skyNeutral);

    final tickerSymbol = extractShortTicker(
      title,
      body,
      vm: vm,
      ruleJson: ruleJson,
    );

    final exchangeOrMarket = _resolveMarketHeader(
      title: title,
      body: body,
      lang: code,
      vm: vm,
    );

    final cleanTitle = _formatCleanTitle(
      title,
      lang: code,
      isUpward: isUpward,
      isDownward: isDownward,
      useFaDigits: useFaDigits,
      vm: vm,
    );

    final (collapsedBody, expandedBody) = _formatBodies(
      title: title,
      body: body,
      exchangeOrMarket: exchangeOrMarket,
      lang: code,
      useFaDigits: useFaDigits,
      isUpward: isUpward,
      isDownward: isDownward,
      vm: vm,
    );

    final summarySubText = exchangeOrMarket.isNotEmpty
        ? exchangeOrMarket
        : _defaultHeaderName(code);

    final avatarPngBytes = generateCircularAvatarPng(
      ticker: tickerSymbol,
      isUpward: isUpward,
      isDownward: isDownward,
    );

    return NotificationBannerPresentation(
      cleanTitle: cleanTitle,
      collapsedBody: collapsedBody,
      expandedBody: expandedBody,
      summarySubText: summarySubText,
      tickerSymbol: tickerSymbol,
      isUpward: isUpward,
      isDownward: isDownward,
      accentColor: accentColor,
      avatarPngBytes: avatarPngBytes,
    );
  }

  static NotificationLog? _lookupPendingLog({
    String? payload,
    required String rawTitle,
  }) {
    final cleanId = payload?.trim() ?? '';
    if (cleanId.isNotEmpty) {
      final byId = _pendingLogsByKey['id:$cleanId'];
      if (byId != null) return byId;
    }
    final cleanTitle = rawTitle.trim();
    if (cleanTitle.isNotEmpty) {
      final byTitle = _pendingLogsByKey['title:$cleanTitle'];
      if (byTitle != null) return byTitle;
    }
    return null;
  }

  static NotificationLog? _buildLogFromRuleJson({
    required Map<String, dynamic>? ruleJson,
    required String rawTitle,
    required String rawBody,
    String? payload,
  }) {
    if (ruleJson == null || ruleJson.isEmpty) return null;
    try {
      final pair = ruleJson['pair'] is Map<String, dynamic>
          ? ruleJson['pair'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final exchangeId = (ruleJson['exchangeId'] as String?) ??
          (pair['exchangeId'] as String?) ??
          '';
      final marketSymbol = (pair['marketSymbol'] as String?) ??
          (ruleJson['marketSymbol'] as String?) ??
          '';
      if (exchangeId.isEmpty && marketSymbol.isEmpty) return null;

      final conditionType = (ruleJson['conditionType'] as String?) ?? 'priceThreshold';
      final isUp = _detectUpward('$rawTitle\n$rawBody');
      final isDown = !isUp && _detectDownward('$rawTitle\n$rawBody');
      final dir = (ruleJson['direction'] as String?) ?? '';

      double? targetVal;
      if (conditionType == 'priceThreshold') {
        if (dir == 'bothSides') {
          targetVal = isUp
              ? (ruleJson['upperTargetPrice'] as num?)?.toDouble()
              : (ruleJson['lowerTargetPrice'] as num?)?.toDouble();
        } else {
          targetVal = (ruleJson['targetPrice'] as num?)?.toDouble();
        }
      } else if (conditionType == 'percentChange') {
        targetVal = (ruleJson['percent'] as num?)?.toDouble();
      } else if (conditionType == 'absolutePriceChange') {
        targetVal = (ruleJson['deltaAbsolute'] as num?)?.toDouble();
      } else if (conditionType == 'volumeChange') {
        targetVal = (ruleJson['volumePercent'] as num?)?.toDouble();
      } else if (conditionType == 'volumeAbove') {
        targetVal = (ruleJson['targetPrice'] as num?)?.toDouble();
      } else if (conditionType == 'queueBuy' || conditionType == 'queueSell') {
        targetVal = (ruleJson['minQueueVolume'] as num?)?.toDouble();
      }

      final double triggeredPrice =
          (ruleJson['lastCheckedPrice'] as num?)?.toDouble() ??
              _extractPriceFromTitle(rawTitle) ??
              0.0;
      final double? prevPrice =
          (ruleJson['previousPrice'] as num?)?.toDouble() ??
              (ruleJson['basePrice'] as num?)?.toDouble();

      String? customNote = (ruleJson['customNote'] as String?)?.trim();
      if (dir == 'bothSides') {
        final sideNote = isUp
            ? (ruleJson['upperNote'] as String?)?.trim()
            : (ruleJson['lowerNote'] as String?)?.trim();
        if (sideNote != null && sideNote.isNotEmpty) {
          customNote = sideNote;
        }
      }

      return NotificationLog(
        uuid: 'rule_${payload ?? 'tmp'}',
        ruleUuid: payload ?? (ruleJson['uuid'] as String? ?? ''),
        exchangeId: exchangeId,
        marketSymbol: marketSymbol,
        title: rawTitle,
        message: rawBody,
        triggeredPrice: triggeredPrice,
        previousPrice: prevPrice,
        customNote: customNote,
        conditionType: conditionType,
        timestamp: DateTime.now(),
        displayName: (pair['displayName'] as String?),
        ticker: (pair['baseCurrency'] as String?),
        counterCurrency: (pair['counterCurrency'] as String?),
        targetValue: targetVal,
        baselinePrice: (ruleJson['basePrice'] as num?)?.toDouble(),
        isUpward: isUp ? true : (isDown ? false : null),
      );
    } catch (_) {
      return null;
    }
  }

  static double? _extractPriceFromTitle(String title) {
    final latin = _toLatinDigits(title);
    // Remove percentage tokens like +3.25% or -1.80% first
    final withoutPct = latin.replaceAll(RegExp(r'[+-]?\d+(?:\.\d+)?\s*[%٪]'), ' ');
    final matches = RegExp(r'(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?)')
        .allMatches(withoutPct)
        .toList();
    if (matches.isEmpty) return null;
    // Pick the last numeric token (in titles like "طلای 18 عیار $26,738,000", the price is last)
    final candidate = matches.last.group(1)!.replaceAll(',', '');
    return double.tryParse(candidate);
  }

  static bool _detectUpward(String text) {
    return text.contains('🟢') ||
        text.contains('▲') ||
        text.contains('↗️') ||
        text.contains('صعود') ||
        text.contains('صف خرید') ||
        text.contains('بالاتر') ||
        text.contains('سقف') ||
        text.contains('رشد') ||
        text.contains('Surged') ||
        text.contains('Above') ||
        text.contains('Bullish') ||
        text.contains('Buy Queue');
  }

  static bool _detectDownward(String text) {
    return text.contains('🔴') ||
        text.contains('▼') ||
        text.contains('↘️') ||
        text.contains('افت') ||
        text.contains('ریزش') ||
        text.contains('صف فروش') ||
        text.contains('پایین') ||
        text.contains('کف') ||
        text.contains('کاهش') ||
        text.contains('Dropped') ||
        text.contains('Below') ||
        text.contains('Bearish') ||
        text.contains('Sell Queue');
  }

  /// Extracts a 2..4 character badge ticker from the notification title/body.
  static String extractShortTicker(
    String title,
    String body, {
    HistoryLogViewModel? vm,
    Map<String, dynamic>? ruleJson,
  }) {
    final cleaned = title
        .replaceAll(RegExp(r'^[\s🟢🔴🟡🔵⚡🔔🏛️📈📉↗️↘️▲▼]+'), '')
        .trim();

    if (cleaned.contains('طلا') ||
        cleaned.contains('مثقال') ||
        cleaned.contains('آبشده') ||
        cleaned.toLowerCase().contains('gold')) {
      return 'GOLD';
    }
    if (cleaned.contains('سکه') ||
        cleaned.contains('نیم') ||
        cleaned.contains('ربع') ||
        cleaned.toLowerCase().contains('coin')) {
      return 'COIN';
    }
    if (cleaned.contains('دلار')) return 'USD';
    if (cleaned.contains('یورو')) return 'EUR';
    if (cleaned.contains('تتر')) return 'USDT';
    if (cleaned.contains('درهم')) return 'AED';
    if (cleaned.contains('پوند')) return 'GBP';
    if (cleaned.contains('لیر')) return 'TRY';

    if (vm != null) {
      final lookup = vm.logoLookupSymbol.trim().toUpperCase();
      if (RegExp(r'^[A-Z]{2,5}$').hasMatch(lookup)) {
        if (lookup == 'GERAM18' || lookup == 'GERAM24' || lookup == 'MESGHAL') {
          return 'GOLD';
        }
        if (lookup == 'SEKEH' || lookup == 'NIM' || lookup == 'ROB') {
          return 'COIN';
        }
        return lookup.length > 4 ? lookup.substring(0, 4) : lookup;
      }
    }

    final latinMatch = RegExp(r'\b([A-Z]{2,5})(?:/[A-Z0-9]+|\b)')
        .firstMatch(cleaned.toUpperCase());
    if (latinMatch != null) {
      final candidate = latinMatch.group(1)!;
      if (candidate != 'USD' || !cleaned.contains('/')) {
        return candidate.length > 4 ? candidate.substring(0, 4) : candidate;
      }
    }

    if (_detectUpward('$title $body')) return '▲';
    if (_detectDownward('$title $body')) return '▼';
    return '⚡';
  }

  static String _resolveMarketHeader({
    required String title,
    required String body,
    required String lang,
    HistoryLogViewModel? vm,
  }) {
    // Check explicit 🏛️ line in body first so exact exchange names like 'Binance' are preserved
    for (final rawLine in body.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('🏛️') || line.startsWith('🏛')) {
        final extracted = line.replaceFirst(RegExp(r'^🏛️?\s*'), '').trim();
        if (extracted.isNotEmpty) {
          return _localizeExchangeName(extracted, lang: lang);
        }
      }
    }
    if (vm != null && vm.exchangeLabel.trim().isNotEmpty) {
      return _localizeExchangeName(vm.exchangeLabel, lang: lang);
    }
    final combined = '$title $body';
    if (combined.contains('ریال') ||
        combined.contains('صف خرید') ||
        combined.contains('صف فروش') ||
        combined.toLowerCase().contains('tsetmc') ||
        combined.toLowerCase().contains('bourse')) {
      return _localizeExchangeName('tsetmc', lang: lang);
    }
    if (combined.contains('تومان') ||
        combined.toLowerCase().contains('iran market') ||
        combined.contains('بازار ایران')) {
      return _localizeExchangeName('iran_market', lang: lang);
    }
    return '';
  }

  static String _localizeExchangeName(String raw, {required String lang}) {
    final code = lang.trim().toLowerCase();
    final lower = raw.toLowerCase().trim();
    if (lower == 'tsetmc' ||
        lower == 'iran bourse' ||
        lower.contains('بورس')) {
      switch (code) {
        case 'fa':
          return 'بورس تهران';
        case 'ar':
          return 'بورصة طهران';
        case 'ckb':
          return 'بۆرسەی تاران';
        case 'tr':
          return 'Tahran Borsası';
        case 'de':
          return 'Börse Teheran';
        case 'fr':
          return 'Bourse de Téhéran';
        case 'es':
          return 'Bolsa de Teherán';
        case 'ru':
          return 'Тегеранская биржа';
        case 'zh':
          return '德黑兰证券交易所';
        case 'en':
        default:
          return 'Iran Bourse';
      }
    }
    if (lower == 'iran_market' ||
        lower == 'iran market' ||
        lower.contains('بازار ایران')) {
      switch (code) {
        case 'fa':
          return 'بازار ایران';
        case 'ar':
          return 'سوق إيران';
        case 'ckb':
          return 'بازاڕی ئێران';
        case 'tr':
          return 'İran Piyasası';
        case 'de':
          return 'Iran-Markt';
        case 'fr':
          return 'Marché iranien';
        case 'es':
          return 'Mercado de Irán';
        case 'ru':
          return 'Рынок Ирана';
        case 'zh':
          return '伊朗市场';
        case 'en':
        default:
          return 'Iran Market';
      }
    }
    if (lower == 'global_stocks' ||
        lower == 'global stocks' ||
        lower == 'wallst' ||
        lower.contains('سهام جهانی')) {
      switch (code) {
        case 'fa':
          return 'سهام جهانی';
        case 'ar':
          return 'الأسهم العالمية';
        case 'ckb':
          return 'پشکە جیهانییەکان';
        case 'tr':
          return 'Küresel Hisseler';
        case 'de':
          return 'Globale Aktien';
        case 'fr':
          return 'Actions mondiales';
        case 'es':
          return 'Acciones globales';
        case 'ru':
          return 'Мировые акции';
        case 'zh':
          return '全球股票';
        case 'en':
        default:
          return 'Global Stocks';
      }
    }
    return raw;
  }

  static String _defaultHeaderName(String lang) {
    switch (lang) {
      case 'fa':
        return 'رادار هوشمند قیمت';
      case 'ar':
        return 'رادار الأسعار الذكي';
      case 'ckb':
        return 'ڕاداری زیرەکی نرخ';
      case 'tr':
        return 'Akıllı Fiyat Radarı';
      case 'de':
        return 'Smart Price Radar';
      case 'fr':
        return 'Radar de Prix';
      case 'es':
        return 'Radar de Precios';
      case 'ru':
        return 'Умный радар цен';
      case 'zh':
        return '智能价格雷达';
      case 'en':
      default:
        return 'ANI PriceAlert';
    }
  }

  static String _formatCleanTitle(
    String rawTitle, {
    required String lang,
    required bool isUpward,
    required bool isDownward,
    required bool useFaDigits,
    HistoryLogViewModel? vm,
  }) {
    if (vm != null &&
        (vm.log.triggeredPrice > 0 ||
            vm.conditionKind == 'volumeAbove' ||
            vm.conditionKind == 'queueBuy' ||
            vm.conditionKind == 'queueSell')) {
      final String displayAsset = vm.shortNotificationName.isNotEmpty
          ? vm.shortNotificationName
          : ((vm.isIranDomestic && vm.secondaryName.isNotEmpty)
              ? vm.secondaryName
              : vm.primarySymbol);
      final String arrow = isUpward ? '▲' : (isDownward ? '▼' : '');
      final String built;

      switch (vm.conditionKind) {
        case 'queueBuy':
          final tag = _buyQueueLabel(lang);
          final pricePart = vm.log.triggeredPrice > 0
              ? ' \u00b7 ${vm.formattedTriggeredValue}'
              : '';
          built = '🟢 $tag $displayAsset$pricePart';
          break;
        case 'queueSell':
          final tag = _sellQueueLabel(lang);
          final pricePart = vm.log.triggeredPrice > 0
              ? ' \u00b7 ${vm.formattedTriggeredValue}'
              : '';
          built = '🔴 $tag $displayAsset$pricePart';
          break;
        case 'volumeAbove':
          final volPart = vm.formattedVolumeText ?? vm.formattedTriggeredValue;
          final priceSuffix = (vm.formattedVolumeText != null &&
                  vm.log.triggeredPrice > 0)
              ? ' \u00b7 ${vm.formattedTriggeredValue}'
              : '';
          built = '📊 $displayAsset \u00b7 $volPart$priceSuffix';
          break;
        case 'volumeChange':
          final volPct = vm.formattedMovePercent ??
              _extractPercentToken(rawTitle) ??
              (vm.formattedTargetText != null
                  ? '▲ +${vm.formattedTargetText}'
                  : '');
          final pctChip = volPct.isNotEmpty ? ' ($volPct)' : '';
          final priceSuffix = vm.log.triggeredPrice > 0
              ? ' \u00b7 ${vm.formattedTriggeredValue}'
              : '';
          built = '📊 ${_shortVolTag(lang)} $displayAsset$pctChip$priceSuffix';
          break;
        case 'absolutePriceChange':
          final delta = vm.formattedPriceDelta;
          final deltaTag = (delta != null && delta.isNotEmpty)
              ? ' (${arrow.isNotEmpty ? '$arrow ' : ''}$delta)'
              : (arrow.isNotEmpty ? ' $arrow' : '');
          built = '$displayAsset \u00b7 ${vm.formattedTriggeredValue}$deltaTag';
          break;
        case 'percentChange':
          final moveTag = (vm.formattedMovePercent != null &&
                  vm.formattedMovePercent!.isNotEmpty)
              ? ' (${vm.formattedMovePercent})'
              : (arrow.isNotEmpty ? ' $arrow' : '');
          built = '$displayAsset \u00b7 ${vm.formattedTriggeredValue}$moveTag';
          break;
        case 'newRelease':
          final deltaTag = (vm.formattedPriceDelta != null &&
                  vm.formattedPriceDelta!.isNotEmpty)
              ? ' (${arrow.isNotEmpty ? '$arrow ' : ''}${vm.formattedPriceDelta})'
              : (arrow.isNotEmpty ? ' $arrow' : '');
          built = '📢 $displayAsset \u00b7 ${vm.formattedTriggeredValue}$deltaTag';
          break;
        case 'priceThreshold':
        default:
          if (vm.isMacro) {
            final deltaTag = (vm.formattedPriceDelta != null &&
                    vm.formattedPriceDelta!.isNotEmpty)
                ? ' (${arrow.isNotEmpty ? '$arrow ' : ''}${vm.formattedPriceDelta})'
                : (arrow.isNotEmpty ? ' $arrow' : '');
            built = '📢 $displayAsset \u00b7 ${vm.formattedTriggeredValue}$deltaTag';
          } else {
            final arrowSuffix = arrow.isNotEmpty ? ' $arrow' : '';
            built = '$displayAsset \u00b7 ${vm.formattedTriggeredValue}$arrowSuffix';
          }
          break;
      }

      return useFaDigits
          ? FormatUtils.localizeNumericDisplay(built, persianDigits: true)
          : _toLatinDigits(built);
    }

    var s = rawTitle
        .replaceAll(RegExp(r'^[🟢🔴🟡🔵⚡🔔]+\s*'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.isEmpty) s = rawTitle.trim();

    s = _translateAssetAndUnitsInText(s, lang: lang);
    s = _shortenParentheticalDescriptors(s);

    if (isUpward && !s.contains('▲') && !s.contains('↗')) {
      s = '▲ $s';
    } else if (isDownward && !s.contains('▼') && !s.contains('↘')) {
      s = '▼ $s';
    }

    return useFaDigits
        ? FormatUtils.localizeNumericDisplay(s, persianDigits: true)
        : _toLatinDigits(s);
  }

  static String? _extractPercentToken(String text) {
    final m = RegExp(r'([+-]?\d+(?:\.\d+)?\s*[%٪])').firstMatch(text);
    return m?.group(1)?.trim();
  }

  static String _shortenParentheticalDescriptors(String input) {
    return input
        .replaceAll(
          RegExp(
            r'\s*\((?:اسکناس بازار آزاد|بازار آزاد تهران|بازار آزاد|اسکناس و حواله|هر گرم،?\s*محاسبه‌ای|هر گرم|مظنه بازار تهران|طرح جدید|طرح قدیم|تجاری|بازرگانی|هر ۱ دینار|هر ۱ ین|Free Market|Cash)\)',
            caseSensitive: false,
          ),
          '',
        )
        .replaceFirst('سکه تمام بهار آزادی', 'سکه بهار آزادی')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static (String, String) _formatBodies({
    required String title,
    required String body,
    required String exchangeOrMarket,
    required String lang,
    required bool useFaDigits,
    required bool isUpward,
    required bool isDownward,
    HistoryLogViewModel? vm,
  }) {
    final rawLines = body
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final contentLines = <String>[];
    String? noteLine;
    String? releaseDateChip;

    for (final line in rawLines) {
      // Skip redundant exchange line since it is elevated to summarySubText
      if (line.startsWith('🏛️') || line.startsWith('🏛')) {
        continue;
      }
      if (line.startsWith('📝')) {
        final cleanedNote = line
            .replaceFirst(RegExp(r'^📝\s*'), '')
            .replaceFirst(RegExp(r'^(Note|یادداشت|ملاحظة|تێبینی|Not|Hinweis|Nota|Заметка|备注)\s*:\s*', caseSensitive: false), '')
            .trim();
        if (cleanedNote.isNotEmpty) {
          noteLine = '📝 ${_notePrefix(lang)}: $cleanedNote';
        }
        continue;
      }
      if (line.startsWith('📅')) {
        releaseDateChip = useFaDigits
            ? FormatUtils.localizeNumericDisplay(line, persianDigits: true)
            : _toLatinDigits(line);
        continue;
      }
      final translatedLine = _translateConditionLine(line, lang: lang);
      final localizedLine = useFaDigits
          ? FormatUtils.localizeNumericDisplay(translatedLine, persianDigits: true)
          : _toLatinDigits(translatedLine);
      if (localizedLine.isNotEmpty) {
        contentLines.add(localizedLine);
      }
    }

    // Structured path: build crisp, sentence-free, market/condition-specific specs
    if (vm != null) {
      if (noteLine == null && vm.hasNote) {
        noteLine = '📝 ${_notePrefix(lang)}: ${vm.cleanedNote}';
      }
      final specs = _buildStructuredSpecChips(
        vm,
        lang: lang,
        releaseDateChip: releaseDateChip,
      );
      if (specs.isEmpty && exchangeOrMarket.isNotEmpty) {
        specs.add('${_localizeBadge(vm, lang: lang)} \u00b7 $exchangeOrMarket');
      }

      final collapsedParts = <String>[
        if (noteLine != null) noteLine,
        ...specs,
      ];
      final collapsed = collapsedParts.isNotEmpty
          ? collapsedParts.join(' \u00b7 ')
          : exchangeOrMarket;

      final expandedParts = <String>[
        if (noteLine != null) noteLine,
        if (specs.isNotEmpty) specs.join('  \u00b7  '),
      ];
      final expanded =
          expandedParts.isNotEmpty ? expandedParts.join('\n') : collapsed;
      return (collapsed, expanded);
    }

    // Raw text fallback: prioritize Note FIRST on line 2, zero filler sentences
    if (contentLines.isEmpty && releaseDateChip != null) {
      contentLines.add(releaseDateChip);
    }

    final collapsedParts = <String>[
      if (noteLine != null) noteLine,
      ...contentLines.take(2),
    ];
    if (collapsedParts.isEmpty && exchangeOrMarket.isNotEmpty) {
      collapsedParts.add(
        '${isUpward ? '▲' : (isDownward ? '▼' : '⚡')} $exchangeOrMarket',
      );
    }
    final collapsed = collapsedParts.join(' \u00b7 ');

    final expandedParts = <String>[
      if (noteLine != null) noteLine,
      ...contentLines,
    ];
    final expanded =
        expandedParts.isNotEmpty ? expandedParts.join('\n') : collapsed;

    return (collapsed, expanded);
  }

  static List<String> _buildStructuredSpecChips(
    HistoryLogViewModel vm, {
    required String lang,
    String? releaseDateChip,
  }) {
    final specs = <String>[];
    final hasTarget =
        vm.formattedTargetText != null && vm.formattedTargetText!.isNotEmpty;
    final hasPrev =
        vm.formattedPreviousPrice != null && vm.formattedPreviousPrice!.isNotEmpty;
    final hasVol =
        vm.formattedVolumeText != null && vm.formattedVolumeText!.isNotEmpty;

    switch (vm.conditionKind) {
      case 'absolutePriceChange':
        if (hasTarget) {
          specs.add('📏 ${_stepPrefix(lang)}: ${vm.formattedTargetText}');
        }
        if (hasPrev) {
          specs.add('📊 ${_prevPrefix(lang)}: ${vm.formattedPreviousPrice}');
        }
        break;
      case 'percentChange':
        if (hasTarget) {
          specs.add('🎯 ${_targetPrefix(lang)}: ${vm.formattedTargetText}');
        }
        if (hasPrev) {
          specs.add('📊 ${_prevPrefix(lang)}: ${vm.formattedPreviousPrice}');
        }
        break;
      case 'volumeChange':
        if (hasVol) {
          specs.add('📦 ${_volPrefix(lang)}: ${vm.formattedVolumeText}');
        }
        if (hasTarget) {
          specs.add('🎯 ${_targetPrefix(lang)}: +${vm.formattedTargetText}');
        }
        break;
      case 'volumeAbove':
        if (hasTarget) {
          specs.add('🎯 ${_targetPrefix(lang)}: ${vm.formattedTargetText}');
        }
        if (hasVol) {
          specs.add('📦 ${_volPrefix(lang)}: ${vm.formattedVolumeText}');
        }
        break;
      case 'queueBuy':
      case 'queueSell':
        final qVol = hasVol
            ? vm.formattedVolumeText
            : (hasTarget ? vm.formattedTargetText : null);
        if (qVol != null) {
          specs.add('📦 ${_queuePrefix(lang)}: $qVol');
        }
        if (hasPrev) {
          specs.add('📊 ${_prevPrefix(lang)}: ${vm.formattedPreviousPrice}');
        }
        break;
      case 'newRelease':
        if (hasPrev) {
          specs.add('📊 ${_prevPrefix(lang)}: ${vm.formattedPreviousPrice}');
        }
        if (releaseDateChip != null) {
          specs.add(releaseDateChip);
        }
        break;
      case 'priceThreshold':
      default:
        if (hasTarget) {
          specs.add('🎯 ${_targetPrefix(lang)}: ${vm.formattedTargetText}');
        }
        if (hasPrev) {
          specs.add('📊 ${_prevPrefix(lang)}: ${vm.formattedPreviousPrice}');
        }
        if (releaseDateChip != null) {
          specs.add(releaseDateChip);
        }
        break;
    }
    return specs;
  }

  static String _localizeBadge(HistoryLogViewModel vm, {required String lang}) {
    if (lang == 'fa' || lang == 'en') {
      return vm.conditionBadge;
    }
    switch (vm.conditionKind) {
      case 'queueBuy':
        return _buyQueueLabel(lang);
      case 'queueSell':
        return _sellQueueLabel(lang);
      case 'volumeAbove':
      case 'volumeChange':
        return _volPrefix(lang);
      default:
        return _targetPrefix(lang);
    }
  }

  /// Translates Persian/English asset names and currency units inside raw text
  /// so notifications always match the active app language [lang].
  static String _translateAssetAndUnitsInText(String input, {required String lang}) {
    var out = input;
    final isFa = lang == 'fa';

    if (isFa) {
      // English -> Persian asset names & currency units
      final sortedAliasEntries = _shortFaToEnAssetNames.entries.toList()
        ..sort((a, b) => b.value.length.compareTo(a.value.length));
      for (final entry in sortedAliasEntries) {
        if (entry.value.isNotEmpty) {
          out = out.replaceAll(
            RegExp(RegExp.escape(entry.value), caseSensitive: false),
            entry.key,
          );
        }
      }
      for (final entry in _iranAssetsByEnName.entries) {
        final nameEn = entry.value['name'] as String?;
        final nameFa = entry.value['nameFa'] as String?;
        if (nameEn != null && nameFa != null && nameEn.isNotEmpty && nameFa.isNotEmpty) {
          out = out.replaceAll(RegExp(RegExp.escape(nameEn), caseSensitive: false), nameFa);
        }
      }
      for (final entry in _iranAssetsBySymbol.entries) {
        final sym = entry.key;
        final nameFa = entry.value['nameFa'] as String?;
        if (nameFa != null && nameFa.isNotEmpty) {
          out = out.replaceAll(RegExp('\\b${RegExp.escape(sym)}\\b'), nameFa);
        }
      }
      out = out
          .replaceAll(RegExp(r'\bTMN\b|\bToman\b', caseSensitive: false), 'تومان')
          .replaceAll(RegExp(r'\bIRR\b|\bRial\b', caseSensitive: false), 'ریال')
          .replaceAll(RegExp(r'\bshares\b', caseSensitive: false), 'سهم')
          .replaceAll(RegExp(r'\bCrossed Above Target\b', caseSensitive: false), 'عبور از تارگت صعودی')
          .replaceAll(RegExp(r'\bCrossed Below Target\b', caseSensitive: false), 'عبور از تارگت نزولی')
          .replaceAll(RegExp(r'\bSurged\b', caseSensitive: false), 'صعود کرد')
          .replaceAll(RegExp(r'\bDropped\b', caseSensitive: false), 'کاهش یافت');
    } else {
      // Persian -> English/International asset names & currency units
      final sortedShortAliases = _shortFaToEnAssetNames.entries.toList()
        ..sort((a, b) => b.key.length.compareTo(a.key.length));
      for (final entry in sortedShortAliases) {
        if (out.contains(entry.key)) {
          out = out.replaceAll(entry.key, entry.value);
        }
      }
      final sortedFaEntries = _iranAssetsByFaName.entries.toList()
        ..sort((a, b) => b.key.length.compareTo(a.key.length));
      for (final entry in sortedFaEntries) {
        final nameFa = entry.key;
        final nameEn = entry.value['name'] as String?;
        if (nameEn != null && nameEn.isNotEmpty && out.contains(nameFa)) {
          out = out.replaceAll(nameFa, nameEn);
        }
      }
      out = out
          .replaceAll('تومان', 'TMN')
          .replaceAll('ریال', 'IRR')
          .replaceAll('سهم', 'shares')
          .replaceAll('صف خرید', _buyQueueLabel(lang))
          .replaceAll('صف فروش', _sellQueueLabel(lang))
          .replaceAll('حجم معاملات', _volumeLabel(lang))
          .replaceAll('صعود کرد', 'Surged')
          .replaceAll('کاهش یافت', 'Dropped');
    }
    return out;
  }

  static String _translateConditionLine(String line, {required String lang}) {
    var out = _translateAssetAndUnitsInText(line, lang: lang);
    final isFa = lang == 'fa';

    if (isFa) {
      out = out
          .replaceAll(RegExp(r'\bTarget\s*:', caseSensitive: false), 'هدف:')
          .replaceAll(RegExp(r'\bPrev(?:ious)?\s*:', caseSensitive: false), 'قبلی:')
          .replaceAll(
            RegExp(r'Price crossed above target', caseSensitive: false),
            'قیمت از تارگت عبور کرد:',
          )
          .replaceAll(
            RegExp(r'Price crossed below target', caseSensitive: false),
            'قیمت به زیر تارگت رسید:',
          );
    } else {
      out = out
          .replaceAll('هدف:', '${_targetPrefix(lang)}:')
          .replaceAll('تارگت:', '${_targetPrefix(lang)}:')
          .replaceAll('قبلی:', '${_prevPrefix(lang)}:')
          .replaceAll('مبنا:', '${_prevPrefix(lang)}:')
          .replaceAll('کاهش قیمت زیر محدوده', '${_droppedBelowPrefix(lang)}')
          .replaceAll('افزایش قیمت بالای محدوده', '${_crossedAbovePrefix(lang)}')
          .replaceAll('قیمت از تارگت', '${_crossedAbovePrefix(lang)}')
          .replaceAll('قیمت به زیر تارگت', '${_droppedBelowPrefix(lang)}')
          .replaceAll('عبور کرد', '')
          .replaceAll('رسید', '')
          .replaceAll('تشکیل صف خرید در سقف مجاز', _buyQueueFormedLine(lang))
          .replaceAll('تشکیل صف فروش در کف مجاز', _sellQueueFormedLine(lang));
      if (lang != 'en') {
        out = out
            .replaceAll(RegExp(r'\bTarget\s*:', caseSensitive: false), '${_targetPrefix(lang)}:')
            .replaceAll(RegExp(r'\bPrev(?:ious)?\s*:', caseSensitive: false), '${_prevPrefix(lang)}:');
      }
    }
    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _shortVolTag(String lang) {
    switch (lang) {
      case 'fa':
        return 'حجم';
      case 'ar':
        return 'الحجم';
      case 'ckb':
        return 'قەبارە';
      case 'tr':
        return 'Hacim';
      case 'de':
        return 'Vol';
      case 'fr':
        return 'Vol';
      case 'es':
        return 'Vol';
      case 'ru':
        return 'Объём';
      case 'zh':
        return '成交量';
      case 'en':
      default:
        return 'Vol';
    }
  }

  static String _stepPrefix(String lang) {
    switch (lang) {
      case 'fa':
        return 'پله';
      case 'ar':
        return 'الخطوة';
      case 'ckb':
        return 'هەنگاو';
      case 'tr':
        return 'Adım';
      case 'de':
        return 'Schritt';
      case 'fr':
        return 'Écart';
      case 'es':
        return 'Paso';
      case 'ru':
        return 'Шаг';
      case 'zh':
        return '步幅';
      case 'en':
      default:
        return 'Step';
    }
  }

  static String _volPrefix(String lang) {
    switch (lang) {
      case 'fa':
        return 'حجم';
      case 'ar':
        return 'الحجم';
      case 'ckb':
        return 'قەبارە';
      case 'tr':
        return 'Hacim';
      case 'de':
        return 'Volumen';
      case 'fr':
        return 'Volume';
      case 'es':
        return 'Volumen';
      case 'ru':
        return 'Объём';
      case 'zh':
        return '成交量';
      case 'en':
      default:
        return 'Volume';
    }
  }

  static String _queuePrefix(String lang) {
    switch (lang) {
      case 'fa':
        return 'صف';
      case 'ar':
        return 'الطابور';
      case 'ckb':
        return 'ڕیز';
      case 'tr':
        return 'Kuyruk';
      case 'de':
        return 'Orderbuch';
      case 'fr':
        return 'File';
      case 'es':
        return 'Cola';
      case 'ru':
        return 'Очередь';
      case 'zh':
        return '排队量';
      case 'en':
      default:
        return 'Queue';
    }
  }

  static String _notePrefix(String lang) {
    switch (lang) {
      case 'fa':
        return 'یادداشت';
      case 'ar':
        return 'ملاحظة';
      case 'ckb':
        return 'تێبینی';
      case 'tr':
        return 'Not';
      case 'de':
        return 'Hinweis';
      case 'fr':
        return 'Note';
      case 'es':
        return 'Nota';
      case 'ru':
        return 'Заметка';
      case 'zh':
        return '备注';
      case 'en':
      default:
        return 'Note';
    }
  }

  static String _targetPrefix(String lang) {
    switch (lang) {
      case 'fa':
        return 'هدف';
      case 'ar':
        return 'الهدف';
      case 'ckb':
        return 'ئامانج';
      case 'tr':
        return 'Hedef';
      case 'de':
        return 'Ziel';
      case 'fr':
        return 'Cible';
      case 'es':
        return 'Objetivo';
      case 'ru':
        return 'Цель';
      case 'zh':
        return '目标';
      case 'en':
      default:
        return 'Target';
    }
  }

  static String _prevPrefix(String lang) {
    switch (lang) {
      case 'fa':
        return 'قبلی';
      case 'ar':
        return 'السابق';
      case 'ckb':
        return 'پێشوو';
      case 'tr':
        return 'Önceki';
      case 'de':
        return 'Vorher';
      case 'fr':
        return 'Préc.';
      case 'es':
        return 'Previo';
      case 'ru':
        return 'Пред.';
      case 'zh':
        return '前值';
      case 'en':
      default:
        return 'Prev';
    }
  }

  static String _crossedAbovePrefix(String lang) {
    switch (lang) {
      case 'ar':
        return 'تجاوز السعر الهدف';
      case 'ckb':
        return 'نرخ لە ئامانج تێپەڕی';
      case 'tr':
        return 'Fiyat hedefi aştı';
      case 'de':
        return 'Kursziel überschritten';
      case 'fr':
        return 'Cible franchie';
      case 'es':
        return 'Objetivo superado';
      case 'ru':
        return 'Цель пробита вверх';
      case 'zh':
        return '突破目标价';
      default:
        return 'Price crossed above';
    }
  }

  static String _droppedBelowPrefix(String lang) {
    switch (lang) {
      case 'ar':
        return 'هبط السعر دون';
      case 'ckb':
        return 'نرخ هاتە خوار';
      case 'tr':
        return 'Fiyat hedefin altına indi';
      case 'de':
        return 'Kursziel unterschritten';
      case 'fr':
        return 'Sous la cible';
      case 'es':
        return 'Por debajo de';
      case 'ru':
        return 'Ниже цели';
      case 'zh':
        return '跌破目标价';
      default:
        return 'Price dropped below';
    }
  }

  static String _buyQueueLabel(String lang) {
    switch (lang) {
      case 'fa':
        return 'صف خرید';
      case 'ar':
        return 'طابور شراء';
      case 'ckb':
        return 'ڕیزی کڕین';
      case 'tr':
        return 'Alış Kuyruğu';
      case 'de':
        return 'Kaufwarteschlange';
      case 'fr':
        return "File d'achat";
      case 'es':
        return 'Cola de compra';
      case 'ru':
        return 'Очередь на покупку';
      case 'zh':
        return '买盘排队';
      default:
        return 'Buy Queue';
    }
  }

  static String _sellQueueLabel(String lang) {
    switch (lang) {
      case 'fa':
        return 'صف فروش';
      case 'ar':
        return 'طابور بيع';
      case 'ckb':
        return 'ڕیزی فرۆشتن';
      case 'tr':
        return 'Satış Kuyruğu';
      case 'de':
        return 'Verkaufswarteschlange';
      case 'fr':
        return 'File de vente';
      case 'es':
        return 'Cola de venta';
      case 'ru':
        return 'Очередь на продажу';
      case 'zh':
        return '卖盘排队';
      default:
        return 'Sell Queue';
    }
  }

  static String _volumeLabel(String lang) {
    switch (lang) {
      case 'ar':
        return 'حجم التداول';
      case 'ckb':
        return 'قەبارەی مامەڵە';
      case 'tr':
        return 'İşlem Hacmi';
      default:
        return 'Trading Volume';
    }
  }

  static String _buyQueueFormedLine(String lang) {
    switch (lang) {
      case 'tr':
        return 'Tavan fiyatta alış kuyruğu oluştu';
      case 'ar':
        return 'تشكل طابور شراء عند الحد الأعلى';
      default:
        return 'Buy queue formed at daily upper limit';
    }
  }

  static String _sellQueueFormedLine(String lang) {
    switch (lang) {
      case 'tr':
        return 'Taban fiyatta satış kuyruğu oluştu';
      case 'ar':
        return 'تشكل طابور بيع عند الحد الأدنى';
      default:
        return 'Sell queue formed at daily lower limit';
    }
  }

  static String _toLatinDigits(String s) {
    const String persian = '۰۱۲۳۴۵۶۷۸۹';
    const String arabic = '٠١٢٣٤٥٦٧٨٩';
    const String latin = '0123456789';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final int pIdx = persian.indexOf(s[i]);
      if (pIdx >= 0) {
        out.write(latin[pIdx]);
        continue;
      }
      final int aIdx = arabic.indexOf(s[i]);
      if (aIdx >= 0) {
        out.write(latin[aIdx]);
        continue;
      }
      out.write(s[i]);
    }
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // Pure-Dart Offline Circular Avatar PNG Generator (< 0.5 ms, zero GPU/IO)
  // ---------------------------------------------------------------------------

  /// Generates a 64x64 RGBA PNG featuring an anti-aliased dark obsidian circle,
  /// a 3.5px directional status ring (emerald green, coral red, or sky blue),
  /// and crisp vector-pixel ticker glyphs in the center.
  static Uint8List generateCircularAvatarPng({
    required String ticker,
    required bool isUpward,
    required bool isDownward,
  }) {
    final normTicker = ticker.trim().toUpperCase();
    final cacheKey = '$normTicker|$isUpward|$isDownward';
    final cached = _avatarCache[cacheKey];
    if (cached != null) return cached;

    const int size = 64;
    final rgba = Uint8List(size * size * 4);

    // Resolve directional ring RGB & inner badge tint RGB
    final (int ringR, int ringG, int ringB) = isUpward
        ? (16, 185, 129) // #10B981 Emerald
        : (isDownward
            ? (244, 63, 94) // #F43F5E Coral Red
            : _brandColorForTicker(normTicker));

    final (int bgR, int bgG, int bgB) = (15, 23, 42); // #0F172A Deep Obsidian

    const double cx = (size - 1) / 2.0;
    const double cy = (size - 1) / 2.0;
    const double outerR = 30.5;
    const double innerR = 26.2;

    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final dx = x - cx;
        final dy = y - cy;
        final dist = _sqrt(dx * dx + dy * dy);
        final idx = (y * size + x) * 4;

        if (dist > outerR + 0.8) {
          rgba[idx] = 0;
          rgba[idx + 1] = 0;
          rgba[idx + 2] = 0;
          rgba[idx + 3] = 0;
        } else if (dist >= innerR) {
          final alphaFactor = ((outerR + 0.8 - dist).clamp(0.0, 1.0));
          rgba[idx] = ringR;
          rgba[idx + 1] = ringG;
          rgba[idx + 2] = ringB;
          rgba[idx + 3] = (alphaFactor * 255).round();
        } else {
          final t = (dist / innerR).clamp(0.0, 1.0);
          rgba[idx] = (bgR + (ringR - bgR) * 0.16 * (1.0 - t)).round().clamp(0, 255);
          rgba[idx + 1] = (bgG + (ringG - bgG) * 0.16 * (1.0 - t)).round().clamp(0, 255);
          rgba[idx + 2] = (bgB + (ringB - bgB) * 0.16 * (1.0 - t)).round().clamp(0, 255);
          rgba[idx + 3] = 255;
        }
      }
    }

    _drawCenteredLabel(
      rgba,
      size: size,
      label: normTicker,
      r: 248,
      g: 250,
      b: 252,
    );

    final png = _encodeUncompressedRgbaPng(size, size, rgba);
    if (_avatarCache.length < 64) {
      _avatarCache[cacheKey] = png;
    }
    return png;
  }

  static (int, int, int) _brandColorForTicker(String ticker) {
    switch (ticker) {
      case 'BTC':
        return (247, 147, 26); // Bitcoin Orange
      case 'ETH':
        return (98, 126, 234); // Ethereum Indigo
      case 'GOLD':
      case 'XAU':
      case 'COIN':
        return (245, 158, 11); // Gold Amber
      case 'USDT':
      case 'USD':
        return (16, 185, 129); // Dollar/Tether Emerald
      case 'SOL':
        return (153, 69, 255); // Solana Purple
      default:
        return (56, 189, 248); // Sky Blue
    }
  }

  static double _sqrt(double x) {
    if (x <= 0) return 0;
    double r = x;
    for (int i = 0; i < 6; i++) {
      r = 0.5 * (r + x / r);
    }
    return r;
  }

  static void _drawCenteredLabel(
    Uint8List rgba, {
    required int size,
    required String label,
    required int r,
    required int g,
    required int b,
  }) {
    final clean = label.length > 4 ? label.substring(0, 4) : label;
    final scale = clean.length <= 2 ? 3 : 2;
    const glyphW = 5;
    const glyphH = 7;
    final spacing = scale;
    final totalW = clean.length * glyphW * scale + (clean.length - 1) * spacing;
    final totalH = glyphH * scale;
    final startX = ((size - totalW) ~/ 2).clamp(0, size - 1);
    final startY = ((size - totalH) ~/ 2).clamp(0, size - 1);

    for (int ci = 0; ci < clean.length; ci++) {
      final pattern = _glyph5x7(clean[ci]);
      final gx = startX + ci * (glyphW * scale + spacing);
      for (int row = 0; row < glyphH; row++) {
        final rowBits = pattern[row];
        for (int col = 0; col < glyphW; col++) {
          if (((rowBits >> (4 - col)) & 1) == 1) {
            for (int dy = 0; dy < scale; dy++) {
              for (int dx = 0; dx < scale; dx++) {
                final px = gx + col * scale + dx;
                final py = startY + row * scale + dy;
                if (px >= 0 && px < size && py >= 0 && py < size) {
                  final idx = (py * size + px) * 4;
                  rgba[idx] = r;
                  rgba[idx + 1] = g;
                  rgba[idx + 2] = b;
                  rgba[idx + 3] = 255;
                }
              }
            }
          }
        }
      }
    }
  }

  static List<int> _glyph5x7(String ch) {
    switch (ch) {
      case 'A':
        return const [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11];
      case 'B':
        return const [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E];
      case 'C':
        return const [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E];
      case 'D':
        return const [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C];
      case 'E':
        return const [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F];
      case 'F':
        return const [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10];
      case 'G':
        return const [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0E];
      case 'H':
        return const [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11];
      case 'I':
        return const [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E];
      case 'J':
        return const [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C];
      case 'K':
        return const [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11];
      case 'L':
        return const [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F];
      case 'M':
        return const [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11];
      case 'N':
        return const [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11];
      case 'O':
      case '0':
        return const [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E];
      case 'P':
        return const [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10];
      case 'Q':
        return const [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D];
      case 'R':
        return const [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11];
      case 'S':
        return const [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E];
      case 'T':
        return const [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04];
      case 'U':
        return const [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E];
      case 'V':
        return const [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04];
      case 'W':
        return const [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11];
      case 'X':
        return const [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11];
      case 'Y':
        return const [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04];
      case 'Z':
        return const [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F];
      case '▲':
        return const [0x04, 0x0E, 0x1F, 0x04, 0x04, 0x04, 0x04];
      case '▼':
        return const [0x04, 0x04, 0x04, 0x04, 0x1F, 0x0E, 0x04];
      default:
        return const [0x04, 0x0E, 0x15, 0x04, 0x15, 0x0E, 0x04];
    }
  }

  /// Encodes raw RGBA pixels into a valid standard PNG file using uncompressed
  /// zlib blocks (RFC 1950 / RFC 1951 + Adler32 + CRC32) with zero native/io dependencies.
  static Uint8List _encodeUncompressedRgbaPng(int width, int height, Uint8List rgba) {
    final rowSize = width * 4 + 1;
    final rawData = Uint8List(rowSize * height);
    for (int y = 0; y < height; y++) {
      final rowStart = y * rowSize;
      rawData[rowStart] = 0;
      final srcStart = y * width * 4;
      rawData.setRange(rowStart + 1, rowStart + rowSize, rgba, srcStart);
    }

    final zlibBytes = BytesBuilder(copy: false);
    zlibBytes.add(const [0x78, 0x01]);

    int offset = 0;
    final totalLen = rawData.length;
    while (offset < totalLen) {
      final chunkLen = (totalLen - offset) > 65535 ? 65535 : (totalLen - offset);
      final isLast = (offset + chunkLen) >= totalLen;
      zlibBytes.addByte(isLast ? 0x01 : 0x00);
      zlibBytes.addByte(chunkLen & 0xFF);
      zlibBytes.addByte((chunkLen >> 8) & 0xFF);
      final nlen = (~chunkLen) & 0xFFFF;
      zlibBytes.addByte(nlen & 0xFF);
      zlibBytes.addByte((nlen >> 8) & 0xFF);
      zlibBytes.add(Uint8List.sublistView(rawData, offset, offset + chunkLen));
      offset += chunkLen;
    }

    final adler = _adler32(rawData);
    zlibBytes.add(_u32be(adler));

    final idatPayload = zlibBytes.toBytes();

    final ihdr = Uint8List(13);
    final ihdrView = ByteData.view(ihdr.buffer);
    ihdrView.setUint32(0, width, Endian.big);
    ihdrView.setUint32(4, height, Endian.big);
    ihdr[8] = 8;
    ihdr[9] = 6;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;

    final out = BytesBuilder(copy: false);
    out.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
    _writePngChunk(out, 'IHDR', ihdr);
    _writePngChunk(out, 'IDAT', idatPayload);
    _writePngChunk(out, 'IEND', Uint8List(0));
    return out.toBytes();
  }

  static void _writePngChunk(BytesBuilder out, String type, Uint8List data) {
    out.add(_u32be(data.length));
    final typeBytes = ascii.encode(type);
    out.add(typeBytes);
    out.add(data);
    final crcInput = Uint8List(typeBytes.length + data.length);
    crcInput.setRange(0, typeBytes.length, typeBytes);
    crcInput.setRange(typeBytes.length, crcInput.length, data);
    out.add(_u32be(_crc32(crcInput)));
  }

  static List<int> _u32be(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];

  static int _adler32(Uint8List data) {
    int a = 1;
    int b = 0;
    for (int i = 0; i < data.length; i++) {
      a = (a + data[i]) % 65521;
      b = (b + a) % 65521;
    }
    return ((b << 16) | a) & 0xFFFFFFFF;
  }

  static int _crc32(Uint8List data) {
    int crc = 0xFFFFFFFF;
    for (int i = 0; i < data.length; i++) {
      crc ^= data[i];
      for (int j = 0; j < 8; j++) {
        if ((crc & 1) != 0) {
          crc = (crc >>> 1) ^ 0xEDB88320;
        } else {
          crc = crc >>> 1;
        }
      }
    }
    return (~crc) & 0xFFFFFFFF;
  }
}
