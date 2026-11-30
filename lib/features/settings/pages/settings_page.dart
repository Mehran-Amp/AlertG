import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../../core/config.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/google_auth_service.dart';
import '../../../core/theme/tokens.dart';
import '../../alert_engine/bloc/alert_rules_bloc.dart';
import '../../alert_engine/bloc/alert_rules_event.dart';
import '../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../notifications/background/background_service_manager.dart';
import '../../notifications/background/persistent_notification_text.dart';
import '../../notifications/repositories/notification_repository.dart';
import '../models/app_settings.dart';
import '../services/settings_service.dart';
import '../services/sound_manager.dart';
import '../widgets/settings_group_widgets.dart';
import 'debug_diagnostics_page.dart';
import 'subpages/alarm_sound_settings_page.dart';
import 'subpages/appearance_settings_page.dart';
import 'subpages/market_events_settings_page.dart';
import 'subpages/reliability_settings_page.dart';
import 'subpages/telegram_settings_page.dart';

/// Clean, grouped mobile Settings Hub.
/// Shows compact live status previews on the root screen and delegates detailed
/// controls to dedicated sub-pages and bottom sheets.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _isBatteryExempt = false;

  final List<Map<String, String>> _supportedLanguages = const [
    {'code': 'fa', 'name': 'فارسی', 'native': 'فارسی', 'flag': '🇮🇷'},
    {'code': 'en', 'name': 'English', 'native': 'English', 'flag': '🇺🇸'},
    {'code': 'ckb', 'name': 'Kurdish Sorani', 'native': 'کوردی سۆرانی', 'flag': '☀️'},
    {'code': 'ar', 'name': 'Arabic', 'native': 'العربية', 'flag': '🇸🇦'},
    {'code': 'de', 'name': 'German', 'native': 'Deutsch', 'flag': '🇩🇪'},
    {'code': 'fr', 'name': 'French', 'native': 'Français', 'flag': '🇫🇷'},
    {'code': 'es', 'name': 'Spanish', 'native': 'Español', 'flag': '🇪🇸'},
    {'code': 'tr', 'name': 'Turkish', 'native': 'Türkçe', 'flag': '🇹🇷'},
    {'code': 'zh', 'name': 'Chinese', 'native': '中文', 'flag': '🇨🇳'},
    {'code': 'ko', 'name': 'Korean', 'native': '한국어', 'flag': '🇰🇷'},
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
          final entries = <NotificationCalendar, String>{
            NotificationCalendar.jalali: isFa ? 'شمسی (جلالی)' : 'Jalali (Persian)',
            NotificationCalendar.gregorian: isFa ? 'میلادی' : 'Gregorian',
            NotificationCalendar.hijri: isFa ? 'هجری قمری' : 'Hijri (Islamic)',
          };
          return Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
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
                            isFa ? 'تقویم اعلان دائمی' : 'Permanent notification date',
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
                    for (final entry in entries.entries)
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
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
                              DateTime.now(),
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
                            if (entry.key != NotificationCalendar.hijri && ctx.mounted) {
                              Navigator.pop(ctx);
                            }
                          },
                        ),
                      ),
                    if (effective == NotificationCalendar.hijri) ...[
                      const SizedBox(height: 12),
                      Text(
                        isFa ? 'تنظیم روز هجری' : 'Hijri day adjustment',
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
                    return Material(
                      color: Colors.transparent,
                      child: ListTile(
                        leading: Text(l['flag']!, style: const TextStyle(fontSize: 22)),
                        title: Text(
                          l['native']!,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: theme.colorScheme.onSurface,
                          ),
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

  Future<void> _exportBackup(BuildContext context, String lang) async {
    final repo = context.read<JsonAlertRuleRepository>();
    final theme = Theme.of(context);
    final jsonString = await repo.exportAlertsToJson();
    await Clipboard.setData(ClipboardData(text: jsonString));

    if (context.mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.get('backup_copied', lang)),
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _importBackup(BuildContext context, String lang) async {
    final controller = TextEditingController();
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    final jsonString = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            AppStrings.get('restore_backup', lang),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: theme.colorScheme.onSurface),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.get('restore_dialog_hint', lang),
                style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 6,
                style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: theme.colorScheme.onSurface),
                decoration: InputDecoration(
                  hintText: '[{"uuid": "...", "marketSymbol": "BTCUSDT", ...}]',
                  filled: true,
                  fillColor: theme.colorScheme.surfaceContainerHighest,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                AppStrings.get('cancel', lang),
                style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
              ),
              child: Text(AppStrings.get('restore_dialog_btn', lang)),
            ),
          ],
        ),
      ),
    );

    if (jsonString != null && jsonString.isNotEmpty && context.mounted) {
      try {
        final repo = context.read<JsonAlertRuleRepository>();
        final count = await repo.importAlertsFromJson(jsonString);
        if (context.mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$count ${AppStrings.get('restore_success', lang)}'),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppStrings.get('format_error_json', lang)),
              backgroundColor: AppTokens.negative,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }
    }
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

  Widget _buildCompactAccountHeader(
    BuildContext context,
    SettingsService settingsService,
    AppSettings settings,
    ThemeData theme,
    String lang,
    bool isFa,
  ) {
    final isSignedIn = settings.isSignedInWithGoogle;
    final isPremium = settings.isPremium || isSignedIn;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPremium ? AppTokens.warning.withValues(alpha: 0.5) : theme.dividerColor.withValues(alpha: 0.85),
          width: isPremium ? 1.2 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isPremium
                  ? AppTokens.warning.withValues(alpha: 0.14)
                  : theme.colorScheme.primary.withValues(alpha: 0.12),
              border: Border.all(
                color: isPremium ? AppTokens.warning : theme.colorScheme.primary.withValues(alpha: 0.35),
                width: 1.3,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              isPremium ? Icons.workspace_premium_rounded : Icons.person_outline_rounded,
              color: isPremium ? AppTokens.warning : theme.colorScheme.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isSignedIn
                            ? (settings.userDisplayName ?? 'Google User')
                            : (isFa ? 'حساب کاربری مهمان' : 'Guest Account'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SettingsStatusChip(
                      label: isPremium ? 'VIP' : (isFa ? 'رایگان' : 'FREE'),
                      color: isPremium ? AppTokens.warning : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                      showDot: false,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  isSignedIn
                      ? (settings.userEmail ?? (isFa ? 'همگام‌سازی ابری فعال' : 'Cloud sync active'))
                      : (isFa ? 'ورود با گوگل برای VIP و تلگرام' : 'Sign in for VIP & Telegram alerts'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isSignedIn)
            TextButton(
              onPressed: () async {
                final currentEmail = settingsService.settings.userEmail;
                final currentChatId = settingsService.settings.telegramChatId;
                if (currentEmail != null && currentEmail.trim().isNotEmpty) {
                  try {
                    final dir = await getApplicationDocumentsDirectory();
                    final profFile = File('${dir.path}/account_profile_${currentEmail.trim().toLowerCase()}.json');
                    await profFile.writeAsString(jsonEncode({
                      'email': currentEmail,
                      'telegram_chat_id': currentChatId ?? '@aegkalair_bot',
                      'is_connected': currentChatId != null && currentChatId.isNotEmpty,
                      'last_updated': DateTime.now().toIso8601String(),
                    }));
                    if (currentChatId != null && currentChatId.isNotEmpty) {
                      final lastTgFile = File('${dir.path}/last_telegram_chat.txt');
                      await lastTgFile.writeAsString(currentChatId);
                    }
                  } catch (_) {}
                }

                await settingsService.signOut();
                if (context.mounted) {
                  try {
                    final repo = context.read<JsonAlertRuleRepository>();
                    await repo.clearLocalOnly();
                    if (context.mounted) {
                      context.read<AlertRulesBloc>().add(const LoadAlertRules());
                    }
                  } catch (_) {}
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(isFa ? 'از حساب گوگل خارج شدید.' : 'Signed out of Google account.'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              },
              style: TextButton.styleFrom(
                foregroundColor: AppTokens.negative,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                visualDensity: VisualDensity.compact,
              ),
              child: Text(
                isFa ? 'خروج' : 'Sign Out',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            )
          else if (AppConfig.kCloudAccountEnabled)
            FilledButton.tonal(
              onPressed: () async {
                final signedIn = await GoogleAuthService.promptGoogleSignIn(context, settingsService, lang);
                if (signedIn && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isFa ? 'با موفقیت به حساب گوگل متصل شدید (VIP فعال شد).' : 'Connected to Google account (VIP active).',
                      ),
                      backgroundColor: AppTokens.positive,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: Text(
                isFa ? 'ورود' : 'Sign In',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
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
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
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

    final isTelegramConnected = settings.isSignedInWithGoogle && settings.isTelegramConnected;

    final radarMarketsCount = [
      settings.eventsCryptoEnabled,
      settings.eventsMacroEnabled,
      settings.eventsEnergyEnabled,
      settings.eventsStocksEnabled,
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
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Compact Profile & VIP Header
          _buildCompactAccountHeader(context, settingsService, settings, theme, lang, isFa),
          const SizedBox(height: 20),

          // Group 1: Alerts & Delivery
          SettingsSectionTitle(title: isFa ? 'هشدارها و تحویل اعلان' : 'Alerts & Delivery'),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_nav_sound'),
                icon: Icons.notifications_active_rounded,
                iconColor: theme.colorScheme.primary,
                title: isFa ? 'صدا، ویبره و گفتار صوتی' : 'Alarm Sound & Voice',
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
                title: isFa ? 'ربات تلگرام (VIP)' : 'Telegram Bot Alerts',
                subtitle: isTelegramConnected
                    ? (settings.telegramChatId ?? '@aegkalair_bot')
                    : (isFa ? 'ارسال ۲۴ ساعته هشدار به تلگرام' : '24/7 instant alerts on Telegram'),
                trailing: SettingsStatusChip(
                  label: isTelegramConnected
                      ? (isFa ? 'متصل' : 'Connected')
                      : (isFa ? 'غیرمتصل' : 'Off'),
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
                title: isFa ? 'رادار رویدادهای بازار' : 'Market Catalysts Radar',
                subtitle: isFa
                    ? '$radarMarketsCount بازار انتخاب‌شده'
                    : '$radarMarketsCount active markets',
                trailing: SettingsStatusChip(
                  label: isRadarActive ? (isFa ? 'فعال' : 'On') : (isFa ? 'خاموش' : 'Off'),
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
                title: isFa ? 'پایش ۲۴/۷، سلامت اعلان و باتری' : '24/7 Reliability & Battery',
                subtitle: isFa
                    ? 'سلامت سرویس، Autostart و رفع محدودیت باتری'
                    : 'Delivery health, Autostart & battery status',
                trailing: SettingsStatusChip(
                  label: _isBatteryExempt
                      ? (isFa ? 'بهینه' : 'Optimal')
                      : (isFa ? 'بررسی' : 'Review'),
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
          SettingsSectionTitle(title: isFa ? 'ظاهر و تنظیمات منطقه‌ای' : 'Appearance & Regional'),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_nav_appearance'),
                icon: Icons.palette_rounded,
                iconColor: activeTheme.accent,
                title: AppStrings.get('theme_and_colors', lang),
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
                title: AppStrings.get('select_language', lang),
                subtitle: '${currentLangObj['flag']} ${currentLangObj['native']}',
                onTap: () => _showLanguagePicker(context, settingsService, lang),
              ),
              SettingsNavRow(
                key: const Key('settings_nav_calendar'),
                icon: Icons.calendar_month_rounded,
                iconColor: theme.colorScheme.secondary,
                title: isFa ? 'تقویم اعلان دائمی' : 'Permanent notification date',
                subtitle: calendarPreview,
                onTap: () => _showNotificationCalendarPicker(context, settingsService, lang),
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
          SettingsSectionTitle(title: AppStrings.get('backup_and_restore', lang)),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_action_export'),
                icon: Icons.cloud_upload_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('export_backup', lang),
                subtitle: AppStrings.get('export_backup_desc', lang),
                onTap: () => _exportBackup(context, lang),
              ),
              SettingsNavRow(
                key: const Key('settings_action_restore'),
                icon: Icons.cloud_download_rounded,
                iconColor: theme.colorScheme.secondary,
                title: AppStrings.get('restore_backup', lang),
                subtitle: AppStrings.get('restore_backup_desc', lang),
                onTap: () => _importBackup(context, lang),
              ),
              SettingsNavRow(
                key: const Key('settings_action_clear_history'),
                icon: Icons.delete_outline_rounded,
                iconColor: AppTokens.negative,
                title: AppStrings.get('clear_history', lang),
                subtitle: AppStrings.get('clear_history_desc', lang),
                onTap: () => _clearHistory(context, lang),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Group 4: Advanced & Legal
          SettingsSectionTitle(title: isFa ? 'پیشرفته و قوانین' : 'Advanced & Legal'),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                key: const Key('settings_nav_diagnostics'),
                icon: Icons.bug_report_rounded,
                iconColor: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                title: isFa ? 'عیب‌یابی و تست نمادها و صرافی‌ها' : 'Market & Server Diagnostics',
                subtitle: isFa
                    ? 'تست لحظه‌ای قیمت نمادها با گزارش قابل کپی'
                    : 'Live symbol trace & copyable diagnostic report',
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
                title: isFa ? 'پیام حقوقی و سلب مسئولیت' : 'Legal Disclaimer & Risk Warning',
                subtitle: isFa ? 'مطالعه شرایط استفاده و هشدار ریسک بازار' : 'Terms of use and market risk notice',
                onTap: () => _showLegalDisclaimerSheet(context, lang),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
