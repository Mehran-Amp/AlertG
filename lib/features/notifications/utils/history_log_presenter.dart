import 'package:intl/intl.dart' hide TextDirection;
import '../../../core/config.dart';
import '../../../core/localization/symbol_localizer.dart';
import '../../../core/services/asset_naming_service.dart';
import '../../../core/utils/crypto_icons.dart';
import '../../../core/utils/format_utils.dart';
import '../../alert_engine/scheduler/condition_evaluator.dart';
import '../../exchanges/stocks/iran_domestic_exchange.dart';
import '../../iran_bourse/localization/bourse_strings.dart';
import '../../iran_bourse/utils/bourse_format.dart';
import '../background/persistent_notification_text.dart';
import '../models/notification_log.dart';

/// Clean, human-readable presentation model derived from a [NotificationLog]
/// for both History list cards and the 1:1 / 9:16 Visual Share Card Studio.
class HistoryLogViewModel {
  final NotificationLog log;
  final String primarySymbol;
  final String secondaryName;
  final String logoLookupSymbol;
  final String exchangeLabel;
  final String currency;
  final bool isBourse;
  final bool isIranDomestic;
  final bool isMacro;
  final bool isSuppressed;
  final bool isUpward;
  final bool isDownward;
  final String conditionKind; // canonical: priceThreshold | percentChange | absolutePriceChange | volumeChange | volumeAbove | queueBuy | queueSell | newRelease
  final String conditionBadge;
  final String conditionHeadline;
  final String shortNotificationName;
  final String formattedTriggeredValue;
  final String? formattedPreviousPrice;
  final String? formattedTargetText;
  final String? formattedVolumeText;
  final String? formattedPriceDelta;
  final double? movePercent;
  final String? formattedMovePercent;
  final String? cleanedNote;

  const HistoryLogViewModel({
    required this.log,
    required this.primarySymbol,
    required this.secondaryName,
    required this.logoLookupSymbol,
    required this.exchangeLabel,
    required this.currency,
    required this.isBourse,
    required this.isIranDomestic,
    this.isMacro = false,
    required this.isSuppressed,
    required this.isUpward,
    required this.isDownward,
    required this.conditionKind,
    required this.conditionBadge,
    required this.conditionHeadline,
    this.shortNotificationName = '',
    required this.formattedTriggeredValue,
    this.formattedPreviousPrice,
    this.formattedTargetText,
    this.formattedVolumeText,
    this.formattedPriceDelta,
    this.movePercent,
    this.formattedMovePercent,
    this.cleanedNote,
  });

  bool get hasNote => cleanedNote != null && cleanedNote!.isNotEmpty;
}

class HistoryLogPresenter {
  HistoryLogPresenter._();

  static final Map<String, Map<String, dynamic>> _iranAssetBySymbol = {
    for (final item in IranDomesticExchange.predefinedAssets)
      (item['symbol'] as String).toUpperCase(): item,
  };

  /// Builds a normalized, market-aware [HistoryLogViewModel] for UI cards and share cards.
  static HistoryLogViewModel present(
    NotificationLog log, {
    required String lang,
    bool? persianDigits,
  }) {
    final useFaDigits = persianDigits ?? (lang == 'fa');
    final exLower = log.exchangeId.trim().toLowerCase();
    final isSuppressed = log.isSuppressed ||
        log.message.contains('Suppressed') ||
        log.message.toLowerCase().contains('cooldown');

    final isBourse = exLower == 'tsetmc' || _looksLikeTsetmcId(log.marketSymbol);
    final conditionKind = _normalizeConditionKind(log.conditionType, log);
    final isMacro = exLower == 'macro' ||
        exLower == 'bonds' ||
        conditionKind == 'newRelease';
    final currency = _resolveCurrency(log, isBourse: isBourse, exLower: exLower);
    final isIranDomestic = !isBourse &&
        !isMacro &&
        (exLower == 'iran_market' ||
            exLower == 'tabdeal' ||
            exLower == 'kifpool' ||
            currency == 'TMN' ||
            currency == 'IRT' ||
            _iranAssetBySymbol.containsKey(_baseSymbolRaw(log.marketSymbol)));

    final (primarySymbol, secondaryName, logoLookupSymbol) = _resolveAssetIdentity(
      log,
      lang: lang,
      isBourse: isBourse,
      isIranDomestic: isIranDomestic,
    );

    final shortNotificationName = shortenAssetName(
      rawName: (isIranDomestic && secondaryName.isNotEmpty)
          ? secondaryName
          : primarySymbol,
      fallbackSymbol: primarySymbol,
      marketSymbol: log.marketSymbol,
      isBourse: isBourse,
      isIranDomestic: isIranDomestic,
      lang: lang,
    );

    final exchangeLabel = _resolveExchangeLabel(exLower, log.exchangeId, lang: lang);

    final (isUpward, isDownward) = _resolveDirection(
      log,
      conditionKind: conditionKind,
      isSuppressed: isSuppressed,
    );

    final double? refPrev = (log.previousPrice != null && log.previousPrice! > 0)
        ? log.previousPrice
        : ((log.baselinePrice != null && log.baselinePrice! > 0) ? log.baselinePrice : null);

    final bool hasDistinctPrev = refPrev != null &&
        log.triggeredPrice > 0 &&
        (refPrev - log.triggeredPrice).abs() > 1e-8;

    double? movePct = log.triggerPercent;
    if (movePct == null && refPrev != null && refPrev > 0 && log.triggeredPrice > 0) {
      movePct = ((log.triggeredPrice - refPrev) / refPrev) * 100.0;
    }

    final formattedMovePercent = _formatMovePercent(
      movePct,
      lang: lang,
      persianDigits: useFaDigits,
    );

    final formattedVolumeText = (log.triggeredVolume != null && log.triggeredVolume! > 0)
        ? formatVolumeValue(log.triggeredVolume!, isBourse: isBourse, lang: lang)
        : null;

    final formattedTriggeredValue = (conditionKind == 'volumeAbove' &&
            log.triggeredPrice <= 0 &&
            formattedVolumeText != null)
        ? formattedVolumeText
        : formatCurrencyAmount(
            log.triggeredPrice,
            currency: currency,
            isBourse: isBourse,
            isIranDomestic: isIranDomestic,
            lang: lang,
            persianDigits: useFaDigits,
          );

    final formattedPreviousPrice = hasDistinctPrev
        ? formatCurrencyAmount(
            refPrev,
            currency: currency,
            isBourse: isBourse,
            isIranDomestic: isIranDomestic,
            lang: lang,
            persianDigits: useFaDigits,
          )
        : null;

    final bool isVolumeOnlyKind = conditionKind == 'volumeAbove' ||
        conditionKind == 'volumeChange' ||
        conditionKind == 'queueBuy' ||
        conditionKind == 'queueSell';

    String? formattedPriceDelta;
    if (!isVolumeOnlyKind) {
      double? deltaDiff;
      if (hasDistinctPrev) {
        deltaDiff = log.triggeredPrice - refPrev;
      } else if (conditionKind == 'absolutePriceChange' &&
          log.targetValue != null &&
          log.targetValue! > 0) {
        deltaDiff = isDownward ? -log.targetValue! : log.targetValue!;
      }
      if (deltaDiff != null && deltaDiff.abs() > 1e-8) {
        formattedPriceDelta = formatSignedCurrencyDelta(
          deltaDiff,
          currency: currency,
          isBourse: isBourse,
          isIranDomestic: isIranDomestic,
          lang: lang,
          persianDigits: useFaDigits,
        );
      }
    }

    final formattedTargetText = _formatTargetText(
      log,
      conditionKind: conditionKind,
      currency: currency,
      isBourse: isBourse,
      isIranDomestic: isIranDomestic,
      lang: lang,
      persianDigits: useFaDigits,
    );

    final conditionBadge = _formatConditionBadge(
      conditionKind,
      isSuppressed: isSuppressed,
      lang: lang,
    );

    final conditionHeadline = _buildConditionHeadline(
      log,
      conditionKind: conditionKind,
      isUpward: isUpward,
      isDownward: isDownward,
      isSuppressed: isSuppressed,
      isBourse: isBourse,
      formattedTargetText: formattedTargetText,
      formattedVolumeText: formattedVolumeText,
      formattedMovePercent: formattedMovePercent,
      lang: lang,
    );

    final cleanedNote = _extractCleanedNote(log);

    return HistoryLogViewModel(
      log: log,
      primarySymbol: primarySymbol,
      secondaryName: secondaryName,
      logoLookupSymbol: logoLookupSymbol,
      exchangeLabel: exchangeLabel,
      currency: currency,
      isBourse: isBourse,
      isIranDomestic: isIranDomestic,
      isMacro: isMacro,
      isSuppressed: isSuppressed,
      isUpward: isUpward,
      isDownward: isDownward,
      conditionKind: conditionKind,
      conditionBadge: conditionBadge,
      conditionHeadline: conditionHeadline,
      shortNotificationName: shortNotificationName,
      formattedTriggeredValue: formattedTriggeredValue,
      formattedPreviousPrice: formattedPreviousPrice,
      formattedTargetText: formattedTargetText,
      formattedVolumeText: formattedVolumeText,
      formattedPriceDelta: formattedPriceDelta,
      movePercent: movePct,
      formattedMovePercent: formattedMovePercent,
      cleanedNote: cleanedNote,
    );
  }

  /// Formats a numeric monetary/index value according to market rules (Rial/Toman/USD/Yield/etc.).
  static String formatCurrencyAmount(
    double value, {
    required String currency,
    required bool isBourse,
    required bool isIranDomestic,
    required String lang,
    bool? persianDigits,
  }) {
    final isFa = lang == 'fa';
    final useFaDigits = persianDigits ?? isFa;
    if (isBourse || currency.toUpperCase() == 'IRR') {
      if (isFa) {
        return BourseFormat.rial(value, persianDigits: useFaDigits);
      }
      final grouped = BourseFormat.number(value, persianDigits: false);
      return '$grouped IRR';
    }
    final upperCurr = currency.toUpperCase();
    if (upperCurr == 'TMN' || upperCurr == 'IRT' || upperCurr == 'TOMAN' || currency == 'تومان') {
      return FormatUtils.formatIranPrice(
        value,
        unit: 'TMN',
        lang: lang,
        persianDigits: useFaDigits,
      );
    }
    return FormatUtils.formatPrice(
      value,
      currencySymbol: currency.isEmpty ? null : currency,
      lang: lang,
      persianDigits: useFaDigits,
    );
  }

  /// Formats a signed price difference (e.g. `+$500`, `-۱,۵۰۰ تومان`, `+200 ریال`)
  /// preserving LTR isolation around currency prefixes so RTL banners render cleanly.
  static String formatSignedCurrencyDelta(
    double diff, {
    required String currency,
    required bool isBourse,
    required bool isIranDomestic,
    required String lang,
    bool? persianDigits,
  }) {
    final sign = diff >= 0 ? '+' : '-';
    final absFormatted = formatCurrencyAmount(
      diff.abs(),
      currency: currency,
      isBourse: isBourse,
      isIranDomestic: isIranDomestic,
      lang: lang,
      persianDigits: persianDigits,
    );
    if (absFormatted.startsWith('\u202A') && absFormatted.endsWith('\u202C')) {
      final inner = absFormatted.substring(1, absFormatted.length - 1);
      return '\u202A$sign$inner\u202C';
    }
    return '$sign$absFormatted';
  }

  /// Returns a compact asset/symbol name safe for narrow OS notification banners so
  /// price and deltas remain clearly visible.
  static String shortenAssetName({
    required String rawName,
    String? fallbackSymbol,
    String? marketSymbol,
    bool isBourse = false,
    bool isIranDomestic = false,
    String lang = 'fa',
  }) {
    final trimmed = rawName.trim();
    if (isBourse) {
      if (fallbackSymbol != null &&
          fallbackSymbol.trim().isNotEmpty &&
          !_looksLikeTsetmcId(fallbackSymbol.trim())) {
        return fallbackSymbol.trim();
      }
      final noParen = trimmed.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
      return noParen.isNotEmpty ? noParen : trimmed;
    }

    if (isIranDomestic && marketSymbol != null && marketSymbol.trim().isNotEmpty) {
      final baseRaw = _baseSymbolRaw(marketSymbol);
      final asset = _iranAssetBySymbol[baseRaw];
      final cat = (asset?['cat'] as String?) ?? '';
      if (cat == 'TopStocks' || cat == 'IndexFunds') {
        if (lang == 'fa') {
          final parenMatch = RegExp(r'\(([^()]{2,18})\)\s*$').firstMatch(trimmed);
          final inner = parenMatch?.group(1)?.trim();
          if (inner != null &&
              inner.isNotEmpty &&
              !RegExp(r'^[A-Za-z0-9\s]+$').hasMatch(inner)) {
            return inner;
          }
        } else if (fallbackSymbol != null && fallbackSymbol.trim().isNotEmpty) {
          return fallbackSymbol.trim();
        }
      }
    }

    var shortName = trimmed.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    if (shortName.isEmpty) shortName = trimmed;

    if (!isBourse &&
        !isIranDomestic &&
        !shortName.contains('/') &&
        !shortName.contains(' ')) {
      final pairMatch = RegExp(
        r'^([A-Za-z0-9]{2,10})(USDT|USDC|BUSD|FDUSD|TUSD)$',
        caseSensitive: false,
      ).firstMatch(shortName);
      if (pairMatch != null) {
        return '${pairMatch.group(1)!.toUpperCase()}/${pairMatch.group(2)!.toUpperCase()}';
      }
    }

    if (lang == 'fa') {
      shortName = shortName
          .replaceFirst('سکه تمام بهار آزادی', 'سکه بهار آزادی')
          .replaceFirst('آبشده نقدی بنکداری', 'آبشده نقدی')
          .replaceFirst('دلار آزاد تهران', 'دلار آمریکا')
          .trim();
    }
    return shortName;
  }

  /// Formats trading or queue share/coin volume cleanly.
  static String formatVolumeValue(
    double volume, {
    required bool isBourse,
    required String lang,
  }) {
    final isFa = lang == 'fa';
    if (isBourse) {
      if (isFa) {
        return '${BourseFormat.compactVolume(volume, persianDigits: true)} سهم';
      }
      return '${FormatUtils.formatVolume(volume)} shares';
    }
    final vol = FormatUtils.formatVolume(volume);
    return isFa ? FormatUtils.toPersianDigits(vol) : vol;
  }

  /// Formats HH:mm in local time, with Persian digits for `fa`.
  static String formatClockTime(DateTime dt, {required String lang}) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final raw = '$hh:$mm';
    return lang == 'fa' ? FormatUtils.toPersianDigits(raw) : raw;
  }

  /// Formats relative age string (`Just now`, `5m ago`, `۵ دقیقه قبل`).
  static String formatTimeAgo(DateTime dt, {required String lang, DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(dt);
    final isFa = lang == 'fa';
    if (diff.inSeconds < 45) {
      return isFa ? 'همین الان' : 'Just now';
    }
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return isFa ? '${FormatUtils.toPersianDigits(m)} دقیقه قبل' : '${m}m ago';
    }
    if (diff.inHours < 24) {
      final h = diff.inHours;
      return isFa ? '${FormatUtils.toPersianDigits(h)} ساعت قبل' : '${h}h ago';
    }
    final d = diff.inDays;
    return isFa ? '${FormatUtils.toPersianDigits(d)} روز قبل' : '${d}d ago';
  }

  /// Formats full date+time stamp for Share Cards (Jalali for FA, UTC/Gregorian for EN).
  static String formatShareTimestamp(
    DateTime dt, {
    required String cardLang,
    String calendarPref = 'auto',
    int hijriOffsetDays = 0,
  }) {
    final local = dt.toLocal();
    if (cardLang == 'fa') {
      final cal = PersistentNotificationText.resolveCalendar(calendarPref, 'fa');
      final datePart = PersistentNotificationText.title(
        local,
        calendar: cal,
        lang: 'fa',
        hijriOffsetDays: hijriOffsetDays,
      );
      final clock = formatClockTime(local, lang: 'fa');
      return '$datePart · $clock';
    }
    return '${DateFormat('yyyy-MM-dd HH:mm').format(dt.toUtc())} UTC';
  }

  // ---------------------------------------------------------------------------
  // Internal resolution helpers
  // ---------------------------------------------------------------------------

  static bool _looksLikeTsetmcId(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return false;
    if (RegExp(r'^IR[A-Z0-9]{8,}$').hasMatch(s)) return true;
    if (RegExp(r'^\d{10,}$').hasMatch(s)) return true;
    return false;
  }

  static String _baseSymbolRaw(String marketSymbol) {
    var s = marketSymbol.trim().toUpperCase();
    if (s.contains('/')) s = s.split('/').first.trim();
    if (s.contains('-')) s = s.split('-').first.trim();
    s = s.replaceAll(RegExp(r'_(TABDEAL|KIFPOOL)$'), '');
    return s;
  }

  static String _normalizeConditionKind(String? rawType, NotificationLog log) {
    final t = (rawType ?? '').trim();
    switch (t) {
      case 'priceThreshold':
      case 'price_threshold':
      case 'price':
        return 'priceThreshold';
      case 'percentChange':
      case 'percent_change':
      case 'percent':
        return 'percentChange';
      case 'absolutePriceChange':
      case 'absolute_change':
      case 'absoluteChange':
        return 'absolutePriceChange';
      case 'volumeChange':
      case 'volume_change':
        return 'volumeChange';
      case 'volumeAbove':
      case 'volume_above':
        return 'volumeAbove';
      case 'queueBuy':
      case 'queue_buy':
        return 'queueBuy';
      case 'queueSell':
      case 'queue_sell':
        return 'queueSell';
      case 'newRelease':
      case 'new_release':
      case 'macroRelease':
        return 'newRelease';
      default:
        final combined = '${log.title} ${log.message}';
        if (combined.contains('صف خرید') || combined.toLowerCase().contains('buy queue')) {
          return 'queueBuy';
        }
        if (combined.contains('صف فروش') || combined.toLowerCase().contains('sell queue')) {
          return 'queueSell';
        }
        if (combined.contains('حجم معاملات') || combined.toLowerCase().contains('volume')) {
          return log.exchangeId.toLowerCase() == 'tsetmc' ? 'volumeAbove' : 'volumeChange';
        }
        if (combined.contains('%')) return 'percentChange';
        return 'priceThreshold';
    }
  }

  static String _resolveCurrency(
    NotificationLog log, {
    required bool isBourse,
    required String exLower,
  }) {
    final explicit = log.counterCurrency?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      final upper = explicit.toUpperCase();
      if (upper == 'IRR' || upper == 'RLS' || explicit == 'ریال') return 'IRR';
      if (upper == 'TMN' || upper == 'IRT' || upper == 'TOMAN' || explicit == 'تومان') {
        return 'TMN';
      }
      return explicit;
    }

    if (isBourse) return 'IRR';

    final sym = log.marketSymbol.toUpperCase();
    final baseSym = _baseSymbolRaw(sym);
    if (baseSym == 'TOTAL' ||
        baseSym == 'TOTAL2' ||
        baseSym == 'TOTAL3' ||
        sym.contains('B USD')) {
      return 'B USD';
    }
    if (sym.contains('M USD')) return 'M USD';
    if (baseSym == 'BTC.D' ||
        baseSym == 'USDT.D' ||
        baseSym == 'ETH.D' ||
        baseSym == 'OTHERS.D' ||
        baseSym.endsWith('.D') ||
        sym.contains('%')) {
      return '%';
    }
    if (sym.contains('/')) {
      final parts = sym.split('/');
      if (parts.length > 1 && parts[1].trim().isNotEmpty) {
        final q = parts[1].trim().toUpperCase();
        if (q == 'TMN' || q == 'IRT' || q == 'TOMAN') return 'TMN';
        if (q == 'IRR' || q == 'RLS') return 'IRR';
        return parts[1].trim();
      }
    }
    if (sym.endsWith('_TMN') ||
        sym.endsWith('TMN') ||
        sym.endsWith('_TABDEAL') ||
        sym.endsWith('_KIFPOOL') ||
        exLower == 'iran_market') {
      return 'TMN';
    }
    if (_iranAssetBySymbol.containsKey(baseSym)) {
      return 'TMN';
    }
    if (log.message.contains('ریال')) return 'IRR';
    if (log.message.contains('تومان')) return 'TMN';
    return 'USD';
  }

  static (String, String, String) _resolveAssetIdentity(
    NotificationLog log, {
    required String lang,
    required bool isBourse,
    required bool isIranDomestic,
  }) {
    final isFa = lang == 'fa';
    final explicitTicker = log.ticker?.trim();
    final explicitName = log.displayName?.trim();

    if (isBourse) {
      String? ticker = (explicitTicker != null &&
              explicitTicker.isNotEmpty &&
              !_looksLikeTsetmcId(explicitTicker))
          ? explicitTicker
          : null;
      ticker ??= _extractBourseTickerFromTitle(log.title);

      final fallbackSym = _looksLikeTsetmcId(log.marketSymbol)
          ? (explicitName != null && explicitName.isNotEmpty
              ? explicitName
              : (isFa ? 'نماد بورس' : 'Bourse Stock'))
          : log.marketSymbol;

      final primary = (ticker != null && ticker.isNotEmpty) ? ticker : fallbackSym;
      String secondary;
      if (explicitName != null &&
          explicitName.isNotEmpty &&
          explicitName != primary &&
          !_looksLikeTsetmcId(explicitName)) {
        secondary = explicitName;
      } else {
        secondary = isFa ? 'بورس اوراق بهادار تهران' : 'Tehran Stock Exchange';
      }
      return (primary, secondary, primary);
    }

    final baseRaw = _baseSymbolRaw(log.marketSymbol);
    if (isIranDomestic) {
      final iranAsset = _iranAssetBySymbol[baseRaw];
      final cleanSym = log.marketSymbol
          .replaceAll('_TABDEAL', '')
          .replaceAll('_KIFPOOL', '');
      final primary = (explicitTicker != null && explicitTicker.isNotEmpty)
          ? explicitTicker
          : cleanSym;

      String secondary = '';
      if (iranAsset != null) {
        secondary = isFa
            ? (iranAsset['nameFa'] as String? ?? '')
            : (iranAsset['name'] as String? ?? '');
      }
      if (secondary.isEmpty && explicitName != null && explicitName.isNotEmpty) {
        secondary = explicitName;
      }
      if (secondary.isEmpty) {
        secondary = AssetNamingService.resolveFullName(baseRaw);
      }
      if (secondary == primary) {
        secondary = isFa ? 'بازار داخلی ایران' : 'Iran Domestic Market';
      }
      return (primary, secondary, baseRaw);
    }

    // Global assets: Crypto, Stocks, Forex, Commodities, Macro
    final cleanMarket = (explicitTicker != null &&
            explicitTicker.isNotEmpty &&
            !log.marketSymbol.contains('/'))
        ? explicitTicker
        : log.marketSymbol;

    final lookupBase = log.marketSymbol.contains('/')
        ? log.marketSymbol.split('/').first.trim()
        : (explicitTicker?.isNotEmpty == true ? explicitTicker! : log.marketSymbol);

    final categoryHint = _inferGlobalCategory(log.exchangeId);
    final englishName = explicitName?.isNotEmpty == true
        ? explicitName!
        : AssetNamingService.resolveFullName(
            lookupBase,
            baseCurrency: lookupBase,
            counterCurrency: log.counterCurrency,
          );

    var localizedName = SymbolLocalizer.displayName(
      symbol: lookupBase,
      nameEn: englishName,
      category: categoryHint,
      lang: lang,
    );
    if (localizedName.isEmpty || localizedName.toUpperCase() == lookupBase.toUpperCase()) {
      final iconName = CryptoIcons.getName(lookupBase);
      if (iconName.isNotEmpty) localizedName = iconName;
    }

    return (cleanMarket, localizedName, lookupBase);
  }

  static String _inferGlobalCategory(String exchangeId) {
    switch (exchangeId.toLowerCase()) {
      case 'global_stocks':
      case 'stocks':
      case 'wallstreet':
        return 'Stocks';
      case 'forex':
        return 'Forex';
      case 'macro':
      case 'bonds':
        return 'Macro';
      default:
        return 'Crypto';
    }
  }

  static String? _extractBourseTickerFromTitle(String title) {
    var s = title.trim();
    if (s.isEmpty) return null;
    // Strip leading emojis/arrows and alert boilerplate prefixes
    s = s
        .replaceAll(RegExp(r'^[\s🟢🔴🟡🔵⚡🔔🏛️📈📉↗️↘️▲▼]+'), '')
        .replaceFirst(RegExp(r'^(صف خرید|صف فروش|حجم معاملات|هشدار بورس)\s*'), '')
        .trim();
    if (s.isEmpty) return null;

    // Take text up to structural connectors like "به ", "از ", "در ", "|" or newline
    final match = RegExp(r'^([^\s|:،]+)').firstMatch(s);
    final candidate = match?.group(1)?.trim();
    if (candidate == null || candidate.isEmpty || _looksLikeTsetmcId(candidate)) {
      return null;
    }
    return candidate;
  }

  static String _resolveExchangeLabel(
    String exLower,
    String rawExchangeId, {
    required String lang,
  }) {
    final isFa = lang == 'fa';
    switch (exLower) {
      case 'tsetmc':
        return isFa ? 'بورس تهران' : 'Iran Bourse';
      case 'iran_market':
        return isFa ? 'بازار ایران' : 'Iran Market';
      case 'tabdeal':
        return isFa ? 'تبدیل' : 'Tabdeal';
      case 'kifpool':
        return isFa ? 'کیف‌پول' : 'Kifpool';
      case 'nobitex':
        return isFa ? 'نوبیتکس' : 'Nobitex';
      case 'wallex':
        return isFa ? 'والکس' : 'Wallex';
      case 'bitbarg':
        return isFa ? 'بیت‌برگ' : 'BitBarg';
      case 'tetherland':
        return isFa ? 'تترلند' : 'Tetherland';
      case 'abantether':
        return isFa ? 'آبان‌تتر' : 'AbanTether';
      case 'global_stocks':
      case 'stocks':
      case 'wallstreet':
        return isFa ? 'سهام جهانی' : 'Global Stocks';
      case 'forex':
        return isFa ? 'فارکس' : 'Forex';
      case 'macro':
      case 'bonds':
        return isFa ? 'ماکرو و اوراق' : 'Macro / Bonds';
      case 'server':
        return isFa ? 'سرور' : 'Server';
      default:
        return ConditionEvaluator.getFormattedExchangeName(rawExchangeId);
    }
  }

  static (bool, bool) _resolveDirection(
    NotificationLog log, {
    required String conditionKind,
    required bool isSuppressed,
  }) {
    if (isSuppressed) return (false, false);
    if (conditionKind == 'queueBuy') return (true, false);
    if (conditionKind == 'queueSell') return (false, true);
    if (conditionKind == 'volumeAbove') return (true, false);

    if (log.isUpward != null) {
      return (log.isUpward!, !log.isUpward!);
    }

    final text = '${log.title} ${log.message}';
    final looksUp = text.contains('🟢') ||
        text.contains('صعود') ||
        text.contains('بالاتر') ||
        text.contains('سقف') ||
        text.contains('↗️') ||
        text.contains('▲') ||
        text.contains('Surged') ||
        text.contains('Bullish') ||
        text.contains('Above');
    final looksDown = text.contains('🔴') ||
        text.contains('افت') ||
        text.contains('ریزش') ||
        text.contains('پایین') ||
        text.contains('کف') ||
        text.contains('↘️') ||
        text.contains('▼') ||
        text.contains('Dropped') ||
        text.contains('Bearish') ||
        text.contains('Below');

    if (looksUp && !looksDown) return (true, false);
    if (looksDown && !looksUp) return (false, true);

    final refPrev = log.previousPrice ?? log.baselinePrice;
    if (refPrev != null && refPrev > 0 && log.triggeredPrice > 0) {
      if (log.triggeredPrice > refPrev) return (true, false);
      if (log.triggeredPrice < refPrev) return (false, true);
    }
    return (false, false);
  }

  static String? _formatMovePercent(
    double? movePct, {
    required String lang,
    bool? persianDigits,
  }) {
    if (movePct == null || movePct.isNaN || movePct.isInfinite) return null;
    final useFaDigits = persianDigits ?? (lang == 'fa');
    final absStr = movePct.abs().toStringAsFixed(2);
    final raw = movePct >= 0 ? '▲ +$absStr%' : '▼ -$absStr%';
    return useFaDigits ? FormatUtils.toPersianDigits(raw) : raw;
  }

  static String? _formatTargetText(
    NotificationLog log, {
    required String conditionKind,
    required String currency,
    required bool isBourse,
    required bool isIranDomestic,
    required String lang,
    bool? persianDigits,
  }) {
    final target = log.targetValue;
    if (target == null || target <= 0) return null;
    final isFa = lang == 'fa';
    final useFaDigits = persianDigits ?? isFa;

    switch (conditionKind) {
      case 'percentChange':
        final numStr = target.toStringAsFixed(target == target.roundToDouble() ? 1 : 2);
        return useFaDigits ? '${FormatUtils.toPersianDigits(numStr)}٪' : '$numStr%';
      case 'volumeAbove':
      case 'queueBuy':
      case 'queueSell':
        return formatVolumeValue(target, isBourse: isBourse, lang: lang);
      case 'volumeChange':
        final numStr = target.toStringAsFixed(0);
        return useFaDigits ? '${FormatUtils.toPersianDigits(numStr)}٪' : '$numStr%';
      case 'absolutePriceChange':
      case 'priceThreshold':
      default:
        return formatCurrencyAmount(
          target,
          currency: currency,
          isBourse: isBourse,
          isIranDomestic: isIranDomestic,
          lang: lang,
          persianDigits: useFaDigits,
        );
    }
  }

  static String _formatConditionBadge(
    String conditionKind, {
    required bool isSuppressed,
    required String lang,
  }) {
    final isFa = lang == 'fa';
    if (isSuppressed) {
      return isFa ? 'محافظت اسپم' : 'Suppressed';
    }
    switch (conditionKind) {
      case 'queueBuy':
        return isFa ? BourseStrings.queueBuyBadge : 'Buy Queue';
      case 'queueSell':
        return isFa ? BourseStrings.queueSellBadge : 'Sell Queue';
      case 'volumeAbove':
        return isFa ? BourseStrings.kindVolumeAbove : 'Volume Goal';
      case 'percentChange':
        return isFa ? 'تغییر درصدی' : '% Move';
      case 'volumeChange':
        return isFa ? 'جهش حجم' : 'Vol Spike';
      case 'absolutePriceChange':
        return isFa ? 'تغییر قیمتی' : 'Price Delta';
      case 'newRelease':
        return isFa ? 'انتشار آمار' : 'Data Release';
      case 'priceThreshold':
      default:
        return isFa ? 'تارگت قیمت' : 'Price Target';
    }
  }

  static String _buildConditionHeadline(
    NotificationLog log, {
    required String conditionKind,
    required bool isUpward,
    required bool isDownward,
    required bool isSuppressed,
    required bool isBourse,
    required String? formattedTargetText,
    required String? formattedVolumeText,
    required String? formattedMovePercent,
    required String lang,
  }) {
    final isFa = lang == 'fa';
    if (isSuppressed) {
      return isFa
          ? 'هشدار در دوره استراحت (کول‌داون) مهار شد'
          : 'Suppressed during cooldown protection window';
    }

    switch (conditionKind) {
      case 'queueBuy':
        if (formattedVolumeText != null) {
          return isFa
              ? 'صف خرید در سقف مجاز تشکیل شد ($formattedVolumeText)'
              : 'Buy queue formed at upper limit ($formattedVolumeText)';
        }
        return isFa ? 'صف خرید در سقف مجاز تشکیل شد' : 'Buy queue formed at daily limit';
      case 'queueSell':
        if (formattedVolumeText != null) {
          return isFa
              ? 'صف فروش در کف مجاز تشکیل شد ($formattedVolumeText)'
              : 'Sell queue formed at lower limit ($formattedVolumeText)';
        }
        return isFa ? 'صف فروش در کف مجاز تشکیل شد' : 'Sell queue formed at daily floor';
      case 'volumeAbove':
        if (formattedTargetText != null) {
          return isFa
              ? 'حجم معاملات به بالای $formattedTargetText رسید'
              : 'Trading volume exceeded $formattedTargetText';
        }
        return isFa
            ? 'جهش حجم معاملات روزانه ثبت شد'
            : 'Daily trading volume threshold reached';
      case 'percentChange':
        final pctText = formattedMovePercent ?? formattedTargetText ?? '';
        if (isUpward) {
          return isFa ? 'رشد قیمت ${pctText.isNotEmpty ? "($pctText)" : ""} ثبت شد' : 'Upward move ${pctText.isNotEmpty ? "($pctText)" : ""} detected';
        }
        if (isDownward) {
          return isFa ? 'کاهش قیمت ${pctText.isNotEmpty ? "($pctText)" : ""} ثبت شد' : 'Downward move ${pctText.isNotEmpty ? "($pctText)" : ""} detected';
        }
        return isFa ? 'شرط درصد تغییر فعال شد' : 'Percent change condition triggered';
      case 'absolutePriceChange':
        if (formattedTargetText != null) {
          return isFa
              ? 'نوسان قیمتی به میزان $formattedTargetText رخ داد'
              : 'Price moved by $formattedTargetText threshold';
        }
        return isFa ? 'شرط میزان تغییر قیمت فعال شد' : 'Absolute price move triggered';
      case 'newRelease':
        return isFa ? 'آمار جدید ماکرو منتشر شد' : 'New macro data published';
      case 'volumeChange':
        return isFa ? 'جهش غیرعادی حجم معاملات ۲۴ ساعته' : '24h trading volume spike detected';
      case 'priceThreshold':
      default:
        if (formattedTargetText != null) {
          if (isUpward) {
            return isFa
                ? 'قیمت از تارگت $formattedTargetText عبور کرد'
                : 'Price crossed above target $formattedTargetText';
          }
          if (isDownward) {
            return isFa
                ? 'قیمت به زیر تارگت $formattedTargetText رسید'
                : 'Price crossed below target $formattedTargetText';
          }
          return isFa
              ? 'قیمت به هدف $formattedTargetText رسید'
              : 'Price reached target $formattedTargetText';
        }
        // Clean legacy title fallback without exchange clutter
        if (isUpward) {
          return isFa ? 'عبور قیمت از محدوده هدف صعودی' : 'Bullish price target reached';
        }
        if (isDownward) {
          return isFa ? 'عبور قیمت از محدوده هدف نزولی' : 'Bearish price target reached';
        }
        return isBourse
            ? (isFa ? 'شرط هشدار بورس فعال شد' : 'Iran Bourse alert condition triggered')
            : (isFa ? 'شرط هشدار قیمت فعال شد' : 'Price alert condition triggered');
    }
  }

  static String? _extractCleanedNote(NotificationLog log) {
    final direct = log.customNote?.trim();
    if (direct != null && direct.isNotEmpty) {
      return direct.replaceFirst(RegExp(r'^📝\s*'), '').trim();
    }

    final lines = log.message
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    for (final line in lines) {
      if (line.startsWith('📝')) {
        final cleaned = line.replaceFirst(RegExp(r'^📝\s*'), '').trim();
        if (cleaned.isNotEmpty) return cleaned;
      }
    }
    return null;
  }

  /// Exposed helper for Share Sheet & Copy action to generate localized social/clipboard text.
  static String buildShareCaption(
    HistoryLogViewModel vm, {
    required String cardLang,
    bool includeNote = true,
    bool includeReference = true,
    String calendarPref = 'auto',
    int hijriOffsetDays = 0,
  }) {
    final isFa = cardLang == 'fa';
    final stamp = formatShareTimestamp(
      vm.log.timestamp,
      cardLang: cardLang,
      calendarPref: calendarPref,
      hijriOffsetDays: hijriOffsetDays,
    );
    final lines = <String>[];

    if (isFa) {
      lines.add('🔔 هشدار ${vm.primarySymbol} (${vm.exchangeLabel})');
      lines.add('📌 ${vm.conditionHeadline}');
      lines.add('💰 قیمت لحظه اجرا: ${vm.formattedTriggeredValue}');
      if (includeReference && vm.formattedTargetText != null) {
        lines.add('🎯 هدف: ${vm.formattedTargetText}');
      }
      if (includeReference && vm.formattedPreviousPrice != null) {
        lines.add('📊 مبنا/قبلی: ${vm.formattedPreviousPrice}');
      }
      if (vm.formattedMovePercent != null) {
        lines.add('📈 تغییر: ${vm.formattedMovePercent}');
      }
      if (includeNote && vm.hasNote) {
        lines.add('📝 ${vm.cleanedNote}');
      }
      lines.add('🕒 $stamp');
      lines.add('⚡ اپ ANI PriceAlert | ربات تلگرام: ${AppConfig.telegramBotUsername}');
    } else {
      lines.add('🔔 ${vm.primarySymbol} Alert (${vm.exchangeLabel})');
      lines.add('📌 ${vm.conditionHeadline}');
      lines.add('💰 Triggered: ${vm.formattedTriggeredValue}');
      if (includeReference && vm.formattedTargetText != null) {
        lines.add('🎯 Target: ${vm.formattedTargetText}');
      }
      if (includeReference && vm.formattedPreviousPrice != null) {
        lines.add('📊 Previous: ${vm.formattedPreviousPrice}');
      }
      if (vm.formattedMovePercent != null) {
        lines.add('📈 Move: ${vm.formattedMovePercent}');
      }
      if (includeNote && vm.hasNote) {
        lines.add('📝 ${vm.cleanedNote}');
      }
      lines.add('🕒 $stamp');
      lines.add('⚡ ANI PriceAlert App | Telegram Bot: ${AppConfig.telegramBotUsername}');
    }

    return lines.join('\n');
  }
}
