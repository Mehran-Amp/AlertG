import '../../notifications/background/persistent_notification_text.dart';
import '../../settings/models/app_settings.dart';
import '../models/market_event.dart';

/// Formats a [MarketEvent]'s real UTC timestamp into the user's chosen calendar
/// (Jalali / Gregorian / Hijri + hijriOffsetDays from Settings) and device local time.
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

  static String _formatClock(DateTime dt, {required bool useFaDigits}) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final raw = '$hh:$mm';
    return useFaDigits ? _toPersianDigits(raw) : raw;
  }

  /// Full calendar-aware date + local time string (e.g. `چهارشنبه · ۲۱ خرداد ۱۴۰۵ · ۲۱:۳۰`).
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

  /// Short countdown pill label (e.g. `تا ۳ ساعت دیگر` / `in 3h 15m` / `در حال برگزاری`).
  static String? formatCountdown(
    MarketEvent event,
    AppSettings settings, {
    DateTime? nowUtcOverride,
  }) {
    final startUtc = event.startDateTimeUtc;
    if (startUtc == null) return null;

    final nowUtc = nowUtcOverride ?? DateTime.now().toUtc();
    final diff = startUtc.difference(nowUtc);
    final isFa = settings.language == 'fa';

    if (diff.inMinutes <= 0) {
      if (diff.inMinutes >= -120) {
        return isFa ? 'در حال برگزاری' : 'Live now';
      }
      return isFa ? 'منتشر شده' : 'Released';
    }

    if (diff.inMinutes < 60) {
      final m = diff.inMinutes.clamp(1, 59);
      return isFa ? 'تا ${_toPersianDigits('$m')} دقیقه دیگر' : 'in ${m}m';
    }

    if (diff.inHours < 24) {
      final h = diff.inHours;
      final m = diff.inMinutes % 60;
      if (isFa) {
        return m > 0
            ? 'تا ${_toPersianDigits('$h')} ساعت و ${_toPersianDigits('$m')} دقیقه دیگر'
            : 'تا ${_toPersianDigits('$h')} ساعت دیگر';
      }
      return m > 0 ? 'in ${h}h ${m}m' : 'in ${h}h';
    }

    final d = diff.inDays;
    if (d == 1) {
      final clock = _formatClock(startUtc.toLocal(), useFaDigits: isFa);
      return isFa ? 'فردا $clock' : 'Tomorrow $clock';
    }
    return isFa ? 'تا ${_toPersianDigits('$d')} روز دیگر' : 'in ${d}d';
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
