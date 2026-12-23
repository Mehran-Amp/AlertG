import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../../core/config.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/fcm_notification_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_lifecycle_helper.dart';
import '../../alert_engine/bloc/alert_rules_bloc.dart';
import '../../alert_engine/bloc/alert_rules_event.dart';
import '../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../notifications/background/background_service_manager.dart';
import '../../notifications/background/persistent_notification_text.dart';
import '../../notifications/repositories/notification_repository.dart';
import '../models/app_settings.dart';
import '../services/settings_service.dart';
import '../services/sound_manager.dart';
import '../widgets/app_update_sheet.dart';
import '../widgets/first_launch_onboarding_wizard.dart';
import '../widgets/settings_group_widgets.dart';
import 'debug_diagnostics_page.dart';
import 'subpages/alarm_sound_settings_page.dart';
import 'subpages/appearance_settings_page.dart';
import 'subpages/market_events_settings_page.dart';
import 'subpages/reliability_settings_page.dart';
import '../../subscription/models/subscription_tier.dart';
import '../../subscription/pages/subscription_plans_page.dart';
import '../../subscription/services/subscription_policy.dart';
import 'subpages/account_page.dart';
import 'subpages/device_transfer_page.dart';
import 'subpages/telegram_settings_page.dart';

/// Clean, grouped mobile Settings Hub.
/// Shows compact live status previews on the root screen and delegates detailed
/// controls to dedicated sub-pages and bottom sheets.
class SettingsPage extends StatefulWidget {
  /// Test-only override for [SubscriptionPolicy.isSubscriptionUiEnabled].
  final bool? subscriptionUiOverride;

  /// Optional test overrides for [AppConfig.privacyPolicyUrl], [AppConfig.termsUrl],
  /// [AppConfig.deleteAccountUrl], and [AppConfig.supportEmail] (D1 / AC7b).
  final String? privacyPolicyUrlOverride;
  final String? termsUrlOverride;
  final String? deleteAccountUrlOverride;
  final String? supportEmailOverride;

  const SettingsPage({
    super.key,
    this.subscriptionUiOverride,
    this.privacyPolicyUrlOverride,
    this.termsUrlOverride,
    this.deleteAccountUrlOverride,
    this.supportEmailOverride,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _isBatteryExempt = false;

  final List<Map<String, String>> _supportedLanguages = const [
    {'code': 'fa', 'name': 'Persian', 'native': 'فارسی', 'flag': '🇮🇷'},
    {'code': 'en', 'name': 'English', 'native': 'English', 'flag': '🇺🇸'},
    {'code': 'ckb', 'name': 'Kurdish Sorani', 'native': 'کوردی سۆرانی', 'flag': '☀️'},
    {'code': 'ar', 'name': 'Arabic', 'native': 'العربية', 'flag': '🇸🇦'},
    {'code': 'tr', 'name': 'Turkish', 'native': 'Türkçe', 'flag': '🇹🇷'},
    {'code': 'de', 'name': 'German', 'native': 'Deutsch', 'flag': '🇩🇪'},
    {'code': 'es', 'name': 'Spanish', 'native': 'Español', 'flag': '🇪🇸'},
    {'code': 'fr', 'name': 'French', 'native': 'Français', 'flag': '🇫🇷'},
    {'code': 'ru', 'name': 'Russian', 'native': 'Русский', 'flag': '🇷🇺'},
    {'code': 'zh', 'name': 'Chinese', 'native': '中文', 'flag': '🇨🇳'},
  ];

  @override
  void initState() {
    super.initState();
    _checkBatteryStatus();
  }

  Future<void> _checkBatteryStatus() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final status = await Permission.ignoreBatteryOptimizations.status;
        if (mounted) {
          setState(() => _isBatteryExempt = status.isGranted);
        }
      } catch (_) {}
    }
  }

  Future<void> _setNotificationCalendar(SettingsService settingsService, String pref) async {
    await settingsService.setNotificationCalendar(pref);
    BackgroundServiceManager.updateCalendarPref(
      calendar: settingsService.settings.notificationCalendar,
      hijriOffsetDays: settingsService.settings.hijriOffsetDays,
    );
  }

  Future<void> _setHijriOffset(SettingsService settingsService, int days) async {
    await settingsService.setHijriOffsetDays(days);
    BackgroundServiceManager.updateCalendarPref(
      calendar: settingsService.settings.notificationCalendar,
      hijriOffsetDays: settingsService.settings.hijriOffsetDays,
    );
  }

  void _showNotificationCalendarPicker(
    BuildContext context,
    SettingsService settingsService,
    String lang,
  ) {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => ListenableBuilder(
        listenable: settingsService,
        builder: (ctx, _) {
          final s = settingsService.settings;
          final effective = PersistentNotificationText.resolveCalendar(s.notificationCalendar, lang);
          final now = DateTime.now();
          final isDark = theme.brightness == Brightness.dark;
          final primaryDateStr = PersistentNotificationText.title(
            now,
            calendar: effective,
            lang: lang,
            hijriOffsetDays: s.hijriOffsetDays,
          );
          final sepIdx = primaryDateStr.indexOf(' · ');
          final secondaryLabels = PersistentNotificationText.secondaryDateLabels(
            now,
            primary: effective,
            lang: lang,
            hijriOffsetDays: s.hijriOffsetDays,
          );
          final hh = now.hour.toString().padLeft(2, '0');
          final mm = now.minute.toString().padLeft(2, '0');
          final entries = <NotificationCalendar, String>{
            NotificationCalendar.jalali: AppStrings.get('calendar_jalali', lang),
            NotificationCalendar.gregorian: AppStrings.get('calendar_gregorian', lang),
            NotificationCalendar.hijri: AppStrings.get('calendar_hijri', lang),
          };
          final showHijriOffset =
              effective == NotificationCalendar.hijri || s.showSecondaryCalendarsInWidget;

          return Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              AppStrings.get('settings_row_calendar_title', lang),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                            ),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Live Mini Clock & Multi-Calendar Widget Preview Card
                      Container(
                        key: const Key('calendar_picker_widget_preview'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0B1220)
                              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : theme.dividerColor.withValues(alpha: 0.9),
                          ),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                '$hh:$mm',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: theme.colorScheme.onSurface,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              Container(
                                width: 1.5,
                                height: s.showSecondaryCalendarsInWidget ? 32 : 22,
                                margin: const EdgeInsets.symmetric(horizontal: 12),
                                color: isDark
                                    ? const Color(0xFF26354F)
                                    : theme.dividerColor,
                              ),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (sepIdx > 0)
                                      RichText(
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        text: TextSpan(
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: primaryDateStr.substring(0, sepIdx),
                                              style: TextStyle(
                                                color: isDark
                                                    ? const Color(0xFF38BDF8)
                                                    : const Color(0xFF0284C7),
                                              ),
                                            ),
                                            TextSpan(
                                              text: primaryDateStr.substring(sepIdx, sepIdx + 3),
                                              style: TextStyle(
                                                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                                              ),
                                            ),
                                            TextSpan(
                                              text: primaryDateStr.substring(sepIdx + 3),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      Text(
                                        primaryDateStr,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    if (s.showSecondaryCalendarsInWidget && secondaryLabels.length == 2) ...[
                                      const SizedBox(height: 3),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              secondaryLabels[0],
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w300,
                                                color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '  •  ',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w300,
                                              color: theme.colorScheme.onSurface.withValues(alpha: 0.42),
                                            ),
                                          ),
                                          Flexible(
                                            child: Text(
                                              secondaryLabels[1],
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w300,
                                                color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final entry in entries.entries)
                        Material(
                          color: Colors.transparent,
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            title: Text(
                              entry.value,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            subtitle: Text(
                              PersistentNotificationText.title(
                                now,
                                calendar: entry.key,
                                lang: lang,
                                hijriOffsetDays: s.hijriOffsetDays,
                              ),
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                              ),
                            ),
                            trailing: effective == entry.key
                                ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
                                : null,
                            selected: effective == entry.key,
                            selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.12),
                            onTap: () async {
                              await _setNotificationCalendar(settingsService, entry.key.name);
                            },
                          ),
                        ),
                      const SizedBox(height: 6),
                      Divider(
                        height: 16,
                        color: theme.dividerColor.withValues(alpha: 0.65),
                      ),
                      SwitchListTile.adaptive(
                        key: const Key('settings_secondary_calendars_switch'),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        title: Text(
                          AppStrings.get('widget_secondary_calendars_title', lang),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        subtitle: Text(
                          AppStrings.get('widget_secondary_calendars_desc', lang),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
                          ),
                        ),
                        value: s.showSecondaryCalendarsInWidget,
                        onChanged: (val) =>
                            settingsService.setShowSecondaryCalendarsInWidget(val),
                      ),
                      if (showHijriOffset) ...[
                        const SizedBox(height: 10),
                        Text(
                          AppStrings.get('hijri_offset_title', lang),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final v in const [-1, 0, 1])
                              ChoiceChip(
                                label: Text(v > 0 ? '+$v' : '$v'),
                                selected: s.hijriOffsetDays == v,
                                onSelected: (_) => _setHijriOffset(settingsService, v),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isFa
                              ? 'تاریخ هجری محاسباتی (ام‌القری) است و ممکن است با رؤیت هلال محلی یک روز تفاوت داشته باشد.'
                              : 'Calculated (Umm al-Qura) date. It can differ by one day from local moon sighting.',
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showLanguagePicker(BuildContext context, SettingsService settingsService, String currentLang) {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(currentLang);

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.get('select_language', currentLang),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  itemCount: _supportedLanguages.length,
                  separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                  itemBuilder: (context, index) {
                    final l = _supportedLanguages[index];
                    final isSelected = currentLang == l['code'];
                    final isPersian = l['code'] == 'fa';
                    return Material(
                      color: Colors.transparent,
                      child: ListTile(
                        leading: Text(l['flag']!, style: const TextStyle(fontSize: 22)),
                        title: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: [
                            Text(
                              l['native']!,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            if (isPersian)
                              Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                  '· شامل بازار بورس، طلا و ارز',
                                  key: const Key('language_picker_fa_markets_note'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          l['name']!,
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
                            : null,
                        selected: isSelected,
                        selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.12),
                        onTap: () async {
                          await settingsService.setLanguage(l['code']!);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLegalDisclaimerSheet(BuildContext context, String lang) {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(Icons.gavel_rounded, color: Colors.amber, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        AppStrings.get('legal_disclaimer_title', lang),
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.28)),
                  ),
                  child: Text(
                    AppStrings.get('legal_disclaimer_text', lang),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.65,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                    ),
                    textAlign: TextAlign.justify,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _clearHistory(BuildContext context, String lang) async {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            AppStrings.get('clear_history', lang),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: theme.colorScheme.onSurface),
          ),
          content: Text(
            AppStrings.get('clear_history_confirm', lang),
            style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.7)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                AppStrings.get('cancel', lang),
                style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTokens.negative,
                foregroundColor: Colors.white,
              ),
              child: Text(AppStrings.get('clear_history_btn', lang)),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && context.mounted) {
      final repo = context.read<NotificationRepository>();
      await repo.clearAllLogs();
      if (context.mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppStrings.get('clear_history_success', lang)),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// Phase D2 (42): Two-step confirmation to permanently erase all server and local data
  /// for this device, reset the FCM token, and return to first-launch onboarding.
  /// If the server is unreachable, local data is NOT wiped and a retry message is shown.
  Future<void> _deleteAllMyData(
    BuildContext context,
    SettingsService settingsService,
    String lang,
  ) async {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    // Step 1: Explain everything that will be erased (server alerts, Telegram link, local data).
    final step1Confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          key: const Key('delete_all_data_step1_dialog'),
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            AppStrings.get('delete_all_data_step1_title', lang),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: theme.colorScheme.onSurface,
            ),
          ),
          content: Text(
            AppStrings.get('delete_all_data_step1_body', lang),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
            ),
          ),
          actions: [
            TextButton(
              key: const Key('delete_all_data_step1_cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                AppStrings.get('cancel', lang),
                style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
              ),
            ),
            FilledButton(
              key: const Key('delete_all_data_step1_continue'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTokens.negative,
                foregroundColor: Colors.white,
              ),
              child: Text(AppStrings.get('delete_all_data_step1_continue', lang)),
            ),
          ],
        ),
      ),
    );

    if (step1Confirmed != true || !context.mounted) return;

    // Step 2: Final irreversible confirmation.
    final step2Confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          key: const Key('delete_all_data_step2_dialog'),
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            AppStrings.get('delete_all_data_step2_title', lang),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: AppTokens.negative,
            ),
          ),
          content: Text(
            AppStrings.get('delete_all_data_step2_body', lang),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
            ),
          ),
          actions: [
            TextButton(
              key: const Key('delete_all_data_step2_cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                AppStrings.get('cancel', lang),
                style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
              ),
            ),
            FilledButton(
              key: const Key('delete_all_data_step2_confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTokens.negative,
                foregroundColor: Colors.white,
              ),
              child: Text(AppStrings.get('delete_all_data_confirm_btn', lang)),
            ),
          ],
        ),
      ),
    );

    if (step2Confirmed != true || !context.mounted) return;

    // 1. Call token-scoped POST /api/device/erase first.
    // If the server is unreachable, do NOT wipe local data; show retry message.
    final eraseResult = await ServerAlertService.eraseDeviceDataOnServer();
    if (!eraseResult.ok) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const Key('delete_all_data_offline_snackbar'),
            content: Text(AppStrings.get('delete_all_data_offline_error', lang)),
            backgroundColor: AppTokens.negative,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
      return;
    }

    // 2. Cancel any armed/in-flight sync retries and wipe local rules,
    //    notification history, sync baseline, and aux files.
    await ServerAlertService.clearPendingSyncStateForReset();

    JsonAlertRuleRepository? ruleRepo;
    NotificationRepository? notifRepo;
    AlertRulesBloc? rulesBloc;
    if (context.mounted) {
      try {
        ruleRepo = context.read<JsonAlertRuleRepository>();
      } catch (_) {}
      try {
        notifRepo = context.read<NotificationRepository>();
      } catch (_) {}
      try {
        rulesBloc = context.read<AlertRulesBloc>();
      } catch (_) {}
    }

    if (ruleRepo != null) {
      await ruleRepo.clearLocalOnly();
    }
    if (notifRepo != null) {
      await notifRepo.clearAllLogs();
    }
    await ServerAlertService.deleteBaseline();

    String? docsPath;
    try {
      final dir = await getApplicationDocumentsDirectory();
      docsPath = dir.path;
      for (final name in const [
        'alerts.json',
        'alerts.json.bak',
        'notifications.json',
        'sync_baseline.json',
        'sync_pending.flag',
        'pending_acks.json',
        'last_telegram_chat.txt',
      ]) {
        final f = File('${dir.path}/$name');
        if (f.existsSync()) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
      for (final entity in dir.listSync()) {
        if (entity is File) {
          final baseName = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : '';
          if (baseName.startsWith('account_profile_') && baseName.endsWith('.json')) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}

    // 3. Reset FCM token.
    final newToken =
        await FCMNotificationService.resetToken(storageDirectoryPath: docsPath);

    // 4. Reset settings to factory defaults (hasCompletedLanguageSetup: false)
    //    and tell the separate background service isolate to drop all stale
    //    in-memory rules/logs/token/sync timers immediately.
    await settingsService.resetToFactoryDefaults();
    BackgroundServiceManager.notifyLocalDataWiped(newFcmToken: newToken);
    rulesBloc?.add(const LoadAlertRules());

    // 5. Show success notice and return to first-launch onboarding wizard.
    if (context.mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('delete_all_data_success_snackbar'),
          content: Text(AppStrings.get('delete_all_data_success', lang)),
          backgroundColor: AppTokens.positive,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
      await FirstLaunchOnboardingWizard.showIfNeeded(context);
    }
  }

  Widget _buildAccountHeroCard(
    BuildContext context,
    AppSettings settings,
    ThemeData theme,
    String lang,
    AuthState authState,
  ) {
    final isDark = theme.brightness == Brightness.dark;
    final isRtl = AppStrings.isRtl(lang);
    final isSignedIn = authState.isSignedIn;
    final primary = theme.colorScheme.primary;
    final surface = theme.colorScheme.surface;
    final chevronIcon =
        isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;

    final normalizedProviders = authState.providers
        .map((p) => p.trim().toLowerCase())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);

    final rawEmail = authState.emailMasked?.trim();
    final hasEmail = rawEmail != null && rawEmail.isNotEmpty;
    final rawTg = authState.telegramUsername?.trim();
    final formattedTg = (rawTg != null && rawTg.isNotEmpty)
        ? (rawTg.startsWith('@') ? rawTg : '@$rawTg')
        : null;

    final String primaryTitle;
    final bool primaryIsLtr;
    if (isSignedIn) {
      if (hasEmail) {
        primaryTitle = rawEmail;
        primaryIsLtr = true;
      } else if (formattedTg != null) {
        primaryTitle = formattedTg;
        primaryIsLtr = true;
      } else {
        primaryTitle = AppStrings.get('auth_account_title', lang);
        primaryIsLtr = false;
      }
    } else {
      primaryTitle = AppStrings.get('auth_account_guest_title', lang);
      primaryIsLtr = false;
    }

    final String secondaryText;
    final bool secondaryIsLtr;
    if (isSignedIn) {
      if (hasEmail && formattedTg != null) {
        secondaryText = formattedTg;
        secondaryIsLtr = true;
      } else {
        secondaryText = AppStrings.get('auth_account_title', lang);
        secondaryIsLtr = false;
      }
    } else {
      secondaryText = AppStrings.get('auth_account_row_guest_subtitle', lang);
      secondaryIsLtr = false;
    }

    final showSubUi = SubscriptionPolicy.isSubscriptionUiEnabled(
      enforceOverride: widget.subscriptionUiOverride,
    );
    final activeTier = settings.effectiveSubscriptionTier;
    final tierBadgeLabel = activeTier == SubscriptionTier.premium
        ? AppStrings.get('sub_tier_premium', lang)
        : activeTier == SubscriptionTier.plus
            ? AppStrings.get('sub_tier_plus', lang)
            : AppStrings.get('sub_tier_free', lang);
    final tierBadgeColor = activeTier == SubscriptionTier.premium
        ? AppTokens.warning
        : activeTier == SubscriptionTier.plus
            ? primary
            : theme.colorScheme.onSurface.withValues(alpha: 0.58);

    final Color borderColor = isSignedIn
        ? AppTokens.positive.withValues(alpha: isDark ? 0.42 : 0.32)
        : theme.dividerColor.withValues(alpha: isDark ? 0.90 : 0.85);

    final List<Color> gradientColors = isSignedIn
        ? <Color>[
            Color.lerp(surface, AppTokens.positive, isDark ? 0.15 : 0.08) ??
                surface,
            surface,
            Color.lerp(
                  surface,
                  const Color(0xFF06B6D4),
                  isDark ? 0.07 : 0.04,
                ) ??
                surface,
          ]
        : <Color>[
            Color.lerp(surface, primary, isDark ? 0.12 : 0.06) ?? surface,
            surface,
          ];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: gradientColors,
        ),
        border: Border.all(color: borderColor, width: isSignedIn ? 1.2 : 1.0),
        boxShadow: [
          BoxShadow(
            color: isSignedIn
                ? AppTokens.positive.withValues(alpha: isDark ? 0.10 : 0.07)
                : Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
            blurRadius: isSignedIn ? 18 : 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('settings_nav_account'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AccountPage()),
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Luxury Avatar Medallion
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: isSignedIn
                                ? const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      AppTokens.positive,
                                      Color(0xFF059669),
                                    ],
                                  )
                                : LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      primary.withValues(
                                        alpha: isDark ? 0.24 : 0.14,
                                      ),
                                      primary.withValues(
                                        alpha: isDark ? 0.10 : 0.06,
                                      ),
                                    ],
                                  ),
                            border: Border.all(
                              color: isSignedIn
                                  ? AppTokens.positive.withValues(alpha: 0.75)
                                  : primary.withValues(
                                      alpha: isDark ? 0.42 : 0.28,
                                    ),
                              width: 1.3,
                            ),
                            boxShadow: isSignedIn
                                ? [
                                    BoxShadow(
                                      color: AppTokens.positive
                                          .withValues(alpha: 0.28),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            isSignedIn
                                ? Icons.verified_user_rounded
                                : Icons.person_outline_rounded,
                            color: isSignedIn ? Colors.white : primary,
                            size: 24,
                          ),
                        ),
                        if (isSignedIn)
                          PositionedDirectional(
                            bottom: -1,
                            end: -1,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: AppTokens.positive,
                                shape: BoxShape.circle,
                                border: Border.all(color: surface, width: 2.2),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            primaryTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection:
                                primaryIsLtr ? TextDirection.ltr : null,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: primaryIsLtr ? -0.2 : 0,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            secondaryText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textDirection:
                                secondaryIsLtr ? TextDirection.ltr : null,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SettingsStatusChip(
                          label: isSignedIn
                              ? AppStrings.get(
                                  'auth_account_signed_in_badge',
                                  lang,
                                )
                              : AppStrings.get('auth_account_guest_badge', lang),
                          color: isSignedIn
                              ? AppTokens.positive
                              : theme.colorScheme.onSurface
                                  .withValues(alpha: 0.60),
                          showDot: isSignedIn,
                        ),
                        if (showSubUi) ...[
                          const SizedBox(height: 5),
                          SettingsStatusChip(
                            label: tierBadgeLabel,
                            color: tierBadgeColor,
                            showDot: false,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 0.8,
                color: isSignedIn
                    ? AppTokens.positive.withValues(alpha: isDark ? 0.22 : 0.16)
                    : theme.dividerColor.withValues(alpha: 0.55),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10.5),
                child: Row(
                  children: [
                    Expanded(
                      child: isSignedIn
                          ? Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: normalizedProviders.isNotEmpty
                                  ? [
                                      for (final provider
                                          in normalizedProviders)
                                        _buildProviderMiniChip(
                                          theme: theme,
                                          lang: lang,
                                          provider: provider,
                                        ),
                                    ]
                                  : [
                                      Text(
                                        AppStrings.get(
                                          'auth_account_connected_label',
                                          lang,
                                        ),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppTokens.positive,
                                        ),
                                      ),
                                    ],
                            )
                          : Row(
                              children: [
                                Icon(
                                  Icons.cloud_done_outlined,
                                  size: 16,
                                  color: primary,
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    AppStrings.get('settings_sign_in', lang),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: primary,
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Text(
                                    '·',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.40),
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    AppStrings.get('auth_account_title', lang),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.62),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (isSignedIn ? AppTokens.positive : primary)
                            .withValues(alpha: isDark ? 0.16 : 0.10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        chevronIcon,
                        size: 18,
                        color: isSignedIn ? AppTokens.positive : primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProviderMiniChip({
    required ThemeData theme,
    required String lang,
    required String provider,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final IconData icon;
    final Color color;
    final String label;

    if (provider == 'google') {
      icon = Icons.g_mobiledata_rounded;
      color = const Color(0xFF4285F4);
      label = AppStrings.get('auth_account_provider_google', lang);
    } else if (provider == 'telegram') {
      icon = Icons.send_rounded;
      color = const Color(0xFF229ED9);
      label = AppStrings.get('auth_account_provider_telegram', lang);
    } else {
      icon = Icons.vpn_key_rounded;
      color = theme.colorScheme.primary;
      label = provider;
    }

    return Container(
      key: Key('settings_account_provider_chip_$provider'),
      padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.34 : 0.24),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: provider == 'google' ? 16 : 12.5,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final theme = Theme.of(context);

    final currentLangObj = _supportedLanguages.firstWhere(
      (l) => l['code'] == lang,
      orElse: () => _supportedLanguages[0],
    );

    // Live summaries for Hub rows
    final currentPreset = SoundManager.presets.firstWhere(
      (p) => p.id == settings.soundName,
      orElse: () => SoundManager.presets.first,
    );
    final soundSubtitle = '${currentPreset.getTitle(lang)} · ${(settings.alarmVolume * 100).toInt()}%';

    final isTelegramConnected = settings.isTelegramConnected;

    final radarMarketsCount = [
      settings.eventsCryptoEnabled,
      settings.eventsMacroEnabled,
      settings.eventsEnergyEnabled,
      settings.eventsStocksEnabled,
      if (settings.showIranMarkets) settings.eventsIranEnabled,
    ].where((e) => e).length;
    final isRadarActive = settings.showMarketEventsBanner || settings.eventsNotificationEnabled;

    final activeTheme = findSettingsThemeOption(settings.themePalette);

    final effectiveCal = PersistentNotificationText.resolveCalendar(settings.notificationCalendar, lang);
    final calendarPreview = PersistentNotificationText.title(
      DateTime.now(),
      calendar: effectiveCal,
      lang: lang,
      hijriOffsetDays: settings.hijriOffsetDays,
    );

    final iranAccent = theme.brightness == Brightness.dark
        ? const Color(0xFFFFB300)
        : const Color(0xFFD97706);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        title: Text(
          AppStrings.get('settings', lang),
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurface,
          ),
        ),
        actions: [
          AppUpdateHeaderBadge(lang: lang),
          IconButton(
            key: const Key('settings_appbar_share_btn'),
            tooltip: AppStrings.get('share_app_title', lang),
            onPressed: () => AppUpdateService.instance.shareApp(lang: lang),
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.share_rounded,
                size: 19,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Unified Interactive Account Hero Card (AC6b)
          ValueListenableBuilder<AuthState>(
            valueListenable: AccountPage.resolveAuthService(context).state,
            builder: (context, authState, _) {
              return _buildAccountHeroCard(
                context,
                settings,
                theme,
                lang,
                authState,
              );
            },
          ),
          const SizedBox(height: 12),

          // Subscription & Plans quick entry (hidden unless ENFORCE_SUBSCRIPTION=true)
          if (SubscriptionPolicy.isSubscriptionUiEnabled(
            enforceOverride: widget.subscriptionUiOverride,
          )) ...[
            SettingsCardGroup(
              children: [
                SettingsNavRow(
                  key: const Key('settings_nav_subscription'),
                  icon: Icons.workspace_premium_rounded,
                  iconColor: settings.effectiveSubscriptionTier == SubscriptionTier.premium
                      ? AppTokens.warning
                      : theme.colorScheme.primary,
                  title: AppStrings.get('sub_settings_row_title', lang),
                  subtitle: AppStrings.tr('sub_val_alerts_count', lang, {
                    'count': '${settings.planEntitlements.maxActiveAlerts}',
                  }),
                  trailing: SettingsStatusChip(
                    label: settings.effectiveSubscriptionTier == SubscriptionTier.premium
                        ? AppStrings.get('sub_tier_premium', lang)
                        : settings.effectiveSubscriptionTier == SubscriptionTier.plus
                            ? AppStrings.get('sub_tier_plus', lang)
                            : AppStrings.get('sub_tier_free', lang),
                    color: settings.effectiveSubscriptionTier == SubscriptionTier.premium
                        ? AppTokens.warning
                        : settings.effectiveSubscriptionTier == SubscriptionTier.plus
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    showDot: false,
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SubscriptionPlansPage()),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
          ] else
            const SizedBox(height: 8),

          // Group 1: Alerts & Delivery
          SettingsSectionTitle(title: AppStrings.get('settings_group_alerts', lang)),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_nav_sound'),
                icon: Icons.notifications_active_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('settings_row_sound_title', lang),
                subtitle: soundSubtitle,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AlarmSoundSettingsPage()),
                  );
                },
              ),
              SettingsNavRow(
                key: const Key('settings_nav_telegram'),
                icon: Icons.send_rounded,
                iconColor: const Color(0xFF229ED9),
                title: AppStrings.get('settings_row_telegram_title', lang),
                subtitle: isTelegramConnected
                    ? '${settings.telegramChatId} · ${AppConfig.telegramBotUsername}'
                    : '${AppConfig.telegramBotUsername} · ${AppStrings.get('telegram_connect_desc', lang)}',
                trailing: SettingsStatusChip(
                  label: isTelegramConnected
                      ? AppStrings.get('status_connected', lang)
                      : AppStrings.get('status_off', lang),
                  color: isTelegramConnected
                      ? AppTokens.positive
                      : theme.colorScheme.onSurface.withValues(alpha: 0.5),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const TelegramSettingsPage()),
                  );
                },
              ),
              SettingsNavRow(
                key: const Key('settings_nav_radar'),
                icon: Icons.local_fire_department_rounded,
                iconColor: const Color(0xFF6366F1),
                title: AppStrings.get('settings_row_radar_title', lang),
                subtitle: AppStrings.tr('settings_radar_active_markets', lang, {'n': '$radarMarketsCount'}),
                trailing: SettingsStatusChip(
                  label: isRadarActive
                      ? AppStrings.get('status_on', lang)
                      : AppStrings.get('status_off', lang),
                  color: isRadarActive
                      ? const Color(0xFF6366F1)
                      : theme.colorScheme.onSurface.withValues(alpha: 0.5),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const MarketEventsSettingsPage()),
                  );
                },
              ),
              SettingsNavRow(
                key: const Key('settings_nav_reliability'),
                icon: Icons.bolt_rounded,
                iconColor: _isBatteryExempt ? AppTokens.positive : AppTokens.warning,
                title: AppStrings.get('settings_row_reliability_title', lang),
                subtitle: AppStrings.get('reliability_battery_section', lang),
                trailing: SettingsStatusChip(
                  label: _isBatteryExempt
                      ? AppStrings.get('status_healthy', lang)
                      : AppStrings.get('settings_review_badge', lang),
                  color: _isBatteryExempt ? AppTokens.positive : AppTokens.warning,
                ),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ReliabilitySettingsPage()),
                  );
                  if (mounted) _checkBatteryStatus();
                },
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Group 2: Appearance & Regional
          SettingsSectionTitle(title: AppStrings.get('settings_group_personalization', lang)),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_nav_appearance'),
                icon: Icons.palette_rounded,
                iconColor: activeTheme.accent,
                title: AppStrings.get('settings_row_appearance_title', lang),
                subtitle: activeTheme.label(lang),
                trailing: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: activeTheme.bgPreview,
                    shape: BoxShape.circle,
                    border: Border.all(color: activeTheme.accent, width: 2.2),
                  ),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AppearanceSettingsPage()),
                  );
                },
              ),
              SettingsNavRow(
                key: const Key('settings_nav_language'),
                icon: Icons.language_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('settings_row_language_title', lang),
                subtitle: '${currentLangObj['flag']} ${currentLangObj['native']}',
                onTap: () => _showLanguagePicker(context, settingsService, lang),
              ),
              SettingsNavRow(
                key: const Key('settings_nav_calendar'),
                icon: Icons.calendar_month_rounded,
                iconColor: theme.colorScheme.secondary,
                title: AppStrings.get('settings_row_calendar_title', lang),
                subtitle: calendarPreview,
                onTap: () => _showNotificationCalendarPicker(context, settingsService, lang),
              ),
              if (lang == 'fa')
                SettingsSwitchRow(
                  key: const Key('settings_persian_price_digits_tile'),
                  switchKey: const Key('settings_persian_price_digits_switch'),
                  icon: Icons.pin_rounded,
                  iconColor: theme.colorScheme.primary,
                  title: AppStrings.get('persian_price_digits_title', lang),
                  subtitle: AppStrings.get('persian_price_digits_desc', lang),
                  value: settings.persianPriceDigits,
                  onChanged: (val) => settingsService.setPersianPriceDigits(val),
                ),
              if (lang != 'fa')
                SettingsSwitchRow(
                  key: const Key('settings_iran_markets_tile'),
                  switchKey: const Key('settings_iran_markets_switch'),
                  icon: Icons.public_rounded,
                  iconColor: iranAccent,
                  title: AppStrings.get('iran_markets_setting_title', lang),
                  subtitle: AppStrings.get('iran_markets_setting_desc', lang),
                  value: settings.iranMarketsEnabledForNonPersian,
                  onChanged: (val) => settingsService.setIranMarketsEnabledForNonPersian(val),
                ),
            ],
          ),
          const SizedBox(height: 20),

          // Group 3: Data & Backup
          SettingsSectionTitle(title: AppStrings.get('settings_group_data', lang)),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_nav_transfer_device'),
                icon: Icons.phonelink_setup_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('transfer_device_title', lang),
                subtitle: AppStrings.get('transfer_device_subtitle', lang),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DeviceTransferPage()),
                  );
                },
              ),
              SettingsNavRow(
                key: const Key('settings_action_clear_history'),
                icon: Icons.delete_outline_rounded,
                iconColor: AppTokens.negative,
                title: AppStrings.get('clear_history', lang),
                subtitle: AppStrings.get('clear_history_desc', lang),
                onTap: () => _clearHistory(context, lang),
              ),
              SettingsNavRow(
                key: const Key('settings_action_delete_all_data'),
                icon: Icons.delete_forever_rounded,
                iconColor: AppTokens.negative,
                title: AppStrings.get('delete_all_data_title', lang),
                subtitle: AppStrings.get('delete_all_data_subtitle', lang),
                onTap: () => _deleteAllMyData(context, settingsService, lang),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Group 4: Advanced & Legal (About)
          SettingsSectionTitle(title: AppStrings.get('settings_group_about', lang)),
          Builder(
            builder: (context) {
              final privacyUrl = (widget.privacyPolicyUrlOverride ?? AppConfig.privacyPolicyUrl).trim();
              final termsUrl = (widget.termsUrlOverride ?? AppConfig.termsUrl).trim();
              final deleteAccountUrl =
                  (widget.deleteAccountUrlOverride ?? AppConfig.deleteAccountUrl).trim();
              final supportEmail = (widget.supportEmailOverride ?? AppConfig.supportEmail).trim();

              return SettingsCardGroup(
                children: [
                  SettingsNavRow(
                    key: const Key('settings_action_share_app'),
                    icon: Icons.share_rounded,
                    iconColor: AppTokens.positive,
                    title: AppStrings.get('share_app_title', lang),
                    subtitle: AppStrings.get('share_app_subtitle', lang),
                    onTap: () => AppUpdateService.instance.shareApp(lang: lang),
                  ),
                  SettingsNavRow(
                    key: const Key('settings_nav_diagnostics'),
                    icon: Icons.health_and_safety_rounded,
                    iconColor: theme.colorScheme.primary,
                    title: AppStrings.get('settings_row_diagnostics_title', lang),
                    subtitle: (lang == 'fa' || lang == 'ar' || lang == 'ckb')
                        ? 'بررسی سلامت سیستم، تحویل اعلان‌ها، نبض سلامت و تست سخت‌افزار'
                        : 'System checks, notification delivery health, heartbeat & hardware tests',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const DebugDiagnosticsPage()),
                      );
                    },
                  ),
                  SettingsNavRow(
                    key: const Key('settings_nav_legal'),
                    icon: Icons.gavel_rounded,
                    iconColor: Colors.amber,
                    title: AppStrings.get('settings_row_legal_title', lang),
                    subtitle: AppStrings.get('legal_disclaimer_short', lang),
                    onTap: () => _showLegalDisclaimerSheet(context, lang),
                  ),
                  if (privacyUrl.isNotEmpty)
                    SettingsNavRow(
                      key: const Key('settings_about_privacy_policy'),
                      icon: Icons.privacy_tip_rounded,
                      iconColor: theme.colorScheme.primary,
                      title: AppStrings.get('about_privacy_policy_title', lang),
                      subtitle: privacyUrl,
                      onTap: () => AppLifecycleHelper.openExternalUrl(privacyUrl),
                    ),
                  if (termsUrl.isNotEmpty)
                    SettingsNavRow(
                      key: const Key('settings_about_terms'),
                      icon: Icons.description_rounded,
                      iconColor: theme.colorScheme.secondary,
                      title: AppStrings.get('about_terms_title', lang),
                      subtitle: termsUrl,
                      onTap: () => AppLifecycleHelper.openExternalUrl(termsUrl),
                    ),
                  if (deleteAccountUrl.isNotEmpty)
                    SettingsNavRow(
                      key: const Key('settings_about_delete_account'),
                      icon: Icons.manage_accounts_rounded,
                      iconColor: AppTokens.negative,
                      title: AppStrings.get('about_delete_account_title', lang),
                      subtitle: deleteAccountUrl,
                      onTap: () => AppLifecycleHelper.openExternalUrl(deleteAccountUrl),
                    ),
                  if (supportEmail.isNotEmpty)
                    SettingsNavRow(
                      key: const Key('settings_about_support_email'),
                      icon: Icons.alternate_email_rounded,
                      iconColor: theme.colorScheme.primary,
                      title: AppStrings.get('about_support_email_title', lang),
                      subtitle: supportEmail,
                      onTap: () {
                        final uri = supportEmail.startsWith('mailto:')
                            ? supportEmail
                            : 'mailto:$supportEmail';
                        AppLifecycleHelper.openExternalUrl(uri);
                      },
                    ),
                  ValueListenableBuilder<AppUpdateState>(
                    valueListenable: AppUpdateService.instance.state,
                    builder: (context, updateState, _) {
                      final hasUpdate = updateState.hasUpdate;
                      final isForce = updateState.isForceUpdate;
                      return SettingsNavRow(
                        key: const Key('settings_about_app_version'),
                        icon: hasUpdate
                            ? Icons.system_update_alt_rounded
                            : Icons.info_outline_rounded,
                        iconColor: hasUpdate
                            ? (isForce ? AppTokens.warning : AppTokens.positive)
                            : theme.colorScheme.onSurface.withValues(alpha: 0.65),
                        title: AppStrings.get('about_app_version_title', lang),
                        subtitle: hasUpdate
                            ? '${AppConfig.appVersionBuild} → ${updateState.formattedLatestVersion}'
                            : AppConfig.appVersionBuild,
                        trailing: hasUpdate
                            ? SettingsStatusChip(
                                key: const Key('settings_about_update_chip'),
                                label: AppStrings.get('app_update_available_badge', lang),
                                color: isForce ? AppTokens.warning : AppTokens.positive,
                                showDot: true,
                              )
                            : null,
                        showChevron: hasUpdate,
                        onTap: () {
                          if (hasUpdate) {
                            AppUpdateBottomSheet.show(
                              context,
                              lang: lang,
                              isForceUpdate: isForce,
                            );
                          }
                        },
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
