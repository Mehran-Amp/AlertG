import '../../../core/utils/format_utils.dart';
import '../models/alert_rule.dart';

/// Result of evaluating an alert rule condition against current market data
class EvaluationResult {
  final bool isTriggered;
  final String title;
  final String message;
  final double? newBasePrice;
  final double? newBaseVolume;
  final bool newIsActive;
  final bool newIsTriggered;
  final DateTime? cooldownUntil;
  final bool? isUpward;

  const EvaluationResult({
    required this.isTriggered,
    this.title = '',
    this.message = '',
    this.newBasePrice,
    this.newBaseVolume,
    this.newIsActive = true,
    this.newIsTriggered = false,
    this.cooldownUntil,
    this.isUpward,
  });

  static const notTriggered = EvaluationResult(isTriggered: false);
}

/// Pure evaluation functions per condition type with color-coded emojis and arrow formatting.
abstract class ConditionEvaluator {
  /// Evaluates an [AlertRule] against current market price and volume
  static EvaluationResult evaluate({
    required AlertRule rule,
    required double currentPrice,
    double? currentVolume,
  }) {
    if (rule.isInCooldown) {
      return EvaluationResult.notTriggered;
    }

    switch (rule.conditionType) {
      case AlertConditionType.priceThreshold:
        return _evaluatePriceThreshold(rule, currentPrice);
      case AlertConditionType.percentChange:
        return _evaluatePercentChange(rule, currentPrice);
      case AlertConditionType.absolutePriceChange:
        return _evaluateAbsolutePriceChange(rule, currentPrice);
      case AlertConditionType.volumeChange:
        return _evaluateVolumeChange(rule, currentVolume ?? 0.0);
      case AlertConditionType.queueBuy:
      case AlertConditionType.queueSell:
      case AlertConditionType.volumeAbove:
        return EvaluationResult.notTriggered;
    }
  }

  static String _formatVal(double val, {String? currencySymbol}) {
    return FormatUtils.formatPrice(val, currencySymbol: currencySymbol);
  }

  static String _formatDeltaVal(double diff, {String? currencySymbol}) {
    final sign = diff >= 0 ? '+' : '-';
    final absFormatted = FormatUtils.formatPrice(
      diff.abs(),
      currencySymbol: currencySymbol,
    );
    if (absFormatted.startsWith('\u202A') && absFormatted.endsWith('\u202C')) {
      final inner = absFormatted.substring(1, absFormatted.length - 1);
      return '\u202A$sign$inner\u202C';
    }
    return '$sign$absFormatted';
  }

  static String _shortAssetName(AlertRule rule) {
    final exLower = rule.exchangeId.toLowerCase();
    final isDomestic =
        exLower == 'iran_market' || exLower == 'tabdeal' || exLower == 'kifpool';
    final raw = isDomestic
        ? (rule.baseCurrency.trim().isNotEmpty
            ? rule.baseCurrency.trim()
            : rule.pair.displayName.trim())
        : rule.pair.displayName.trim();
    if (raw.isEmpty) return rule.marketSymbol;
    if (isDomestic) {
      final parenMatch = RegExp(r'\(([^()]{2,18})\)\s*$').firstMatch(raw);
      final inner = parenMatch?.group(1)?.trim();
      final prefix = raw.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
      // Domestic stocks like "فولاد مبارکه اصفهان (فولاد)" put the short ticker inside parens
      if (inner != null &&
          inner.isNotEmpty &&
          !RegExp(r'^[A-Za-z0-9\s]+$').hasMatch(inner) &&
          prefix.split(RegExp(r'\s+')).length >= 3 &&
          inner.split(RegExp(r'\s+')).length == 1) {
        return inner;
      }
      var shortName = prefix.isNotEmpty ? prefix : raw;
      shortName = shortName
          .replaceFirst('سکه تمام بهار آزادی', 'سکه بهار آزادی')
          .replaceFirst('آبشده نقدی بنکداری', 'آبشده نقدی')
          .replaceFirst('دلار آزاد تهران', 'دلار آمریکا')
          .trim();
      return shortName;
    }
    final noParen = raw.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    return noParen.isNotEmpty ? noParen : raw;
  }

  static String getFormattedExchangeName(String exchangeId) {
    final ex = exchangeId.toLowerCase();
    switch (ex) {
      case 'nobitex': return 'Nobitex';
      case 'wallex': return 'Wallex';
      case 'binance': return 'Binance';
      case 'tabdeal': return 'Tabdeal';
      case 'kifpool': return 'Kifpool';
      case 'kucoin': return 'KuCoin';
      case 'mexc': return 'MEXC';
      case 'gateio':
      case 'gate': return 'Gate.io';
      case 'lbank': return 'LBank';
      case 'okx': return 'OKX';
      case 'bybit': return 'Bybit';
      case 'bitbarg': return 'BitBarg';
      case 'tetherland': return 'Tetherland';
      case 'abantether': return 'AbanTether';
      case 'global_stocks':
      case 'stocks':
      case 'wallstreet': return 'Global Stocks';
      case 'forex': return 'Forex';
      case 'macro':
      case 'bonds': return 'Macro / Bonds';
      case 'iran_market': return 'Iran Market';
      default: return exchangeId.isNotEmpty ? '${exchangeId[0].toUpperCase()}${exchangeId.substring(1)}' : 'Unknown';
    }
  }

  static String _buildBodyText(
    AlertRule rule,
    double currentPrice, {
    String? overrideNote,
  }) {
    final exName = getFormattedExchangeName(rule.exchangeId);
    final rawNote = (overrideNote != null && overrideNote.trim().isNotEmpty)
        ? overrideNote.trim()
        : rule.customNote?.trim();
    if (rawNote != null && rawNote.isNotEmpty) {
      final cleanNote = rawNote.startsWith('📝') ? rawNote : '📝 $rawNote';
      return '$cleanNote\n🏛️ $exName';
    }
    return '🏛️ $exName';
  }

  /// 1. Price Threshold (One-shot or Both Way Channel):
  static EvaluationResult _evaluatePriceThreshold(
    AlertRule rule,
    double currentPrice,
  ) {
    final assetName = _shortAssetName(rule);

    // A. Both Way Mode: Range / Channel Breakout
    if (rule.direction == AlertDirection.bothSides) {
      final upper = rule.upperTargetPrice;
      final lower = rule.lowerTargetPrice;

      final isDualActive = rule.bothWayBehavior == BothWayBehavior.dualActive;
      final newActive = isDualActive;
      final newTriggered = !isDualActive;
      final cooldown = isDualActive
          ? DateTime.now().add(Duration(seconds: rule.checkIntervalSeconds > 30 ? rule.checkIntervalSeconds : 30))
          : null;

      if (upper != null && upper > 0 && currentPrice >= upper) {
        final formattedPrice = _formatVal(currentPrice, currencySymbol: rule.pair.counterCurrency);
        final body = _buildBodyText(rule, currentPrice, overrideNote: rule.upperNote);

        return EvaluationResult(
          isTriggered: true,
          title: '🟢 $assetName $formattedPrice ▲',
          message: body,
          newIsActive: newActive,
          newIsTriggered: newTriggered,
          newBasePrice: currentPrice,
          cooldownUntil: cooldown,
          isUpward: true,
        );
      } else if (lower != null && lower > 0 && currentPrice <= lower) {
        final formattedPrice = _formatVal(currentPrice, currencySymbol: rule.pair.counterCurrency);
        final body = _buildBodyText(rule, currentPrice, overrideNote: rule.lowerNote);

        return EvaluationResult(
          isTriggered: true,
          title: '🔴 $assetName $formattedPrice ▼',
          message: body,
          newIsActive: newActive,
          newIsTriggered: newTriggered,
          newBasePrice: currentPrice,
          cooldownUntil: cooldown,
          isUpward: false,
        );
      }

      return EvaluationResult.notTriggered;
    }

    // B. Single Direction Mode (Above or Below)
    final target = rule.targetPrice ?? 0.0;
    if (target <= 0.0) return EvaluationResult.notTriggered;

    bool triggered = false;
    if (rule.direction == AlertDirection.above) {
      triggered = currentPrice >= target;
    } else if (rule.direction == AlertDirection.below) {
      triggered = currentPrice <= target;
    }

    if (!triggered) return EvaluationResult.notTriggered;

    final isUpward = rule.direction == AlertDirection.above;
    final emoji = isUpward ? '🟢' : '🔴';
    final arrow = isUpward ? '▲' : '▼';
    final formattedPrice = _formatVal(currentPrice, currencySymbol: rule.pair.counterCurrency);

    return EvaluationResult(
      isTriggered: true,
      title: '$emoji $assetName $formattedPrice $arrow',
      message: _buildBodyText(rule, currentPrice),
      newIsActive: false,     // One-shot: deactivates
      newIsTriggered: true,   // Marked as triggered in UI
      newBasePrice: currentPrice,
      isUpward: isUpward,
    );
  }

  /// 2. Percent Change (Recurring):
  static EvaluationResult _evaluatePercentChange(
    AlertRule rule,
    double currentPrice,
  ) {
    final base = rule.basePrice ?? currentPrice;
    final targetPercent = rule.percent ?? 0.0;
    if (base <= 0.0 || targetPercent <= 0.0) return EvaluationResult.notTriggered;

    final diff = currentPrice - base;
    final actualPercent = (diff / base) * 100.0;

    bool triggered = false;
    if (rule.direction == AlertDirection.above) {
      triggered = actualPercent >= targetPercent;
    } else if (rule.direction == AlertDirection.below) {
      triggered = actualPercent <= -targetPercent;
    } else {
      triggered = actualPercent.abs() >= targetPercent;
    }

    if (!triggered) return EvaluationResult.notTriggered;

    final isUpward = actualPercent >= 0;
    final emoji = isUpward ? '🟢' : '🔴';
    final arrow = isUpward ? '▲' : '▼';
    final sign = isUpward ? '+' : '-';
    final pctStr = '$sign${actualPercent.abs().toStringAsFixed(2)}%';
    final formattedPrice = _formatVal(currentPrice, currencySymbol: rule.pair.counterCurrency);
    final assetName = _shortAssetName(rule);

    final isBothSides = rule.direction == AlertDirection.bothSides;
    final minCooldownSecs = rule.checkIntervalSeconds > 15 ? rule.checkIntervalSeconds : 30;
    final cooldown = DateTime.now().add(Duration(seconds: minCooldownSecs));

    return EvaluationResult(
      isTriggered: true,
      title: '$emoji $assetName $pctStr $formattedPrice $arrow',
      message: _buildBodyText(rule, currentPrice),
      newBasePrice: currentPrice, // Update baseline for next cycle to latest price!
      newIsActive: isBothSides,   // Only Both Way stays active (🔄 Active); Above & Below close!
      newIsTriggered: !isBothSides, // Above & Below close with ✅ Done; Both Way does not get Done
      cooldownUntil: cooldown,
      isUpward: isUpward,
    );
  }

  /// 3. Absolute Price Change (One-shot or Recurring):
  static EvaluationResult _evaluateAbsolutePriceChange(
    AlertRule rule,
    double currentPrice,
  ) {
    final base = rule.basePrice ?? currentPrice;
    final delta = rule.deltaAbsolute ?? 0.0;
    if (delta <= 0.0) return EvaluationResult.notTriggered;

    final diff = currentPrice - base;

    bool triggered = false;
    if (rule.direction == AlertDirection.above) {
      triggered = diff >= delta;
    } else if (rule.direction == AlertDirection.below) {
      triggered = diff <= -delta;
    } else {
      triggered = diff.abs() >= delta;
    }

    if (!triggered) return EvaluationResult.notTriggered;

    final isUpward = diff >= 0;
    final emoji = isUpward ? '🟢' : '🔴';
    final arrow = isUpward ? '▲' : '▼';
    final diffStr = _formatDeltaVal(diff, currencySymbol: rule.pair.counterCurrency);
    final formattedPrice = _formatVal(currentPrice, currencySymbol: rule.pair.counterCurrency);
    final assetName = _shortAssetName(rule);
    final isOneShot = rule.triggerMode == TriggerMode.oneShot;
    final minCooldownSecs = rule.checkIntervalSeconds > 15 ? rule.checkIntervalSeconds : 30;
    final cooldown = isOneShot ? null : DateTime.now().add(Duration(seconds: minCooldownSecs));

    return EvaluationResult(
      isTriggered: true,
      title: '$emoji $assetName $diffStr $formattedPrice $arrow',
      message: _buildBodyText(rule, currentPrice),
      newBasePrice: currentPrice,
      newIsActive: !isOneShot,
      newIsTriggered: isOneShot,
      cooldownUntil: cooldown,
      isUpward: isUpward,
    );
  }

  /// 4. Volume Change (Recurring):
  static EvaluationResult _evaluateVolumeChange(
    AlertRule rule,
    double currentVolume,
  ) {
    final baseVolume = rule.baseVolume ?? currentVolume;
    final volumePercent = rule.volumePercent ?? 0.0;
    if (baseVolume <= 0.0 || volumePercent <= 0.0) {
      return EvaluationResult.notTriggered;
    }

    final diff = currentVolume - baseVolume;
    final actualPercent = (diff / baseVolume) * 100.0;

    if (actualPercent >= volumePercent) {
      final isUpward = actualPercent >= 0;
      final sign = isUpward ? '+' : '-';
      final pctStr = '$sign${actualPercent.abs().toStringAsFixed(2)}%';
      final currentPrice = rule.lastCheckedPrice ?? 0.0;
      final assetName = _shortAssetName(rule);
      final pricePart = currentPrice > 0
          ? ' ${_formatVal(currentPrice, currencySymbol: rule.pair.counterCurrency)}'
          : '';
      final minCooldownSecs = rule.checkIntervalSeconds > 15 ? rule.checkIntervalSeconds : 30;
      final cooldown = DateTime.now().add(Duration(seconds: minCooldownSecs));

      return EvaluationResult(
        isTriggered: true,
        title: '📊 $assetName Vol $pctStr$pricePart',
        message: _buildBodyText(rule, currentPrice),
        newBaseVolume: currentVolume,
        newIsActive: true,
        newIsTriggered: false,
        cooldownUntil: cooldown,
        isUpward: isUpward,
      );
    }

    return EvaluationResult.notTriggered;
  }
}
