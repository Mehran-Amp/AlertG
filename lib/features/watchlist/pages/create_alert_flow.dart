import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/localization/symbol_localizer.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/crypto_icons.dart';
import '../../../core/utils/format_utils.dart';
import '../../alert_engine/models/alert_rule.dart';
import '../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../exchanges/base/crypto_catalog_service.dart';
import '../../exchanges/base/currency_pair.dart';
import '../../exchanges/base/exchange.dart';
import '../../exchanges/registry/exchange_catalog.dart';
import '../../exchanges/registry/exchange_registry.dart';
import '../../exchanges/stocks/global_stocks_exchange.dart';
import '../../exchanges/stocks/iran_domestic_exchange.dart';
import '../../iran_bourse/alerts/bourse_alert_flow.dart';
import '../../settings/services/settings_service.dart';
import '../../settings/services/sound_manager.dart';
import '../../../core/services/catalog_sync_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/utils/symbol_filter_helper.dart';
import '../../auth/widgets/sign_in_sheet.dart';
import '../utils/check_now_feedback_helper.dart';

enum CheckUnit { seconds, minutes, hours, days }

enum MarketFlowType {
  none,
  crypto,
  macro,
  iran,
}

class CreateAlertFlow extends StatefulWidget {
  final ExchangeRegistry registry;
  final JsonAlertRuleRepository repository;
  final AlertRule? initialRule;

  const CreateAlertFlow({
    super.key,
    required this.registry,
    required this.repository,
    this.initialRule,
  });

  static Future<bool?> open(
    BuildContext context, {
    required ExchangeRegistry registry,
    required JsonAlertRuleRepository repository,
    AlertRule? initialRule,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CreateAlertFlow(
          registry: registry,
          repository: repository,
          initialRule: initialRule,
        ),
      ),
    );
  }

  @override
  State<CreateAlertFlow> createState() => _CreateAlertFlowState();
}

class _CreateAlertFlowState extends State<CreateAlertFlow> {
  MarketFlowType _flowType = MarketFlowType.none;
  int _step = 1;

  // Crypto Flow State
  Exchange? _selectedExchange;
  String _exchangeSearchQuery = '';
  List<CurrencyPair> _exchangePairs = [];
  bool _isLoadingPairs = false;
  String _pairSearchQuery = '';
  CurrencyPair? _selectedPair;

  // Macro Flow State
  String _macroCategoryFilter = 'all';
  String _macroSearchQuery = '';
  final TextEditingController _macroSearchController = TextEditingController();
  Map<String, dynamic>? _selectedMacroAsset;
  final Map<String, double> _macroLivePrices = {};

  // Iran Flow State
  Exchange? _selectedIranExchange;
  String _iranCategoryFilter = 'all';
  String _iranSearchQuery = '';
  Map<String, dynamic>? _selectedIranDomesticAsset;
  final Map<String, double> _iranLivePrices = {};
  Map<String, dynamic>? _iranMarketsStatus;
  final Map<String, Map<String, dynamic>> _iranItemMeta = {};

  // Snapshot
  double? _currentPrice;
  bool _isLoadingPrice = false;

  // Frequency
  CheckUnit _checkUnit = CheckUnit.hours;
  late final TextEditingController _unitValueController;

  // Condition
  AlertConditionType _conditionType = AlertConditionType.percentChange;
  AlertDirection _direction = AlertDirection.bothSides;
  BothWayBehavior _bothWayBehavior = BothWayBehavior.oco;
  late final TextEditingController _percentController;
  late final TextEditingController _deltaAbsoluteController;
  late final TextEditingController _targetPriceController;
  late final TextEditingController _upperPriceController;
  late final TextEditingController _upperNoteController;
  late final TextEditingController _lowerPriceController;
  late final TextEditingController _lowerNoteController;

  // Custom Notification, Sound & Note
  late final TextEditingController _customNoteController;
  String _selectedUpperSound = 'bullish_rise';
  String _selectedLowerSound = 'alarm_siren';
  bool _soundEnabled = true;
  bool _ttsEnabled = false;
  bool _vibrationEnabled = true;
  bool _flashEnabled = false;
  bool _breakThroughQuiet = false;
  bool _preferServerProxy = false;

  @override
  void initState() {
    super.initState();

    if (widget.initialRule != null) {
      final rule = widget.initialRule!;
      _conditionType = rule.conditionType;
      _direction = rule.direction;
      _bothWayBehavior = rule.bothWayBehavior;
      _currentPrice = rule.currentDisplayPrice;
      _selectedUpperSound = rule.upperSound ?? rule.customSound ?? 'bullish_rise';
      _selectedLowerSound = rule.lowerSound ?? rule.customSound ?? 'alarm_siren';
      _soundEnabled = rule.soundEnabled;
      _ttsEnabled = rule.ttsEnabled;
      _vibrationEnabled = rule.vibrationEnabled;
      _flashEnabled = rule.flashEnabled;
      _breakThroughQuiet = rule.breakThroughQuiet;
      _customNoteController = TextEditingController(text: rule.customNote ?? '');

      // Determine Interval Unit and Value
      final secs = rule.checkIntervalSeconds;
      if (secs % 86400 == 0 && secs >= 86400) {
        _checkUnit = CheckUnit.days;
        _unitValueController = TextEditingController(text: (secs ~/ 86400).toString());
      } else if (secs % 3600 == 0 && secs >= 3600) {
        _checkUnit = CheckUnit.hours;
        _unitValueController = TextEditingController(text: (secs ~/ 3600).toString());
      } else if (secs % 60 == 0 && secs >= 60) {
        _checkUnit = CheckUnit.minutes;
        _unitValueController = TextEditingController(text: (secs ~/ 60).toString());
      } else {
        _checkUnit = CheckUnit.seconds;
        _unitValueController = TextEditingController(text: secs.toString());
      }

      final rawPct = rule.percent ?? 2.5;
      final pctText = (rawPct == rawPct.roundToDouble()) ? rawPct.toInt().toString() : rawPct.toString();
      _percentController = TextEditingController(
        text: pctText,
      );
      _deltaAbsoluteController = TextEditingController(
        text: rule.deltaAbsolute != null
            ? FormatUtils.formatInputNumberForUnit(rule.deltaAbsolute!, rule.counterCurrency)
            : '',
      );
      _targetPriceController = TextEditingController(
        text: rule.targetPrice != null
            ? FormatUtils.formatInputNumberForUnit(rule.targetPrice!, rule.counterCurrency)
            : (_currentPrice != null
                ? FormatUtils.formatInputNumberForUnit(_currentPrice!, rule.counterCurrency)
                : ''),
      );
      _upperPriceController = TextEditingController(
        text: rule.upperTargetPrice != null
            ? FormatUtils.formatInputNumberForUnit(rule.upperTargetPrice!, rule.counterCurrency)
            : '',
      );
      _upperNoteController = TextEditingController(
        text: rule.upperNote ?? '',
      );
      _lowerPriceController = TextEditingController(
        text: rule.lowerTargetPrice != null
            ? FormatUtils.formatInputNumberForUnit(rule.lowerTargetPrice!, rule.counterCurrency)
            : '',
      );
      _lowerNoteController = TextEditingController(
        text: rule.lowerNote ?? '',
      );

      // Determine Market Type
      if (rule.exchangeId == 'global_stocks') {
        _flowType = MarketFlowType.macro;
        _step = 2;
        _selectedMacroAsset = GlobalStocksExchange.predefinedStocks.firstWhere(
          (s) => s['symbol'] == rule.baseCurrency,
          orElse: () => {
            'symbol': rule.baseCurrency,
            'name': rule.pair.displayName,
            'nameFa': rule.pair.displayName,
            'cat': 'Custom',
            'price': rule.currentDisplayPrice ?? 0.0,
          },
        );
      } else if (rule.exchangeId == 'iran_market') {
        _flowType = MarketFlowType.iran;
        _step = 2;
        _selectedIranDomesticAsset = IranDomesticExchange.predefinedAssets.firstWhere(
          (s) => s['symbol'] == rule.baseCurrency,
          orElse: () => {
            'symbol': rule.baseCurrency,
            'name': rule.pair.displayName,
            'nameFa': rule.pair.displayName,
            'cat': 'Custom',
            'unit': 'تومان',
            'price': rule.currentDisplayPrice ?? 0.0,
          },
        );
      } else if (['tabdeal', 'kifpool'].contains(rule.exchangeId)) {
        _flowType = MarketFlowType.iran;
        _step = 3;
        _selectedIranExchange = widget.registry.get(rule.exchangeId);
        _selectedExchange = _selectedIranExchange;
        _selectedPair = rule.pair;
      } else {
        _flowType = MarketFlowType.crypto;
        _step = 3;
        _selectedExchange = widget.registry.get(rule.exchangeId);
        _selectedPair = rule.pair;
      }
    } else {
      _checkUnit = CheckUnit.hours;
      _unitValueController = TextEditingController(text: '1');
      _percentController = TextEditingController();
      _deltaAbsoluteController = TextEditingController();
      _targetPriceController = TextEditingController();
      _upperPriceController = TextEditingController();
      _upperNoteController = TextEditingController();
      _lowerPriceController = TextEditingController();
      _lowerNoteController = TextEditingController();
      _customNoteController = TextEditingController();
      _selectedUpperSound = 'bullish_rise';
      _selectedLowerSound = 'alarm_siren';
      _soundEnabled = true;
      _vibrationEnabled = true;
      _flashEnabled = false;
      _breakThroughQuiet = false;
    }

    _loadIranMarketOverview();
  }

  @override
  void dispose() {
    _unitValueController.dispose();
    _percentController.dispose();
    _deltaAbsoluteController.dispose();
    _targetPriceController.dispose();
    _upperPriceController.dispose();
    _upperNoteController.dispose();
    _lowerPriceController.dispose();
    _lowerNoteController.dispose();
    _customNoteController.dispose();
    _macroSearchController.dispose();
    super.dispose();
  }

  int _maxUnitValue(CheckUnit unit) {
    switch (unit) {
      case CheckUnit.seconds:
        return 3600;
      case CheckUnit.minutes:
        return 1440;
      case CheckUnit.hours:
        return 168;
      case CheckUnit.days:
        return 7;
    }
  }

  int _parsedUnitValue() {
    final normalized = FormatUtils.normalizePersianDigits(_unitValueController.text.trim());
    final parsed = int.tryParse(normalized);
    if (parsed == null || parsed < 1) return 1;
    return parsed.clamp(1, _maxUnitValue(_checkUnit));
  }

  void _stepUnitValue(int delta) {
    final current = _parsedUnitValue();
    final next = (current + delta).clamp(1, _maxUnitValue(_checkUnit));
    setState(() {
      _unitValueController.text = next.toString();
    });
  }

  void _selectCheckUnit(CheckUnit unit) {
    final current = _parsedUnitValue();
    final clamped = current.clamp(1, _maxUnitValue(unit));
    setState(() {
      _checkUnit = unit;
      _unitValueController.text = clamped.toString();
    });
  }

  int _calculateTotalIntervalSeconds() {
    final value = _parsedUnitValue();
    final isCrypto = (_flowType == MarketFlowType.crypto);
    switch (_checkUnit) {
      case CheckUnit.seconds:
        return (value * 1).clamp(isCrypto ? 2 : 180, 86400 * 7);
      case CheckUnit.minutes:
        return (value * 60).clamp(60, 86400 * 7);
      case CheckUnit.hours:
        return (value * 3600).clamp(3600, 86400 * 7);
      case CheckUnit.days:
        return (value * 86400).clamp(86400, 86400 * 7);
    }
  }

  String _formatCalculatedInterval(String lang) {
    final val = _parsedUnitValue();
    switch (_checkUnit) {
      case CheckUnit.seconds:
        return '$val ${AppStrings.get('seconds', lang)}';
      case CheckUnit.minutes:
        return '$val ${AppStrings.get('minutes', lang)}';
      case CheckUnit.hours:
        return '$val ${AppStrings.get('hours', lang)}';
      case CheckUnit.days:
        return '$val ${AppStrings.get('days', lang)}';
    }
  }

  void _onExchangeChosen(Exchange exchange) {
    setState(() {
      _selectedExchange = exchange;
      _step = 2;
    });
    _fetchPairsForSelectedExchange();
  }

  Future<void> _fetchPairsForSelectedExchange({bool forceRefresh = false}) async {
    if (_selectedExchange == null) return;
    setState(() => _isLoadingPairs = true);
    try {
      final pairs = forceRefresh
          ? await widget.registry.refreshCurrencyPairs(_selectedExchange!.id)
          : await widget.registry.getCurrencyPairs(_selectedExchange!.id);
      if (mounted) {
        setState(() {
          _exchangePairs = pairs;
          _isLoadingPairs = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _exchangePairs = [];
          _isLoadingPairs = false;
        });
      }
    }
  }

  String _formatSmartPrice(double price, String quoteCurrency) {
    final settings = context.read<SettingsService>().settings;
    final lang = settings.language;
    final usePersianDigits = settings.usePersianPriceDigits;
    String finish(String raw) => FormatUtils.localizeNumericDisplay(
          raw,
          lang: lang,
          persianDigits: usePersianDigits,
        );

    // 1. Check for scaled currency abbreviation (e.g. quoteCurrency == 'Billion USD', 'B USD', 'M USD', 'TOTAL')
    final scaled = FormatUtils.formatScaledCurrencyPrice(
      price,
      quoteCurrency,
      lang: lang,
      persianDigits: usePersianDigits,
    );
    if (scaled != null) {
      return scaled;
    }
    if (quoteCurrency == 'Billion USD' || quoteCurrency == 'B USD') {
      return FormatUtils.formatScaledCurrencyPrice(
            price,
            'B USD',
            lang: lang,
            persianDigits: usePersianDigits,
          ) ??
          finish('\$${_formatInputNumber(price, 'B USD')}B');
    }

    final upper = quoteCurrency.toUpperCase();
    final isToman = upper == 'TMN' || upper == 'IRT' || upper == 'TOMAN' || quoteCurrency == 'تومان' || quoteCurrency == 'ت';
    if (_flowType == MarketFlowType.iran || isToman) {
      return FormatUtils.formatIranPrice(
        price,
        unit: quoteCurrency,
        lang: lang,
        persianDigits: usePersianDigits,
      );
    }
    final numStr = _formatInputNumber(price, quoteCurrency);
    final isRials = upper == 'IRR' || upper == 'RLS' || quoteCurrency == 'ریال';
    if (isRials) {
      final rNum = FormatUtils.formatPrice(
        price,
        showSymbol: false,
        lang: lang,
        persianDigits: usePersianDigits,
      );
      final rUnit = FormatUtils.resolveCurrencyDisplayName(quoteCurrency, lang: lang);
      return '$rNum $rUnit';
    } else if (quoteCurrency == 'EUR') {
      return finish('\u202A€$numStr\u202C');
    } else if (quoteCurrency == 'GBP') {
      return finish('\u202A£$numStr\u202C');
    } else if (quoteCurrency == 'BTC') {
      return finish('\u202A₿${price.toStringAsFixed(8)}\u202C');
    } else if (quoteCurrency == '%' || upper == 'BTC.D' || upper == 'USDT.D' || upper == 'ETH.D') {
      return finish('${price.toStringAsFixed(2)}%');
    } else if (quoteCurrency == 'pts') {
      return finish('$numStr pts');
    } else if (quoteCurrency == 'JPY' || quoteCurrency == 'CNY') {
      return finish('\u202A¥$numStr\u202C');
    } else if (quoteCurrency == 'CHF') {
      return finish('$numStr CHF');
    } else if (quoteCurrency == 'CAD') {
      return finish('\u202AC\$$numStr\u202C');
    } else if (quoteCurrency == 'TRY') {
      return finish('\u202A₺$numStr\u202C');
    } else if (quoteCurrency == 'AED') {
      return finish('$numStr AED');
    } else {
      return finish('\u202A\$$numStr\u202C');
    }
  }

  String _resolveActiveQuoteCurrency([String? quoteCurrency]) {
    return quoteCurrency ??
        (_selectedMacroAsset != null ? (_selectedMacroAsset!['unit'] as String?) : null) ??
        _selectedPair?.counterCurrency ??
        (_flowType == MarketFlowType.iran
            ? (_selectedIranDomesticAsset?['unit'] as String? ?? 'TMN')
            : (_selectedExchange?.defaultCounterCurrency ?? 'USD'));
  }

  String _formatInputNumber(double price, [String? quoteCurrency]) {
    final quote = _resolveActiveQuoteCurrency(quoteCurrency);
    return FormatUtils.formatInputNumberForUnit(price, quote);
  }

  String _formatSmartNumber(double price, [String? quoteCurrency]) {
    return _formatInputNumber(price, quoteCurrency);
  }

  String _resolvePriceChangeUnitLabel(String lang) {
    final quote = _resolveActiveQuoteCurrency().trim();
    final upper = quote.toUpperCase();
    if (upper == 'USD' || upper == 'USDT' || upper == 'USDC' || upper == 'FDUSD') {
      return '\$';
    }
    return FormatUtils.resolveCurrencyDisplayName(quote, lang: lang);
  }

  String _suggestPriceChangeHint() {
    final p = _currentPrice;
    if (p == null || p <= 0) return '500';
    if (p >= 10000) return '500';
    if (p >= 1000) return '50';
    if (p >= 100) return '5';
    if (p >= 10) return '1';
    if (p >= 1) return '0.01';
    return '0.001';
  }

  Future<void> _fetchLivePriceForSelectedAsset() async {
    // 0. Iran Domestic Asset Special Handling (Bonbast, TSETMC & Tabdeal/Kifpool)
    if (_flowType == MarketFlowType.iran && _selectedIranDomesticAsset != null) {
      final sym = _selectedIranDomesticAsset!['symbol'] as String;
      final unit = (_selectedIranDomesticAsset!['unit'] as String?) ?? 'TMN';
      final pair = CurrencyPair(baseCurrency: sym, counterCurrency: unit, marketSymbol: sym);

      setState(() => _isLoadingPrice = true);

      // 1. Primary: Server fetch with 60s Bonbast / 5s Tabdeal-Kifpool cache
      try {
        final details = await ServerAlertService.fetchPriceDetailsViaServer('iran_market', sym);
        if (details != null && mounted) {
          final serverPrice = (details['price'] as num?)?.toDouble();
          if (serverPrice != null && serverPrice > 0) {
            setState(() {
              _iranItemMeta[sym] = details;
              _iranLivePrices[sym] = serverPrice;
              _currentPrice = serverPrice;
              _targetPriceController.text = _formatSmartNumber(serverPrice);
              _preferServerProxy = true;
              _isLoadingPrice = false;
            });
            return;
          }
        }
      } catch (_) {}

      // 2. Fallback: Local adapter fetch
      try {
        final snapshot = await widget.registry.fetchSnapshotFrom('iran_market', pair).timeout(const Duration(seconds: 10));
        if (snapshot != null && snapshot.price > 0 && mounted) {
          setState(() {
            _iranLivePrices[sym] = snapshot.price;
            _currentPrice = snapshot.price;
            _targetPriceController.text = _formatSmartNumber(snapshot.price);
            _preferServerProxy = false;
            _isLoadingPrice = false;
          });
          return;
        }
      } catch (_) {}

      if (mounted) setState(() => _isLoadingPrice = false);
      return;
    }

    if (_selectedPair == null || _selectedExchange == null) return;
    setState(() {
      _isLoadingPrice = true;
    });

    final exchangeId = _selectedExchange!.id;
    final isRegistered = widget.registry.get(exchangeId) != null;

    // 1. Fetch via registered adapter (server-first via ServerPriceGateway + direct fallback)
    if (isRegistered) {
      try {
        final snapshot = await widget.registry.fetchSnapshotFrom(
          exchangeId,
          _selectedPair!,
        ).timeout(const Duration(seconds: 12));

        if (snapshot != null && snapshot.price > 0 && mounted) {
          setState(() {
            _currentPrice = snapshot.price;
            _targetPriceController.text = _formatSmartNumber(snapshot.price);
            _preferServerProxy = false;
            _isLoadingPrice = false;
          });
          return;
        }
      } catch (_) {
        // Both server gateway and direct adapter fallback failed
      }
    } else {
      // 2. Fallback if exchange adapter is not registered in registry
      try {
        final serverPrice = await ServerAlertService.fetchPriceViaServer(
          exchangeId,
          _selectedPair!.marketSymbol,
        );

        if (serverPrice != null && serverPrice > 0 && mounted) {
          setState(() {
            _currentPrice = serverPrice;
            _targetPriceController.text = _formatSmartNumber(serverPrice);
            _preferServerProxy = true;
            _isLoadingPrice = false;
          });
          return;
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() => _isLoadingPrice = false);
    }
  }

  Future<void> _onIranDomesticAssetChosen(Map<String, dynamic> asset) async {
    final sym = asset['symbol'] as String;
    final initialLivePrice = _iranLivePrices[sym] ?? (asset['price'] as num?)?.toDouble();
    setState(() {
      _selectedIranDomesticAsset = asset;
      _selectedIranExchange = null;
      _selectedExchange = null;
      _selectedPair = null;
      _step = 2;
      _isLoadingPrice = true;
      _currentPrice = initialLivePrice;
      if (_currentPrice != null && _currentPrice! > 0) {
        _targetPriceController.text = _formatSmartNumber(_currentPrice!);
      }
    });

    final unit = (asset['unit'] as String?) ?? 'TMN';
    final pair = CurrencyPair(baseCurrency: sym, counterCurrency: unit, marketSymbol: sym);

    // 1. Primary: Live Server fetch (/api/price/iran_market/<SYM>) with 60s Bonbast / 5s Tabdeal-Kifpool cache
    try {
      final details = await ServerAlertService.fetchPriceDetailsViaServer('iran_market', sym);
      if (details != null && mounted) {
        final serverPrice = (details['price'] as num?)?.toDouble();
        if (serverPrice != null && serverPrice > 0) {
          setState(() {
            _iranItemMeta[sym] = details;
            _iranLivePrices[sym] = serverPrice;
            _currentPrice = serverPrice;
            _targetPriceController.text = _formatSmartNumber(serverPrice);
            _preferServerProxy = true;
            _isLoadingPrice = false;
          });
          return;
        }
      }
    } catch (_) {}

    // 2. Fallback: Local adapter fetch
    try {
      final snapshot = await widget.registry.fetchSnapshotFrom('iran_market', pair).timeout(const Duration(seconds: 10));
      if (snapshot != null && snapshot.price > 0 && mounted) {
        setState(() {
          _iranLivePrices[sym] = snapshot.price;
          _currentPrice = snapshot.price;
          _targetPriceController.text = _formatSmartNumber(snapshot.price);
          _preferServerProxy = false;
          _isLoadingPrice = false;
        });
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _isLoadingPrice = false);
    }
  }

  Future<void> _loadIranMarketOverview() async {
    try {
      final overview = await ServerAlertService.fetchMarketsOverview();
      if (overview != null && mounted) {
        setState(() {
          if (overview['markets'] is Map<String, dynamic>) {
            _iranMarketsStatus = overview['markets'] as Map<String, dynamic>;
          }
          final items = overview['items'] as Map<String, dynamic>?;
          if (items != null) {
            items.forEach((key, val) {
              if (val is Map<String, dynamic>) {
                _iranItemMeta[key] = val;
                final p = (val['price'] as num?)?.toDouble();
                if (p != null && p > 0) {
                  _iranLivePrices[key] = p;
                }
              }
            });
          }
        });
      }
    } catch (e) {
      debugPrint('⚠️ Error fetching Iran market overview: $e');
    }
  }

  Future<void> _onPairChosen(CurrencyPair pair) async {
    setState(() {
      _selectedPair = pair;
      _step = 3;
      _isLoadingPrice = true;
      _currentPrice = null;
    });

    await _fetchLivePriceForSelectedAsset();
  }

  Future<void> _onMacroAssetChosen(Map<String, dynamic> asset) async {
    setState(() {
      _selectedMacroAsset = asset;
      _step = 2;
      _isLoadingPrice = true;
    });

    final sym = asset['symbol'] as String;
    final unit = (asset['unit'] as String?) ?? 'USD';
    final pair = CurrencyPair(baseCurrency: sym, counterCurrency: unit, marketSymbol: '$sym/USD');

    // 1. Try local direct fetch first
    try {
      final snapshot = await widget.registry.fetchSnapshotFrom('global_stocks', pair).timeout(const Duration(seconds: 10));
      if (snapshot != null && snapshot.price > 0 && mounted) {
        setState(() {
          _macroLivePrices[sym] = snapshot.price;
          _currentPrice = snapshot.price;
          _targetPriceController.text = FormatUtils.formatInputNumberForUnit(snapshot.price, unit);
          _preferServerProxy = false;
          _isLoadingPrice = false;
        });
        return;
      }
    } catch (e) {
      debugPrint('Local stock price fetch failed for $sym: $e');
    }

    // 2. Server Fallback for Stocks & Macro
    try {
      final serverPrice = await ServerAlertService.fetchPriceViaServer('global_stocks', sym);
      if (serverPrice != null && serverPrice > 0 && mounted) {
        setState(() {
          _macroLivePrices[sym] = serverPrice;
          _currentPrice = serverPrice;
          _targetPriceController.text = FormatUtils.formatInputNumberForUnit(serverPrice, unit);
          _preferServerProxy = true;
          _isLoadingPrice = false;
        });
        return;
      }
    } catch (e) {
      debugPrint('Server fallback price fetch failed for $sym: $e');
    }

    if (mounted) {
      setState(() {
        _isLoadingPrice = false;
      });
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final lang = widget.initialRule?.language ?? 'fa';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(lang == 'fa'
              ? 'دریافت قیمت زنده $sym از منابع محلی و سرور امکان‌پذیر نبود. می‌توانید قیمت هدف را به صورت دستی وارد نمایید.'
              : 'Could not fetch live price for $sym from providers or server. You may enter target price manually.'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _saveAlert(String lang) async {
    final intervalSeconds = _calculateTotalIntervalSeconds();

    // Enforce check interval rules: minimum 2 seconds for crypto (sub-second engine), 180 seconds for non-crypto
    final isCrypto = (_flowType == MarketFlowType.crypto);
    final minInterval = isCrypto ? 2 : 180;
    if (intervalSeconds < minInterval) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final isRtl = (lang == 'fa' || lang == 'ar' || lang == 'ckb');
      final msg = isCrypto
          ? (isRtl
              ? '⏱️ حداقل زمان پایش آلارم رمزارز ۲ ثانیه است.'
              : '⏱️ Minimum check interval for crypto is 2 seconds.')
          : (isRtl
              ? '⏱️ حداقل زمان پایش آلارم باید ۳ دقیقه (۱۸۰ ثانیه) یا بیشتر باشد.'
              : '⏱️ Minimum check interval must be 3 minutes (180 seconds) or more.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
      return;
    }

    String exchangeId;
    CurrencyPair pair;

    if (_flowType == MarketFlowType.crypto) {
      if (_selectedExchange == null || _selectedPair == null) return;
      exchangeId = _selectedExchange!.id;
      pair = _selectedPair!;
    } else if (_flowType == MarketFlowType.iran) {
      if (_selectedIranDomesticAsset != null) {
        exchangeId = 'iran_market';
        final sym = _selectedIranDomesticAsset!['symbol'] as String;
        final unit = (_selectedIranDomesticAsset!['unit'] as String?) ?? 'TMN';
        pair = CurrencyPair(
          baseCurrency: sym,
          counterCurrency: unit,
          marketSymbol: sym,
        );
      } else if (_selectedIranExchange != null && _selectedPair != null) {
        exchangeId = _selectedIranExchange!.id;
        pair = _selectedPair!;
      } else {
        return;
      }
    } else {
      if (_selectedMacroAsset == null) return;
      exchangeId = 'global_stocks';
      final sym = _selectedMacroAsset!['symbol'] as String;
      final unit = (_selectedMacroAsset!['unit'] as String?) ?? 'USD';
      pair = CurrencyPair(
        baseCurrency: sym,
        counterCurrency: unit,
        marketSymbol: '$sym/USD',
      );
    }

    double? percent;
    double? deltaAbsolute;
    double? targetPrice;
    double? upperTargetPrice;
    String? upperNote;
    double? lowerTargetPrice;
    String? lowerNote;

    if (_conditionType == AlertConditionType.percentChange) {
      final textVal = _percentController.text.trim();
      final parsed = double.tryParse(FormatUtils.normalizePersianDigits(textVal));
      if (parsed == null || parsed <= 0) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(lang == 'fa'
                ? 'لطفاً درصد نوسان مورد نظر خود را وارد کنید (مثال: ۲.۵٪)'
                : 'Please enter a target percentage (e.g. 2.5%)'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
        return;
      }
      if (_flowType == MarketFlowType.iran) {
        percent = parsed.roundToDouble(); // Integer percentage only for Iran market
      } else {
        percent = parsed;
      }
    } else if (_conditionType == AlertConditionType.absolutePriceChange) {
      final rawText = FormatUtils.normalizePersianDigits(_deltaAbsoluteController.text.trim())
          .replaceAll(',', '')
          .replaceAll('،', '')
          .replaceAll(' ', '');
      final parsed = double.tryParse(rawText);
      if (parsed == null || !parsed.isFinite || parsed <= 0) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppStrings.get('price_change_required', lang)),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
        return;
      }
      deltaAbsolute = parsed;
    } else if (_conditionType == AlertConditionType.priceThreshold && _direction == AlertDirection.bothSides) {
      upperTargetPrice = double.tryParse(FormatUtils.normalizePersianDigits(_upperPriceController.text.trim()));
      lowerTargetPrice = double.tryParse(FormatUtils.normalizePersianDigits(_lowerPriceController.text.trim()));
      upperNote = _upperNoteController.text.trim().isNotEmpty ? _upperNoteController.text.trim() : null;
      lowerNote = _lowerNoteController.text.trim().isNotEmpty ? _lowerNoteController.text.trim() : null;

      if (upperTargetPrice == null && lowerTargetPrice == null) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(lang == 'fa' ? 'لطفاً حداقل یکی از قیمت‌های حد بالا یا حد پایین را وارد کنید' : 'Please enter at least Upper Price or Lower Price'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
        return;
      }
    } else {
      targetPrice = double.tryParse(FormatUtils.normalizePersianDigits(_targetPriceController.text.trim()));
      if (targetPrice == null) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppStrings.get('target_price_required', lang)),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
        return;
      }
    }

    final customNote = _customNoteController.text.trim().isNotEmpty
        ? _customNoteController.text.trim()
        : null;

    // Ensure live current price is available for percentage / absolute price change calculation
    var liveBasePrice = _currentPrice;
    if (liveBasePrice == null || liveBasePrice <= 0) {
      liveBasePrice = await ServerAlertService.fetchPriceViaServer(exchangeId, pair.marketSymbol);
    }

    // Calculate real effective target price for server (never send 0.0 or 1.0 fallback for relative rules)
    double effectiveTargetPrice;
    if (_conditionType == AlertConditionType.percentChange ||
        _conditionType == AlertConditionType.absolutePriceChange) {
      if (liveBasePrice == null || liveBasePrice <= 0) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(lang == 'fa'
                ? 'برای نمادهای فاقد قیمت یا بازار بسته، لطفاً نوع شرط را روی «رسیدن به قیمت هدف» بگذارید تا بتوانید قیمت دلخواه خود را مستقیماً وارد کنید.'
                : 'For symbols without live price, please use "Target Price" condition to set your desired price directly.'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
        return;
      }
      final baseP = liveBasePrice;
      if (_conditionType == AlertConditionType.percentChange) {
        final p = percent ?? 2.5;
        if (_direction == AlertDirection.below) {
          effectiveTargetPrice = baseP * (1.0 - (p / 100.0));
        } else {
          effectiveTargetPrice = baseP * (1.0 + (p / 100.0));
        }
      } else {
        final d = deltaAbsolute ?? 0.0;
        if (_direction == AlertDirection.below) {
          effectiveTargetPrice = (baseP - d) > 0 ? (baseP - d) : 0.0;
        } else {
          effectiveTargetPrice = baseP + d;
        }
      }
    } else {
      effectiveTargetPrice = targetPrice ?? upperTargetPrice ?? lowerTargetPrice ?? liveBasePrice ?? 0.0;
    }

    final realUserId = await ServerAlertService.getEffectiveUserId();

    if (widget.initialRule != null) {
      final derivedTriggerMode = (_conditionType == AlertConditionType.priceThreshold && _bothWayBehavior != BothWayBehavior.dualActive ||
              _conditionType == AlertConditionType.queueBuy ||
              _conditionType == AlertConditionType.queueSell ||
              _conditionType == AlertConditionType.volumeAbove ||
              (_conditionType == AlertConditionType.percentChange &&
                  _direction != AlertDirection.bothSides))
          ? TriggerMode.oneShot
          : TriggerMode.recurring;
      final primarySound = _direction == AlertDirection.above
          ? _selectedUpperSound
          : _selectedLowerSound;
      final updatedRule = widget.initialRule!.copyWith(
        baseCurrency: pair.baseCurrency,
        counterCurrency: pair.counterCurrency,
        marketSymbol: pair.marketSymbol,
        exchangeId: exchangeId,
        checkIntervalSeconds: intervalSeconds,
        conditionType: _conditionType,
        direction: _direction,
        bothWayBehavior: _bothWayBehavior,
        triggerMode: derivedTriggerMode,
        percent: percent,
        clearPercent: percent == null,
        deltaAbsolute: deltaAbsolute,
        clearDeltaAbsolute: deltaAbsolute == null,
        targetPrice: targetPrice,
        clearTargetPrice: targetPrice == null,
        upperTargetPrice: upperTargetPrice,
        clearUpperTargetPrice: upperTargetPrice == null,
        upperNote: upperNote,
        clearUpperNote: upperNote == null,
        lowerTargetPrice: lowerTargetPrice,
        clearLowerTargetPrice: lowerTargetPrice == null,
        lowerNote: lowerNote,
        clearLowerNote: lowerNote == null,
        customNote: customNote,
        customSound: primarySound,
        upperSound: _selectedUpperSound,
        lowerSound: _selectedLowerSound,
        language: lang,
        soundEnabled: _soundEnabled,
        ttsEnabled: _ttsEnabled,
        vibrationEnabled: _vibrationEnabled,
        flashEnabled: _flashEnabled,
        breakThroughQuiet: _breakThroughQuiet,
        preferServerProxy: _preferServerProxy,
        basePrice: liveBasePrice ?? widget.initialRule!.basePrice,
        lastCheckedPrice: liveBasePrice ?? widget.initialRule!.lastCheckedPrice,
        previousPrice: (liveBasePrice != null && widget.initialRule!.lastCheckedPrice != null && (liveBasePrice - widget.initialRule!.lastCheckedPrice!).abs() > 1e-8)
            ? widget.initialRule!.lastCheckedPrice
            : (widget.initialRule!.previousPrice ?? widget.initialRule!.basePrice),
      );
      await widget.repository.saveRule(updatedRule);
      // Sync to Python Alert Engine
      ServerAlertService.createAlertOnServer(
        ruleId: updatedRule.uuid,
        userId: realUserId,
        exchange: exchangeId,
        symbol: pair.marketSymbol,
        targetPrice: effectiveTargetPrice,
        condition: _direction == AlertDirection.below ? 'BELOW' : (_direction == AlertDirection.bothSides ? 'BOTHSIDES' : 'ABOVE'),
        conditionType: _conditionType.name,
        direction: _direction.name,
        bothWayBehavior: _bothWayBehavior.name,
        percent: percent,
        deltaAbsolute: deltaAbsolute,
        upperTargetPrice: upperTargetPrice,
        upperNote: upperNote,
        lowerTargetPrice: lowerTargetPrice,
        lowerNote: lowerNote,
        basePrice: updatedRule.basePrice,
        baseCurrency: pair.baseCurrency,
        counterCurrency: pair.counterCurrency,
        marketSymbol: pair.marketSymbol,
        language: lang,
        preferServerProxy: _preferServerProxy,
        checkIntervalSeconds: intervalSeconds,
        note: customNote ?? upperNote ?? lowerNote,
        triggerMode: updatedRule.triggerMode == TriggerMode.recurring ? 'recurring' : 'oneShot',
        soundEnabled: _soundEnabled,
        vibrationEnabled: _vibrationEnabled,
        flashEnabled: _flashEnabled,
        ttsEnabled: _ttsEnabled,
        sound: primarySound,
        upperSound: _selectedUpperSound,
        lowerSound: _selectedLowerSound,
        rawRule: updatedRule.toJson(),
      );
    } else {
      final primarySound = _direction == AlertDirection.above
          ? _selectedUpperSound
          : _selectedLowerSound;
      debugPrint('🔍 [Create] _flashEnabled = $_flashEnabled');
      final newRule = AlertRule.create(
        pair: pair,
        exchangeId: exchangeId,
        checkIntervalSeconds: intervalSeconds,
        conditionType: _conditionType,
        direction: _direction,
        bothWayBehavior: _bothWayBehavior,
        percent: percent,
        deltaAbsolute: deltaAbsolute,
        targetPrice: targetPrice,
        upperTargetPrice: upperTargetPrice,
        upperNote: upperNote,
        lowerTargetPrice: lowerTargetPrice,
        lowerNote: lowerNote,
        customNote: customNote,
        customSound: primarySound,
        upperSound: _selectedUpperSound,
        lowerSound: _selectedLowerSound,
        language: lang,
        soundEnabled: _soundEnabled,
        ttsEnabled: _ttsEnabled,
        vibrationEnabled: _vibrationEnabled,
        flashEnabled: _flashEnabled,
        breakThroughQuiet: _breakThroughQuiet,
        preferServerProxy: _preferServerProxy,
        currentPrice: liveBasePrice,
      );
      debugPrint('🔍 [Create] newRule.flashEnabled = ${newRule.flashEnabled}');
      await widget.repository.saveRule(newRule);      // Sync to Python Alert Engine
      ServerAlertService.createAlertOnServer(
        ruleId: newRule.uuid,
        userId: realUserId,
        exchange: exchangeId,
        symbol: pair.marketSymbol,
        targetPrice: effectiveTargetPrice,
        condition: _direction == AlertDirection.below ? 'BELOW' : (_direction == AlertDirection.bothSides ? 'BOTHSIDES' : 'ABOVE'),
        conditionType: _conditionType.name,
        direction: _direction.name,
        bothWayBehavior: _bothWayBehavior.name,
        percent: percent,
        deltaAbsolute: deltaAbsolute,
        upperTargetPrice: upperTargetPrice,
        upperNote: upperNote,
        lowerTargetPrice: lowerTargetPrice,
        lowerNote: lowerNote,
        basePrice: newRule.basePrice,
        baseCurrency: pair.baseCurrency,
        counterCurrency: pair.counterCurrency,
        marketSymbol: pair.marketSymbol,
        language: lang,
        preferServerProxy: _preferServerProxy,
        checkIntervalSeconds: intervalSeconds,
        note: customNote ?? upperNote ?? lowerNote,
        triggerMode: newRule.triggerMode == TriggerMode.recurring ? 'recurring' : 'oneShot',
        soundEnabled: _soundEnabled,
        vibrationEnabled: _vibrationEnabled,
        flashEnabled: _flashEnabled,
        ttsEnabled: _ttsEnabled,
        sound: primarySound,
        upperSound: _selectedUpperSound,
        lowerSound: _selectedLowerSound,
        rawRule: newRule.toJson(),
      );
      await _maybePromptSignInAfterCreate();
    }

    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _maybePromptSignInAfterCreate() async {
    if (!mounted) return;
    try {
      await SignInSheet.maybePromptAfterAlertCreation(
        context,
        settingsService: context.read<SettingsService>(),
        totalAlertCount: widget.repository.allRules.length,
      );
    } catch (_) {}
  }

  void _handleBackNavigation() {
    if (widget.initialRule != null) {
      Navigator.of(context).pop();
    } else if (_flowType == MarketFlowType.iran) {
      if (_step > 1) {
        setState(() {
          _selectedIranDomesticAsset = null;
          _selectedExchange = null;
          _selectedPair = null;
          _step = 1;
        });
      } else {
        setState(() {
          _flowType = MarketFlowType.none;
          _step = 1;
        });
      }
    } else if (_step > 1) {
      setState(() => _step--);
    } else if (_flowType != MarketFlowType.none) {
      setState(() {
        _flowType = MarketFlowType.none;
        _step = 1;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  bool get _isOnConditionStep {
    if (_flowType == MarketFlowType.crypto) return _step >= 3;
    if (_flowType == MarketFlowType.macro) return _step >= 2;
    if (_flowType == MarketFlowType.iran) return _step >= 2;
    return false;
  }

  Widget _buildStickySaveBar(ThemeData theme, String lang) {
    final effectiveLang = _flowType == MarketFlowType.iran ? 'fa' : lang;
    final isRtl = _flowType == MarketFlowType.iran || AppStrings.isRtl(effectiveLang);
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.7)),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                key: const Key('sticky_save_alert_btn'),
                onPressed: () => _saveAlert(effectiveLang),
                icon: const Icon(Icons.notifications_active_rounded, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    AppStrings.get(
                      widget.initialRule != null ? 'save_changes_cta' : 'save_alert_cta',
                      effectiveLang,
                    ),
                    maxLines: 1,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settingsService = context.watch<SettingsService>();
    final lang = settingsService.settings.language;

    final isEditMode = widget.initialRule != null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackNavigation();
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: theme.colorScheme.surface,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back_rounded, color: theme.colorScheme.onSurface),
            onPressed: _handleBackNavigation,
          ),
          title: Text(
            isEditMode
                ? AppStrings.get('edit_alert_title', lang)
                : (_flowType == MarketFlowType.none
                    ? AppStrings.get('choose_market_step', lang)
                    : (_flowType == MarketFlowType.crypto
                        ? AppStrings.get('crypto_market_title', lang)
                        : (_flowType == MarketFlowType.macro
                            ? AppStrings.get('macro_market_title', lang)
                            : (_step == 2 && _selectedIranExchange != null
                                ? '${AppStrings.get('exchange', lang)}: ${_selectedIranExchange!.name}'
                                : AppStrings.get('iran_market_title', lang))))),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
          ),
        ),
        body: _buildCurrentBody(
          theme,
          lang,
          showIranMarkets: settingsService.settings.showIranMarkets,
        ),
        bottomNavigationBar: _isOnConditionStep ? _buildStickySaveBar(theme, lang) : null,
      ),
    );
  }

  Widget _buildCurrentBody(
    ThemeData theme,
    String lang, {
    required bool showIranMarkets,
  }) {
    if (_flowType == MarketFlowType.none) {
      return _buildMarketTypeChooser(
        theme,
        lang,
        showIranMarkets: showIranMarkets,
      );
    } else if (_flowType == MarketFlowType.crypto) {
      if (_step == 1) return _buildCryptoExchangePicker(theme, lang);
      if (_step == 2) return _buildCryptoPairPicker(theme, lang);
      return _buildConditionAndFrequencyStep(theme, lang);
    } else if (_flowType == MarketFlowType.macro) {
      if (_step == 1) return _buildMacroAssetPicker(theme, lang);
      return _buildConditionAndFrequencyStep(theme, lang);
    } else {
      // MarketFlowType.iran -> 100% STRICT RTL & PURE PERSIAN
      Widget iranChild;
      if (_step == 1) {
        iranChild = _buildIranMarketPicker(theme, 'fa');
      } else {
        iranChild = _buildConditionAndFrequencyStep(theme, 'fa');
      }
      return Directionality(
        textDirection: TextDirection.rtl,
        child: iranChild,
      );
    }
  }

  Future<void> _openIranBourseFlow() async {
    final bourseAlertCounts = <String, int>{};
    for (final r in widget.repository.allRules) {
      if (r.isActive && r.exchangeId.toLowerCase() == 'tsetmc') {
        bourseAlertCounts[r.marketSymbol] = (bourseAlertCounts[r.marketSymbol] ?? 0) + 1;
      }
    }
    final usePersianDigits =
        context.read<SettingsService>().settings.usePersianPriceDigits;
    final created = await BourseAlertFlow.open(
      context,
      alertCounts: bourseAlertCounts,
      persianDigits: usePersianDigits,
      saveRule: (rule) => widget.repository.saveRule(rule, syncToServer: false),
    );
    if (created == true && mounted) {
      await _maybePromptSignInAfterCreate();
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    }
  }

  Widget _buildMarketTypeChooser(
    ThemeData theme,
    String lang, {
    required bool showIranMarkets,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final bourseAccent = isDark ? const Color(0xFF00BFA5) : const Color(0xFF00796B);
    final iranGoldAccent = isDark ? const Color(0xFFFFB300) : const Color(0xFFD97706);

    int cryptoActiveCount = 0;
    int macroActiveCount = 0;
    int bourseActiveCount = 0;
    int iranDomesticActiveCount = 0;
    for (final r in widget.repository.allRules) {
      if (!r.isActive) continue;
      final exId = r.exchangeId.toLowerCase();
      if (exId == 'tsetmc') {
        bourseActiveCount++;
      } else if (exId == 'iran_market') {
        iranDomesticActiveCount++;
      } else if (exId == 'global_stocks') {
        macroActiveCount++;
      } else {
        cryptoActiveCount++;
      }
    }

    // Non-Persian default mode (Iran Markets disabled): show 2 mature, spacious global cards.
    if (!showIranMarkets) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 28),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.get('choose_market_title', lang),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurface,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  AppStrings.get('choose_market_desc', lang),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.64),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          _buildRichGlobalMarketCard(
            key: const Key('market_card_crypto'),
            theme: theme,
            icon: Icons.currency_bitcoin_rounded,
            accentColor: theme.colorScheme.primary,
            title: AppStrings.get('crypto_market_title', lang),
            description: AppStrings.get('crypto_market_desc', lang),
            badgeText: AppStrings.get('crypto_market_badge', lang),
            highlights: const ['Binance', 'OKX', 'Bybit', 'KuCoin'],
            exploreText: AppStrings.get('crypto_market_explore', lang),
            activeCount: cryptoActiveCount,
            lang: lang,
            onTap: () {
              setState(() {
                _flowType = MarketFlowType.crypto;
                _step = 1;
              });
            },
          ),
          const SizedBox(height: 16),

          _buildRichGlobalMarketCard(
            key: const Key('market_card_macro'),
            theme: theme,
            icon: Icons.account_balance_rounded,
            accentColor: theme.colorScheme.secondary,
            title: AppStrings.get('macro_market_title', lang),
            description: AppStrings.get('macro_market_desc', lang),
            badgeText: AppStrings.get('macro_market_badge', lang),
            highlights: const ['NVDA · AAPL', 'SPY · QQQ', 'Gold (XAU)', 'EUR/USD'],
            exploreText: AppStrings.get('macro_market_explore', lang),
            activeCount: macroActiveCount,
            lang: lang,
            onTap: () {
              setState(() {
                _flowType = MarketFlowType.macro;
                _step = 1;
              });
            },
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.get('choose_market_title', lang),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                AppStrings.get('choose_market_desc', lang),
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // SECTION 1: INTERNATIONAL MARKETS
        _buildMarketSectionHeader(
          key: const Key('market_section_international'),
          theme: theme,
          icon: Icons.public_rounded,
          title: AppStrings.get('markets_section_international', lang),
        ),
        const SizedBox(height: 10),

        // CARD 1: CRYPTO MARKETS (18 Global & Regional Exchanges)
        _buildMarketCard(
          key: const Key('market_card_crypto'),
          theme: theme,
          icon: Icons.currency_bitcoin_rounded,
          accentColor: theme.colorScheme.primary,
          title: AppStrings.get('crypto_market_title', lang),
          description: AppStrings.get('crypto_market_desc', lang),
          badgeText: AppStrings.get('crypto_market_badge', lang),
          activeCount: cryptoActiveCount,
          lang: lang,
          onTap: () {
            setState(() {
              _flowType = MarketFlowType.crypto;
              _step = 1;
            });
          },
        ),
        const SizedBox(height: 10),

        // CARD 2: US STOCKS, GOLD & FOREX
        _buildMarketCard(
          key: const Key('market_card_macro'),
          theme: theme,
          icon: Icons.account_balance_rounded,
          accentColor: theme.colorScheme.secondary,
          title: AppStrings.get('macro_market_title', lang),
          description: AppStrings.get('macro_market_desc', lang),
          badgeText: AppStrings.get('macro_market_badge', lang),
          activeCount: macroActiveCount,
          lang: lang,
          onTap: () {
            setState(() {
              _flowType = MarketFlowType.macro;
              _step = 1;
            });
          },
        ),
        const SizedBox(height: 22),

        // SECTION 2: IRAN MARKETS
        _buildMarketSectionHeader(
          key: const Key('market_section_iran'),
          theme: theme,
          icon: Icons.location_on_rounded,
          title: AppStrings.get('markets_section_iran', lang),
        ),
        const SizedBox(height: 10),

        // CARD 3: IRAN BOURSE (TSETMC - Direct Entry)
        _buildMarketCard(
          key: const Key('market_card_iran_bourse'),
          theme: theme,
          icon: Icons.candlestick_chart_rounded,
          accentColor: bourseAccent,
          title: AppStrings.get('iran_bourse_market_title', lang),
          description: AppStrings.get('iran_bourse_market_desc', lang),
          badgeText: AppStrings.get('iran_bourse_market_badge', lang),
          activeCount: bourseActiveCount,
          lang: lang,
          onTap: _openIranBourseFlow,
        ),
        const SizedBox(height: 10),

        // CARD 4: IRAN GOLD, COINS & FX (Direct Domestic Picker)
        _buildMarketCard(
          key: const Key('market_card_iran_domestic'),
          theme: theme,
          icon: Icons.monetization_on_rounded,
          accentColor: iranGoldAccent,
          title: AppStrings.get('iran_market_title', lang),
          description: AppStrings.get('iran_market_desc', lang),
          badgeText: AppStrings.get('iran_market_badge', lang),
          activeCount: iranDomesticActiveCount,
          lang: lang,
          onTap: () {
            setState(() {
              _flowType = MarketFlowType.iran;
              _step = 1;
            });
            _loadIranMarketOverview();
          },
        ),
      ],
    );
  }

  Widget _buildMarketSectionHeader({
    required Key key,
    required ThemeData theme,
    required IconData icon,
    required String title,
  }) {
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.58);
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: muted,
                letterSpacing: 0.1,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 1,
              color: theme.dividerColor.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMarketCard({
    required Key key,
    required ThemeData theme,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String description,
    required String badgeText,
    required int activeCount,
    required String lang,
    required VoidCallback onTap,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final activeSuffix = AppStrings.get('market_active_alerts_suffix', lang);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: accentColor.withValues(alpha: 0.12),
        highlightColor: accentColor.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accentColor.withValues(alpha: isDark ? 0.30 : 0.28),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: accentColor.withValues(alpha: isDark ? 0.06 : 0.07),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.16 : 0.12),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: accentColor.withValues(alpha: isDark ? 0.34 : 0.28),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: accentColor, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.onSurface,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.66),
                        height: 1.38,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: isDark ? 0.14 : 0.10),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: accentColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                badgeText,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activeCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: theme.dividerColor.withValues(alpha: 0.6),
                              ),
                            ),
                            child: Text(
                              '$activeCount $activeSuffix',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                size: 20,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.42),
              ),
            ],
          ),
        ),
      ),
    );
  }
  /// Mature, elevated card used when only the 2 global markets are shown (non-Persian default).
  Widget _buildRichGlobalMarketCard({
    required Key key,
    required ThemeData theme,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String description,
    required String badgeText,
    required List<String> highlights,
    required String exploreText,
    required int activeCount,
    required String lang,
    required VoidCallback onTap,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final activeSuffix = AppStrings.get('market_active_alerts_suffix', lang);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        splashColor: accentColor.withValues(alpha: 0.14),
        highlightColor: accentColor.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accentColor.withValues(alpha: isDark ? 0.10 : 0.07),
                theme.colorScheme.surface,
              ],
            ),
            border: Border.all(
              color: accentColor.withValues(alpha: isDark ? 0.34 : 0.30),
              width: 1.3,
            ),
            boxShadow: [
              BoxShadow(
                color: accentColor.withValues(alpha: isDark ? 0.08 : 0.09),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: isDark ? 0.18 : 0.14),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: accentColor.withValues(alpha: isDark ? 0.38 : 0.32),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, color: accentColor, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: isDark ? 0.16 : 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: accentColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                badgeText,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activeCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
                            ),
                            child: Text(
                              '$activeCount $activeSuffix',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                style: TextStyle(
                  fontSize: 12.5,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: highlights
                    .map(
                      (tag) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: isDark ? 0.55 : 0.75),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.65)),
                        ),
                        child: Text(
                          tag,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.16 : 0.11),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accentColor.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        exploreText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      isRtl ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
                      size: 18,
                      color: accentColor,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCryptoExchangePicker(ThemeData theme, String lang) {
    // 18 Canonical Crypto Exchanges (16 global exchanges first, Tabdeal & Kifpool at the end)
    const canonicalOrder = [
      'binance',
      'okx',
      'bybit',
      'coinbase',
      'kucoin',
      'kraken',
      'bitget',
      'mexc',
      'gateio',
      'htx',
      'bingx',
      'bitfinex',
      'lbank',
      'poloniex',
      'toobit',
      'xt',
      'tabdeal',
      'kifpool',
    ];

    final allExchanges = <Exchange>[];
    for (final id in canonicalOrder) {
      final ex = widget.registry.get(id);
      if (ex != null) {
        allExchanges.add(ex);
      }
    }
    // Fallback if any exchange instance was not in registry, preserving canonicalOrder.
    if (allExchanges.length < 18) {
      for (final ex in ExchangeCatalog.buildCryptoExchanges()) {
        if (!allExchanges.any((e) => e.id == ex.id)) {
          allExchanges.add(ex);
        }
      }
      final orderMap = {for (var i = 0; i < canonicalOrder.length; i++) canonicalOrder[i]: i};
      allExchanges.sort((a, b) => (orderMap[a.id] ?? 999).compareTo(orderMap[b.id] ?? 999));
    }

    final q = _exchangeSearchQuery.trim().toLowerCase();
    final filtered = allExchanges.where((ex) {
      if (q.isEmpty) return true;
      final name = ex.name.toLowerCase();
      final id = ex.id.toLowerCase();
      final badge = ex.countryBadge.toLowerCase();
      final faAlias = ex.id == 'tabdeal'
          ? 'تبدیل'
          : (ex.id == 'kifpool'
              ? 'کیف پول من کیفپول'
              : (ex.id == 'binance'
                  ? 'بایننس'
                  : (ex.id == 'kucoin'
                      ? 'کوکوین'
                      : (ex.id == 'mexc' ? 'مکس سی' : ''))));
      return name.contains(q) || id.contains(q) || badge.contains(q) || faAlias.contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (val) => setState(() => _exchangeSearchQuery = val),
                  style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    hintText: lang == 'fa'
                        ? 'جستجوی صرافی (بایننس، OKX، بای‌بیت، کوکوین...)'
                        : AppStrings.get('search_exchange_hint', lang),
                    prefixIcon: Icon(Icons.search, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                    filled: true,
                    fillColor: theme.colorScheme.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: lang == 'fa' ? 'عیب‌یابی وضعیت کاتالوگ' : 'Catalog Diagnostics',
                icon: const Icon(Icons.monitor_heart_outlined, size: 20),
                onPressed: () => _showDiagnosticsBottomSheet(context, allExchanges, theme, lang),
              ),
            ],
          ),
        ),

        // Category tabs removed for crypto mode: Single unified list directly displayed

        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final ex = filtered[index];
              final isCapable = ex.isAlertCapable;
              return InkWell(
                onTap: () {
                  if (!isCapable) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          lang == 'fa'
                              ? 'صرافی ${ex.name} در حال حاضر فقط جهت نمایش قیمت فعال است و امکان ساخت هشدار ندارد.'
                              : '${ex.name} is currently display-only (price tracking only, alerts not available).',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    return;
                  }
                  _onExchangeChosen(ex);
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: isCapable
                              ? theme.colorScheme.primary.withValues(alpha: 0.12)
                              : Colors.amber.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          ex.name.substring(0, 1).toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isCapable ? theme.colorScheme.primary : Colors.amber[800],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  lang == 'fa'
                                      ? (ex.id == 'tabdeal'
                                          ? 'تبدیل (Tabdeal)'
                                          : (ex.id == 'kifpool' ? 'کیف پول من (Kifpool)' : ex.name))
                                      : ex.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                if (ex.id == 'tabdeal' || ex.id == 'kifpool') ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.green.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      lang == 'fa' ? 'صرافی داخلی' : 'Domestic',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green[800],
                                      ),
                                    ),
                                  ),
                                ],
                                if (!isCapable) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      lang == 'fa' ? 'فقط قیمت' : 'Price Only',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.amber[900],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              ex.id == 'tabdeal'
                                  ? (lang == 'fa' ? '🇮🇷 ایران · بازار تومانی و تتری' : '🇮🇷 Iran · TMN & USDT pairs')
                                  : (ex.id == 'kifpool'
                                      ? (lang == 'fa' ? '🇮🇷 ایران · بیش از ۱,۲۰۰ کوین' : '🇮🇷 Iran · 1,200+ Coins')
                                      : '${ex.countryBadge} · ${ex.defaultCounterCurrency}'),
                              style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.55)),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        isCapable ? Icons.arrow_forward_ios_rounded : Icons.info_outline_rounded,
                        size: 14,
                        color: isCapable
                            ? theme.colorScheme.onSurface.withValues(alpha: 0.4)
                            : Colors.amber[700],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _showDiagnosticsBottomSheet(
    BuildContext context,
    List<Exchange> exchanges,
    ThemeData theme,
    String lang,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final allDiags = CryptoCatalogService.instance.getAllDiagnostics();
            return DraggableScrollableSheet(
              initialChildSize: 0.75,
              maxChildSize: 0.95,
              minChildSize: 0.5,
              expand: false,
              builder: (_, scrollController) {
                return Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 10),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.dividerColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.monitor_heart_rounded, color: theme.colorScheme.primary, size: 22),
                              const SizedBox(width: 8),
                              Text(
                                lang == 'fa' ? 'عیب‌یابی کاتالوگ صرافی‌ها' : 'Exchange Catalog Diagnostics',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            tooltip: lang == 'fa' ? 'تازه سازی' : 'Refresh',
                            onPressed: () => setModalState(() {}),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.all(16),
                        itemCount: exchanges.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final ex = exchanges[index];
                          final diag = allDiags[ex.id.toLowerCase()];
                          final source = diag?.source ?? 'pending';
                          final count = diag?.pairCount ?? 0;
                          final hasError = diag?.error != null;

                          Color badgeColor;
                          String badgeLabel;
                          IconData badgeIcon;

                          switch (source) {
                            case 'server':
                              badgeColor = Colors.green;
                              badgeLabel = lang == 'fa' ? 'سرور زنده' : 'Live Server';
                              badgeIcon = Icons.cloud_done_rounded;
                              break;
                            case 'disk_cache':
                              badgeColor = Colors.blue;
                              badgeLabel = lang == 'fa' ? 'کش دیسک' : 'Disk Cache';
                              badgeIcon = Icons.storage_rounded;
                              break;
                            case 'direct_exchange':
                              badgeColor = Colors.purple;
                              badgeLabel = lang == 'fa' ? 'اتصال مستقیم' : 'Direct API';
                              badgeIcon = Icons.swap_horiz_rounded;
                              break;
                            case 'empty':
                              badgeColor = Colors.redAccent;
                              badgeLabel = lang == 'fa' ? 'آفلاین / بدون داده' : 'Offline / Empty';
                              badgeIcon = Icons.cloud_off_rounded;
                              break;
                            default:
                              badgeColor = Colors.grey;
                              badgeLabel = lang == 'fa' ? 'آماده استعلام' : 'Ready to fetch';
                              badgeIcon = Icons.hourglass_empty_rounded;
                          }

                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            ex.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                              color: theme.colorScheme.onSurface,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            ex.countryBadge,
                                            style: const TextStyle(fontSize: 10),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        count > 0
                                            ? '$count ${lang == 'fa' ? 'جفت‌ارز در دسترس' : 'pairs available'}'
                                            : (lang == 'fa' ? 'آماده بارگذاری' : 'Ready to load'),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                        ),
                                      ),
                                      if (hasError)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 2),
                                          child: Text(
                                            diag!.error!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 10, color: Colors.orange),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(badgeIcon, size: 12, color: badgeColor),
                                      const SizedBox(width: 4),
                                      Text(
                                        badgeLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: badgeColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildCryptoPairPicker(ThemeData theme, String lang) {
    final filtered = SymbolFilterHelper.filterAndSort(_exchangePairs, _pairSearchQuery);
    final currentDiag = _selectedExchange != null ? CryptoCatalogService.instance.getDiagnostic(_selectedExchange!.id) : null;
    final isDiskCache = currentDiag?.source == 'disk_cache';

    return Column(
      children: [
        if (isDiskCache)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.history_toggle_off_rounded, size: 16, color: Colors.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    lang == 'fa'
                        ? 'فهرست آفلاین از حافظه دستگاه بارگذاری شده و ممکن است قدیمی باشد. برای دریافت آخرین فهرست زنده، دکمه همگام‌سازی را بزنید.'
                        : 'Showing cached list from device disk — it may be outdated. Tap refresh to sync live catalog.',
                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.85)),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.dividerColor),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${AppStrings.get('exchange', lang)}: ${_selectedExchange?.name} (${_exchangePairs.length} ${AppStrings.get('pair', lang)})',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: theme.colorScheme.onSurface),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _isLoadingPairs ? null : () => _fetchPairsForSelectedExchange(forceRefresh: true),
                  icon: _isLoadingPairs
                      ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.sync_rounded, size: 14),
                  label: Text(AppStrings.get('refresh_list', lang), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                ),
              ],
            ),
          ),
        ),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            onChanged: (val) => setState(() => _pairSearchQuery = val),
            style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface),
            decoration: InputDecoration(
              hintText: AppStrings.get('search_crypto_hint', lang),
              prefixIcon: Icon(Icons.search, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
              filled: true,
              fillColor: theme.colorScheme.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
            ),
          ),
        ),
        const SizedBox(height: 8),

        Expanded(
          child: _isLoadingPairs
              ? Center(child: CircularProgressIndicator(color: theme.colorScheme.primary))
              : (filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _exchangePairs.isEmpty ? Icons.cloud_off_rounded : Icons.search_off_rounded,
                              size: 48,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _exchangePairs.isEmpty
                                  ? (lang == 'fa' ? 'کاتالوگ صرافی در دسترس نیست' : 'Exchange catalog unavailable')
                                  : AppStrings.get('no_matching_symbols', lang),
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: theme.colorScheme.onSurface),
                              textAlign: TextAlign.center,
                            ),
                            if (_exchangePairs.isEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                lang == 'fa'
                                    ? 'اتصال به سرور و حافظه کش محلی برای این صرافی برقرار نشد. لطفاً دوباره تلاش کنید.'
                                    : 'Unable to reach server and no offline cache exists for this exchange. Please retry.',
                                style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withValues(alpha: 0.65)),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: () => _fetchPairsForSelectedExchange(forceRefresh: true),
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: Text(
                                  AppStrings.get('retry_btn', lang),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colorScheme.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ],
                            if (_pairSearchQuery.trim().isNotEmpty) ...[
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: () {
                                  final base = _pairSearchQuery.trim().toUpperCase();
                                  final quote = _selectedExchange?.defaultCounterCurrency ?? 'USDT';
                                  _onPairChosen(CurrencyPair(
                                    baseCurrency: base,
                                    counterCurrency: quote,
                                    marketSymbol: '$base$quote',
                                  ));
                                },
                                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                                label: Text(
                                  'پایش دستی ${_pairSearchQuery.trim().toUpperCase()} / ${_selectedExchange?.defaultCounterCurrency ?? "USDT"}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colorScheme.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final pair = filtered[index];
                        final fullName = CryptoIcons.getName(pair.baseCurrency);
                        return InkWell(
                          onTap: () => _onPairChosen(pair),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Row(
                              children: [
                                CryptoIcons.buildLogo(pair.baseCurrency, size: 36),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        pair.displayName,
                                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.onSurface),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        fullName,
                                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.55)),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    AppStrings.get('select_cta', lang),
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    )),
        ),
      ],
    );
  }

  static String _normalizeSearchText(String text) {
    return text
        .trim()
        .toLowerCase()
        .replaceAll('\u200c', '')
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('آ', 'ا');
  }

  static String _localizedMacroCategoryLabel(String cat, String lang) {
    switch (cat) {
      case 'Stocks':
        return AppStrings.get('global_cat_stocks', lang);
      case 'ETF':
        return AppStrings.get('global_cat_etf', lang);
      case 'Commodities':
        return AppStrings.get('global_cat_commodities', lang);
      case 'Forex':
        return AppStrings.get('global_cat_forex', lang);
      case 'Indices':
        return AppStrings.get('global_cat_indices', lang);
      case 'Macro':
        return AppStrings.get('global_cat_macro', lang);
      case 'CryptoMacro':
        return AppStrings.get('global_cat_crypto_macro', lang);
      default:
        return cat;
    }
  }

  Widget _buildMacroAssetPicker(ThemeData theme, String lang) {
    return AnimatedBuilder(
      animation: CatalogSyncService.instance,
      builder: (context, _) {
        final allAssets = GlobalStocksExchange.predefinedStocks;

        // Count real symbols per UI category so empty tabs are never rendered.
        final categoryCounts = <String, int>{};
        for (final a in allAssets) {
          final cat = a['cat'] as String? ?? '';
          if (cat.isNotEmpty) {
            categoryCounts[cat] = (categoryCounts[cat] ?? 0) + 1;
          }
        }

        // Canonical data-driven tabs matching real catalog categories (+ local CryptoMacro).
        final tabDefs = <({String key, String label})>[
          (key: 'all', label: AppStrings.get('global_cat_all', lang)),
          (key: 'Stocks', label: AppStrings.get('global_cat_stocks', lang)),
          (key: 'ETF', label: AppStrings.get('global_cat_etf', lang)),
          (key: 'Commodities', label: AppStrings.get('global_cat_commodities', lang)),
          (key: 'Forex', label: AppStrings.get('global_cat_forex', lang)),
          (key: 'Indices', label: AppStrings.get('global_cat_indices', lang)),
          (key: 'Macro', label: AppStrings.get('global_cat_macro', lang)),
          (key: 'CryptoMacro', label: AppStrings.get('global_cat_crypto_macro', lang)),
        ];

        final visibleTabs = tabDefs
            .where((t) => t.key == 'all' || (categoryCounts[t.key] ?? 0) > 0)
            .toList();

        // Guard against stale selection if a category disappears (e.g., offline fallback).
        final activeFilter = visibleTabs.any((t) => t.key == _macroCategoryFilter)
            ? _macroCategoryFilter
            : 'all';

        final q = _normalizeSearchText(_macroSearchQuery);
        final filtered = allAssets.where((a) {
          if (activeFilter != 'all' && a['cat'] != activeFilter) {
            return false;
          }
          if (q.isEmpty) return true;
          return SymbolLocalizer.matchesQuery(
            symbol: a['symbol'] as String? ?? '',
            nameEn: a['name'] as String? ?? '',
            nameFa: a['nameFa'] as String? ?? '',
            marketName: a['marketName'] as String? ?? '',
            category: a['cat'] as String? ?? '',
            rawQuery: _macroSearchQuery,
            lang: lang,
          );
        }).toList();

        // In default "All" view (without search), surface cross-market leaders first
        // and keep CryptoMacro after US/Global instruments.
        if (activeFilter == 'all' && q.isEmpty) {
          final featuredRank = <String, int>{
            for (var i = 0; i < GlobalStocksExchange.featuredAllPriority.length; i++)
              GlobalStocksExchange.featuredAllPriority[i]: i,
          };
          final indexed = filtered.asMap().entries.toList()
            ..sort((a, b) {
              final symA = (a.value['symbol'] as String? ?? '').toUpperCase();
              final symB = (b.value['symbol'] as String? ?? '').toUpperCase();
              final rankA = featuredRank[symA] ?? (a.value['cat'] == 'CryptoMacro' ? 20000 : 10000);
              final rankB = featuredRank[symB] ?? (b.value['cat'] == 'CryptoMacro' ? 20000 : 10000);
              if (rankA != rankB) return rankA.compareTo(rankB);
              return a.key.compareTo(b.key);
            });
          filtered
            ..clear()
            ..addAll(indexed.map((e) => e.value));
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                key: const Key('macro_search_field'),
                controller: _macroSearchController,
                onChanged: (val) => setState(() => _macroSearchQuery = val),
                style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface),
                decoration: InputDecoration(
                  hintText: AppStrings.get('global_search_hint', lang),
                  prefixIcon: Icon(Icons.search, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                  suffixIcon: _macroSearchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.close_rounded, size: 18, color: theme.colorScheme.onSurface.withValues(alpha: 0.55)),
                          onPressed: () {
                            _macroSearchController.clear();
                            setState(() => _macroSearchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: theme.colorScheme.surface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
                ),
              ),
            ),

            // Data-driven Category Filter Chips (empty tabs are automatically hidden)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: visibleTabs.map((tab) {
                  final count = tab.key == 'all' ? allAssets.length : (categoryCounts[tab.key] ?? 0);
                  return _buildMacroChip(
                    label: tab.label,
                    catKey: tab.key,
                    count: count,
                    selected: activeFilter == tab.key,
                    theme: theme,
                  );
                }).toList(),
              ),
            ),

            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 44,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.32),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              AppStrings.get('no_matching_symbols', lang),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            if (_macroSearchQuery.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              TextButton.icon(
                                onPressed: () {
                                  _macroSearchController.clear();
                                  setState(() => _macroSearchQuery = '');
                                },
                                icon: const Icon(Icons.close_rounded, size: 16),
                                label: Text(AppStrings.get('clear_search_btn', lang)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final asset = filtered[index];
                        final sym = asset['symbol'] as String;
                        final unit = (asset['unit'] as String?) ?? 'USD';
                        final livePrice = _macroLivePrices[sym];
                        final iconStr = asset['icon']?.toString() ?? '📊';
                        final nameEn = asset['name'] as String? ?? sym;
                        final nameFa = (asset['nameFa'] as String? ?? '').trim();
                        final cat = asset['cat'] as String? ?? '';
                        final displayTitle = SymbolLocalizer.displayName(
                          symbol: sym,
                          nameEn: nameEn,
                          nameFa: nameFa,
                          category: cat,
                          lang: lang,
                        );
                        final rawMarket = (asset['marketName'] as String? ?? '').trim();
                        final subtitleTag = (rawMarket.isNotEmpty && rawMarket != 'Global')
                            ? rawMarket
                            : _localizedMacroCategoryLabel(cat, lang);

                        return InkWell(
                          onTap: () => _onMacroAssetChosen(asset),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.secondary.withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    iconStr,
                                    style: const TextStyle(fontSize: 18),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$sym · $subtitleTag',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      livePrice != null ? _formatSmartPrice(livePrice, unit) : '—',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        fontFamily: 'monospace',
                                        color: livePrice != null
                                            ? theme.colorScheme.onSurface
                                            : theme.colorScheme.onSurface.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    Text(
                                      AppStrings.get('select_cta', lang),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMacroChip({
    required String label,
    required String catKey,
    required int count,
    required bool selected,
    required ThemeData theme,
  }) {
    final accent = theme.colorScheme.secondary;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
      child: FilterChip(
        key: Key('macro_tab_$catKey'),
        selected: selected,
        showCheckmark: false,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? accent.withValues(alpha: 0.18)
                    : theme.colorScheme.onSurface.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
          ],
        ),
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? accent : theme.colorScheme.onSurface.withValues(alpha: 0.78),
        ),
        selectedColor: accent.withValues(alpha: 0.14),
        backgroundColor: theme.colorScheme.surface,
        side: BorderSide(color: selected ? accent : theme.dividerColor),
        onSelected: (_) => setState(() => _macroCategoryFilter = catKey),
      ),
    );
  }

  
  // =========================================================================
  // IRAN DOMESTIC GOLD, COINS & FX PICKER (DIRECT LIST, NO SEGMENTED TABS)
  // =========================================================================
  Widget _buildIranMarketPicker(ThemeData theme, String lang) {
    // Legacy TSE categories remain in IranDomesticExchange.predefinedAssets for editing old saved alerts,
    // but are hidden here because Iran Bourse now has its own direct card in the Market Chooser.
    const legacyTseCategories = {
      'Bourse',
      'GoldFunds',
      'LeveragedFunds',
      'IndexFunds',
      'TopStocks',
    };
    final allAssets = IranDomesticExchange.predefinedAssets;
    final filtered = allAssets.where((a) {
      if (legacyTseCategories.contains(a['cat'])) return false;
      if (_iranCategoryFilter != 'all') {
        if (a['cat'] != _iranCategoryFilter) return false;
      }
      final q = _iranSearchQuery.trim().toLowerCase();
      if (q.isEmpty) return true;
      final sym = (a['symbol'] as String).toLowerCase();
      final name = (a['name'] as String).toLowerCase();
      final nameFa = (a['nameFa'] as String).toLowerCase();
      return sym.contains(q) || name.contains(q) || nameFa.contains(q);
    }).toList();

    return Column(
      children: [
        // Search Bar in Persian (Gold, Coins, FX, Tether, Digital Gold)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            key: const Key('iran_domestic_search'),
            onChanged: (val) => setState(() => _iranSearchQuery = val),
            style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface),
            decoration: InputDecoration(
              hintText: 'جستجوی نماد (دلار، طلای ۱۸، سکه، تتر تبدیل، تتر کیف پول من، طلای دیجیتال، درهم)...',
              prefixIcon: Icon(Icons.search, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
              filled: true,
              fillColor: theme.colorScheme.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
            ),
          ),
        ),

        // Category Filter Chips in Persian (domestic non-TSE categories only)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _buildIranChip(AppStrings.get('iran_cat_all', lang), 'all', theme),
              _buildIranChip(AppStrings.get('iran_cat_gold', lang), 'Gold', theme),
              _buildIranChip(AppStrings.get('iran_cat_coins', lang), 'Coins', theme),
              _buildIranChip(AppStrings.get('iran_cat_currencies', lang), 'Currencies', theme),
              _buildIranChip(AppStrings.get('iran_cat_tether', lang), 'Tether', theme),
              _buildIranChip(AppStrings.get('iran_cat_digital_gold', lang), 'DigitalGold', theme),
            ],
          ),
        ),

        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final asset = filtered[index];
              final sym = asset['symbol'] as String;
              final unit = (asset['unit'] as String?) ?? 'تومان';
              final livePrice = _iranLivePrices[sym] ?? (asset['price'] as num?)?.toDouble();
              final displayName = asset['nameFa'] as String? ?? asset['name'] as String;
              final iconStr = asset['icon']?.toString() ?? '🪙';
              final cat = asset['cat'] as String? ?? '';
              final isTseAsset = cat == 'Bourse' || cat == 'GoldFunds' || cat == 'LeveragedFunds' || cat == 'IndexFunds' || cat == 'TopStocks';
              final tseInfo = _iranMarketsStatus?['tse'] as Map<String, dynamic>?;
              final isTseClosed = tseInfo != null ? (tseInfo['status'] == 'closed') : true;
              final showClosedBadge = isTseAsset && isTseClosed;

              return InkWell(
                onTap: () => _onIranDomesticAssetChosen(asset),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFB300).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          iconStr,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    displayName,
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.onSurface),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (showClosedBadge) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: Colors.red.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      'بسته',
                                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.redAccent),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _iranItemMeta[sym]?['state_fa'] != null
                                  ? '$sym · ${_iranItemMeta[sym]!['state_fa']}'
                                  : '$sym · ${asset['cat'] ?? ''}',
                              style: TextStyle(
                                fontSize: 11,
                                color: (_iranItemMeta[sym]?['state'] == 'no_data' || _iranItemMeta[sym]?['state'] == 'no_trade_today')
                                    ? Colors.orangeAccent.withValues(alpha: 0.9)
                                    : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            livePrice != null ? _formatSmartPrice(livePrice, unit) : '—',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              fontFamily: 'monospace',
                              color: livePrice != null ? const Color(0xFFFFB300) : theme.colorScheme.onSurface.withValues(alpha: 0.4),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            livePrice != null ? AppStrings.get('select_cta', lang) : (_iranItemMeta[sym]?['state_fa'] ?? 'فعلاً داده‌ای نیست'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: livePrice != null ? const Color(0xFFFFB300) : Colors.orangeAccent.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildIranChip(String label, String catKey, ThemeData theme) {
    final isSelected = _iranCategoryFilter == catKey;
    return Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 6),
      child: FilterChip(
        selected: isSelected,
        label: Text(label),
        labelStyle: TextStyle(
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? const Color(0xFFFFB300) : theme.colorScheme.onSurface.withValues(alpha: 0.7),
        ),
        selectedColor: const Color(0xFFFFB300).withValues(alpha: 0.15),
        backgroundColor: theme.colorScheme.surface,
        side: BorderSide(color: isSelected ? const Color(0xFFFFB300) : theme.dividerColor),
        onSelected: (_) => setState(() => _iranCategoryFilter = catKey),
      ),
    );
  }
  Widget _buildConditionAndFrequencyStep(ThemeData theme, String lang) {
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    final String assetName;
    final String quoteCurrency;
    final String? exchangeDisplayName;

    if (_flowType == MarketFlowType.crypto) {
      assetName = _selectedPair?.displayName ?? '';
      quoteCurrency = _selectedPair?.counterCurrency ?? 'USDT';
      exchangeDisplayName = _selectedExchange?.name;
    } else if (_flowType == MarketFlowType.iran) {
      if (_selectedIranDomesticAsset != null) {
        assetName = (_selectedIranDomesticAsset!['nameFa'] as String?) ?? (_selectedIranDomesticAsset!['name'] as String? ?? '');
        quoteCurrency = (_selectedIranDomesticAsset!['unit'] as String?) ?? 'TMN';
        final displayUnit = FormatUtils.resolveCurrencyDisplayName(quoteCurrency, lang: lang);
        exchangeDisplayName = isFa ? '🇮🇷 بازار تهران ($displayUnit)' : '🇮🇷 Tehran Market ($displayUnit)';
      } else {
        assetName = _selectedPair?.displayName ?? '';
        quoteCurrency = _selectedPair?.counterCurrency ?? 'TMN';
        exchangeDisplayName = _selectedIranExchange?.name;
      }
    } else {
      final macro = _selectedMacroAsset;
      if (macro != null) {
        assetName = SymbolLocalizer.displayName(
          symbol: (macro['symbol'] as String?) ?? '',
          nameEn: (macro['name'] as String?) ?? '',
          nameFa: (macro['nameFa'] as String?) ?? '',
          category: (macro['cat'] as String?) ?? '',
          lang: lang,
        );
        quoteCurrency = (macro['unit'] as String?) ?? 'USD';
      } else {
        assetName = '';
        quoteCurrency = 'USD';
      }
      exchangeDisplayName = '🏛️ ${AppStrings.get('macro_market_title', lang)}';
    }

    final bool isMacroIndicator = _flowType == MarketFlowType.macro &&
        (_selectedMacroAsset?['cat'] == 'Macro' ||
         _selectedMacroAsset?['cat'] == 'CryptoMacro' ||
         ['CPI', 'FEDFUNDS', 'US10Y', 'UNRATE', 'DX-Y.NYB'].contains(_selectedMacroAsset?['symbol']));

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Premium Selected Asset & Live Price Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.35), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.primary.withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_flowType == MarketFlowType.crypto && _selectedPair != null)
                    CryptoIcons.buildLogo(_selectedPair!.baseCurrency, size: 42)
                  else
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondary.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(Icons.show_chart_rounded, color: theme.colorScheme.secondary, size: 24),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                assetName,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (exchangeDisplayName != null)
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _flowType == MarketFlowType.iran
                                        ? const Color(0xFFFFB300).withValues(alpha: 0.15)
                                        : theme.colorScheme.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    exchangeDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: _flowType == MarketFlowType.iran
                                          ? const Color(0xFFFFB300)
                                          : theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _flowType == MarketFlowType.crypto && _selectedPair != null
                              ? CryptoIcons.getName(_selectedPair!.baseCurrency)
                              : AppStrings.get('selected_asset', lang),
                          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.55)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: theme.dividerColor),
              const SizedBox(height: 12),

              // Live Current Price Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isLoadingPrice
                                ? Colors.amber
                                : (_currentPrice != null ? const Color(0xFF00E676) : Colors.red),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _isLoadingPrice
                                ? AppStrings.get('fetching_live_price', lang)
                                : (_currentPrice != null
                                    ? AppStrings.get('live_market_price', lang)
                                    : AppStrings.get('live_price_unavailable', lang)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_isLoadingPrice)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: theme.colorScheme.primary),
                    )
                  else if (_currentPrice != null)
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerEnd,
                              child: Text(
                                _formatSmartPrice(_currentPrice!, quoteCurrency),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  fontFamily: 'monospace',
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: _fetchLivePriceForSelectedAsset,
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(Icons.refresh_rounded, size: 18, color: theme.colorScheme.primary),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.orange.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                (_selectedIranDomesticAsset != null && _iranItemMeta[_selectedIranDomesticAsset!['symbol']]?['state_fa'] != null)
                                    ? _iranItemMeta[_selectedIranDomesticAsset!['symbol']]!['state_fa']
                                    : AppStrings.get('live_price_unavailable', lang),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.orangeAccent),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: _fetchLivePriceForSelectedAsset,
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(Icons.refresh_rounded, size: 18, color: theme.colorScheme.primary),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (_flowType == MarketFlowType.iran && _selectedIranDomesticAsset != null) ...[
                Builder(
                  builder: (context) {
                    final symKey = _selectedIranDomesticAsset!['symbol'] as String? ?? '';
                    final cat = _selectedIranDomesticAsset!['cat'] as String? ?? '';
                    final meta = _iranItemMeta[symKey];
                    final isTseAsset = cat == 'Bourse' || cat == 'GoldFunds' || cat == 'LeveragedFunds' || cat == 'IndexFunds' || cat == 'TopStocks';
                    final tseInfo = _iranMarketsStatus?['tse'] as Map<String, dynamic>?;
                    final isTseClosed = tseInfo != null ? (tseInfo['status'] == 'closed') : true;

                    if (_currentPrice == null || meta?['state'] == 'no_data') {
                      final stateFa = meta?['state_fa'] as String? ?? 'فعلاً داده‌ای نیست';
                      return Container(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orange.withValues(alpha: 0.25)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline, size: 16, color: Colors.orangeAccent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    stateFa,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.orangeAccent),
                                  ),
                                  Text(
                                    'این نماد در سامانه پشتیبانی می‌شود. لطفاً قیمت هدف دلخواه خود را مستقیماً وارد نمایید تا پس از معامله در بازار بررسی گردد.',
                                    style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurface.withValues(alpha: 0.8)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    if (!isTseAsset || !isTseClosed) return const SizedBox.shrink();

                    final scheduleFa = tseInfo?['schedule_fa'] as String? ?? 'شنبه تا چهارشنبه، ۰۹:۰۰ تا ۱۲:۳۰ (وقت تهران)';
                    final rawNextOpenFa = tseInfo?['next_open_fa'] as String? ?? tseInfo?['next_open'] as String?;
                    final nextOpenFa = rawNextOpenFa != null
                        ? (CheckNowFeedbackHelper.localizeMarketNextOpen(rawNextOpenFa, 'fa') ?? rawNextOpenFa)
                        : null;
                    final exchangeStateFa = tseInfo?['exchange_state_fa'] as String?;

                    return Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.red.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_clock, size: 16, color: Colors.redAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'بازار بورس بسته است (آخرین قیمت ثبت‌شده)',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.redAccent),
                                ),
                                Text(
                                  scheduleFa,
                                  style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurface.withValues(alpha: 0.8)),
                                ),
                                if (nextOpenFa != null || exchangeStateFa != null)
                                  Text(
                                    [
                                      if (nextOpenFa != null) 'بازگشایی: $nextOpenFa',
                                      if (exchangeStateFa != null) 'وضعیت: $exchangeStateFa',
                                    ].join(' · '),
                                    style: TextStyle(fontSize: 9.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 1. FREQUENCY SECTION (Compact inline stepper + Min | Hour | Day segmented selector)
        Row(
          children: [
            Expanded(
              child: Text(
                AppStrings.get('auto_check_schedule', lang),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.onSurface),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                key: const Key('schedule_summary_badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.25)),
                ),
                child: Text(
                  '${AppStrings.get('interval_prefix', lang)}${_formatCalculatedInterval(lang)}${AppStrings.get('interval_suffix', lang)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: theme.colorScheme.primary, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          key: const Key('schedule_compact_bar'),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              // Compact Numeric Stepper + Editable Field
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      key: const Key('schedule_dec_btn'),
                      onTap: () => _stepUnitValue(-1),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: Icon(
                          Icons.remove_rounded,
                          size: 16,
                          color: _parsedUnitValue() > 1
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.onSurface.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 38,
                      child: TextField(
                        key: const Key('schedule_value_field'),
                        controller: _unitValueController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: theme.colorScheme.onSurface,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 6),
                          border: InputBorder.none,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    InkWell(
                      key: const Key('schedule_inc_btn'),
                      onTap: () => _stepUnitValue(1),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: _parsedUnitValue() < _maxUnitValue(_checkUnit)
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.onSurface.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // 3-Option Inline Segmented Unit Selector (Min | Hour | Day)
              Expanded(
                child: Container(
                  key: const Key('unit_segmented_control'),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      _buildUnitSegment(
                        key: const Key('unit_seg_minutes'),
                        label: AppStrings.get('minutes', lang),
                        unit: CheckUnit.minutes,
                        theme: theme,
                      ),
                      _buildUnitSegment(
                        key: const Key('unit_seg_hours'),
                        label: AppStrings.get('hours', lang),
                        unit: CheckUnit.hours,
                        theme: theme,
                      ),
                      _buildUnitSegment(
                        key: const Key('unit_seg_days'),
                        label: AppStrings.get('days', lang),
                        unit: CheckUnit.days,
                        theme: theme,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. CONDITION TYPE (Sleek Mobile Segmented Control)
        Text(
          AppStrings.get('condition_type', lang),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.onSurface),
        ),
        const SizedBox(height: 8),

        if (isMacroIndicator) ...[
          // Specialized Macro Indicator Condition Selector
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.colorScheme.secondary.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.query_stats_rounded, size: 16, color: theme.colorScheme.secondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        lang == 'fa' ? 'نوع شرط شاخص کلان اقتصادی:' : 'Macro Economic Alert Condition:',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.secondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _conditionType = AlertConditionType.percentChange;
                            _percentController.text = '0.01';
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: _conditionType == AlertConditionType.percentChange
                                ? theme.colorScheme.secondary.withValues(alpha: 0.2)
                                : theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _conditionType == AlertConditionType.percentChange
                                  ? theme.colorScheme.secondary
                                  : theme.dividerColor,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            AppStrings.get('macro_cond_new_value', lang),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _conditionType == AlertConditionType.percentChange
                                  ? theme.colorScheme.secondary
                                  : theme.colorScheme.onSurface.withValues(alpha: 0.8),
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _conditionType = AlertConditionType.priceThreshold;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: _conditionType == AlertConditionType.priceThreshold
                                ? theme.colorScheme.secondary.withValues(alpha: 0.2)
                                : theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _conditionType == AlertConditionType.priceThreshold
                                  ? theme.colorScheme.secondary
                                  : theme.dividerColor,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            AppStrings.get('macro_cond_threshold', lang),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _conditionType == AlertConditionType.priceThreshold
                                  ? theme.colorScheme.secondary
                                  : theme.colorScheme.onSurface.withValues(alpha: 0.8),
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ] else ...[
          // Standard Financial Price Condition Segmented Control
          Container(
            key: const Key('condition_segmented_control'),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                _buildConditionSegment(
                  key: const Key('condition_tab_percent_change'),
                  label: AppStrings.get('percent_change', lang),
                  icon: Icons.percent_rounded,
                  type: AlertConditionType.percentChange,
                  theme: theme,
                ),
                _buildConditionSegment(
                  key: const Key('condition_tab_price_change'),
                  label: AppStrings.get('price_change', lang),
                  icon: Icons.swap_vert_rounded,
                  type: AlertConditionType.absolutePriceChange,
                  theme: theme,
                ),
                _buildConditionSegment(
                  key: const Key('condition_tab_price_target'),
                  label: AppStrings.get('price_target', lang),
                  icon: Icons.track_changes_rounded,
                  type: AlertConditionType.priceThreshold,
                  theme: theme,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),

        if (_conditionType == AlertConditionType.percentChange) ...[
          _buildDirectionSegmentedTrack(
            theme: theme,
            children: [
              _buildDirectionChip(AppStrings.get('both_ways', lang), AlertDirection.bothSides, theme),
              _buildDirectionChip(AppStrings.get('above_only', lang), AlertDirection.above, theme),
              _buildDirectionChip(AppStrings.get('below_only', lang), AlertDirection.below, theme),
            ],
          ),
          const SizedBox(height: 10),
          if (_flowType == MarketFlowType.iran) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [1, 2, 3, 5, 10, 15, 20].map((p) {
                    final currentVal = FormatUtils.normalizePersianDigits(_percentController.text.trim());
                    final isSel = currentVal == p.toString();
                    return Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ActionChip(
                        label: Text(FormatUtils.toPersianDigits('$p٪')),
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                          color: isSel ? const Color(0xFFFFB300) : theme.colorScheme.onSurface.withValues(alpha: 0.7),
                        ),
                        backgroundColor: isSel ? const Color(0xFFFFB300).withValues(alpha: 0.15) : theme.colorScheme.surface,
                        side: BorderSide(color: isSel ? const Color(0xFFFFB300) : theme.dividerColor),
                        onPressed: () {
                          setState(() {
                            _percentController.text = p.toString();
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
          TextField(
            key: const Key('percent_change_value_field'),
            controller: _percentController,
            keyboardType: _flowType == MarketFlowType.iran
                ? TextInputType.number
                : const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace', color: theme.colorScheme.onSurface),
            decoration: InputDecoration(
              labelText: _flowType == MarketFlowType.iran ? 'درصد نوسان مد نظر (%)' : AppStrings.get('percent_label', lang),
              hintText: _flowType == MarketFlowType.iran ? 'یک درصد وارد کنید (مثال: ۲)' : (lang == 'fa' ? 'یک درصد وارد کنید (مثال: ۲.۵)' : 'Enter a percentage (e.g. 2.5)'),
              helperText: lang == 'fa' ? 'درصد تغییرات دلخواه را وارد کنید' : 'Enter target percentage change',
              filled: true,
              fillColor: theme.colorScheme.surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
            ),
          ),
        ],

        if (_conditionType == AlertConditionType.absolutePriceChange) ...[
          _buildDirectionSegmentedTrack(
            theme: theme,
            children: [
              _buildDirectionChip(AppStrings.get('both_ways', lang), AlertDirection.bothSides, theme),
              _buildDirectionChip(AppStrings.get('above_only', lang), AlertDirection.above, theme),
              _buildDirectionChip(AppStrings.get('below_only', lang), AlertDirection.below, theme),
            ],
          ),
          const SizedBox(height: 10),
          Builder(builder: (context) {
            final unitLabel = _resolvePriceChangeUnitLabel(lang);
            final hintVal = _suggestPriceChangeHint();
            final rawDelta = FormatUtils.normalizePersianDigits(_deltaAbsoluteController.text.trim())
                .replaceAll(',', '')
                .replaceAll('،', '')
                .replaceAll(' ', '');
            final parsedDelta = double.tryParse(rawDelta);
            final hasPreview = _currentPrice != null &&
                _currentPrice! > 0 &&
                parsedDelta != null &&
                parsedDelta.isFinite &&
                parsedDelta > 0;
            final activeQuote = _resolveActiveQuoteCurrency();
            final upperPreview = hasPreview ? _currentPrice! + parsedDelta : null;
            final lowerPreview = hasPreview ? (_currentPrice! - parsedDelta) : null;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('price_change_amount_field'),
                  controller: _deltaAbsoluteController,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace', color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: '${AppStrings.get('price_change_amount_label', lang)} ($unitLabel)',
                    hintText: lang == 'fa'
                        ? 'مثال: ${FormatUtils.toPersianDigits(hintVal)}'
                        : 'e.g. $hintVal',
                    helperText: AppStrings.get('price_change_helper', lang),
                    helperMaxLines: 2,
                    suffixText: unitLabel,
                    filled: true,
                    fillColor: theme.colorScheme.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
                  ),
                ),
                if (hasPreview) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('price_change_preview_strip'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.25)),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      alignment: WrapAlignment.center,
                      children: [
                        if (_direction == AlertDirection.bothSides || _direction == AlertDirection.above)
                          Text(
                            '▲ ${FormatUtils.formatPrice(upperPreview!, currencySymbol: activeQuote, lang: lang, persianDigits: context.read<SettingsService>().settings.usePersianPriceDigits)}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                              color: AppTokens.positive,
                            ),
                          ),
                        if (_direction == AlertDirection.bothSides && lowerPreview! > 0)
                          Text(
                            '|',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                            ),
                          ),
                        if ((_direction == AlertDirection.bothSides || _direction == AlertDirection.below) &&
                            lowerPreview! > 0)
                          Text(
                            '▼ ${FormatUtils.formatPrice(lowerPreview, currencySymbol: activeQuote, lang: lang, persianDigits: context.read<SettingsService>().settings.usePersianPriceDigits)}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                              color: AppTokens.negative,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          }),
        ],

        if (_conditionType == AlertConditionType.priceThreshold) ...[
          _buildDirectionSegmentedTrack(
            theme: theme,
            children: [
              _buildDirectionChip(AppStrings.get('both_ways', lang), AlertDirection.bothSides, theme),
              _buildDirectionChip(AppStrings.get('above_only', lang), AlertDirection.above, theme),
              _buildDirectionChip(AppStrings.get('below_only', lang), AlertDirection.below, theme),
            ],
          ),
          const SizedBox(height: 10),

          if (_currentPrice != null && _currentPrice! > 0) ...[
            Builder(builder: (context) {
              final h24 = _currentPrice! * 1.025;
              final l24 = _currentPrice! * 0.975;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (_direction == AlertDirection.bothSides) {
                            _upperPriceController.text = _formatInputNumber(h24);
                          } else {
                            _targetPriceController.text = _formatInputNumber(h24);
                            setState(() => _direction = AlertDirection.above);
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppTokens.positive.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTokens.positive.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(lang == 'fa' ? '🔼 سقف ۲۴h:' : '🔼 24h High:', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppTokens.positive)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(_formatInputNumber(h24), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, fontFamily: 'monospace', color: AppTokens.positive), overflow: TextOverflow.ellipsis),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (_direction == AlertDirection.bothSides) {
                            _lowerPriceController.text = _formatInputNumber(l24);
                          } else {
                            _targetPriceController.text = _formatInputNumber(l24);
                            setState(() => _direction = AlertDirection.below);
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppTokens.negative.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTokens.negative.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(lang == 'fa' ? '🔽 کف ۲۴h:' : '🔽 24h Low:', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppTokens.negative)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(_formatInputNumber(l24), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, fontFamily: 'monospace', color: AppTokens.negative), overflow: TextOverflow.ellipsis),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],

          // Both Way Mode Inputs
          if (_direction == AlertDirection.bothSides) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // BOTH WAY BEHAVIOR MODE (OCO vs Dual-Active)
                  Text(
                    lang == 'fa' ? 'رفتار پس از اولین تاچ قیمت:' : 'Behavior after first trigger:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.8)),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _bothWayBehavior = BothWayBehavior.oco),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            decoration: BoxDecoration(
                              color: _bothWayBehavior == BothWayBehavior.oco
                                  ? AppTokens.warning.withValues(alpha: 0.15)
                                  : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _bothWayBehavior == BothWayBehavior.oco
                                    ? AppTokens.warning
                                    : theme.dividerColor,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  lang == 'fa' ? '🛑 خروج با اولین تارگت' : '🛑 One-Cancels-Other',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _bothWayBehavior == BothWayBehavior.oco
                                        ? AppTokens.warning
                                        : theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lang == 'fa' ? 'بسته شدن با ✅ Done' : 'Deactivates with Done',
                                  style: TextStyle(fontSize: 9.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _bothWayBehavior = BothWayBehavior.dualActive),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            decoration: BoxDecoration(
                              color: _bothWayBehavior == BothWayBehavior.dualActive
                                  ? theme.colorScheme.primary.withValues(alpha: 0.15)
                                  : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _bothWayBehavior == BothWayBehavior.dualActive
                                    ? theme.colorScheme.primary
                                    : theme.dividerColor,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  lang == 'fa' ? '🔄 پایش دائمی کانال' : '🔄 Dual-Active Channel',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _bothWayBehavior == BothWayBehavior.dualActive
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lang == 'fa' ? 'کانال باز می‌ماند (Active)' : 'Stays active forever',
                                  style: TextStyle(fontSize: 9.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(height: 1),
                  ),

                  // UPPER TARGET SECTION
                  Row(
                    children: [
                      const Icon(Icons.arrow_upward_rounded, size: 16, color: AppTokens.positive),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          lang == 'fa' ? 'حد بالا (Upper Target / مقاومت):' : 'Upper Target (Resistance):',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTokens.positive),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _upperPriceController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace', color: theme.colorScheme.onSurface),
                    decoration: InputDecoration(
                      labelText: lang == 'fa' ? 'قیمت حد بالا (Upper Price)' : 'Upper Price',
                      hintText: '4.00',
                      prefixIcon: const Icon(Icons.show_chart_rounded, size: 18),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: theme.dividerColor)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _upperNoteController,
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface),
                    decoration: InputDecoration(
                      labelText: lang == 'fa' ? 'یادداشت حد بالا (Upper Note)' : 'Upper Note',
                      hintText: lang == 'fa' ? '«رسید به مقاومت، بررسی کن»' : 'Hit resistance, check take profit',
                      prefixIcon: const Icon(Icons.edit_note_rounded, size: 18),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: theme.dividerColor)),
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider(height: 1),
                  ),

                  // LOWER TARGET SECTION
                  Row(
                    children: [
                      const Icon(Icons.arrow_downward_rounded, size: 16, color: AppTokens.negative),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          lang == 'fa' ? 'حد پایین (Lower Target / حمایت):' : 'Lower Target (Support):',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTokens.negative),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _lowerPriceController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace', color: theme.colorScheme.onSurface),
                    decoration: InputDecoration(
                      labelText: lang == 'fa' ? 'قیمت حد پایین (Lower Price)' : 'Lower Price',
                      hintText: '2.00',
                      prefixIcon: const Icon(Icons.trending_down_rounded, size: 18),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: theme.dividerColor)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _lowerNoteController,
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface),
                    decoration: InputDecoration(
                      labelText: lang == 'fa' ? 'یادداشت حد پایین (Lower Note)' : 'Lower Note',
                      hintText: lang == 'fa' ? '«حمایت شکست، بفروش»' : 'Support broke, sell / stop loss',
                      prefixIcon: const Icon(Icons.edit_note_rounded, size: 18),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: theme.dividerColor)),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            // Single Direction Mode (Above or Below)
            TextField(
              key: const Key('target_price_single_field'),
              controller: _targetPriceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace', color: theme.colorScheme.onSurface),
              decoration: InputDecoration(
                labelText: _flowType == MarketFlowType.iran ? (lang == 'fa' ? 'قیمت هدف به تومان' : 'Target Price (IRT)') : AppStrings.get('target_price_label', lang),
                hintText: _flowType == MarketFlowType.iran ? (_currentPrice != null ? FormatUtils.toPersianDigits(_formatSmartNumber(_currentPrice!)) : '۲۷۰۰۰۰') : '95000',
                filled: true,
                fillColor: theme.colorScheme.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.dividerColor)),
              ),
            ),
          ],
        ],

        const SizedBox(height: 16),

        // 3. COMPACT SOUND, VIBRATION, DUAL RINGTONE & NOTE SECTION
        Text(
          AppStrings.get('sound_and_vibrate_section', lang),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.onSurface),
        ),
        const SizedBox(height: 8),

        Material(
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: theme.dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 3.1 Compact 4-Button Single-Row Icon Toggle Bar
                Row(
                  key: const Key('alert_toggles_bar'),
                  children: [
                    _buildCompactAlertToggle(
                      key: const Key('toggle_btn_sound'),
                      icon: _soundEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      label: AppStrings.get('toggle_sound', lang),
                      active: _soundEnabled,
                      theme: theme,
                      onTap: () => setState(() => _soundEnabled = !_soundEnabled),
                    ),
                    const SizedBox(width: 6),
                    _buildCompactAlertToggle(
                      key: const Key('toggle_btn_vibrate'),
                      icon: Icons.vibration_rounded,
                      label: AppStrings.get('toggle_vibrate', lang),
                      active: _vibrationEnabled,
                      theme: theme,
                      onTap: () => setState(() => _vibrationEnabled = !_vibrationEnabled),
                    ),
                    const SizedBox(width: 6),
                    _buildCompactAlertToggle(
                      key: const Key('toggle_btn_flash'),
                      icon: _flashEnabled ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                      label: AppStrings.get('toggle_flash', lang),
                      active: _flashEnabled,
                      theme: theme,
                      onTap: () => setState(() => _flashEnabled = !_flashEnabled),
                    ),
                    const SizedBox(width: 6),
                    _buildCompactAlertToggle(
                      key: const Key('toggle_btn_voice'),
                      icon: Icons.record_voice_over_rounded,
                      label: AppStrings.get('toggle_voice', lang),
                      active: _ttsEnabled,
                      theme: theme,
                      onTap: () => setState(() => _ttsEnabled = !_ttsEnabled),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  key: const Key('alert_break_through_quiet_tile'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _breakThroughQuiet
                        ? theme.colorScheme.primary.withValues(alpha: 0.08)
                        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _breakThroughQuiet
                          ? theme.colorScheme.primary.withValues(alpha: 0.35)
                          : theme.dividerColor.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.priority_high_rounded,
                        size: 16,
                        color: _breakThroughQuiet
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.get('important_alert_title', lang),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            Text(
                              AppStrings.get('important_alert_desc', lang),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        key: const Key('alert_break_through_quiet_switch'),
                        value: _breakThroughQuiet,
                        onChanged: (v) => setState(() => _breakThroughQuiet = v),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ],
                  ),
                ),

                // Conditional Voice Test Strip (only when Voice/TTS is active)
                if (_ttsEnabled) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.record_voice_over_rounded, size: 15, color: theme.colorScheme.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            AppStrings.get('tts_voice_desc', lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.75)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          key: const Key('tts_test_voice_btn'),
                          onPressed: () => TtsService.instance.testVoice(),
                          icon: const Icon(Icons.volume_up_rounded, size: 13),
                          label: Text(
                            AppStrings.get('tts_test_button', lang),
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // 3.2 Smart Dual Up / Down Ringtone Selectors
                const SizedBox(height: 10),
                Opacity(
                  opacity: _soundEnabled ? 1.0 : 0.45,
                  child: Column(
                    children: [
                      if (_direction == AlertDirection.bothSides || _direction == AlertDirection.above)
                        _buildDirectionalSoundTile(
                          key: const Key('ringtone_up_tile'),
                          playButtonKey: const Key('ringtone_up_play_btn'),
                          directionSymbol: '▲',
                          label: AppStrings.get('ringtone_up_label', lang),
                          soundId: _selectedUpperSound,
                          accentColor: AppTokens.positive,
                          theme: theme,
                          lang: lang,
                          onTap: () => _showSoundPickerModal(
                            context,
                            theme,
                            lang,
                            currentSoundId: _selectedUpperSound,
                            titleOverride: AppStrings.get('ringtone_up_label', lang),
                            accentColor: AppTokens.positive,
                            onSelected: (id) => setState(() => _selectedUpperSound = id),
                          ),
                        ),
                      if (_direction == AlertDirection.bothSides) const SizedBox(height: 8),
                      if (_direction == AlertDirection.bothSides || _direction == AlertDirection.below)
                        _buildDirectionalSoundTile(
                          key: const Key('ringtone_down_tile'),
                          playButtonKey: const Key('ringtone_down_play_btn'),
                          directionSymbol: '▼',
                          label: AppStrings.get('ringtone_down_label', lang),
                          soundId: _selectedLowerSound,
                          accentColor: AppTokens.negative,
                          theme: theme,
                          lang: lang,
                          onTap: () => _showSoundPickerModal(
                            context,
                            theme,
                            lang,
                            currentSoundId: _selectedLowerSound,
                            titleOverride: AppStrings.get('ringtone_down_label', lang),
                            accentColor: AppTokens.negative,
                            onSelected: (id) => setState(() => _selectedLowerSound = id),
                          ),
                        ),
                    ],
                  ),
                ),

                // 3.3 Compact Single-Line Custom Note Field
                const SizedBox(height: 10),
                TextField(
                  controller: _customNoteController,
                  style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    labelText: AppStrings.get('custom_note_title', lang),
                    hintText: AppStrings.get('custom_note_hint', lang),
                    prefixIcon: Icon(Icons.edit_note_rounded, size: 20, color: theme.colorScheme.primary),
                    prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 36),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: theme.dividerColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: theme.dividerColor.withValues(alpha: 0.7)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Bottom breathing room above sticky Save CTA
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildUnitSegment({
    required Key key,
    required String label,
    required CheckUnit unit,
    required ThemeData theme,
  }) {
    final isSelected = _checkUnit == unit;
    return Expanded(
      child: InkWell(
        key: key,
        onTap: () => _selectCheckUnit(unit),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected ? theme.colorScheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: theme.colorScheme.primary.withValues(alpha: 0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                color: isSelected
                    ? Colors.white
                    : theme.colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConditionSegment({
    required Key key,
    required String label,
    required IconData icon,
    required AlertConditionType type,
    required ThemeData theme,
  }) {
    final isSelected = _conditionType == type;
    return Expanded(
      child: InkWell(
        key: key,
        onTap: () => setState(() => _conditionType = type),
        borderRadius: BorderRadius.circular(9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected ? theme.colorScheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: theme.colorScheme.primary.withValues(alpha: 0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 13,
                  color: isSelected
                      ? Colors.white
                      : theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 11.5,
                    color: isSelected
                        ? Colors.white
                        : theme.colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDirectionSegmentedTrack({
    required ThemeData theme,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
      ),
      child: Row(children: children),
    );
  }

  Widget _buildCompactAlertToggle({
    required Key key,
    required IconData icon,
    required String label,
    required bool active,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: active
                ? theme.colorScheme.primary.withValues(alpha: 0.14)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? theme.colorScheme.primary
                  : theme.dividerColor.withValues(alpha: 0.7),
              width: active ? 1.2 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: active ? FontWeight.bold : FontWeight.w500,
                    color: active
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDirectionalSoundTile({
    required Key key,
    required Key playButtonKey,
    required String directionSymbol,
    required String label,
    required String soundId,
    required Color accentColor,
    required ThemeData theme,
    required String lang,
    required VoidCallback onTap,
  }) {
    final currentPreset = SoundManager.presets.firstWhere(
      (p) => p.id == soundId,
      orElse: () => SoundManager.presets.first,
    );
    final soundTitle = currentPreset.getTitle(lang);
    final isPlaying = SoundManager().isSoundPlaying(currentPreset.id);

    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accentColor.withValues(alpha: 0.28)),
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                directionSymbol,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentColor),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                  Text(
                    soundTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: playButtonKey,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              icon: Icon(
                isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                color: isPlaying ? AppTokens.negative : accentColor,
                size: 22,
              ),
              onPressed: () async {
                if (isPlaying) {
                  await SoundManager().stop();
                } else {
                  await SoundManager().playPreset(currentPreset.id);
                }
                if (mounted) setState(() {});
              },
            ),
            Icon(
              Icons.navigate_next_rounded,
              size: 18,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
            ),
          ],
        ),
      ),
    );
  }

  void _showSoundPickerModal(
    BuildContext context,
    ThemeData theme,
    String lang, {
    required String currentSoundId,
    required ValueChanged<String> onSelected,
    String? titleOverride,
    Color? accentColor,
  }) {
    final isRtl = AppStrings.isRtl(lang);
    final effectiveAccent = accentColor ?? theme.colorScheme.primary;
    var activeSelection = currentSoundId;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(Icons.music_note_rounded, size: 22, color: effectiveAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              titleOverride ?? AppStrings.get('select_alarm_sound', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                      onPressed: () {
                        SoundManager().stop();
                        Navigator.pop(ctx);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: SoundManager.presets.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                    itemBuilder: (context, index) {
                      final preset = SoundManager.presets[index];
                      final isSelected = activeSelection == preset.id;
                      final isPlaying = SoundManager().isSoundPlaying(preset.id);
                      final title = preset.getTitle(lang);

                      return InkWell(
                        onTap: () async {
                          await SoundManager().playPreset(preset.id);
                          activeSelection = preset.id;
                          onSelected(preset.id);
                          setModalState(() {});
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? effectiveAccent.withValues(alpha: 0.1)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: isSelected
                                ? Border.all(color: effectiveAccent.withValues(alpha: 0.35))
                                : null,
                          ),
                          child: Row(
                            children: [
                              Text(preset.icon, style: const TextStyle(fontSize: 22)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: isSelected ? effectiveAccent : theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                                  color: isPlaying ? AppTokens.negative : effectiveAccent,
                                  size: 28,
                                ),
                                onPressed: () async {
                                  if (isPlaying) {
                                    await SoundManager().stop();
                                  } else {
                                    await SoundManager().playPreset(preset.id);
                                  }
                                  setModalState(() {});
                                },
                              ),
                              if (isSelected)
                                Icon(Icons.check_circle_rounded, color: effectiveAccent, size: 22),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      SoundManager().stop();
                      Navigator.pop(ctx);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: effectiveAccent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(AppStrings.get('confirm_sound_btn', lang), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      SoundManager().stop();
    });
  }

  Widget _buildDirectionChip(String label, AlertDirection dir, ThemeData theme) {
    final isSelected = _direction == dir;
    final Color activeColor;
    switch (dir) {
      case AlertDirection.above:
        activeColor = AppTokens.positive;
        break;
      case AlertDirection.below:
        activeColor = AppTokens.negative;
        break;
      case AlertDirection.bothSides:
        activeColor = theme.colorScheme.primary;
        break;
    }

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _direction = dir),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                color: isSelected
                    ? Colors.white
                    : theme.colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
