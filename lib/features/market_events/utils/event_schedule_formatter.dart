import '../../../core/localization/app_strings.dart';
import '../../notifications/background/persistent_notification_text.dart';
import '../../settings/models/app_settings.dart';
import '../models/market_event.dart';

/// Formats a [MarketEvent]'s real UTC timestamp into the user's chosen calendar
/// (Jalali / Gregorian / Hijri + hijriOffsetDays from Settings) and device local time,
/// with localized countdown labels across all 10 official app languages.
class EventScheduleFormatter {
  EventScheduleFormatter._();

  static String _toPersianDigits(String s) {
    const en = '0123456789';
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final idx = en.indexOf(s[i]);
      buf.write(idx >= 0 ? fa[idx] : s[i]);
    }
    return buf.toString();
  }

  static String _localizeNumber(int value, String lang) {
    final s = '$value';
    return lang == 'fa' ? _toPersianDigits(s) : s;
  }

  static String _formatClock(DateTime dt, {required bool useFaDigits}) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final raw = '$hh:$mm';
    return useFaDigits ? _toPersianDigits(raw) : raw;
  }

  /// Formats a [Duration] timezone offset as `UTC+HH:MM` or `UTC-HH:MM` (or `UTC` when 0).
  static String formatUtcOffset(Duration offset) {
    final totalMin = offset.inMinutes;
    if (totalMin == 0) return 'UTC';
    final sign = totalMin >= 0 ? '+' : '-';
    final absMin = totalMin.abs();
    final hh = (absMin ~/ 60).toString().padLeft(2, '0');
    final mm = (absMin % 60).toString().padLeft(2, '0');
    return 'UTC$sign$hh:$mm';
  }

  /// Formats [event] into the user's local device timezone with an explicit `(UTC±HH:MM)` badge
  /// for 1:1 social share cards and advance notifications.
  static String formatLocalCardTime(
    MarketEvent event, {
    DateTime? localDateOverride,
    Duration? localOffsetOverride,
  }) {
    final localDt = localDateOverride ?? event.startDateTimeLocal;
    if (localDt == null) return event.timeUtc;

    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final wd = weekdays[(localDt.weekday - 1).clamp(0, 6)];
    final mo = months[(localDt.month - 1).clamp(0, 11)];
    final clock = _formatClock(localDt, useFaDigits: false);
    final offset = localOffsetOverride ?? localDt.timeZoneOffset;
    return '$wd, ${localDt.day} $mo ${localDt.year} · $clock (${formatUtcOffset(offset)})';
  }

  /// Full calendar-aware date + local time string (e.g. `جمعه · ۱۵ آبان ۱۴۰۵ · ۱۸:۳۰`).
  static String formatFullDateTime(
    MarketEvent event,
    AppSettings settings, {
    DateTime? localDateOverride,
  }) {
    final localDt = localDateOverride ?? event.startDateTimeLocal;
    if (localDt == null) return event.timeUtc;

    final lang = settings.language;
    final cal = PersistentNotificationText.resolveCalendar(settings.notificationCalendar, lang);
    final datePart = PersistentNotificationText.title(
      localDt,
      calendar: cal,
      lang: lang,
      hijriOffsetDays: settings.hijriOffsetDays,
    );
    final clockPart = _formatClock(localDt, useFaDigits: lang == 'fa');
    return '$datePart · $clockPart';
  }

  /// Short countdown pill label localized across all 10 languages.
  static String? formatCountdown(
    MarketEvent event,
    AppSettings settings, {
    DateTime? nowUtcOverride,
  }) {
    final startUtc = event.startDateTimeUtc;
    if (startUtc == null) return null;

    final nowUtc = nowUtcOverride ?? DateTime.now().toUtc();
    final diff = startUtc.difference(nowUtc);
    final lang = settings.language;

    if (diff.inMinutes <= 0) {
      if (diff.inMinutes >= -120) {
        return AppStrings.get('event_live_now', lang);
      }
      return AppStrings.get('event_released', lang);
    }

    if (diff.inMinutes < 60) {
      final m = diff.inMinutes.clamp(1, 59);
      return AppStrings.tr('event_in_minutes', lang, {'m': _localizeNumber(m, lang)});
    }

    if (diff.inHours < 24) {
      final h = diff.inHours;
      final m = diff.inMinutes % 60;
      if (m > 0) {
        return AppStrings.tr('event_in_hours_minutes', lang, {
          'h': _localizeNumber(h, lang),
          'm': _localizeNumber(m, lang),
        });
      }
      return AppStrings.tr('event_in_hours', lang, {'h': _localizeNumber(h, lang)});
    }

    final d = diff.inDays;
    if (d == 1) {
      final clock = _formatClock(startUtc.toLocal(), useFaDigits: lang == 'fa');
      return AppStrings.tr('event_tomorrow', lang, {'clock': clock});
    }
    return AppStrings.tr('event_in_days', lang, {'d': _localizeNumber(d, lang)});
  }

  /// Concise ticker label for the scrolling top banner.
  static String formatCompactBanner(
    MarketEvent event,
    AppSettings settings, {
    DateTime? nowUtcOverride,
  }) {
    final startUtc = event.startDateTimeUtc;
    if (startUtc == null) return event.timeUtc;

    final nowUtc = nowUtcOverride ?? DateTime.now().toUtc();
    final diff = startUtc.difference(nowUtc);
    if (diff.inHours >= -2 && diff.inHours < 24) {
      final countdown = formatCountdown(event, settings, nowUtcOverride: nowUtc);
      final clock = _formatClock(startUtc.toLocal(), useFaDigits: settings.language == 'fa');
      if (countdown != null) {
        return '$countdown ($clock)';
      }
    }
    return formatFullDateTime(event, settings);
  }
}
