import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/app_lifecycle_helper.dart';
import '../../../../core/utils/oem_reliability_guide.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_group_widgets.dart';

/// Focused 24/7 Keep-Alive & Brand-Specific Device Optimization page.
///
/// Automatically detects the Android manufacturer/model via [OemDeviceGuide] and
/// routes the user directly to the exact OEM Autostart / Never-Sleeping screen
/// (Samsung One UI, Xiaomi MIUI/HyperOS, Huawei/Honor, Oppo/Realme, OnePlus,
/// Vivo, ASUS, etc.), while auto-refreshing live permission states on resume.
///
/// Delivery health diagnostics and manual heartbeat triggers live in
/// [DebugDiagnosticsPage] to keep this page fast, focused, and clutter-free.
class ReliabilitySettingsPage extends StatefulWidget {
  const ReliabilitySettingsPage({super.key});

  @override
  State<ReliabilitySettingsPage> createState() => _ReliabilitySettingsPageState();
}

class _ReliabilitySettingsPageState extends State<ReliabilitySettingsPage>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _notifGranted = false;
  bool _batteryExempt = false;
  bool _autostartVisited = false;
  OemDeviceGuide _oemGuide = OemDeviceGuide.generic;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissions();
    }
  }

  Future<void> _loadStatus() async {
    final guideFuture = OemDeviceGuide.detect();
    await _refreshPermissions(updateLoading: false);
    final guide = await guideFuture;
    if (!mounted) return;
    setState(() {
      _oemGuide = guide;
      _isLoading = false;
    });
  }

  Future<void> _refreshPermissions({bool updateLoading = false}) async {
    if (updateLoading && mounted) {
      setState(() => _isLoading = true);
    }
    bool notif = _notifGranted;
    bool batt = _batteryExempt;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        notif = await Permission.notification.status.isGranted;
      } catch (_) {}
      try {
        batt = await Permission.ignoreBatteryOptimizations.status.isGranted;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _notifGranted = notif;
      _batteryExempt = batt;
      if (updateLoading) _isLoading = false;
    });
  }

  Future<void> _requestNotification(String lang, bool isFa) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await Permission.notification.request();
      if (!mounted) return;
      setState(() => _notifGranted = status.isGranted);
      if (status.isGranted) {
        _showToast(
          isFa ? 'مجوز اعلان‌ها فعال شد.' : 'Notifications permission granted.',
          isSuccess: true,
        );
      } else if (status.isPermanentlyDenied) {
        final opened = await AppLifecycleHelper.openNotificationSettings();
        if (!opened) await openAppSettings();
      }
    } catch (_) {
      final opened = await AppLifecycleHelper.openNotificationSettings();
      if (!opened) await openAppSettings();
    }
  }

  Future<void> _requestBatteryExemption(String lang, bool isFa) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await Permission.ignoreBatteryOptimizations.request();
      if (!mounted) return;
      setState(() => _batteryExempt = status.isGranted);
      if (status.isGranted) {
        _showToast(AppStrings.get('battery_exempt_success', lang), isSuccess: true);
      } else {
        await AppLifecycleHelper.openBatteryOptimizationSettings();
      }
    } catch (_) {
      await AppLifecycleHelper.openBatteryOptimizationSettings();
    }
  }

  Future<void> _openOemAutostart() async {
    setState(() => _autostartVisited = true);
    final opened = await AppLifecycleHelper.openAutostartSettings();
    if (!opened) {
      await openAppSettings();
    }
  }

  void _showToast(String message, {bool isSuccess = false}) {
    if (!mounted) return;
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        content: Text(message),
        backgroundColor: isSuccess
            ? AppTokens.positive
            : theme.colorScheme.surfaceContainerHighest,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final lang = settingsService.settings.language;
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    final theme = Theme.of(context);

    final bool oemStepSatisfied =
        _autostartVisited || (_batteryExempt && _oemGuide.batteryExemptCoversNeverSleep);
    final int totalCritical = _oemGuide.needsOemBackgroundStep ? 3 : 2;
    final int doneCount = (_notifGranted ? 1 : 0) +
        (_batteryExempt ? 1 : 0) +
        (_oemGuide.needsOemBackgroundStep && oemStepSatisfied ? 1 : 0);
    final bool coreReady = _notifGranted && _batteryExempt;
    final double progress = (doneCount / totalCritical).clamp(0.0, 1.0);

    return SettingsSubPageScaffold(
      title: AppStrings.get('reliability_page_title', lang),
      lang: lang,
      body: RefreshIndicator(
        onRefresh: _loadStatus,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
          children: [
            // 1. Detected Device & Live Readiness Summary
            Container(
              key: const Key('reliability_device_banner'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: coreReady
                      ? AppTokens.positive.withValues(alpha: 0.45)
                      : theme.dividerColor.withValues(alpha: 0.9),
                  width: coreReady ? 1.2 : 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: (coreReady ? AppTokens.positive : theme.colorScheme.primary)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          coreReady ? Icons.verified_user_rounded : Icons.bolt_rounded,
                          color: coreReady ? AppTokens.positive : theme.colorScheme.primary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              coreReady
                                  ? (isFa ? 'پایداری ۲۴/۷ آماده است' : '24/7 Keep-Alive Ready')
                                  : (isFa ? 'تنظیمات پایداری ۲۴/۷' : '24/7 Background Setup'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _isLoading
                                  ? (isFa ? 'در حال شناسایی مدل گوشی...' : 'Detecting device model...')
                                  : _oemGuide.deviceLabel(isFa: isFa),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        isFa ? '$doneCount از $totalCritical' : '$doneCount/$totalCritical',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: coreReady ? AppTokens.positive : theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: theme.colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        coreReady ? AppTokens.positive : theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isFa
                        ? 'با فعال کردن موارد زیر، گوشی شما در حالت قفل صفحه و پس‌زمینه نیز هشدارها را بدون تاخیر تحویل می‌دهد.'
                        : 'Enable these items so your phone delivers price alerts instantly even while locked or in the background.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            SettingsSectionTitle(
              title: AppStrings.get('settings_device_opt_section', lang),
            ),

            // 2. Step-by-step Actionable Checklist tailored to detected brand
            _buildStepCard(
              key: const Key('reliability_step_notification'),
              theme: theme,
              stepNum: isFa ? '۱' : '1',
              icon: Icons.notifications_active_rounded,
              title: isFa ? 'مجوز نمایش اعلان‌ها' : 'Allow Notifications',
              description: isFa
                  ? 'برای نمایش هشدار قیمت و پخش آژیر فوری روی صفحه قفل ضروری است.'
                  : 'Required to show instant price alerts and play alarms on the lock screen.',
              isDone: _notifGranted,
              statusText: _notifGranted
                  ? (isFa ? 'فعال' : 'Enabled')
                  : (isFa ? 'غیرفعال' : 'Required'),
              buttonLabel: _notifGranted
                  ? (isFa ? 'تنظیمات اعلان' : 'Notification Settings')
                  : (isFa ? 'فعال‌سازی با ۱ کلیک' : 'Enable Now'),
              onTap: _notifGranted
                  ? () => AppLifecycleHelper.openNotificationSettings()
                  : () => _requestNotification(lang, isFa),
            ),

            const SizedBox(height: 10),

            _buildStepCard(
              key: const Key('reliability_step_battery'),
              theme: theme,
              stepNum: isFa ? '۲' : '2',
              icon: Icons.battery_charging_full_rounded,
              title: isFa ? 'برداشتن محدودیت باتری (Unrestricted)' : 'Unrestricted Battery Usage',
              description: _oemGuide.batteryInstruction(isFa: isFa),
              isDone: _batteryExempt,
              statusText: _batteryExempt
                  ? (isFa ? 'بدون محدودیت' : 'Unrestricted')
                  : (isFa ? 'محدودشده' : 'Restricted'),
              buttonLabel: _batteryExempt
                  ? (isFa ? 'تنظیمات باتری' : 'Battery Settings')
                  : (isFa ? 'اعمال معافیت باتری' : 'Grant Exemption'),
              onTap: _batteryExempt
                  ? () => AppLifecycleHelper.openBatteryOptimizationSettings()
                  : () => _requestBatteryExemption(lang, isFa),
            ),

            const SizedBox(height: 10),

            _buildStepCard(
              key: const Key('reliability_step_autostart'),
              theme: theme,
              stepNum: isFa ? '۳' : '3',
              icon: Icons.power_settings_new_rounded,
              title: _oemGuide.autostartTitle(isFa: isFa),
              description: _oemGuide.autostartInstruction(
                isFa: isFa,
                batteryExempt: _batteryExempt,
              ),
              isDone: oemStepSatisfied,
              statusText: _autostartVisited
                  ? (isFa ? 'بررسی شد' : 'Opened')
                  : (oemStepSatisfied
                      ? (isFa ? 'پوشش داده شده' : 'Covered')
                      : _oemGuide.brandDisplayName(isFa: isFa)),
              isStatusNeutral: !oemStepSatisfied,
              buttonLabel: _oemGuide.autostartButtonLabel(isFa: isFa),
              onTap: _openOemAutostart,
            ),

            if (_oemGuide.benefitsFromRecentLock) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.dividerColor.withValues(alpha: 0.85)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFa
                                ? 'نکته تکمیلی: قفل در برنامه‌های اخیر (Recent Apps)'
                                : 'Tip: Lock in Recent Apps',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isFa
                                ? 'در صفحه برنامه‌های اخیر، روی پنجره ANI PriceAlert نگه دارید و آیکون قفل را بزنید تا با پاک کردن رم بسته نشود.'
                                : 'Long-press ANI PriceAlert in Recent Apps and tap Lock so clearing RAM does not close it.',
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.4,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 18),

            // Secondary shortcut to System App Info
            OutlinedButton.icon(
              key: const Key('reliability_open_app_settings_btn'),
              onPressed: () async {
                final opened = await AppLifecycleHelper.openAppSettings();
                if (!opened) await openAppSettings();
              },
              icon: const Icon(Icons.settings_outlined, size: 17),
              label: Text(
                AppStrings.get('settings_system_settings_btn', lang),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.onSurface,
                side: BorderSide(color: theme.dividerColor),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepCard({
    Key? key,
    required ThemeData theme,
    required String stepNum,
    required IconData icon,
    required String title,
    required String description,
    required bool isDone,
    required String statusText,
    required String buttonLabel,
    required VoidCallback onTap,
    bool isStatusNeutral = false,
  }) {
    final statusColor = isDone
        ? AppTokens.positive
        : (isStatusNeutral
            ? theme.colorScheme.onSurface.withValues(alpha: 0.65)
            : AppTokens.warning);

    return Container(
      key: key,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDone
              ? AppTokens.positive.withValues(alpha: 0.45)
              : theme.dividerColor.withValues(alpha: 0.9),
          width: isDone ? 1.2 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: (isDone ? AppTokens.positive : theme.colorScheme.primary)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  isDone ? Icons.check_rounded : icon,
                  size: 18,
                  color: isDone ? AppTokens.positive : theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$stepNum. $title',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: isDone
                ? OutlinedButton.icon(
                    onPressed: onTap,
                    icon: const Icon(Icons.launch_rounded, size: 15),
                    label: Text(
                      buttonLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.onSurface,
                      side: BorderSide(color: theme.dividerColor),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  )
                : FilledButton.icon(
                    onPressed: onTap,
                    icon: const Icon(Icons.launch_rounded, size: 15),
                    label: Text(
                      buttonLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
