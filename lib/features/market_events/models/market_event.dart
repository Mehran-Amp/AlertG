import 'package:flutter/material.dart';

class MarketEvent {
  final String id;
  final String category; // 'crypto' | 'macro' | 'energy' | 'stocks' | 'iran'
  final String market;
  final String title;
  final String summary;
  final String impact; // 'high' | 'medium'
  final String timeUtc;
  final String badgeColorHex;
  final String symbol;
  final int? startUtc; // Unix epoch seconds (UTC)
  final String? forecast;
  final String? previous;
  final String? source;
  final String? lang;
  final String? sourceUrl;
  final String? subType;

  const MarketEvent({
    required this.id,
    required this.category,
    required this.market,
    required this.title,
    required this.summary,
    required this.impact,
    required this.timeUtc,
    required this.badgeColorHex,
    required this.symbol,
    this.startUtc,
    this.forecast,
    this.previous,
    this.source,
    this.lang,
    this.sourceUrl,
    this.subType,
  });

  factory MarketEvent.fromJson(Map<String, dynamic> json) {
    final rawStart = json['start_utc'];
    int? parsedStart;
    if (rawStart is int) {
      parsedStart = rawStart;
    } else if (rawStart is num) {
      parsedStart = rawStart.toInt();
    } else if (rawStart is String) {
      parsedStart = int.tryParse(rawStart.trim());
    }

    String? cleanOpt(dynamic v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    return MarketEvent(
      id: json['id'] as String? ?? 'event_${DateTime.now().millisecondsSinceEpoch}',
      category: (json['category'] as String? ?? 'macro').toLowerCase(),
      market: json['market'] as String? ?? 'Global Market',
      title: json['title'] as String? ?? 'Market Catalyst',
      summary: json['summary'] as String? ?? 'High-impact market event.',
      impact: json['impact'] as String? ?? 'high',
      timeUtc: json['time_utc'] as String? ?? 'Upcoming',
      badgeColorHex: json['badge_color'] as String? ?? '#0284C7',
      symbol: json['symbol'] as String? ?? 'GLOBAL',
      startUtc: parsedStart,
      forecast: cleanOpt(json['forecast']),
      previous: cleanOpt(json['previous']),
      source: cleanOpt(json['source']),
      lang: cleanOpt(json['lang']),
      sourceUrl: cleanOpt(json['url']),
      subType: cleanOpt(json['sub_type']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'category': category,
    'market': market,
    'title': title,
    'summary': summary,
    'impact': impact,
    'time_utc': timeUtc,
    'badge_color': badgeColorHex,
    'symbol': symbol,
    if (startUtc != null) 'start_utc': startUtc,
    if (forecast != null) 'forecast': forecast,
    if (previous != null) 'previous': previous,
    if (source != null) 'source': source,
    if (lang != null) 'lang': lang,
    if (sourceUrl != null) 'url': sourceUrl,
    if (subType != null) 'sub_type': subType,
  };

  /// Exact event timestamp in UTC, when provided by the live backend calendar.
  DateTime? get startDateTimeUtc =>
      startUtc != null ? DateTime.fromMillisecondsSinceEpoch(startUtc! * 1000, isUtc: true) : null;

  /// Exact event timestamp converted to the user's local device timezone.
  DateTime? get startDateTimeLocal => startDateTimeUtc?.toLocal();

  /// Returns true if the event finished more than 2 hours ago.
  bool isExpired([DateTime? nowUtc]) {
    if (startUtc == null) return false;
    final refSec = (nowUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
    return startUtc! < (refSec - 7200);
  }

  Color get categoryColor {
    switch (category) {
      case 'crypto':
        return const Color(0xFF10B981); // Emerald
      case 'energy':
        return const Color(0xFFF59E0B); // Amber
      case 'stocks':
        return const Color(0xFF8B5CF6); // Purple
      case 'iran':
        return const Color(0xFFD97706); // Warm Persian Gold/Amber
      case 'macro':
      default:
        return const Color(0xFF0284C7); // Sky Blue
    }
  }

  String get categoryLabel {
    switch (category) {
      case 'crypto':
        return 'CRYPTO';
      case 'energy':
        return 'ENERGY';
      case 'stocks':
        return 'STOCKS';
      case 'iran':
        return 'IRAN';
      case 'macro':
      default:
        return 'MACRO';
    }
  }

  String get categoryEmoji {
    switch (category) {
      case 'crypto':
        return '🪙';
      case 'energy':
        return '🛢️';
      case 'stocks':
        return '📈';
      case 'iran':
        return '🇮🇷';
      case 'macro':
      default:
        return '🌐';
    }
  }
}
