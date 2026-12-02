import 'package:flutter/material.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/format_utils.dart';
import '../background/persistent_notification_text.dart';

/// Group header for separating notification logs by day.
/// Automatically respects Jalali (Shamsi) for Persian (`fa`), Hijri, or Gregorian calendars.
class HistoryGroupHeader extends StatelessWidget {
  final DateTime date;
  final String? lang;
  final String calendarPref;
  final int hijriOffsetDays;
  final int? itemCount;

  const HistoryGroupHeader({
    super.key,
    required this.date,
    this.lang,
    this.calendarPref = PersistentNotificationText.prefAuto,
    this.hijriOffsetDays = 0,
    this.itemCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeLang = lang ?? 'en';
    final title = _formatHeader(date, activeLang);
    final countText = itemCount != null
        ? (activeLang == 'fa'
            ? FormatUtils.toPersianDigits(itemCount.toString())
            : itemCount.toString())
        : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space16,
        vertical: AppTokens.space8,
      ),
      color: theme.scaffoldBackgroundColor,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                letterSpacing: activeLang == 'fa' ? 0 : 0.4,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
          ),
          if (countText != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.6),
                ),
              ),
              child: Text(
                countText,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatHeader(DateTime dt, String activeLang) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final checkDate = DateTime(dt.year, dt.month, dt.day);

    final cal = PersistentNotificationText.resolveCalendar(calendarPref, activeLang);
    final dateLang = activeLang == 'fa' ? 'fa' : 'en';

    if (checkDate == today) {
      return AppStrings.get('date_today', activeLang);
    } else if (checkDate == yesterday) {
      return AppStrings.get('date_yesterday', activeLang);
    } else {
      return PersistentNotificationText.title(
        dt,
        calendar: cal,
        lang: dateLang,
        hijriOffsetDays: hijriOffsetDays,
      );
    }
  }
}
