import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/app_lifecycle_helper.dart';
import '../../services/settings_service.dart';
import '../../widgets/device_health_card.dart';
import '../../widgets/settings_group_widgets.dart';
import '../notification_health_page.dart';

/// Unified 24/7 Background Sync, Battery Optimization & Notification Health center.
/// Consolidates DeviceHealthCard, NotificationHealthPage entry, and the 3-step OS reliability guide.
class ReliabilitySettingsPage extends StatefulWidget {
  const ReliabilitySettingsPage({super.key});

  @override
  State<ReliabilitySettingsPage> createState() => _ReliabilitySettingsPageState();
}

class _ReliabilitySettingsPageState extends State<ReliabilitySettingsPage> {
  bool _isBatteryExempt = false;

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

  Future<void> _requestBatteryExemption(String lang) async {
    try {
      final status = await Permission.ignoreBatteryOptimizations.request();
      if (mounted) {
        setState(() => _isBatteryExempt = status.isGranted);
        if (status.isGranted) {
          final theme = Theme.of(context);
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              content: Text(AppStrings.get('battery_exempt_success', lang)),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          );
        }
      }
    } catch (_) {}
  }

  Widget _buildSetupStep({
    required String number,
    required String title,
    required String description,
    required IconData icon,
    required ThemeData theme,
    Widget? trailingWidget,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 17, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$number. $title',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (trailingWidget != null) trailingWidget,
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final lang = settingsService.settings.language;
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    final theme = Theme.of(context);

    return SettingsSubPageScaffold(
      title: isFa ? 'پایش ۲۴/۷ و باتری' : '24/7 Reliability & Battery',
      lang: lang,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          SettingsSectionTitle(title: isFa ? 'وضعیت زنده سرویس و اعلان‌ها' : 'Live Delivery Monitor'),
          DeviceHealthCard(lang: lang),
          const SizedBox(height: 12),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                icon: Icons.health_and_safety_rounded,
                iconColor: theme.colorScheme.primary,
                title: isFa ? 'گزارش کامل سلامت اعلان‌ها و لاگ‌ها' : 'Notification Health & Service Logs',
                subtitle: isFa
                    ? 'مجوزها، Doze، آخرین Sync، نبض سلامت و ارسال تست Push'
                    : 'Permissions, Doze mode, sync state, heartbeat & test push',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => NotificationHealthPage(lang: lang)),
                  );
                },
              ),
            ],
          ),

          const SizedBox(height: 22),
          SettingsSectionTitle(
            title: isFa ? 'تنظیمات ضروری گوشی (شیائومی، سامسونگ و اندروید)' : 'Device Optimization Checklist',
          ),
          Material(
            color: theme.colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.85)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSetupStep(
                    number: isFa ? '۱' : '1',
                    title: isFa ? 'فعال‌سازی شروع خودکار (Autostart)' : 'Enable Autostart',
                    description: isFa
                        ? 'برای دریافت پایدار هشدارها حتی پس از بستن برنامه، Autostart را برای SignalAlert روشن کنید.'
                        : 'Turn Autostart ON for SignalAlert in your device settings for uninterrupted 24/7 alerts.',
                    icon: Icons.power_settings_new_rounded,
                    theme: theme,
                    trailingWidget: TextButton.icon(
                      onPressed: () async {
                        final opened = await AppLifecycleHelper.openAutostartSettings();
                        if (!opened) await openAppSettings();
                      },
                      icon: Icon(Icons.launch_rounded, size: 14, color: theme.colorScheme.primary),
                      label: Text(
                        isFa ? 'باز کردن' : 'Open',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.1),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildSetupStep(
                    number: isFa ? '۲' : '2',
                    title: isFa ? 'برداشتن محدودیت باتری (No restrictions)' : 'Remove Battery Restrictions',
                    description: isFa
                        ? 'روی «اعمال مستقیم» بزنید یا در تنظیمات باتری گزینه بدون محدودیت را انتخاب کنید.'
                        : 'Tap "Grant" or set Battery usage to "Unrestricted / No restrictions".',
                    icon: Icons.battery_charging_full_rounded,
                    theme: theme,
                    trailingWidget: TextButton.icon(
                      onPressed: () => _requestBatteryExemption(lang),
                      icon: Icon(
                        _isBatteryExempt ? Icons.check_circle_rounded : Icons.offline_bolt_outlined,
                        size: 14,
                        color: _isBatteryExempt ? AppTokens.positive : theme.colorScheme.primary,
                      ),
                      label: Text(
                        _isBatteryExempt
                            ? (isFa ? 'فعال' : 'Exempted')
                            : (isFa ? 'اعمال' : 'Grant'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _isBatteryExempt ? AppTokens.positive : theme.colorScheme.primary,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        backgroundColor: (_isBatteryExempt ? AppTokens.positive : theme.colorScheme.primary)
                            .withValues(alpha: 0.1),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildSetupStep(
                    number: isFa ? '۳' : '3',
                    title: isFa ? 'قفل کردن در برنامه‌های اخیر (Recent Apps)' : 'Lock in Recent Apps',
                    description: isFa
                        ? 'در صفحه برنامه‌های اخیر، روی پنجره برنامه نگه دارید و آیکون قفل را بزنید تا بسته نشود.'
                        : 'Open Recent Apps, long-press SignalAlert, and tap the Lock icon.',
                    icon: Icons.lock_outline_rounded,
                    theme: theme,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final opened = await AppLifecycleHelper.openAutostartSettings();
                            if (!opened) await openAppSettings();
                          },
                          icon: const Icon(Icons.rocket_launch_rounded, size: 15),
                          label: Text(
                            isFa ? 'مدیریت Autostart' : 'Autostart Manager',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => openAppSettings(),
                          icon: const Icon(Icons.settings_outlined, size: 15),
                          label: Text(
                            isFa ? 'تنظیمات سیستم' : 'App Details',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.colorScheme.onSurface,
                            side: BorderSide(color: theme.dividerColor),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
