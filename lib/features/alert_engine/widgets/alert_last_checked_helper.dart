import '../../../core/localization/app_strings.dart';
import '../../../core/utils/format_utils.dart';
import '../../iran_bourse/alerts/bourse_alert_draft.dart' show bourseExchangeId;
import '../../watchlist/utils/check_now_feedback_helper.dart';
import '../models/alert_rule.dart';

/// Selects the authoritative timestamp to display on an alert card (Phase 29e).
///
/// Rules:
/// - For Iranian Bourse (`tsetmc`) alerts, **always** return
///   `rule.serverLastCheckedAt` exclusively (never fall back to local
///   `rule.lastCheckedAt`, since IB-17b Bourse alerts are never evaluated locally).
/// - For non-Bourse alerts (crypto, global stocks, forex, etc.), return the
///   fresher (most recent) of `rule.serverLastCheckedAt` and
///   `rule.lastCheckedAt` so local scheduler / manual `Check now` updates are
///   never shadowed by an older cached server timestamp.
/// - Returns `null` when neither valid timestamp is available (hides the line).
DateTime? effectiveLastCheckedAt(AlertRule rule) {
  final serverTs = rule.serverLastCheckedAt;
  if (rule.exchangeId.trim().toLowerCase() == bourseExchangeId) {
    return serverTs;
  }
  final localTs = rule.lastCheckedAt;
  if (serverTs == null) return localTs;
  if (localTs == null) return serverTs;
  return localTs.isAfter(serverTs) ? localTs : serverTs;
}

/// Formats a relative "last checked" string (seconds, minutes, hours, days)
/// using an injectable clock (`now`).
///
/// Returns `null` when [checkedAt] is `null`.
/// Handles future timestamps (clock skew) gracefully as "just now".
String? formatLastCheckedRelative(
  DateTime? checkedAt, {
  required String lang,
  DateTime? now,
}) {
  if (checkedAt == null) return null;

  final reference = now ?? DateTime.now();
  final diff = reference.difference(checkedAt);

  if (diff.isNegative || diff.inSeconds == 0) {
    return AppStrings.get('alert_last_checked_just_now', lang);
  }

  String formatCount(int value) {
    final s = value.toString();
    return lang == 'fa' ? FormatUtils.toPersianDigits(s) : s;
  }

  if (diff.inSeconds < 60) {
    return AppStrings.get('alert_last_checked_seconds', lang)
        .replaceAll('{n}', formatCount(diff.inSeconds));
  }
  if (diff.inMinutes < 60) {
    return AppStrings.get('alert_last_checked_minutes', lang)
        .replaceAll('{n}', formatCount(diff.inMinutes));
  }
  if (diff.inHours < 24) {
    return AppStrings.get('alert_last_checked_hours', lang)
        .replaceAll('{n}', formatCount(diff.inHours));
  }
  return AppStrings.get('alert_last_checked_days', lang)
      .replaceAll('{n}', formatCount(diff.inDays));
}

/// Convenience helper combining [effectiveLastCheckedAt] and [formatLastCheckedRelative],
/// plus the Phase 39 / E4 closed-market countdown + next-open line when
/// `rule.serverMarketOpen == false` and `rule.serverMarketNextOpenUtc` is in the future.
/// When `serverMarketNextOpenUtc` is missing or in the past, returns the existing text.
String? formatAlertLastCheckedLine(
  AlertRule rule, {
  required String lang,
  DateTime? now,
  bool? persianDigits,
  Duration? localOffsetOverride,
}) {
  if (rule.serverMarketOpen == false && rule.serverMarketNextOpenUtc != null) {
    final nextOpenLine = CheckNowFeedbackHelper.formatNextOpenCountdownLine(
      rule,
      lang: lang,
      deviceNow: now,
      persianDigits: persianDigits,
      localOffsetOverride: localOffsetOverride,
    );
    if (nextOpenLine != null && nextOpenLine.isNotEmpty) {
      return nextOpenLine;
    }
  }
  return formatLastCheckedRelative(
    effectiveLastCheckedAt(rule),
    lang: lang,
    now: now,
  );
}
