import 'package:equatable/equatable.dart';
import '../../../core/utils/mojibake_repair_helper.dart';

/// Represents a logged notification event fired when an alert condition triggers.
class NotificationLog extends Equatable {
  final String uuid;
  final String ruleUuid;
  final String exchangeId;
  final String marketSymbol;
  final String title;
  final String message;
  final double triggeredPrice;
  final double? previousPrice;
  final String? customNote;
  final String? conditionType;
  final DateTime timestamp;

  // Enriched metadata for clear History cards & 1:1 / 9:16 visual share cards
  // (nullable / optional for full backwards compatibility with legacy logs).
  final String? displayName;
  final String? ticker;
  final String? counterCurrency;
  final double? targetValue;
  final double? baselinePrice;
  final double? triggerPercent;
  final double? triggeredVolume;
  final bool? isUpward;
  final String? sourceChannel;
  final String? deliveryId;
  final bool isSuppressed;

  const NotificationLog({
    required this.uuid,
    required this.ruleUuid,
    required this.exchangeId,
    required this.marketSymbol,
    required this.title,
    required this.message,
    required this.triggeredPrice,
    this.previousPrice,
    this.customNote,
    this.conditionType,
    required this.timestamp,
    this.displayName,
    this.ticker,
    this.counterCurrency,
    this.targetValue,
    this.baselinePrice,
    this.triggerPercent,
    this.triggeredVolume,
    this.isUpward,
    this.sourceChannel,
    this.deliveryId,
    this.isSuppressed = false,
  });

  Map<String, dynamic> toJson() => {
        'uuid': uuid,
        'ruleUuid': ruleUuid,
        'exchangeId': exchangeId,
        'marketSymbol': marketSymbol,
        'title': title,
        'message': message,
        'triggeredPrice': triggeredPrice,
        'previousPrice': previousPrice,
        'customNote': customNote,
        'conditionType': conditionType,
        'timestamp': timestamp.toIso8601String(),
        if (displayName != null) 'displayName': displayName,
        if (ticker != null) 'ticker': ticker,
        if (counterCurrency != null) 'counterCurrency': counterCurrency,
        if (targetValue != null) 'targetValue': targetValue,
        if (baselinePrice != null) 'baselinePrice': baselinePrice,
        if (triggerPercent != null) 'triggerPercent': triggerPercent,
        if (triggeredVolume != null) 'triggeredVolume': triggeredVolume,
        if (isUpward != null) 'isUpward': isUpward,
        if (sourceChannel != null) 'sourceChannel': sourceChannel,
        if (deliveryId != null) 'deliveryId': deliveryId,
        if (isSuppressed) 'isSuppressed': isSuppressed,
      };

  factory NotificationLog.fromJson(Map<String, dynamic> json) =>
      NotificationLog(
        uuid: json['uuid'] as String,
        ruleUuid: json['ruleUuid'] as String? ?? '',
        exchangeId: json['exchangeId'] as String? ?? '',
        marketSymbol: json['marketSymbol'] as String? ?? '',
        title: repairMojibake(json['title'] as String?) ?? (json['title'] as String? ?? ''),
        message: repairMojibake(json['message'] as String?) ?? (json['message'] as String? ?? ''),
        triggeredPrice: (json['triggeredPrice'] as num?)?.toDouble() ?? 0.0,
        previousPrice: (json['previousPrice'] as num?)?.toDouble() ??
            (json['previous_price'] as num?)?.toDouble(),
        customNote: repairMojibake(
          json['customNote'] as String? ?? json['custom_note'] as String?,
        ),
        conditionType: json['conditionType'] as String? ?? json['condition_type'] as String?,
        timestamp: json['timestamp'] != null
            ? DateTime.parse(json['timestamp'] as String)
            : DateTime.now(),
        displayName: repairMojibake(
          json['displayName'] as String? ?? json['display_name'] as String?,
        ),
        ticker: repairMojibake(json['ticker'] as String?),
        counterCurrency: repairMojibake(
          json['counterCurrency'] as String? ?? json['counter_currency'] as String?,
        ),
        targetValue: (json['targetValue'] as num?)?.toDouble() ??
            (json['target_value'] as num?)?.toDouble(),
        baselinePrice: (json['baselinePrice'] as num?)?.toDouble() ??
            (json['baseline_price'] as num?)?.toDouble(),
        triggerPercent: (json['triggerPercent'] as num?)?.toDouble() ??
            (json['trigger_percent'] as num?)?.toDouble(),
        triggeredVolume: (json['triggeredVolume'] as num?)?.toDouble() ??
            (json['triggered_volume'] as num?)?.toDouble(),
        isUpward: json['isUpward'] is bool
            ? json['isUpward'] as bool
            : (json['is_upward'] is bool ? json['is_upward'] as bool : null),
        sourceChannel: json['sourceChannel'] as String? ?? json['source_channel'] as String?,
        deliveryId: json['deliveryId'] as String? ?? json['delivery_id'] as String?,
        isSuppressed: json['isSuppressed'] as bool? ?? json['is_suppressed'] as bool? ?? false,
      );

  @override
  List<Object?> get props => [
        uuid,
        ruleUuid,
        exchangeId,
        marketSymbol,
        title,
        message,
        triggeredPrice,
        previousPrice,
        customNote,
        conditionType,
        timestamp,
        displayName,
        ticker,
        counterCurrency,
        targetValue,
        baselinePrice,
        triggerPercent,
        triggeredVolume,
        isUpward,
        sourceChannel,
        deliveryId,
        isSuppressed,
      ];
}
