import '../../../core/utils/format_utils.dart';
import '../models/app_settings.dart';

/// Default scheduled quiet-hours window: 23:00 (1380) -> 07:00 (420), all 7 days.
const int kDefaultQuietStartMinutes = 23 * 60;
const int kDefaultQuietEndMinutes = 7 * 60;

/// 7-bit weekday mask where bit `(weekday - 1)` corresponds to Dart's
/// `DateTime.monday (1)` .. `DateTime.sunday (7)`:
///   Mon=1<<0 (1), Tue=1<<1 (2), Wed=1<<2 (4), Thu=1<<3 (8),
///   Fri=1<<4 (16), Sat=1<<5 (32), Sun=1<<6 (64).
const int kQuietDaysAllMask = 0x7F;

/// Returns the single bit for Dart [weekday] (`DateTime.monday`..`DateTime.sunday`).
int quietDayBit(int weekday) {
  if (weekday < DateTime.monday || weekday > DateTime.sunday) return 0;
  return 1 << (weekday - 1);
}

/// Returns whether [weekday] (1=Mon..7=Sun) is enabled in [mask].
bool isQuietDayEnabled(int mask, int weekday) {
  final bit = quietDayBit(weekday);
  if (bit == 0) return false;
  return (mask & bit) != 0;
}

/// Toggles [weekday] (1=Mon..7=Sun) in [mask] and returns the updated 7-bit mask.
int toggleQuietDayBit(int mask, int weekday) {
  final bit = quietDayBit(weekday);
  if (bit == 0) return mask & kQuietDaysAllMask;
  return (mask ^ bit) & kQuietDaysAllMask;
}

/// Pure scheduled quiet-hours evaluator using device local wall-clock [nowLocal].
///
/// Rules (Phase 40 / B1):
/// - Disabled when `s.quietHoursEnabled == false`, `start == end`,
///   invalid start/end outside `0..1439`, or empty 7-bit day mask.
/// - Start minute is **inclusive** (`>= start`), end minute is **exclusive** (`< end`).
/// - Same-day window (`start < end`): active iff `start <= nowMin < end` and
///   `nowLocal.weekday` is enabled in `s.quietDaysMask`.
/// - Overnight window (`start > end`):
///   * If `nowMin >= start`: window started today -> check `nowLocal.weekday`.
///   * If `nowMin < end`: window started yesterday -> check yesterday's weekday
///     (wraps Monday -> Sunday).
/// - Uses [nowLocal]'s wall-clock `.hour`, `.minute`, `.weekday` directly so
///   device DST transitions are handled automatically.
bool isQuietNow(AppSettings s, DateTime nowLocal) {
  if (!s.quietHoursEnabled) return false;

  final start = s.quietStartMinutes;
  final end = s.quietEndMinutes;
  if (start < 0 || start > 1439 || end < 0 || end > 1439) return false;
  if (start == end) return false;

  final mask = s.quietDaysMask & kQuietDaysAllMask;
  if (mask == 0) return false;

  final nowMin = nowLocal.hour * 60 + nowLocal.minute;

  if (start < end) {
    return nowMin >= start &&
        nowMin < end &&
        isQuietDayEnabled(mask, nowLocal.weekday);
  }

  // Overnight window (start > end): day-of-week refers to the day the window STARTS.
  if (nowMin >= start) {
    return isQuietDayEnabled(mask, nowLocal.weekday);
  }
  if (nowMin < end) {
    final prevWeekday = nowLocal.weekday == DateTime.monday
        ? DateTime.sunday
        : nowLocal.weekday - 1;
    return isQuietDayEnabled(mask, prevWeekday);
  }
  return false;
}

/// Unified central silence gate combining manual Silent Mode and scheduled Quiet Hours.
///
/// Precedence (Phase 40 / B1 + B2):
/// 1. Manual Silent Mode (`s.silentModeUntilUtc`) ALWAYS silences incoming alerts
///    and is NEVER bypassed by [breakThroughQuiet].
/// 2. Scheduled Quiet Hours (`isQuietNow`) silences incoming alerts UNLESS
///    [breakThroughQuiet] is `true`.
bool isSilentNow(
  AppSettings s,
  DateTime now, {
  bool breakThroughQuiet = false,
}) {
  if (s.isSilentModeActiveAt(now.toUtc())) {
    return true;
  }
  if (breakThroughQuiet) {
    return false;
  }
  final localNow = now.isUtc ? now.toLocal() : now;
  return isQuietNow(s, localNow);
}

/// Formats minutes-since-midnight (`0..1439`) as `HH:mm`, optionally using Persian digits.
String formatQuietMinutes(int minutes, {bool persianDigits = false}) {
  final safe = minutes.clamp(0, 1439).toInt();
  final h = (safe ~/ 60).toString().padLeft(2, '0');
  final m = (safe % 60).toString().padLeft(2, '0');
  return FormatUtils.localizeNumericDisplay('$h:$m', persianDigits: persianDigits);
}
