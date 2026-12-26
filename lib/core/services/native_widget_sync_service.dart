import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../features/alert_engine/models/alert_rule.dart';
import '../../features/exchanges/stocks/iran_domestic_exchange.dart';
import '../../features/market_events/models/market_event.dart';
import '../../features/market_events/services/market_events_service.dart';
import '../../features/notifications/background/persistent_notification_text.dart';
import '../../features/settings/models/app_settings.dart';
import '../../features/subscription/models/subscription_tier.dart';
import '../../features/subscription/services/subscription_policy.dart';
import '../utils/format_utils.dart';
import 'catalog_sync_service.dart';
import 'server_alert_service.dart';

/// Resolved presentation model for a single compact 2-line financial row in the Home Widget.
/// 100% aligned with WatchlistPage's live price, baseline % change, target progress bar,
/// and Iran Bourse (`tsetmc` Rial) / Iran Domestic (Toman) / Global market formatting.
class WidgetAlertItemViewModel {
  final String symbolTitle;
  final String sourceLabel;
  final String targetText;
  final String subtitle;
  final String formattedPrice;
  final String badgeText;
  final bool isPositive;
  final bool isNegative;
  final bool isNeutral;
  final bool isDone;
  final bool isNearTarget;
  final bool isIranAsset;
  final bool isBourseAsset;
  final int proximity; // 0..100

  const WidgetAlertItemViewModel({
    required this.symbolTitle,
    required this.sourceLabel,
    required this.targetText,
    required this.subtitle,
    required this.formattedPrice,
    required this.badgeText,
    required this.isPositive,
    required this.isNegative,
    this.isNeutral = false,
    required this.isDone,
    required this.isNearTarget,
    required this.isIranAsset,
    this.isBourseAsset = false,
    required this.proximity,
  });
}

/// Service that serializes active alerts to the Native Android Home Screen Widget
/// with 1:1 semantic parity with WatchlistPage:
/// - Live price uses exact market currency (IRR/ریال for `tsetmc` Iran Bourse, TMN/ت for Iran Domestic, $/quote for global)
/// - Badge shows true price change % relative to rule baseline (`basePrice`), never misleading distance-to-target
/// - Proximity bar uses the exact same directional/both-way/volume progress math as `WatchlistPage`
/// - Full metadata is passed to Kotlin for accurate periodic & manual background refresh
class NativeWidgetSyncService {
  static const _appLifecycleChannel =
      MethodChannel('com.faridamp.anipricealert/app_lifecycle');
  static const _widgetChannel =
      MethodChannel('com.faridamp.anipricealert/widget');

  static List<AlertRule> _cachedRules = [];
  static bool _isDarkTheme = true;
  static bool _isWidgetLocked = false;
  static bool _persianPriceDigits = false;
  static String _calendarPref = PersistentNotificationText.prefAuto;
  static int _hijriOffsetDays = 0;
  static bool _showSecondaryCalendars = true;
  static bool _showDateTime = true;
  static String _language = 'fa';
  static bool _showMarketEventsBanner = true;
  static bool _eventsCryptoEnabled = true;
  static bool _eventsMacroEnabled = true;
  static bool _eventsEnergyEnabled = true;
  static bool _eventsStocksEnabled = true;
  static bool _eventsIranEnabled = true;
  static bool _iranMarketsEnabledForNonPersian = false;

  /// Canonical Home Widget market buckets for client-side filtering (zero extra API calls).
  static const String marketCrypto = 'crypto';
  static const String marketUsStocks = 'us_stocks';
  static const String marketTehranBourse = 'tehran_bourse';
  static const String marketGoldFx = 'gold_fx';

  /// Resolves any of the 10 app palettes into the widget's 2-theme model:
  /// Dark (true) for all dark* palettes, Light (false) for all light* palettes.
  static bool isDarkPalette(AppThemePalette palette) {
    switch (palette) {
      case AppThemePalette.darkGreen:
      case AppThemePalette.darkOrange:
      case AppThemePalette.darkPurpleBlue:
      case AppThemePalette.darkGold:
      case AppThemePalette.darkSapphire:
        return true;
      case AppThemePalette.lightGreen:
      case AppThemePalette.lightOrange:
      case AppThemePalette.lightPurpleBlue:
      case AppThemePalette.lightGold:
      case AppThemePalette.lightSapphire:
        return false;
    }
  }

  /// Resolves whether the Home Screen Widget should be locked for [tier]
  /// according to [SubscriptionPolicy.checkHomeWidget].
  static bool isWidgetLockedForTier(
    SubscriptionTier tier, {
    bool? enforceOverride,
  }) {
    return !SubscriptionPolicy.checkHomeWidget(
      tier,
      enforceOverride: enforceOverride,
    ).allowed;
  }

  /// Current resolved widget theme category (`true` = dark, `false` = light).
  static bool get currentIsDarkTheme => _isDarkTheme;

  /// Current resolved Home Screen widget lock state (`true` = Free plan locked).
  static bool get currentIsWidgetLocked => _isWidgetLocked;

  /// Current resolved Persian digit setting for Home Screen widget prices & percentages.
  static bool get currentPersianPriceDigits => _persianPriceDigits;

  /// Current resolved calendar preference ('auto' | 'jalali' | 'gregorian' | 'hijri').
  static String get currentCalendarPref => _calendarPref;

  /// Current resolved Hijri offset days (-1..+1).
  static int get currentHijriOffsetDays => _hijriOffsetDays;

  /// Current resolved multi-calendar widget toggle.
  static bool get currentShowSecondaryCalendars => _showSecondaryCalendars;

  /// Current resolved Clock & Date header visibility toggle for the Home Screen widget.
  static bool get currentShowDateTime => _showDateTime;

  /// Current resolved widget display language code.
  static String get currentLanguage => _language;

  /// Updates this isolate's cached widget theme without triggering a native write.
  /// Used to keep the background service isolate aligned with UI theme switches.
  static void setCachedDarkTheme(bool isDark) {
    _isDarkTheme = isDark;
  }

  /// Updates this isolate's cached widget plan lock without triggering a native write.
  static void setCachedWidgetLocked(bool isLocked) {
    _isWidgetLocked = isLocked;
  }

  /// Updates this isolate's cached Persian digit preference without triggering a native write.
  static void setCachedPersianPriceDigits(bool enabled) {
    _persianPriceDigits = enabled;
  }

  /// Updates this isolate's cached calendar preference without triggering a native write.
  static void setCachedCalendarPref(
    String calendarPref,
    int hijriOffsetDays, {
    String? lang,
    bool? showSecondaryCalendars,
    bool? showDateTime,
  }) {
    _calendarPref = PersistentNotificationText.sanitizePref(calendarPref);
    _hijriOffsetDays = hijriOffsetDays.clamp(-1, 1).toInt();
    if (showSecondaryCalendars != null) {
      _showSecondaryCalendars = showSecondaryCalendars;
    }
    if (showDateTime != null) {
      _showDateTime = showDateTime;
    }
    if (lang != null && lang.trim().isNotEmpty) {
      _language = lang.trim();
    }
  }

  /// Updates this isolate's cached Market Events filter preferences without triggering a native write.
  static void setCachedEventPrefs(AppSettings settings) {
    _showMarketEventsBanner = settings.showMarketEventsBanner;
    _eventsCryptoEnabled = settings.eventsCryptoEnabled;
    _eventsMacroEnabled = settings.eventsMacroEnabled;
    _eventsEnergyEnabled = settings.eventsEnergyEnabled;
    _eventsStocksEnabled = settings.eventsStocksEnabled;
    _eventsIranEnabled = settings.eventsIranEnabled;
    _iranMarketsEnabledForNonPersian = settings.iranMarketsEnabledForNonPersian;
  }

  /// Localizes known fallback event IDs (`macro_fomc_rate`, `crypto_eth_upgrade`,
  /// `energy_eia_crude`, `stocks_nvda_earnings`) to [lang] so that even when offline
  /// or before a live language fetch completes, the widget event title follows the app language.
  static String localizeKnownEventTitle(
    String eventId,
    String rawTitle,
    String lang,
  ) {
    final code = lang.trim().toLowerCase();
    switch (eventId) {
      case 'macro_fomc_rate':
        switch (code) {
          case 'fa':
            return 'تصمیم نرخ بهره فدرال رزرو (FOMC)';
          case 'ar':
            return 'قرار سعر الفائدة الفيدرالي (FOMC)';
          case 'ckb':
            return 'بڕیاری نرخی سوودی فیدراڵ (FOMC)';
          case 'tr':
            return 'ABD Fed Faiz Kararı (FOMC)';
          case 'de':
            return 'US-Fed Zinsentscheidung (FOMC)';
          case 'fr':
            return 'Décision des taux de la Fed (FOMC)';
          case 'es':
            return 'Decisión de tipos de la Fed (FOMC)';
          case 'ru':
            return 'Решение ФРС США по ставке (FOMC)';
          case 'zh':
            return '美联储利率决议 (FOMC)';
          case 'en':
            return 'US Fed Interest Rate Decision (FOMC)';
          default:
            return rawTitle;
        }
      case 'crypto_eth_upgrade':
        switch (code) {
          case 'fa':
            return 'ارتقای شبکه و هاردفورک اتریوم';
          case 'ar':
            return 'ترقية شبكة إيثريوم';
          case 'ckb':
            return 'نوێکردنەوەی تۆڕی ئێثەریۆم';
          case 'tr':
            return 'Ethereum Ağ Güncellemesi';
          case 'de':
            return 'Ethereum-Netzwerk-Upgrade';
          case 'fr':
            return 'Mise à niveau du réseau Ethereum';
          case 'es':
            return 'Actualización de la red Ethereum';
          case 'ru':
            return 'Обновление сети Ethereum';
          case 'zh':
            return '以太坊网络升级与硬分叉';
          case 'en':
            return 'Ethereum Network Upgrade & Hard Fork';
          default:
            return rawTitle;
        }
      case 'energy_eia_crude':
        switch (code) {
          case 'fa':
            return 'گزارش ذخایر نفت خام آمریکا (EIA)';
          case 'ar':
            return 'تقرير مخزونات النفط الخام الأمريكية (EIA)';
          case 'ckb':
            return 'ڕاپۆرتی یەدەگی نەوتی خاوی ئەمریکا (EIA)';
          case 'tr':
            return 'EIA ABD Ham Petrol Stokları Raporu';
          case 'de':
            return 'EIA US-Rohöllagerbestände';
          case 'fr':
            return 'Stocks de pétrole brut EIA (USA)';
          case 'es':
            return 'Inventarios de petróleo crudo EIA (EE.UU.)';
          case 'ru':
            return 'Запасы сырой нефти в США (EIA)';
          case 'zh':
            return '美国EIA原油库存报告';
          case 'en':
            return 'EIA US Crude Oil Inventories Report';
          default:
            return rawTitle;
        }
      case 'stocks_nvda_earnings':
        switch (code) {
          case 'fa':
            return 'گزارش درآمد فصلی انویدیا (NVDA)';
          case 'ar':
            return 'تقرير أرباح إنفيديا الفصلية (NVDA)';
          case 'ckb':
            return 'ڕاپۆرتی داهاتی وەرزی انڤیدیا (NVDA)';
          case 'tr':
            return 'NVIDIA (NVDA) Çeyreklik Kazanç Raporu';
          case 'de':
            return 'NVIDIA (NVDA) Quartalszahlen';
          case 'fr':
            return 'Résultats trimestriels NVIDIA (NVDA)';
          case 'es':
            return 'Resultados trimestrales de NVIDIA (NVDA)';
          case 'ru':
            return 'Квартальный отчёт NVIDIA (NVDA)';
          case 'zh':
            return '英伟达 (NVDA) 季度财报发布';
          case 'en':
            return 'NVIDIA (NVDA) Quarterly Earnings Release';
          default:
            return rawTitle;
        }
      default:
        return rawTitle;
    }
  }

  /// Resolves the next [maxCount] upcoming market events (sorted by earliest `startUtc` > `nowSec`)
  /// for the Date Ticker Home Screen widget so Kotlin can dynamically select the nearest non-expired
  /// event and compute a live countdown on every widget render without any network requests.
  static List<Map<String, dynamic>> resolveUpcomingEventsForWidget({
    List<MarketEvent>? events,
    DateTime? nowUtc,
    bool? showBanner,
    bool? cryptoEnabled,
    bool? macroEnabled,
    bool? energyEnabled,
    bool? stocksEnabled,
    bool? iranEnabled,
    bool? iranMarketsForNonPersian,
    String? lang,
    int maxCount = 4,
  }) {
    if (!(showBanner ?? _showMarketEventsBanner)) {
      return const <Map<String, dynamic>>[];
    }

    final refUtc = (nowUtc ?? DateTime.now()).toUtc();
    final nowSec = refUtc.millisecondsSinceEpoch ~/ 1000;
    final effLang = (lang ?? _language).trim().toLowerCase();
    final showIran = effLang == 'fa' ||
        (iranMarketsForNonPersian ?? _iranMarketsEnabledForNonPersian);
    final effCrypto = cryptoEnabled ?? _eventsCryptoEnabled;
    final effMacro = macroEnabled ?? _eventsMacroEnabled;
    final effEnergy = energyEnabled ?? _eventsEnergyEnabled;
    final effStocks = stocksEnabled ?? _eventsStocksEnabled;
    final effIran = iranEnabled ?? _eventsIranEnabled;

    final source = events ??
        (MarketEventsService.instance.cachedEvents.isNotEmpty
            ? MarketEventsService.instance.cachedEvents
            : MarketEventsService.fallbackEvents);

    final candidates = <Map<String, dynamic>>[];
    for (final ev in source) {
      final rawTitle = ev.title.trim();
      if (rawTitle.isEmpty) continue;
      final title = localizeKnownEventTitle(ev.id, rawTitle, effLang);

      final bool allowed;
      switch (ev.category) {
        case 'crypto':
          allowed = effCrypto;
          break;
        case 'macro':
          allowed = effMacro;
          break;
        case 'energy':
          allowed = effEnergy;
          break;
        case 'stocks':
          allowed = effStocks;
          break;
        case 'iran':
          allowed = showIran && effIran;
          break;
        default:
          allowed = true;
      }
      if (!allowed) continue;

      final parsedDt = MarketEvent.tryParseTimeUtcString(ev.timeUtc, refUtc);
      final int? epochSec = ev.startUtc ??
          (parsedDt != null ? parsedDt.millisecondsSinceEpoch ~/ 1000 : null);
      if (epochSec == null || epochSec <= nowSec) continue;

      candidates.add({
        'id': ev.id,
        'title': title,
        'category': ev.category,
        'impact': ev.impact,
        'badgeColorHex': ev.badgeColorHex,
        'startUtc': epochSec,
      });
    }

    candidates.sort(
      (a, b) => (a['startUtc'] as int).compareTo(b['startUtc'] as int),
    );

    if (candidates.length > maxCount) {
      return candidates.sublist(0, maxCount);
    }
    return candidates;
  }

  static const Map<String, String> _conciseIranNames = {
    'USD_TMN': 'دلار آزاد',
    'EUR_TMN': 'یورو آزاد',
    'GBP_TMN': 'پوند انگلیس',
    'AED_TMN': 'درهم امارات',
    'AED_REMIT_DUB': 'حواله درهم دبی',
    'CNY_REMIT': 'حواله یوآن چین',
    'TRY_TMN': 'لیر ترکیه',
    'CAD_TMN': 'دلار کانادا',
    'AUD_TMN': 'دلار استرالیا',
    'CNY_TMN': 'یوآن چین',
    'CHF_TMN': 'فرانک سوئیس',
    'SAR_TMN': 'ریال عربستان',
    'KWD_TMN': 'دینار کویت',
    'BHD_TMN': 'دینار بحرین',
    'OMR_TMN': 'ریال عمان',
    'QAR_TMN': 'ریال قطر',
    'IQD_TMN': 'دینار عراق',
    'JPY_TMN': 'ین ژاپن',
    'RUB_TMN': 'روبل روسیه',
    'AZN_TMN': 'منات آذربایجان',
    'AMD_TMN': 'درام ارمنستان',
    'GEL_TMN': 'لاری گرجستان',
    'AFN_TMN': 'افغانی افغانستان',
    'PKR_TMN': 'روپیه پاکستان',
    'INR_TMN': 'روپیه هند',
    'MYR_TMN': 'رینگیت مالزی',
    'THB_TMN': 'بات تایلند',
    'SGD_TMN': 'دلار سنگاپور',
    'HKD_TMN': 'دلار هنگ‌کنگ',
    'SEK_TMN': 'کرون سوئد',
    'NOK_TMN': 'کرون نروژ',
    'DKK_TMN': 'کرون دانمارک',
    'SYP_TMN': 'لیر سوریه',
    'GERAM18': 'طلای ۱۸ عیار',
    'GERAM24': 'طلای ۲۴ عیار (محاسبه‌ای)',
    'MESGHAL': 'مثقال طلا',
    'MITHQAL': 'مثقال طلا',
    'GOLD_USED': 'طلای دست دوم (محاسبه‌ای)',
    'GOLD_MELTED': 'آبشده نقدی',
    'COIN_EMAMI': 'سکه امامی',
    'SEKE_EMAMI': 'سکه امامی',
    'COIN_BAHAR': 'سکه بهار آزادی',
    'SEKE_BAHAR': 'سکه بهار آزادی',
    'COIN_HALF': 'نیم سکه',
    'SEKE_NIM': 'نیم سکه',
    'COIN_QUARTER': 'ربع سکه',
    'SEKE_ROB': 'ربع سکه',
    'COIN_GRAM': 'سکه گرمی',
    'SEKE_GERAMI': 'سکه گرمی',
    'USDT_TABDEAL': 'تتر تبدیل',
    'USDT_KIFPOOL': 'تتر کیف پول من',
    'GOLD_TABDEAL': 'پکس گلد تبدیل',
    'XAUT_TABDEAL': 'تتر گلد تبدیل',
    'GOLD_KIFPOOL': 'پکس گلد کیف پول من',
    'XAUT_KIFPOOL': 'تتر گلد کیف پول من',
  };

  /// Determines whether an AlertRule belongs to the Iranian Bourse (TSETMC, priced in Rials).
  static bool isBourseRule(AlertRule rule) {
    final ex = rule.exchangeId.toLowerCase().trim();
    final counter = rule.counterCurrency.toUpperCase().trim();
    final explicitToman = counter == 'TMN' ||
        counter == 'IRT' ||
        rule.counterCurrency.contains('تومان');
    if (ex == 'tsetmc' || ex == 'iran_bourse') {
      return true;
    }
    if (counter == 'IRR' || rule.counterCurrency.contains('ریال')) {
      return true;
    }
    if (ex == 'tse' && !explicitToman) {
      return true;
    }
    return false;
  }

  /// Determines whether an AlertRule belongs to the Iranian domestic/crypto/bourse ecosystem.
  static bool isIranMarketRule(AlertRule rule) {
    if (isBourseRule(rule)) return true;
    final ex = rule.exchangeId.toLowerCase().trim();
    if (ex == 'iran_market' ||
        ex == 'iran_domestic' ||
        ex == 'iran_bourse' ||
        ex == 'tsetmc' ||
        ex == 'tse' ||
        ex == 'tabdeal' ||
        ex == 'kifpool') {
      return true;
    }
    final symUpper = rule.marketSymbol.toUpperCase().trim();
    final baseUpper = rule.baseCurrency.toUpperCase().trim();
    if (_conciseIranNames.containsKey(symUpper) ||
        _conciseIranNames.containsKey(baseUpper)) {
      return true;
    }
    final counter = rule.counterCurrency.toUpperCase().trim();
    return counter == 'TMN' ||
        counter == 'IRT' ||
        counter == 'IRR' ||
        rule.counterCurrency.contains('تومان') ||
        rule.counterCurrency.contains('ریال');
  }

  static const Set<String> _cryptoMacroSymbols = {
    'TOTAL',
    'TOTAL2',
    'TOTAL3',
    'BTC.D',
    'USDT.D',
    'ETH.D',
    'CRYPTO_FGI',
  };

  static const Set<String> _globalGoldFxSymbols = {
    'GOLD',
    'GC=F',
    'SILVER',
    'SI=F',
    'XAUUSD',
    'XAGUSD',
    'XAU',
    'XAG',
    'XAU_USD',
    'XAG_USD',
    'PLATINUM',
    'PL=F',
    'PALLADIUM',
    'PA=F',
    'DXY',
    'DX-Y.NYB',
    'EURUSD',
    'GBPUSD',
    'USDJPY',
    'USDCHF',
    'USDCAD',
    'AUDUSD',
    'NZDUSD',
    'EURGBP',
    'EURJPY',
    'GBPJPY',
    'USDTRY',
    'USDAED',
  };

  /// Returns whether [rule] is currently active and waiting (excludes paused & one-shot triggered alerts).
  static bool isTrulyActiveRule(AlertRule rule) {
    final isPermanentRecurring =
        (rule.conditionType == AlertConditionType.percentChange &&
            rule.direction == AlertDirection.bothSides) ||
        (rule.conditionType == AlertConditionType.absolutePriceChange &&
            rule.triggerMode == TriggerMode.recurring);
    final isTriggeredOneShot = !isPermanentRecurring && rule.isTriggered;
    final isPaused = !isPermanentRecurring && !rule.isActive && !rule.isTriggered;
    return rule.isActive && !isTriggeredOneShot && !isPaused;
  }

  /// Classifies any [AlertRule] into one of the 4 Home Widget markets
  /// ('crypto', 'us_stocks', 'tehran_bourse', 'gold_fx') without network calls.
  static String resolveMarketGroup(AlertRule rule) {
    final ex = rule.exchangeId.toLowerCase().trim();
    final symUpper = rule.marketSymbol.toUpperCase().trim();
    final baseUpper = rule.baseCurrency.toUpperCase().trim();

    if (isBourseRule(rule)) {
      return marketTehranBourse;
    }

    if (ex == 'iran_market' || ex == 'iran_domestic') {
      if (symUpper == 'TEDPIX' ||
          symUpper == 'TEDPIX_EQUAL' ||
          symUpper == 'IFX' ||
          baseUpper == 'TEDPIX' ||
          baseUpper == 'TEDPIX_EQUAL' ||
          baseUpper == 'IFX') {
        return marketTehranBourse;
      }
      String? cat;
      for (final asset in IranDomesticExchange.predefinedAssets) {
        final code = (asset['symbol']?.toString() ?? '').toUpperCase();
        if (code == symUpper || code == baseUpper) {
          cat = asset['cat']?.toString();
          break;
        }
      }
      if (cat == 'GoldFunds' ||
          cat == 'LeveragedFunds' ||
          cat == 'IndexFunds' ||
          cat == 'TopStocks' ||
          cat == 'Bourse') {
        return marketTehranBourse;
      }
      if (cat == 'Tether') {
        return marketCrypto;
      }
      if (cat == 'Gold' ||
          cat == 'Coins' ||
          cat == 'DigitalGold' ||
          cat == 'Currencies') {
        return marketGoldFx;
      }
      if (symUpper.startsWith('USDT_') || baseUpper.startsWith('USDT_')) {
        return marketCrypto;
      }
      if (symUpper.startsWith('GERAM') ||
          symUpper.startsWith('MESGHAL') ||
          symUpper.startsWith('MITHQAL') ||
          symUpper.startsWith('GOLD_') ||
          symUpper.startsWith('COIN_') ||
          symUpper.startsWith('SEKE_') ||
          symUpper.startsWith('XAUT_') ||
          symUpper.endsWith('_TMN') ||
          symUpper.contains('_REMIT') ||
          symUpper == 'CNY_REMIT') {
        return marketGoldFx;
      }
      return marketGoldFx;
    }

    if (ex == 'forex' || ex == 'metals' || ex == 'commodities') {
      return marketGoldFx;
    }

    if (ex == 'tabdeal' || ex == 'kifpool') {
      if (baseUpper == 'PAXG' ||
          baseUpper == 'XAUT' ||
          symUpper.startsWith('GOLD_') ||
          symUpper.startsWith('XAUT_')) {
        return marketGoldFx;
      }
      return marketCrypto;
    }

    if (_cryptoMacroSymbols.contains(symUpper) ||
        _cryptoMacroSymbols.contains(baseUpper)) {
      return marketCrypto;
    }

    if (ex == 'global_stocks' ||
        ex == 'stocks' ||
        ex == 'wallstreet' ||
        ex == 'yahoo' ||
        ex == 'macro' ||
        ex == 'bonds') {
      if (_globalGoldFxSymbols.contains(symUpper) ||
          _globalGoldFxSymbols.contains(baseUpper) ||
          symUpper.endsWith('=X') ||
          baseUpper.endsWith('=X')) {
        return marketGoldFx;
      }
      for (final item in CatalogSyncService.instance.items) {
        final itemId = item.id.toUpperCase().trim();
        final itemSym = item.symbol.toUpperCase().trim();
        if (itemId == symUpper ||
            itemSym == symUpper ||
            itemId == baseUpper ||
            itemSym == baseUpper) {
          if (item.category == 'forex') {
            return marketGoldFx;
          }
          if (item.category == 'commodity' &&
              (itemId.contains('GOLD') ||
                  itemId.contains('SILVER') ||
                  itemId.contains('XAU') ||
                  itemId.contains('XAG') ||
                  itemId.contains('PLATINUM') ||
                  itemId.contains('PALLADIUM'))) {
            return marketGoldFx;
          }
          break;
        }
      }
      return marketUsStocks;
    }

    return marketCrypto;
  }

  /// Resolves a crisp, human-readable Persian title for Iranian market assets
  /// and clean English pair format for global crypto & international markets.
  static String resolveReadableSymbolTitle(AlertRule rule) {
    final symUpper = rule.marketSymbol.toUpperCase().trim();
    final baseUpper = rule.baseCurrency.toUpperCase().trim();
    final ex = rule.exchangeId.toLowerCase().trim();

    if (_conciseIranNames.containsKey(symUpper)) {
      return _conciseIranNames[symUpper]!;
    }
    if (_conciseIranNames.containsKey(baseUpper)) {
      return _conciseIranNames[baseUpper]!;
    }

    if (ex == 'tsetmc' || ex == 'iran_bourse' || ex == 'tse') {
      final base = rule.baseCurrency.trim();
      if (base.isNotEmpty) return base;
      return rule.marketSymbol.trim();
    }

    for (final asset in IranDomesticExchange.predefinedAssets) {
      final code = (asset['symbol']?.toString() ?? '').toUpperCase();
      if (code.isNotEmpty && (code == symUpper || code == baseUpper)) {
        final nameFa = (asset['nameFa']?.toString() ?? '').trim();
        if (nameFa.isNotEmpty) {
          return nameFa
              .replaceAll('(بازار آزاد)', '')
              .replaceAll('(اسکناس بازار آزاد)', '')
              .replaceAll('(هر گرم)', '')
              .trim();
        }
      }
    }

    if (ex == 'tabdeal') {
      if (baseUpper == 'USDT') return 'تتر تبدیل';
      if (baseUpper == 'PAXG') return 'پکس گلد تبدیل';
      if (baseUpper == 'XAUT') return 'تتر گلد تبدیل';
      final counterLabel = (rule.counterCurrency.toUpperCase() == 'IRT' ||
              rule.counterCurrency.toUpperCase() == 'TMN' ||
              rule.counterCurrency.contains('تومان'))
          ? 'تومان'
          : rule.counterCurrency.toUpperCase();
      return '$baseUpper / $counterLabel';
    }

    if (ex == 'kifpool') {
      if (baseUpper == 'USDT') return 'تتر کیف پول من';
      if (baseUpper == 'PAXG') return 'پکس گلد کیف پول من';
      if (baseUpper == 'XAUT') return 'تتر گلد کیف پول من';
      final counterLabel = (rule.counterCurrency.toUpperCase() == 'IRT' ||
              rule.counterCurrency.toUpperCase() == 'TMN' ||
              rule.counterCurrency.contains('تومان'))
          ? 'تومان'
          : rule.counterCurrency.toUpperCase();
      return '$baseUpper / $counterLabel';
    }

    final base = rule.baseCurrency.trim();
    final rawCounter = rule.counterCurrency.trim();
    final counter = rawCounter.toUpperCase();
    final isPersianBase = RegExp(r'[\u0600-\u06FF]').hasMatch(base);
    if (counter.isEmpty ||
        counter == base.toUpperCase() ||
        ex == 'global_stocks' ||
        ex == 'macro' ||
        ex == 'iran_market' ||
        ex == 'iran_domestic' ||
        isBourseRule(rule) ||
        isPersianBase ||
        counter == 'IRR' ||
        counter == 'RLS' ||
        counter == 'TMN' ||
        counter == 'IRT' ||
        rawCounter.contains('ریال') ||
        rawCounter.contains('تومان')) {
      return base.isNotEmpty ? base : rule.marketSymbol.trim();
    }
    return '$base/$counter';
  }

  /// Resolves the concise exchange/market source tag shown inline next to symbol on Line 1.
  static String resolveSourceLabel(AlertRule rule) {
    final baseLabel = resolveBaseSourceLabel(rule);
    if (rule.serverMarketOpen == false && isIranMarketRule(rule)) {
      return '$baseLabel (بسته)';
    }
    return baseLabel;
  }

  /// Base exchange/market source name without open/closed status suffix.
  static String resolveBaseSourceLabel(AlertRule rule) {
    final ex = rule.exchangeId.toLowerCase().trim();
    final symUpper = rule.marketSymbol.toUpperCase().trim();
    final baseUpper = rule.baseCurrency.toUpperCase().trim();

    if (symUpper.endsWith('_TABDEAL') ||
        baseUpper.endsWith('_TABDEAL') ||
        ex == 'tabdeal') {
      return 'تبدیل';
    }
    if (symUpper.endsWith('_KIFPOOL') ||
        baseUpper.endsWith('_KIFPOOL') ||
        ex == 'kifpool') {
      return 'کیف پول من';
    }
    if (ex == 'tsetmc' || ex == 'iran_bourse' || ex == 'tse') {
      return 'بورس تهران';
    }
    if (ex == 'iran_market' || ex == 'iran_domestic') {
      String? cat;
      for (final asset in IranDomesticExchange.predefinedAssets) {
        final code = (asset['symbol']?.toString() ?? '').toUpperCase();
        if (code == symUpper || code == baseUpper) {
          cat = asset['cat']?.toString();
          break;
        }
      }
      if (cat == 'GoldFunds' ||
          cat == 'LeveragedFunds' ||
          cat == 'IndexFunds' ||
          cat == 'TopStocks') {
        return 'بورس تهران';
      }
      return 'بازار آزاد';
    }

    switch (ex) {
      case 'binance':
        return 'Binance';
      case 'kucoin':
        return 'KuCoin';
      case 'bybit':
        return 'Bybit';
      case 'okx':
        return 'OKX';
      case 'mexc':
        return 'MEXC';
      case 'gateio':
        return 'Gate.io';
      case 'bitget':
        return 'Bitget';
      case 'bingx':
        return 'BingX';
      case 'coinbase':
        return 'Coinbase';
      case 'kraken':
        return 'Kraken';
      case 'lbank':
        return 'LBank';
      case 'xt':
        return 'XT.com';
      case 'toobit':
        return 'Toobit';
      case 'ourbit':
        return 'Ourbit';
      case 'kcex':
        return 'KCEX';
      case 'global_stocks':
        return 'Wall St';
      case 'forex':
        return 'Forex';
      case 'macro':
        return 'Macro';
      default:
        return ex.isNotEmpty
            ? '${ex[0].toUpperCase()}${ex.substring(1)}'
            : 'Market';
    }
  }

  /// Formats share volume concisely for Bourse volume & queue alerts.
  static String formatCompactVolume(double volume, {bool isIran = true}) {
    final unit = isIran ? 'سهم' : 'sh';
    final absVal = volume.abs();
    if (absVal >= 1e9) {
      return '${(volume / 1e9).toStringAsFixed(1)}B $unit';
    }
    if (absVal >= 1e6) {
      return '${(volume / 1e6).toStringAsFixed(1)}M $unit';
    }
    if (absVal >= 1e3) {
      return '${(volume / 1e3).toStringAsFixed(1)}K $unit';
    }
    return '${NumberFormat('#,###', 'en_US').format(volume.round())} $unit';
  }

  /// Resolves the clean target condition text shown on Line 2.
  static String resolveTargetText(
    AlertRule rule,
    bool isIran, {
    bool isBourse = false,
    bool? persianDigits,
  }) {
    final useFaDigits = persianDigits ?? _persianPriceDigits;
    switch (rule.conditionType) {
      case AlertConditionType.priceThreshold:
        if (rule.direction == AlertDirection.bothSides &&
            rule.upperTargetPrice != null &&
            rule.lowerTargetPrice != null) {
          final upStr = _formatCompactTarget(
            rule.upperTargetPrice!,
            rule.counterCurrency,
            isIran,
            isBourse: isBourse,
            persianDigits: useFaDigits,
          );
          final lowStr = _formatCompactTarget(
            rule.lowerTargetPrice!,
            rule.counterCurrency,
            isIran,
            isBourse: isBourse,
            persianDigits: useFaDigits,
          );
          return isIran
              ? 'هدف: ▲$upStr / ▼$lowStr'
              : 'Target: ▲$upStr / ▼$lowStr';
        }
        final tp = rule.targetPrice ??
            rule.upperTargetPrice ??
            rule.lowerTargetPrice ??
            0.0;
        if (tp > 0) {
          final tpStr = _formatCompactTarget(
            tp,
            rule.counterCurrency,
            isIran,
            isBourse: isBourse,
            persianDigits: useFaDigits,
          );
          final dirArrow = rule.direction == AlertDirection.below ? '▼' : '▲';
          return isIran ? 'هدف: $dirArrow $tpStr' : 'Target: $dirArrow $tpStr';
        }
        return isIran ? 'آلارم قیمت' : 'Price Alert';
      case AlertConditionType.percentChange:
        final pct = rule.percent ?? 0.0;
        if (pct > 0) {
          final dirPrefix = rule.direction == AlertDirection.bothSides
              ? '±'
              : (rule.direction == AlertDirection.below ? '-' : '+');
          final pctStr = FormatUtils.localizeNumericDisplay(
            '${pct.toStringAsFixed(1)}%',
            persianDigits: useFaDigits,
          );
          return isIran
              ? 'هدف نوسان: $dirPrefix$pctStr'
              : 'Target: $dirPrefix$pctStr';
        }
        return isIran ? 'نوسان درصدی' : 'Percent Alert';
      case AlertConditionType.absolutePriceChange:
        final delta = rule.deltaAbsolute ?? 0.0;
        if (delta > 0) {
          final dirPrefix = rule.direction == AlertDirection.bothSides
              ? '±'
              : (rule.direction == AlertDirection.below ? '-' : '+');
          final dStr = _formatCompactTarget(
            delta,
            rule.counterCurrency,
            isIran,
            isBourse: isBourse,
            persianDigits: useFaDigits,
          );
          return isIran ? 'نوسان هدف: $dirPrefix$dStr' : 'Delta: $dirPrefix$dStr';
        }
        return isIran ? 'تغییر قیمتی' : 'Price Change';
      case AlertConditionType.queueBuy:
        final minVol = rule.minQueueVolume ?? 0.0;
        if (minVol > 0) {
          final vStr = formatCompactVolume(minVol, isIran: isIran);
          return isIran ? 'صف خرید ≥ $vStr' : 'Buy Queue ≥ $vStr';
        }
        return isIran ? 'هشدار صف خرید' : 'Buy Queue';
      case AlertConditionType.queueSell:
        final minVol = rule.minQueueVolume ?? 0.0;
        if (minVol > 0) {
          final vStr = formatCompactVolume(minVol, isIran: isIran);
          return isIran ? 'صف فروش ≥ $vStr' : 'Sell Queue ≥ $vStr';
        }
        return isIran ? 'هشدار صف فروش' : 'Sell Queue';
      case AlertConditionType.volumeAbove:
        final targetVol = rule.targetPrice ?? 0.0;
        if (targetVol > 0) {
          final vStr = formatCompactVolume(targetVol, isIran: isIran);
          return isIran ? 'حجم هدف: $vStr' : 'Vol Target: $vStr';
        }
        return isIran ? 'هشدار حجم معاملات' : 'Volume Surge';
      case AlertConditionType.volumeChange:
        return isIran ? 'هشدار حجم معاملات' : 'Volume Surge';
    }
  }

  /// Compact price formatting for widget cards:
  /// - Iran Bourse (`tsetmc` / IRR): strictly Rials (`ریال`) — never Toman!
  /// - Iran Domestic (`iran_market` / TMN / IRT): compact Toman (`ت`).
  /// - Global markets: matches Watchlist `FormatUtils.formatPrice`.
  static String formatWidgetPrice(
    double price,
    String counterCurrency,
    bool isIran, {
    bool isBourse = false,
    bool? persianDigits,
  }) {
    if (price <= 0) return '—';
    final useFaDigits = persianDigits ?? _persianPriceDigits;
    final upper = counterCurrency.toUpperCase().trim();
    final explicitToman =
        upper == 'TMN' || upper == 'IRT' || counterCurrency.contains('تومان');
    final isRial = !explicitToman &&
        (isBourse || upper == 'IRR' || counterCurrency.contains('ریال'));
    if (isRial) {
      return FormatUtils.localizeNumericDisplay(
        '${NumberFormat('#,###', 'en_US').format(price.round())} ریال',
        persianDigits: useFaDigits,
      );
    }
    final isToman = isIran || explicitToman;
    if (isToman) {
      return FormatUtils.localizeNumericDisplay(
        '${NumberFormat('#,###', 'en_US').format(price.round())} ت',
        persianDigits: useFaDigits,
      );
    }
    return FormatUtils.formatPrice(
      price,
      currencySymbol: counterCurrency,
      lang: 'en',
      persianDigits: useFaDigits,
    );
  }

  static String _formatCompactTarget(
    double value,
    String counterCurrency,
    bool isIran, {
    bool isBourse = false,
    bool? persianDigits,
  }) {
    final useFaDigits = persianDigits ?? _persianPriceDigits;
    final upper = counterCurrency.toUpperCase().trim();
    final explicitToman =
        upper == 'TMN' || upper == 'IRT' || counterCurrency.contains('تومان');
    final isRial = !explicitToman &&
        (isBourse || upper == 'IRR' || counterCurrency.contains('ریال'));
    if (isRial) {
      return FormatUtils.localizeNumericDisplay(
        '${NumberFormat('#,###', 'en_US').format(value.round())} ریال',
        persianDigits: useFaDigits,
      );
    }
    final isToman = isIran || explicitToman;
    if (isToman) {
      return FormatUtils.localizeNumericDisplay(
        '${NumberFormat('#,###', 'en_US').format(value.round())} ت',
        persianDigits: useFaDigits,
      );
    }
    final prefix = (upper == 'USD' || upper == 'USDT' || upper == 'USDC')
        ? '\$'
        : '';
    final String raw;
    if (value >= 1000) {
      raw = '$prefix${NumberFormat('#,##0.##', 'en_US').format(value)}';
    } else if (value >= 1) {
      raw = '$prefix${NumberFormat('#,##0.####', 'en_US').format(value)}';
    } else {
      raw = '$prefix${value.toStringAsFixed(5)}';
    }
    return FormatUtils.localizeNumericDisplay(raw, persianDigits: useFaDigits);
  }

  /// Computes progress toward target (0..100) using the exact same formula as
  /// `WatchlistPage`'s `computeTargetProgressState(rule)` so the progress bar
  /// is 100% consistent between the app and the Android Home Widget.
  static int computeTargetProximity(AlertRule rule) {
    if (rule.conditionType == AlertConditionType.volumeAbove) {
      final targetVol = rule.targetPrice;
      final curVol = rule.currentVolume;
      if (targetVol == null || targetVol <= 0 || curVol == null || curVol <= 0) {
        return 0;
      }
      return ((curVol / targetVol).clamp(0.0, 1.0) * 100.0).round();
    }

    if (rule.conditionType == AlertConditionType.queueBuy ||
        rule.conditionType == AlertConditionType.queueSell) {
      return 0;
    }

    if (rule.conditionType == AlertConditionType.volumeChange) {
      return 50;
    }

    final displayPrice = rule.currentDisplayPrice;
    final basePrice = rule.basePrice;
    if (displayPrice == null ||
        displayPrice <= 0 ||
        basePrice == null ||
        basePrice <= 0) {
      return 0;
    }

    double progress = 0.0;

    switch (rule.conditionType) {
      case AlertConditionType.priceThreshold:
        if (rule.direction == AlertDirection.bothSides) {
          final upper = rule.upperTargetPrice;
          final lower = rule.lowerTargetPrice;
          if (displayPrice > basePrice) {
            if (upper != null && upper > basePrice) {
              progress = (displayPrice - basePrice) / (upper - basePrice);
            } else if (upper != null && upper > 0) {
              progress = (displayPrice - basePrice) / upper;
            }
          } else if (displayPrice < basePrice) {
            if (lower != null && lower < basePrice && basePrice > lower) {
              progress = (basePrice - displayPrice) / (basePrice - lower);
            } else if (lower != null && lower > 0) {
              progress = (basePrice - displayPrice) / basePrice;
            }
          }
        } else if (rule.direction == AlertDirection.above) {
          final target = rule.targetPrice ?? rule.upperTargetPrice ?? 0.0;
          if (displayPrice > basePrice) {
            if (target > basePrice) {
              progress = (displayPrice - basePrice) / (target - basePrice);
            } else if (target > 0) {
              progress = displayPrice / target;
            }
          }
        } else if (rule.direction == AlertDirection.below) {
          final target = rule.targetPrice ?? rule.lowerTargetPrice ?? 0.0;
          if (displayPrice < basePrice) {
            if (basePrice > target && target > 0) {
              progress = (basePrice - displayPrice) / (basePrice - target);
            } else if (basePrice > 0) {
              progress = (basePrice - displayPrice) / basePrice;
            }
          }
        }
        break;

      case AlertConditionType.percentChange:
        final targetPct = rule.percent ?? 0.0;
        final actualPct = ((displayPrice - basePrice) / basePrice) * 100.0;
        if (targetPct > 0) {
          if (rule.direction == AlertDirection.above && actualPct > 0) {
            progress = actualPct / targetPct;
          } else if (rule.direction == AlertDirection.below && actualPct < 0) {
            progress = actualPct.abs() / targetPct;
          } else if (rule.direction == AlertDirection.bothSides &&
              actualPct != 0) {
            progress = actualPct.abs() / targetPct;
          }
        }
        break;

      case AlertConditionType.absolutePriceChange:
        final delta = rule.deltaAbsolute ?? 0.0;
        final diff = displayPrice - basePrice;
        if (delta > 0) {
          if (rule.direction == AlertDirection.above && diff > 0) {
            progress = diff / delta;
          } else if (rule.direction == AlertDirection.below && diff < 0) {
            progress = diff.abs() / delta;
          } else if (rule.direction == AlertDirection.bothSides && diff != 0) {
            progress = diff.abs() / delta;
          }
        }
        break;

      case AlertConditionType.volumeChange:
      case AlertConditionType.volumeAbove:
      case AlertConditionType.queueBuy:
      case AlertConditionType.queueSell:
        break;
    }

    return (progress.clamp(0.0, 1.0) * 100.0).round();
  }

  /// Computes the complete presentation view model for a single alert row
  /// (100% consistent across WatchlistPage, Native Android AppWidget, Kotlin background refresh, and In-App Preview).
  static WidgetAlertItemViewModel computeRowViewModel(
    AlertRule rule, {
    bool? persianDigits,
  }) {
    final useFaDigits = persianDigits ?? _persianPriceDigits;
    final isBourse = isBourseRule(rule);
    final isIran = isIranMarketRule(rule);
    final symbolTitle = resolveReadableSymbolTitle(rule);
    final sourceLabel = resolveSourceLabel(rule);
    final targetText = resolveTargetText(
      rule,
      isIran,
      isBourse: isBourse,
      persianDigits: useFaDigits,
    );
    final subtitle = '$sourceLabel • $targetText';

    final currentPrice = rule.currentDisplayPrice ?? 0.0;
    final formattedPrice = formatWidgetPrice(
      currentPrice,
      rule.pair.counterCurrency,
      isIran,
      isBourse: isBourse,
      persianDigits: useFaDigits,
    );

    final isPermanentRecurring =
        (rule.conditionType == AlertConditionType.percentChange &&
            rule.direction == AlertDirection.bothSides) ||
        (rule.conditionType == AlertConditionType.absolutePriceChange &&
            rule.triggerMode == TriggerMode.recurring);
    final isTriggeredOneShot = !isPermanentRecurring && rule.isTriggered;
    final isPaused = !isPermanentRecurring && !rule.isActive && !rule.isTriggered;
    final isDone = isTriggeredOneShot || isPaused;

    String badgeText;
    bool isPositive = false;
    bool isNegative = false;
    bool isNeutral = false;
    bool isNearTarget = false;
    int proximity;

    final base = rule.basePrice ?? 0.0;

    if (isTriggeredOneShot) {
      badgeText = isIran ? '🔔 فعال شد' : '🔔 Triggered';
      isPositive = true;
      proximity = 100;
    } else if (isPaused) {
      badgeText = isIran ? '⏸ متوقف' : '⏸ Paused';
      isNeutral = true;
      proximity = 0;
    } else {
      proximity = computeTargetProximity(rule);
      isNearTarget = proximity >= 85;

      if (rule.conditionType == AlertConditionType.volumeAbove &&
          (rule.currentVolume ?? 0.0) > 0) {
        final volText = formatCompactVolume(rule.currentVolume!, isIran: isIran);
        badgeText = isNearTarget ? '🔥 $volText' : volText;
        isPositive = true;
      } else {
        // Exact same baseline % change formula as WatchlistPage (line 767):
        // ((currentDisplayPrice - basePrice) / basePrice) * 100
        double? changePct;
        if (currentPrice > 0 && base > 0) {
          changePct = ((currentPrice - base) / base) * 100.0;
        }

        if (changePct == null || changePct.abs() < 0.005) {
          isNeutral = true;
          final zeroPct = FormatUtils.localizeNumericDisplay(
            '• 0.00%',
            persianDigits: useFaDigits,
          );
          badgeText = isNearTarget ? '🔥 $zeroPct' : zeroPct;
        } else if (changePct > 0) {
          isPositive = true;
          final pctCore = FormatUtils.localizeNumericDisplay(
            '+${changePct.toStringAsFixed(2)}% ▲',
            persianDigits: useFaDigits,
          );
          badgeText = isNearTarget ? '🔥 $pctCore' : pctCore;
        } else {
          isNegative = true;
          final pctCore = FormatUtils.localizeNumericDisplay(
            '${changePct.toStringAsFixed(2)}% ▼',
            persianDigits: useFaDigits,
          );
          badgeText = isNearTarget ? '🔥 $pctCore' : pctCore;
        }
      }
    }

    return WidgetAlertItemViewModel(
      symbolTitle: symbolTitle,
      sourceLabel: sourceLabel,
      targetText: targetText,
      subtitle: subtitle,
      formattedPrice: formattedPrice,
      badgeText: badgeText,
      isPositive: isPositive,
      isNegative: isNegative,
      isNeutral: isNeutral,
      isDone: isDone,
      isNearTarget: isNearTarget,
      isIranAsset: isIran,
      isBourseAsset: isBourse,
      proximity: proximity,
    );
  }

  /// Sync list of rules to native Android AppWidget
  static Future<void> syncAlerts(
    List<AlertRule> rules, {
    AppThemePalette? themePalette,
    SubscriptionTier? subscriptionTier,
    bool? enforcePlanOverride,
    bool? persianDigits,
    String? lang,
    String? calendarPref,
    int? hijriOffsetDays,
    bool? showSecondaryCalendars,
    bool? showDateTime,
    bool themeOnly = false,
  }) async {
    try {
      if (!themeOnly) {
        _cachedRules = rules;
      }
      final bool themeExplicit = themePalette != null;
      if (themePalette != null) {
        _isDarkTheme = isDarkPalette(themePalette);
      }
      final bool planExplicit = subscriptionTier != null;
      if (subscriptionTier != null) {
        _isWidgetLocked = isWidgetLockedForTier(
          subscriptionTier,
          enforceOverride: enforcePlanOverride,
        );
      }
      final bool digitsExplicit = persianDigits != null;
      if (persianDigits != null) {
        _persianPriceDigits = persianDigits;
      }
      final bool calendarExplicit = calendarPref != null;
      if (calendarPref != null) {
        _calendarPref = PersistentNotificationText.sanitizePref(calendarPref);
      }
      final bool hijriOffsetExplicit = hijriOffsetDays != null;
      if (hijriOffsetDays != null) {
        _hijriOffsetDays = hijriOffsetDays.clamp(-1, 1).toInt();
      }
      final bool showSecondaryCalendarsExplicit = showSecondaryCalendars != null;
      if (showSecondaryCalendars != null) {
        _showSecondaryCalendars = showSecondaryCalendars;
      }
      final bool showDateTimeExplicit = showDateTime != null;
      if (showDateTime != null) {
        _showDateTime = showDateTime;
      }
      final bool langExplicit = lang != null && lang.trim().isNotEmpty;
      if (langExplicit) {
        _language = lang.trim();
      }

      final items = rules.map((rule) {
        final vm = computeRowViewModel(rule, persianDigits: _persianPriceDigits);
        final isBourse = vm.isBourseAsset;
        final isPermanentRecurring =
            (rule.conditionType == AlertConditionType.percentChange &&
                rule.direction == AlertDirection.bothSides) ||
            (rule.conditionType == AlertConditionType.absolutePriceChange &&
                rule.triggerMode == TriggerMode.recurring);
        final isTriggeredOneShot = !isPermanentRecurring && rule.isTriggered;
        final isPaused =
            !isPermanentRecurring && !rule.isActive && !rule.isTriggered;
        final isTrulyActive = rule.isActive && !isTriggeredOneShot && !isPaused;
        final marketGroup = resolveMarketGroup(rule);
        final effTarget = rule.targetPrice ??
            rule.upperTargetPrice ??
            rule.lowerTargetPrice ??
            0.0;
        final rawSym = rule.marketSymbol.trim().isNotEmpty
            ? rule.marketSymbol.trim()
            : rule.baseCurrency.trim();
        final resolvedCurrency = rule.pair.counterCurrency.trim().isNotEmpty
            ? rule.pair.counterCurrency.trim()
            : (isBourse ? 'IRR' : (vm.isIranAsset ? 'TMN' : 'USDT'));

        return {
          'symbol': vm.symbolTitle,
          'sourceLabel': vm.sourceLabel,
          'baseSourceLabel': resolveBaseSourceLabel(rule),
          'targetText': vm.targetText,
          'subtitle': vm.subtitle,
          'price': vm.formattedPrice,
          'badge': vm.badgeText,
          'isPositive': vm.isPositive,
          'isNegative': vm.isNegative,
          'isNeutral': vm.isNeutral,
          'isDone': vm.isDone,
          'isTriggered': isTriggeredOneShot,
          'isPaused': isPaused,
          'isTrulyActive': isTrulyActive,
          'marketGroup': marketGroup,
          'isNearTarget': vm.isNearTarget,
          'isIranAsset': vm.isIranAsset,
          'isBourseAsset': isBourse,
          'proximity': vm.proximity,
          'isActive': rule.isActive,
          // Full metadata for accurate parallel background refresh & closed-market guard in Kotlin
          'exchangeId': rule.exchangeId,
          'rawSymbol': rawSym,
          'basePrice': rule.basePrice ?? 0.0,
          'targetPrice': effTarget,
          'upperTargetPrice': rule.upperTargetPrice ?? 0.0,
          'lowerTargetPrice': rule.lowerTargetPrice ?? 0.0,
          'deltaAbsolute': rule.deltaAbsolute ?? 0.0,
          'currentVolume': rule.currentVolume ?? 0.0,
          'conditionType': rule.conditionType.name,
          'direction': rule.direction.name,
          'percent': rule.percent ?? 0.0,
          'counterCurrency': resolvedCurrency,
          'checkIntervalSeconds': rule.checkIntervalSeconds,
          'lastCheckedEpochMs': rule.lastCheckedAt?.millisecondsSinceEpoch ?? 0,
          'marketOpen': rule.serverMarketOpen ?? true,
        };
      }).toList();

      final activeCount = rules.where(isTrulyActiveRule).length;
      final hitCount = rules.where((r) => !isTrulyActiveRule(r)).length;
      final timeNow = DateFormat('HH:mm').format(DateTime.now());
      final subtitle = hitCount > 0
          ? '$activeCount فعال • $hitCount زده‌شده • $timeNow'
          : '$activeCount آلارم فعال • بروزرسانی $timeNow';

      final payload = {
        'activeCount': activeCount,
        'hitCount': hitCount,
        'title': 'ANI PriceAlert',
        'subtitle': subtitle,
        'refreshText': '⟳ بروزرسانی',
        'lastUpdated': timeNow,
        'lastRefreshEpochMs': DateTime.now().millisecondsSinceEpoch,
        'serverUrl': ServerAlertService.effectiveBaseUrl,
        'isDark': _isDarkTheme,
        'themeExplicit': themeExplicit,
        'widgetLocked': _isWidgetLocked,
        'planExplicit': planExplicit,
        'persianDigits': _persianPriceDigits,
        'digitsExplicit': digitsExplicit,
        'calendarPref': _calendarPref,
        'calendarExplicit': calendarExplicit,
        'hijriOffsetDays': _hijriOffsetDays,
        'hijriOffsetExplicit': hijriOffsetExplicit,
        'showSecondaryCalendars': _showSecondaryCalendars,
        'showSecondaryCalendarsExplicit': showSecondaryCalendarsExplicit,
        'showDateTime': _showDateTime,
        'showDateTimeExplicit': showDateTimeExplicit,
        'lang': _language,
        'langExplicit': langExplicit,
        'theme': buildWidgetThemeMap(isDark: _isDarkTheme),
        'upcomingEvents': resolveUpcomingEventsForWidget(),
        'items': items,
      };

      final jsonStr = jsonEncode(payload);
      final channelArgs = {
        'json': jsonStr,
        'themeExplicit': themeExplicit,
        'isDark': _isDarkTheme,
        'planExplicit': planExplicit,
        'widgetLocked': _isWidgetLocked,
        'digitsExplicit': digitsExplicit,
        'persianDigits': _persianPriceDigits,
        'calendarExplicit': calendarExplicit,
        'calendarPref': _calendarPref,
        'hijriOffsetExplicit': hijriOffsetExplicit,
        'hijriOffsetDays': _hijriOffsetDays,
        'showSecondaryCalendarsExplicit': showSecondaryCalendarsExplicit,
        'showSecondaryCalendars': _showSecondaryCalendars,
        'showDateTimeExplicit': showDateTimeExplicit,
        'showDateTime': _showDateTime,
        'langExplicit': langExplicit,
        'lang': _language,
        'themeOnly': themeOnly,
      };

      // 1. Primary: AniPriceAlertNativePlugin (registered on all isolates: UI + Background + FCM)
      var delivered = false;
      try {
        await _appLifecycleChannel.invokeMethod('updateWidgetList', channelArgs);
        delivered = true;
      } catch (_) {}

      // 2. Fallback: MainActivity widget channel only if plugin channel was unavailable
      if (!delivered) {
        try {
          await _widgetChannel.invokeMethod('updateWidgetList', channelArgs);
        } catch (_) {}
      }
    } catch (_) {
      // Ignore platform channel exceptions gracefully
    }
  }

  /// Sync theme change (switches widget cleanly between Dark and Light modes).
  static Future<void> syncTheme(AppThemePalette palette) async {
    _isDarkTheme = isDarkPalette(palette);
    await syncAlerts(
      _cachedRules,
      themePalette: palette,
      themeOnly: _cachedRules.isEmpty,
    );
  }

  /// Sync subscription plan lock state for Home Screen widgets.
  static Future<void> syncPlan(
    SubscriptionTier tier, {
    bool? enforceOverride,
  }) async {
    _isWidgetLocked =
        isWidgetLockedForTier(tier, enforceOverride: enforceOverride);
    await syncAlerts(
      _cachedRules,
      subscriptionTier: tier,
      enforcePlanOverride: enforceOverride,
      themeOnly: _cachedRules.isEmpty,
    );
  }

  /// Sync Persian price & percentage digit preference to Home Screen widgets.
  static Future<void> syncPersianDigits(bool enabled) async {
    _persianPriceDigits = enabled;
    await syncAlerts(
      _cachedRules,
      persianDigits: enabled,
      themeOnly: _cachedRules.isEmpty,
    );
  }

  /// Sync calendar preference, Hijri offset, secondary-dates visibility, and display language for the Date Widget.
  static Future<void> syncCalendarPref({
    required String calendarPref,
    required int hijriOffsetDays,
    bool? showSecondaryCalendars,
    bool? showDateTime,
    String? lang,
  }) async {
    _calendarPref = PersistentNotificationText.sanitizePref(calendarPref);
    _hijriOffsetDays = hijriOffsetDays.clamp(-1, 1).toInt();
    if (showSecondaryCalendars != null) {
      _showSecondaryCalendars = showSecondaryCalendars;
    }
    if (showDateTime != null) {
      _showDateTime = showDateTime;
    }
    if (lang != null && lang.trim().isNotEmpty) {
      _language = lang.trim();
    }
    await syncAlerts(
      _cachedRules,
      calendarPref: _calendarPref,
      hijriOffsetDays: _hijriOffsetDays,
      showSecondaryCalendars: showSecondaryCalendars,
      showDateTime: showDateTime,
      lang: _language,
      themeOnly: _cachedRules.isEmpty,
    );
  }

  /// Sync theme, subscription plan lock, optional Persian digits, and calendar preferences atomically.
  static Future<void> syncThemeAndPlan({
    required AppThemePalette palette,
    required SubscriptionTier tier,
    bool? enforceOverride,
    bool? persianDigits,
    String? calendarPref,
    int? hijriOffsetDays,
    bool? showSecondaryCalendars,
    bool? showDateTime,
    String? lang,
  }) async {
    _isDarkTheme = isDarkPalette(palette);
    _isWidgetLocked =
        isWidgetLockedForTier(tier, enforceOverride: enforceOverride);
    if (persianDigits != null) {
      _persianPriceDigits = persianDigits;
    }
    if (calendarPref != null) {
      _calendarPref = PersistentNotificationText.sanitizePref(calendarPref);
    }
    if (hijriOffsetDays != null) {
      _hijriOffsetDays = hijriOffsetDays.clamp(-1, 1).toInt();
    }
    if (showSecondaryCalendars != null) {
      _showSecondaryCalendars = showSecondaryCalendars;
    }
    if (showDateTime != null) {
      _showDateTime = showDateTime;
    }
    if (lang != null && lang.trim().isNotEmpty) {
      _language = lang.trim();
    }
    await syncAlerts(
      _cachedRules,
      themePalette: palette,
      subscriptionTier: tier,
      enforcePlanOverride: enforceOverride,
      persianDigits: persianDigits,
      calendarPref: calendarPref,
      hijriOffsetDays: hijriOffsetDays,
      showSecondaryCalendars: showSecondaryCalendars,
      showDateTime: showDateTime,
      lang: lang,
      themeOnly: _cachedRules.isEmpty,
    );
  }

  /// Syncs the latest upcoming market events list to the Home Screen Date Ticker widget.
  static Future<void> syncUpcomingEvents({AppSettings? settings}) async {
    if (settings != null) {
      setCachedEventPrefs(settings);
    }
    await syncAlerts(
      _cachedRules,
      themeOnly: _cachedRules.isEmpty,
    );
  }

  /// Returns the widget's 2-theme color map (Obsidian Dark vs Crisp Light).
  static Map<String, dynamic> buildWidgetThemeMap({required bool isDark}) {
    if (isDark) {
      return {
        'bg': 0xFF080D1A,
        'surface': 0xFF111827,
        'primary': 0xFF10B981,
        'textPrimary': 0xFFF8FAFC,
        'textSecondary': 0xFF94A3B8,
        'border': 0xFF1E293B,
        'price': 0xFFF8FAFC,
        'isDark': 1,
      };
    }
    return {
      'bg': 0xFFF8FAFC,
      'surface': 0xFFFFFFFF,
      'primary': 0xFF059669,
      'textPrimary': 0xFF0F172A,
      'textSecondary': 0xFF475569,
      'border': 0xFFE2E8F0,
      'price': 0xFF0F172A,
      'isDark': 0,
    };
  }
}
