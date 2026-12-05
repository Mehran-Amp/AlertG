import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/utils/countdown_formatter.dart';
import '../../alert_engine/models/alert_rule.dart';
import '../../alert_engine/scheduler/scheduler_service.dart';
import '../../alert_engine/widgets/alert_status_dot.dart' show kAlertStaleThreshold;
import '../../iran_bourse/alerts/bourse_alert_draft.dart' show bourseExchangeId;

/// Semantic styling and localized copy for manual "Check Now" feedback toasts.
class CheckNowFeedbackHelper {
  CheckNowFeedbackHelper._();

  static const Color _okColor = Color(0xFF10B981);
  static const Color _closedColor = Color(0xFFD97706);
  static const Color _serverColor = Color(0xFF6366F1);
  static const Color _unavailableColor = Color(0xFFEA580C);
  static const Color _offlineColor = Color(0xFFEF4444);

  /// Comfortable reading durations per outcome so users have ample time to read
  /// market-closed schedules, symbol names, and next steps (and can dismiss early).
  static Duration durationFor(CheckOutcome outcome) {
    switch (outcome) {
      case CheckOutcome.ok:
        return const Duration(seconds: 4);
      case CheckOutcome.marketClosed:
        return const Duration(seconds: 6);
      case CheckOutcome.serverManaged:
      case CheckOutcome.unavailable:
      case CheckOutcome.offline:
        return const Duration(seconds: 5);
    }
  }

  /// Permanent UTC offset of Iran Standard Time (Asia/Tehran = UTC+03:30 = +210 minutes).
  static const int tehranUtcOffsetMinutes = 210;

  static const List<String> _orderedWeekdays = [
    'mon',
    'tue',
    'wed',
    'thu',
    'fri',
    'sat',
    'sun',
  ];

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

  /// Phase 39 / E4: Formats the compact countdown + next opening weekday & clock
  /// from `rule.serverMarketNextOpenUtc` and `deviceNow + clockOffset`.
  ///
  /// - Global markets (`exchangeId != 'tsetmc'`):
  ///   `"در ۲d ۵h دیگر · دوشنبه ۰۹:۳۰"` (device local wall clock, or [localOffsetOverride]).
  /// - Tehran Bourse (`exchangeId == 'tsetmc'`):
  ///   `"در ۲d ۵h دیگر · شنبه ۰۹:۰۰ تهران"` (always Tehran time `UTC+03:30`).
  /// - Returns `null` when `rule.serverMarketNextOpenUtc` is missing, non-positive,
  ///   or not strictly in the future relative to `deviceNow + clockOffset`
  ///   (never guesses; caller falls back to existing text).
  static String? formatNextOpenCountdownLine(
    AlertRule rule, {
    required String lang,
    DateTime? deviceNow,
    bool? persianDigits,
    Duration? localOffsetOverride,
  }) {
    final nextOpenEpoch = rule.serverMarketNextOpenUtc;
    if (nextOpenEpoch == null || nextOpenEpoch <= 0) return null;

    final adjustedNow = ServerAlertService.adjustedNowUtc(
      deviceNow,
      rule.serverNowUtc,
    );
    final nextOpenUtc = DateTime.fromMillisecondsSinceEpoch(
      nextOpenEpoch * 1000,
      isUtc: true,
    );
    final remaining = nextOpenUtc.difference(adjustedNow);
    if (remaining <= Duration.zero) return null;

    final useFaDigits = persianDigits ?? (lang == 'fa');
    final inPhrase = formatCountdownInPhrase(
      remaining,
      lang: lang,
      persianDigits: useFaDigits,
    );
    if (inPhrase.isEmpty) return null;

    final isBourse = rule.exchangeId.trim().toLowerCase() == bourseExchangeId;
    final DateTime targetWall;
    if (isBourse) {
      targetWall = nextOpenUtc.add(
        const Duration(minutes: tehranUtcOffsetMinutes),
      );
    } else if (localOffsetOverride != null) {
      targetWall = nextOpenUtc.add(localOffsetOverride);
    } else {
      targetWall = nextOpenUtc.toLocal();
    }

    final weekdayKey = _orderedWeekdays[(targetWall.weekday - 1).clamp(0, 6)];
    final weekdayStr = _weekdayLabel(weekdayKey, lang);
    final hh = targetWall.hour.toString().padLeft(2, '0');
    final mm = targetWall.minute.toString().padLeft(2, '0');
    final rawClock = '$hh:$mm';
    final clockStr = useFaDigits ? _toPersianDigits(rawClock) : rawClock;

    if (isBourse) {
      final tehranLabel = AppStrings.get('countdown_tehran_tz_suffix', lang);
      return '$inPhrase · $weekdayStr $clockStr $tehranLabel';
    }
    return '$inPhrase · $weekdayStr $clockStr';
  }

  static const Set<String> _nonCryptoExchangeIds = {
    bourseExchangeId,
    'iran_bourse',
    'tse',
    'iran_market',
    'iran_domestic',
    'bonbast',
    'bridge',
    'global_stocks',
    'stocks',
    'wallstreet',
    'yahoo',
    'forex',
    'metals',
    'commodities',
    'macro',
    'bonds',
  };

  static bool _isCryptoRule(AlertRule rule) {
    final ex = rule.exchangeId.trim().toLowerCase();
    if (ex.isEmpty) return false;
    if (ex == 'iran_market' || ex == 'iran_domestic') {
      final sym = rule.marketSymbol.trim().toUpperCase();
      final base = rule.baseCurrency.trim().toUpperCase();
      return sym.contains('USDT') ||
          sym.contains('PAXG') ||
          sym.contains('XAUT') ||
          base == 'USDT' ||
          base == 'PAXG' ||
          base == 'XAUT';
    }
    return !_nonCryptoExchangeIds.contains(ex);
  }

  static String _formatLocalWallClock(
    DateTime dt, {
    required String lang,
    Duration? localOffsetOverride,
    bool? persianDigits,
  }) {
    final utc = dt.toUtc();
    final DateTime wallTime = localOffsetOverride != null
        ? utc.add(localOffsetOverride)
        : utc.toLocal();
    final hh = wallTime.hour.toString().padLeft(2, '0');
    final mm = wallTime.minute.toString().padLeft(2, '0');
    final raw = '$hh:$mm';
    final useFaDigits = persianDigits ?? (lang == 'fa');
    return useFaDigits ? _toPersianDigits(raw) : raw;
  }

  /// Resolves the localized body text for a [CheckOutcome].
  ///
  /// When `rule.serverMarketNextOpenUtc` is present and in the future relative
  /// to `deviceNow + clockOffset`, displays the Phase E4 countdown + opening time;
  /// otherwise falls back to the existing `serverMarketNextOpenFa` text.
  static String buildMessage({
    required CheckOutcome outcome,
    required AlertRule rule,
    required String lang,
    Duration? localOffsetOverride,
    DateTime? now,
    bool? persianDigits,
  }) {
    final isBourse = rule.exchangeId.trim().toLowerCase() == bourseExchangeId;
    switch (outcome) {
      case CheckOutcome.ok:
        if (!isBourse) {
          return _buildGlobalOrCryptoMessage(
            rule: rule,
            lang: lang,
            localOffsetOverride: localOffsetOverride,
            now: now,
            persianDigits: persianDigits,
          );
        }
        return '${AppStrings.get('check_price_done', lang)}${rule.pair.displayName}';
      case CheckOutcome.marketClosed:
        if (!isBourse) {
          return _buildGlobalOrCryptoMessage(
            rule: rule,
            lang: lang,
            localOffsetOverride: localOffsetOverride,
            now: now,
            persianDigits: persianDigits,
          );
        }
        final baseClosed = AppStrings.get('check_now_market_closed', lang);
        final countdownLine = formatNextOpenCountdownLine(
          rule,
          lang: lang,
          deviceNow: now,
          persianDigits: persianDigits,
          localOffsetOverride: localOffsetOverride,
        );
        if (countdownLine != null && countdownLine.isNotEmpty) {
          return '$baseClosed ($countdownLine)';
        }
        final localizedNextOpen = localizeMarketNextOpen(
          rule.serverMarketNextOpenFa,
          lang,
          localOffsetOverride: localOffsetOverride,
        );
        return (localizedNextOpen != null && localizedNextOpen.isNotEmpty)
            ? '$baseClosed ($localizedNextOpen)'
            : baseClosed;
      case CheckOutcome.serverManaged:
        return _buildServerManagedMessage(
          rule: rule,
          lang: lang,
          localOffsetOverride: localOffsetOverride,
          now: now,
          persianDigits: persianDigits,
        );
      case CheckOutcome.unavailable:
        return AppStrings.get('check_now_price_unavailable', lang);
      case CheckOutcome.offline:
        return AppStrings.get('offline_error', lang);
    }
  }

  /// Phase M2: Resolves unified check-now feedback messages for non-Bourse
  /// global and crypto markets (`CheckOutcome.ok` & `CheckOutcome.marketClosed`):
  /// - Crypto (24/7): never closed; shows price up to date + local `HH:MM`.
  /// - Extended hours (`PRE`/`POST`): extended-hours thin-liquidity note.
  /// - Open & fresh (`OPEN`/`REGULAR` or `serverMarketOpen == true`): open + local `HH:MM`.
  ///   (Open-stale state is omitted because non-tsetmc quote age/state is not
  ///   available on `AlertRule` / `calendar.py` — documented in M2.md.)
  /// - Closed (`serverMarketOpen == false` / `CLOSED` / `WEEKEND_CLOSED` / `DAILY_BREAK`):
  ///   closed + local countdown/schedule or bare closed.
  /// - Unknown (`serverMarketOpen == null` and no recognized `serverMarketState`): try shortly.
  static String _buildGlobalOrCryptoMessage({
    required AlertRule rule,
    required String lang,
    Duration? localOffsetOverride,
    DateTime? now,
    bool? persianDigits,
  }) {
    if (_isCryptoRule(rule)) {
      final checkedAt = rule.lastCheckedAt ?? now ?? rule.serverLastCheckedAt;
      if (checkedAt == null) {
        return AppStrings.get('check_now_market_crypto_fresh', lang);
      }
      final timeStr = _formatLocalWallClock(
        checkedAt,
        lang: lang,
        localOffsetOverride: localOffsetOverride,
        persianDigits: persianDigits,
      );
      return AppStrings.tr(
        'check_now_market_crypto_fresh_checked',
        lang,
        {'time': timeStr},
      );
    }

    final stateUpper = rule.serverMarketState?.trim().toUpperCase();
    const extendedStates = {
      'PRE',
      'POST',
      'PREPRE',
      'PRE_MARKET',
      'POSTPOST',
      'AFTER_HOURS',
      'POST_MARKET',
    };
    if (stateUpper != null && extendedStates.contains(stateUpper)) {
      return AppStrings.get('check_now_market_extended_hours', lang);
    }

    final isExplicitlyOpen = rule.serverMarketOpen == true ||
        stateUpper == 'OPEN' ||
        stateUpper == 'REGULAR';
    if (isExplicitlyOpen && rule.serverMarketOpen != false) {
      final checkedAt = rule.lastCheckedAt ?? now ?? rule.serverLastCheckedAt;
      if (checkedAt == null) {
        return AppStrings.get('check_now_market_open_fresh', lang);
      }
      final timeStr = _formatLocalWallClock(
        checkedAt,
        lang: lang,
        localOffsetOverride: localOffsetOverride,
        persianDigits: persianDigits,
      );
      return AppStrings.tr(
        'check_now_market_open_fresh_checked',
        lang,
        {'time': timeStr},
      );
    }

    final isClosedState = rule.serverMarketOpen == false ||
        stateUpper == 'CLOSED' ||
        stateUpper == 'WEEKEND_CLOSED' ||
        stateUpper == 'DAILY_BREAK';
    if (isClosedState) {
      final countdownLine = formatNextOpenCountdownLine(
        rule,
        lang: lang,
        deviceNow: now,
        persianDigits: persianDigits,
        localOffsetOverride: localOffsetOverride,
      );
      if (countdownLine != null && countdownLine.isNotEmpty) {
        return AppStrings.tr(
          'check_now_market_closed_with_schedule',
          lang,
          {'schedule': countdownLine},
        );
      }
      final localizedNextOpen = localizeMarketNextOpen(
        rule.serverMarketNextOpenFa,
        lang,
        localOffsetOverride: localOffsetOverride,
      );
      if (localizedNextOpen != null && localizedNextOpen.isNotEmpty) {
        return AppStrings.tr(
          'check_now_market_closed_with_schedule',
          lang,
          {'schedule': localizedNextOpen},
        );
      }
      return AppStrings.get('check_now_market_closed_bare', lang);
    }

    return AppStrings.get('check_now_market_unknown', lang);
  }

  /// Phase M1: Resolves the 4 clear Bourse (`tsetmc`) feedback messages for
  /// [CheckOutcome.serverManaged]:
  /// 1. Open & fresh (`OPEN` + checked <= 10m): open + last check `HH:MM` (Tehran time)
  /// 2. Open & stale (`market_state == 'STALE'` or open + checked > 10m): delayed warning
  /// 3. Closed (`serverMarketOpen == false` / `CLOSED`): closed + countdown / Tehran open time
  /// 4. Unknown (`serverMarketOpen == null` and no recognized `serverMarketState`): try shortly
  static String _buildServerManagedMessage({
    required AlertRule rule,
    required String lang,
    Duration? localOffsetOverride,
    DateTime? now,
    bool? persianDigits,
  }) {
    final stateUpper = rule.serverMarketState?.trim().toUpperCase();
    final adjustedNow = ServerAlertService.adjustedNowUtc(
      now,
      rule.serverNowUtc,
    );
    final checkedAt = rule.serverLastCheckedAt ?? rule.lastCheckedAt;
    final isStaleByAge = checkedAt != null &&
        adjustedNow.difference(checkedAt.toUtc()) > kAlertStaleThreshold;

    if (stateUpper == 'STALE') {
      return AppStrings.get('check_now_bourse_open_stale', lang);
    }

    final isExplicitlyOpen = rule.serverMarketOpen == true ||
        stateUpper == 'OPEN' ||
        stateUpper == 'REGULAR';
    if (isExplicitlyOpen && rule.serverMarketOpen != false) {
      if (isStaleByAge) {
        return AppStrings.get('check_now_bourse_open_stale', lang);
      }
      if (checkedAt == null) {
        return AppStrings.get('check_now_bourse_open_fresh', lang);
      }
      final isBourse = rule.exchangeId.trim().toLowerCase() == bourseExchangeId;
      final checkedUtc = checkedAt.toUtc();
      final DateTime wallTime;
      if (isBourse) {
        wallTime = checkedUtc.add(
          const Duration(minutes: tehranUtcOffsetMinutes),
        );
      } else if (localOffsetOverride != null) {
        wallTime = checkedUtc.add(localOffsetOverride);
      } else {
        wallTime = checkedUtc.toLocal();
      }
      final hh = wallTime.hour.toString().padLeft(2, '0');
      final mm = wallTime.minute.toString().padLeft(2, '0');
      final useFaDigits = persianDigits ?? (lang == 'fa');
      final timeStr = useFaDigits ? _toPersianDigits('$hh:$mm') : '$hh:$mm';
      return AppStrings.tr(
        'check_now_bourse_open_fresh_checked',
        lang,
        {'time': timeStr},
      );
    }

    if (rule.serverMarketOpen == false || stateUpper == 'CLOSED') {
      final countdownLine = formatNextOpenCountdownLine(
        rule,
        lang: lang,
        deviceNow: now,
        persianDigits: persianDigits,
        localOffsetOverride: localOffsetOverride,
      );
      if (countdownLine != null && countdownLine.isNotEmpty) {
        return AppStrings.tr(
          'check_now_bourse_closed_with_schedule',
          lang,
          {'schedule': countdownLine},
        );
      }
      final localizedNextOpen = localizeMarketNextOpen(
        rule.serverMarketNextOpenFa,
        lang,
        localOffsetOverride: localOffsetOverride,
      );
      if (localizedNextOpen != null && localizedNextOpen.isNotEmpty) {
        return AppStrings.tr(
          'check_now_bourse_closed_with_schedule',
          lang,
          {'schedule': localizedNextOpen},
        );
      }
      return AppStrings.get('check_now_bourse_closed', lang);
    }

    return AppStrings.get('check_now_bourse_unknown', lang);
  }

  static String _titleFor(CheckOutcome outcome, String lang) {
    switch (outcome) {
      case CheckOutcome.ok:
        return AppStrings.get('check_now_title_ok', lang);
      case CheckOutcome.marketClosed:
        return AppStrings.get('check_now_title_closed', lang);
      case CheckOutcome.serverManaged:
        return AppStrings.get('check_now_title_server', lang);
      case CheckOutcome.unavailable:
        return AppStrings.get('check_now_title_unavailable', lang);
      case CheckOutcome.offline:
        return AppStrings.get('check_now_title_offline', lang);
    }
  }

  static IconData _iconFor(CheckOutcome outcome) {
    switch (outcome) {
      case CheckOutcome.ok:
        return Icons.check_circle_rounded;
      case CheckOutcome.marketClosed:
        return Icons.schedule_rounded;
      case CheckOutcome.serverManaged:
        return Icons.cloud_done_rounded;
      case CheckOutcome.unavailable:
        return Icons.warning_amber_rounded;
      case CheckOutcome.offline:
        return Icons.wifi_off_rounded;
    }
  }

  static Color _accentFor(CheckOutcome outcome) {
    switch (outcome) {
      case CheckOutcome.ok:
        return _okColor;
      case CheckOutcome.marketClosed:
        return _closedColor;
      case CheckOutcome.serverManaged:
        return _serverColor;
      case CheckOutcome.unavailable:
        return _unavailableColor;
      case CheckOutcome.offline:
        return _offlineColor;
    }
  }

  /// Builds a high-contrast, RTL/LTR-aware floating SnackBar card for [CheckOutcome].
  static SnackBar buildCheckNowSnackBar({
    required BuildContext context,
    required CheckOutcome outcome,
    required AlertRule rule,
    required String lang,
    DateTime? now,
    bool? persianDigits,
    Duration? localOffsetOverride,
  }) {
    final message = buildMessage(
      outcome: outcome,
      rule: rule,
      lang: lang,
      now: now,
      persianDigits: persianDigits,
      localOffsetOverride: localOffsetOverride,
    );
    final title = _titleFor(outcome, lang);
    final accent = _accentFor(outcome);
    final icon = _iconFor(outcome);
    final duration = durationFor(outcome);

    return buildStatusSnackBar(
      context: context,
      lang: lang,
      title: title,
      message: message,
      accentColor: accent,
      icon: icon,
      duration: duration,
      contentKey: Key('check_now_feedback_${outcome.name}'),
    );
  }

  /// Reusable polished, accessible, RTL/LTR-aware floating status card SnackBar.
  static SnackBar buildStatusSnackBar({
    required BuildContext context,
    required String lang,
    required String message,
    String? title,
    required Color accentColor,
    IconData? icon,
    bool showSpinner = false,
    Duration duration = const Duration(seconds: 4),
    Key? contentKey,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isRtl = AppStrings.isRtl(lang);
    final surfaceBg = isDark ? const Color(0xFF162032) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final bodyColor = isDark
        ? const Color(0xFFCBD5E1)
        : const Color(0xFF334155);
    final closeColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    return SnackBar(
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.horizontal,
      backgroundColor: Colors.transparent,
      elevation: 0,
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      duration: duration,
      content: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          key: contentKey,
          decoration: BoxDecoration(
            color: surfaceBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Container(
              decoration: BoxDecoration(
                border: BorderDirectional(
                  start: BorderSide(color: accentColor, width: 4),
                ),
              ),
              padding: const EdgeInsetsDirectional.fromSTEB(12, 11, 8, 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: isDark ? 0.18 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: showSpinner
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: accentColor,
                            ),
                          )
                        : Icon(
                            icon ?? Icons.info_outline_rounded,
                            size: 19,
                            color: accentColor,
                          ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (title != null && title.isNotEmpty) ...[
                          Text(
                            title,
                            textAlign: TextAlign.start,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                        ],
                        Text(
                          message,
                          textAlign: TextAlign.start,
                          softWrap: true,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w500,
                            color: bodyColor,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Builder(
                    builder: (innerContext) => IconButton(
                      key: const Key('check_now_snackbar_close'),
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded, size: 17, color: closeColor),
                      onPressed: () {
                        (ScaffoldMessenger.maybeOf(innerContext) ??
                                ScaffoldMessenger.maybeOf(context))
                            ?.hideCurrentSnackBar();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Localizes structured server `market_next_open_fa` strings into the active app language
  /// and converts the schedule from Tehran time (`UTC+03:30`) to the user's device local timezone.
  ///
  /// - When the device is in Iran (`UTC+03:30`) and `lang == 'fa'`, returns the original server string untouched.
  /// - When the device is outside Iran (e.g. Canada `UTC-05:00` / `UTC-08:00`, Europe `UTC+01:00`),
  ///   shifts both the clock (`HH:MM`) and the weekday to the user's local timezone and appends `(UTC±HH:MM)`.
  /// - Returns `null` if the string is empty or cannot be cleanly localized into a
  ///   non-Persian language (preventing raw Persian strings from leaking into non-Persian UIs).
  static String? localizeMarketNextOpen(
    String? rawNextOpenFa,
    String lang, {
    Duration? localOffsetOverride,
  }) {
    final trimmed = rawNextOpenFa?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;

    final Duration localOffset =
        localOffsetOverride ?? DateTime.now().timeZoneOffset;
    final int targetOffsetMinutes = localOffset.inMinutes;
    final int deltaMinutes = targetOffsetMinutes - tehranUtcOffsetMinutes;
    final bool isTehranLocal = deltaMinutes == 0;

    final normalized = _normalizeDigits(trimmed)
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('\u200c', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final timeMatch = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(normalized);
    final weekdayKey = _detectPersianWeekday(normalized);

    String? localTimeStr;
    int dayShift = 0;
    if (timeMatch != null) {
      final tehHour = int.tryParse(timeMatch.group(1)!) ?? 0;
      final tehMin = int.tryParse(timeMatch.group(2)!) ?? 0;
      final tehTotalMin = tehHour * 60 + tehMin;
      final shiftedMin = tehTotalMin + deltaMinutes;
      dayShift = (shiftedMin / 1440).floor();
      final localMinOfDay = shiftedMin - (dayShift * 1440);
      final localHour = (localMinOfDay ~/ 60).toString().padLeft(2, '0');
      final localMin = (localMinOfDay % 60).toString().padLeft(2, '0');
      localTimeStr = '$localHour:$localMin';
    }

    if (lang == 'fa') {
      if (isTehranLocal || !normalized.contains('ساعت') || localTimeStr == null) {
        return trimmed;
      }
      final faClock = _toPersianDigits(localTimeStr);
      final tzBadge = '(${formatUtcOffset(localOffset)})';
      if (normalized.contains('روز کاری بعد')) {
        final prefix = normalized.contains('جلسه بعدی') ? 'جلسه بعدی: ' : '';
        return '${prefix}ساعت $faClock روز کاری بعد $tzBadge';
      }
      if (weekdayKey != null) {
        final shiftedKey = _shiftWeekdayKey(weekdayKey, dayShift);
        final localDayFa = _weekdayLabel(shiftedKey, 'fa');
        final prefix = normalized.contains('جلسه بعدی') ? 'جلسه بعدی: ' : '';
        return '$prefix$localDayFa ساعت $faClock $tzBadge';
      }
      final prefix = normalized.contains('جلسه') ? 'جلسه بعدی: ' : '';
      return '${prefix}ساعت $faClock $tzBadge';
    }

    // If the server already sent a non-Persian string (no Arabic/Persian script), keep it.
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(normalized)) {
      return normalized;
    }

    // Extract optional parenthesized English timezone note like "(17:00 ET)"
    final etMatch = RegExp(r'\((\d{1,2}:\d{2}\s*ET)\)').firstMatch(normalized);
    final etSuffix = etMatch != null ? ' (${etMatch.group(1)})' : '';

    // Detect Iran/Tehran timezone mention
    final hasIranTz = normalized.contains('به وقت ایران') ||
        normalized.contains('به وقت تهران');
    final String suffix = isTehranLocal
        ? '${hasIranTz ? ' ${_tzIrst(lang)}' : ''}$etSuffix'
        : ' (${formatUtcOffset(localOffset)})';

    // Case 1: "روز کاری بعد" (e.g. "جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد" or "۰۹:۰۰ روز کاری بعد")
    if (normalized.contains('روز کاری بعد')) {
      final nextBiz = _nextBusinessDayLabel(lang);
      if (localTimeStr != null) {
        return '${_nextSessionPrefix(lang)}$nextBiz $localTimeStr$suffix';
      }
      return '${_nextSessionPrefix(lang)}$nextBiz';
    }

    // Case 2: Specific Persian weekday (e.g. "جلسه بعدی: شنبه ساعت ۰۹:۰۰", "یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)", "دوشنبه ۰۰:۳۰ بامداد")
    if (weekdayKey != null) {
      final shiftedKey = _shiftWeekdayKey(weekdayKey, dayShift);
      final localDay = _weekdayLabel(shiftedKey, lang);
      final prefix = normalized.contains('جلسه بعدی') ? _nextSessionPrefix(lang) : '';
      if (localTimeStr != null) {
        return '$prefix$localDay $localTimeStr$suffix';
      }
      return '$prefix$localDay$suffix';
    }

    // Case 3: FRED periodic macro schedule
    if (normalized.contains('FRED')) {
      return _fredScheduleLabel(lang);
    }

    // Case 4: Active / open strings
    if (normalized.contains('فعال')) {
      return _activeSessionLabel(lang);
    }

    // Unknown untranslatable Persian text -> omit rather than leaking raw Persian in non-Persian UI
    return null;
  }

  static String _shiftWeekdayKey(String weekdayKey, int dayShift) {
    if (dayShift == 0) return weekdayKey;
    final idx = _orderedWeekdays.indexOf(weekdayKey);
    if (idx == -1) return weekdayKey;
    final shiftedIdx = ((idx + dayShift) % 7 + 7) % 7;
    return _orderedWeekdays[shiftedIdx];
  }

  static String _toPersianDigits(String input) {
    const en = '0123456789';
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    final buf = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final idx = en.indexOf(input[i]);
      buf.write(idx >= 0 ? fa[idx] : input[i]);
    }
    return buf.toString();
  }

  static String _normalizeDigits(String input) {
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    final buf = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final pIdx = persian.indexOf(ch);
      if (pIdx != -1) {
        buf.write(pIdx);
        continue;
      }
      final aIdx = arabic.indexOf(ch);
      if (aIdx != -1) {
        buf.write(aIdx);
        continue;
      }
      buf.write(ch);
    }
    return buf.toString();
  }

  static String? _detectPersianWeekday(String normalized) {
    // Check compound weekdays before "شنبه" so "یکشنبه"/"دوشنبه"/etc. match first!
    if (normalized.contains('یکشنبه') || normalized.contains('یک شنبه')) return 'sun';
    if (normalized.contains('دوشنبه') || normalized.contains('دو شنبه')) return 'mon';
    if (normalized.contains('سه شنبه') || normalized.contains('سه‌شنبه')) return 'tue';
    if (normalized.contains('چهارشنبه') || normalized.contains('چهار شنبه')) return 'wed';
    if (normalized.contains('پنجشنبه') || normalized.contains('پنج شنبه') || normalized.contains('پنج‌شنبه')) return 'thu';
    if (normalized.contains('جمعه')) return 'fri';
    if (normalized.contains('شنبه')) return 'sat';
    return null;
  }

  static String _nextSessionPrefix(String lang) {
    switch (lang) {
      case 'ar':
        return 'الجلسة القادمة: ';
      case 'ckb':
        return 'دانیشتنی داهاتوو: ';
      case 'tr':
        return 'Sonraki seans: ';
      case 'de':
        return 'Nächste Sitzung: ';
      case 'fr':
        return 'Prochaine séance : ';
      case 'es':
        return 'Próxima sesión: ';
      case 'ru':
        return 'Следующая сессия: ';
      case 'zh':
        return '下次开盘：';
      case 'en':
      default:
        return 'Next session: ';
    }
  }

  static String _nextBusinessDayLabel(String lang) {
    switch (lang) {
      case 'ar':
        return 'يوم العمل التالي';
      case 'ckb':
        return 'ڕۆژی کاری داهاتوو';
      case 'tr':
        return 'sonraki iş günü';
      case 'de':
        return 'nächster Werktag';
      case 'fr':
        return 'prochain jour ouvré';
      case 'es':
        return 'próximo día hábil';
      case 'ru':
        return 'следующий рабочий день';
      case 'zh':
        return '下个交易日';
      case 'en':
      default:
        return 'next business day';
    }
  }

  static String _tzIrst(String lang) {
    switch (lang) {
      case 'ar':
        return 'بتوقيت طهران';
      case 'ckb':
        return 'بە کاتی تاران';
      case 'zh':
        return '(伊朗时间)';
      default:
        return 'IRST';
    }
  }

  static String _fredScheduleLabel(String lang) {
    switch (lang) {
      case 'ar':
        return 'نشر دوري حسب تقويم FRED';
      case 'ckb':
        return 'بڵاوکردنەوەی خولی بەپێی خشتەی FRED';
      case 'tr':
        return 'FRED takvimine göre dönemsel yayın';
      case 'de':
        return 'Periodische Veröffentlichung laut FRED-Kalender';
      case 'fr':
        return 'Publication périodique selon le calendrier FRED';
      case 'es':
        return 'Publicación periódica según calendario FRED';
      case 'ru':
        return 'Периодическая публикация по календарю FRED';
      case 'zh':
        return '按 FRED 日历定期发布';
      case 'en':
      default:
        return 'Periodic release per FRED calendar';
    }
  }

  static String _activeSessionLabel(String lang) {
    switch (lang) {
      case 'ar':
        return 'الجلسة نشطة الآن';
      case 'ckb':
        return 'بازاڕ ئێستا چالاکە';
      case 'tr':
        return 'Seans şu anda açık';
      case 'de':
        return 'Sitzung aktiv';
      case 'fr':
        return 'Séance active';
      case 'es':
        return 'Sesión activa';
      case 'ru':
        return 'Сессия активна';
      case 'zh':
        return '交易时段进行中';
      case 'en':
      default:
        return 'Session active';
    }
  }

  static const Map<String, Map<String, String>> _weekdays = {
    'fa': {
      'sat': 'شنبه',
      'sun': 'یکشنبه',
      'mon': 'دوشنبه',
      'tue': 'سه‌شنبه',
      'wed': 'چهارشنبه',
      'thu': 'پنج‌شنبه',
      'fri': 'جمعه',
    },
    'en': {
      'sat': 'Saturday',
      'sun': 'Sunday',
      'mon': 'Monday',
      'tue': 'Tuesday',
      'wed': 'Wednesday',
      'thu': 'Thursday',
      'fri': 'Friday',
    },
    'ar': {
      'sat': 'السبت',
      'sun': 'الأحد',
      'mon': 'الاثنين',
      'tue': 'الثلاثاء',
      'wed': 'الأربعاء',
      'thu': 'الخميس',
      'fri': 'الجمعة',
    },
    'ckb': {
      'sat': 'شەممە',
      'sun': 'یەکشەممە',
      'mon': 'دووشەممە',
      'tue': 'سێشەممە',
      'wed': 'چوارشەممە',
      'thu': 'پێنجشەممە',
      'fri': 'هەینی',
    },
    'tr': {
      'sat': 'Cumartesi',
      'sun': 'Pazar',
      'mon': 'Pazartesi',
      'tue': 'Salı',
      'wed': 'Çarşamba',
      'thu': 'Perşembe',
      'fri': 'Cuma',
    },
    'de': {
      'sat': 'Samstag',
      'sun': 'Sonntag',
      'mon': 'Montag',
      'tue': 'Dienstag',
      'wed': 'Mittwoch',
      'thu': 'Donnerstag',
      'fri': 'Freitag',
    },
    'fr': {
      'sat': 'Samedi',
      'sun': 'Dimanche',
      'mon': 'Lundi',
      'tue': 'Mardi',
      'wed': 'Mercredi',
      'thu': 'Jeudi',
      'fri': 'Vendredi',
    },
    'es': {
      'sat': 'Sábado',
      'sun': 'Domingo',
      'mon': 'Lunes',
      'tue': 'Martes',
      'wed': 'Miércoles',
      'thu': 'Jueves',
      'fri': 'Viernes',
    },
    'ru': {
      'sat': 'Суббота',
      'sun': 'Воскресенье',
      'mon': 'Понедельник',
      'tue': 'Вторник',
      'wed': 'Среда',
      'thu': 'Четверг',
      'fri': 'Пятница',
    },
    'zh': {
      'sat': '周六',
      'sun': '周日',
      'mon': '周一',
      'tue': '周二',
      'wed': '周三',
      'thu': '周四',
      'fri': '周五',
    },
  };

  static String _weekdayLabel(String dayKey, String lang) {
    final map = _weekdays[lang] ?? _weekdays['en']!;
    return map[dayKey] ?? _weekdays['en']![dayKey] ?? dayKey;
  }
}
