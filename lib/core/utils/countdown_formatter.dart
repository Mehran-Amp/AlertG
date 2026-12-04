import '../localization/app_strings.dart';
import 'format_utils.dart';

/// Pure compact countdown formatter (Phase 39 / E3).
///
/// Rules:
/// - `duration <= Duration.zero` -> `''` (empty string; caller hides countdown).
/// - `< 1h` -> `{m}{unitM}` (e.g. `45m`, clamped to at least `1m` for positive sub-minute durations).
/// - `< 24h` -> `{h}{unitH} {m}{unitM}` (e.g. `5h 20m`).
/// - `<= 7d` -> `{d}{unitD} {h}{unitH}` (e.g. `2d 5h`).
/// - `> 7d` -> `{d}{unitD}` (e.g. `10d`).
/// - Digits follow the Persian-digit setting ([persianDigits], defaulting to `lang == 'fa'`).
/// - Short unit labels (`countdown_unit_d`, `countdown_unit_h`, `countdown_unit_m`)
///   are localized across all 10 official app locales.
String formatCountdown(
  Duration duration, {
  String lang = 'en',
  bool? persianDigits,
}) {
  if (duration <= Duration.zero) {
    return '';
  }

  final useFaDigits = persianDigits ?? (lang == 'fa');
  String fmtNum(int value) {
    final s = value.toString();
    return useFaDigits ? FormatUtils.toPersianDigits(s) : s;
  }

  final unitD = AppStrings.get('countdown_unit_d', lang);
  final unitH = AppStrings.get('countdown_unit_h', lang);
  final unitM = AppStrings.get('countdown_unit_m', lang);

  if (duration < const Duration(hours: 1)) {
    final minutes = duration.inMinutes < 1 ? 1 : duration.inMinutes;
    return '${fmtNum(minutes)}$unitM';
  }

  if (duration < const Duration(hours: 24)) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    return '${fmtNum(hours)}$unitH ${fmtNum(minutes)}$unitM';
  }

  if (duration <= const Duration(days: 7)) {
    final days = duration.inDays;
    final hours = duration.inHours % 24;
    return '${fmtNum(days)}$unitD ${fmtNum(hours)}$unitH';
  }

  final days = duration.inDays;
  return '${fmtNum(days)}$unitD';
}

/// Wraps [formatCountdown] inside the locale's relative-future phrase
/// (`countdown_in_wrapper`, e.g. `در ۲d ۵h دیگر` in Persian, `in 2d 5h` in English).
/// Returns `''` when [duration] is zero or negative.
String formatCountdownInPhrase(
  Duration duration, {
  String lang = 'en',
  bool? persianDigits,
}) {
  final compact = formatCountdown(
    duration,
    lang: lang,
    persianDigits: persianDigits,
  );
  if (compact.isEmpty) return '';
  return AppStrings.tr('countdown_in_wrapper', lang, {'countdown': compact});
}
