import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../alert_engine/models/alert_rule.dart';
import '../../alert_engine/scheduler/scheduler_service.dart';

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

  /// Resolves the localized body text for a [CheckOutcome].
  ///
  /// For Persian (`fa`), preserves the exact server `serverMarketNextOpenFa` string.
  /// For all other 9 languages, translates structured server next-open schedules
  /// into the user's selected language so raw Persian text never leaks into non-Persian UIs.
  static String buildMessage({
    required CheckOutcome outcome,
    required AlertRule rule,
    required String lang,
  }) {
    switch (outcome) {
      case CheckOutcome.ok:
        return '${AppStrings.get('check_price_done', lang)}${rule.pair.displayName}';
      case CheckOutcome.marketClosed:
        final baseClosed = AppStrings.get('check_now_market_closed', lang);
        final localizedNextOpen = localizeMarketNextOpen(
          rule.serverMarketNextOpenFa,
          lang,
        );
        return (localizedNextOpen != null && localizedNextOpen.isNotEmpty)
            ? '$baseClosed ($localizedNextOpen)'
            : baseClosed;
      case CheckOutcome.serverManaged:
        return AppStrings.get('check_now_server_managed', lang);
      case CheckOutcome.unavailable:
        return AppStrings.get('check_now_price_unavailable', lang);
      case CheckOutcome.offline:
        return AppStrings.get('offline_error', lang);
    }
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
  }) {
    final message = buildMessage(outcome: outcome, rule: rule, lang: lang);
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

  /// Localizes structured server `market_next_open_fa` strings into the active app language.
  ///
  /// - In Persian (`fa`), returns the trimmed original server text untouched.
  /// - In all other 9 languages, parses known server calendar templates (weekday,
  ///   HH:MM, next business day, IRST/ET suffix, FRED) and renders clean localized text.
  /// - Returns `null` if the string is empty or cannot be cleanly localized into a
  ///   non-Persian language (preventing raw Persian strings from leaking into non-Persian UIs).
  static String? localizeMarketNextOpen(String? rawNextOpenFa, String lang) {
    final trimmed = rawNextOpenFa?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (lang == 'fa') return trimmed;

    final normalized = _normalizeDigits(trimmed)
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('\u200c', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // If the server already sent a non-Persian string (no Arabic/Persian script), keep it.
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(normalized)) {
      return normalized;
    }

    // Extract optional parenthesized English timezone note like "(17:00 ET)"
    final etMatch = RegExp(r'\((\d{1,2}:\d{2}\s*ET)\)').firstMatch(normalized);
    final etSuffix = etMatch != null ? ' (${etMatch.group(1)})' : '';

    // Extract HH:MM if present
    final timeMatch = RegExp(r'(\d{1,2}:\d{2})').firstMatch(normalized);
    final timeStr = timeMatch?.group(1);

    // Detect Iran/Tehran timezone mention
    final hasIranTz = normalized.contains('به وقت ایران') ||
        normalized.contains('به وقت تهران');
    final tzLabel = hasIranTz ? ' ${_tzIrst(lang)}' : '';

    // Case 1: "روز کاری بعد" (e.g. "جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد" or "۰۹:۰۰ روز کاری بعد")
    if (normalized.contains('روز کاری بعد')) {
      final nextBiz = _nextBusinessDayLabel(lang);
      if (timeStr != null) {
        return '${_nextSessionPrefix(lang)}$nextBiz $timeStr$tzLabel$etSuffix';
      }
      return '${_nextSessionPrefix(lang)}$nextBiz';
    }

    // Case 2: Specific Persian weekday (e.g. "جلسه بعدی: شنبه ساعت ۰۹:۰۰", "یکشنبه ساعت ۲۱:۳۰ به وقت ایران (17:00 ET)", "دوشنبه ۰۰:۳۰ بامداد")
    final weekdayKey = _detectPersianWeekday(normalized);
    if (weekdayKey != null) {
      final localDay = _weekdayLabel(weekdayKey, lang);
      final prefix = normalized.contains('جلسه بعدی') ? _nextSessionPrefix(lang) : '';
      if (timeStr != null) {
        return '$prefix$localDay $timeStr$tzLabel$etSuffix';
      }
      return '$prefix$localDay$tzLabel$etSuffix';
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
    if (normalized.contains('پنجشنبه') || normalized.contains('پنج شنبه')) return 'thu';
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
