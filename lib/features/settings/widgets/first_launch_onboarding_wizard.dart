import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_lifecycle_helper.dart';
import '../../../core/utils/oem_reliability_guide.dart';
import '../services/settings_service.dart';

/// First Launch Onboarding Wizard.
///
/// Step 1: Language Selection (with Persian Iran Markets highlight).
/// Step 2: Fast, low-friction 24/7 Keep-Alive Setup tailored to the exact Android
/// manufacturer/model (Samsung One UI, Xiaomi MIUI/HyperOS, Huawei/Honor, etc.).
/// Uses live OS permission checks + lifecycle resume refresh so users complete
/// everything in just a few taps without getting fatigued or lost in menus.
class FirstLaunchOnboardingWizard extends StatefulWidget {
  const FirstLaunchOnboardingWizard({super.key});

  static Future<void> showIfNeeded(BuildContext context) async {
    final settingsService = context.read<SettingsService>();
    if (!settingsService.settings.hasCompletedLanguageSetup) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const FirstLaunchOnboardingWizard(),
      );
    }
  }

  @override
  State<FirstLaunchOnboardingWizard> createState() =>
      _FirstLaunchOnboardingWizardState();
}

class _FirstLaunchOnboardingWizardState
    extends State<FirstLaunchOnboardingWizard> with WidgetsBindingObserver {
  int _currentStep = 0; // 0 = Language, 1 = Fast 24/7 Setup
  late String _selectedLanguageCode;

  bool _notifGranted = false;
  bool _batteryExempt = false;
  bool _oemVisited = false;
  bool _isQuickEnabling = false;
  OemDeviceGuide _oemGuide = OemDeviceGuide.generic;

  final List<Map<String, String>> _languages = const [
    {'code': 'fa', 'flag': '🇮🇷', 'name': 'Persian', 'native': 'فارسی'},
    {'code': 'en', 'flag': '🇺🇸', 'name': 'English', 'native': 'English'},
    {'code': 'ckb', 'flag': '☀️', 'name': 'Kurdish Sorani', 'native': 'کوردی سۆرانی'},
    {'code': 'ar', 'flag': '🇸🇦', 'name': 'Arabic', 'native': 'العربية'},
    {'code': 'tr', 'flag': '🇹🇷', 'name': 'Turkish', 'native': 'Türkçe'},
    {'code': 'de', 'flag': '🇩🇪', 'name': 'German', 'native': 'Deutsch'},
    {'code': 'es', 'flag': '🇪🇸', 'name': 'Spanish', 'native': 'Español'},
    {'code': 'fr', 'flag': '🇫🇷', 'name': 'French', 'native': 'Français'},
    {'code': 'ru', 'flag': '🇷🇺', 'name': 'Russian', 'native': 'Русский'},
    {'code': 'zh', 'flag': '🇨🇳', 'name': 'Chinese', 'native': '中文'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final current = context.read<SettingsService>().settings.language;
    _selectedLanguageCode = current.isNotEmpty ? current : 'fa';
    _initDeviceState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshLivePermissions();
    }
  }

  Future<void> _initDeviceState() async {
    final guideFuture = OemDeviceGuide.detect();
    await _refreshLivePermissions();
    final guide = await guideFuture;
    if (!mounted) return;
    setState(() => _oemGuide = guide);
  }

  Future<void> _refreshLivePermissions() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    bool notif = _notifGranted;
    bool batt = _batteryExempt;
    try {
      notif = await Permission.notification.status.isGranted;
    } catch (_) {}
    try {
      batt = await Permission.ignoreBatteryOptimizations.status.isGranted;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _notifGranted = notif;
      _batteryExempt = batt;
    });
  }

  bool get _isFa =>
      _selectedLanguageCode == 'fa' ||
      _selectedLanguageCode == 'ckb' ||
      _selectedLanguageCode == 'ar';
  bool get _isRtl => AppStrings.isRtl(_selectedLanguageCode);

  Future<void> _requestNotification() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      setState(() => _notifGranted = true);
      return;
    }
    try {
      final status = await Permission.notification.request();
      if (!mounted) return;
      setState(() => _notifGranted = status.isGranted);
      if (status.isPermanentlyDenied) {
        await AppLifecycleHelper.openNotificationSettings();
      }
    } catch (_) {}
  }

  Future<void> _requestBattery() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      setState(() => _batteryExempt = true);
      return;
    }
    try {
      final status = await Permission.ignoreBatteryOptimizations.request();
      if (!mounted) return;
      setState(() => _batteryExempt = status.isGranted);
      if (!status.isGranted) {
        await AppLifecycleHelper.openBatteryOptimizationSettings();
      }
    } catch (_) {
      await AppLifecycleHelper.openBatteryOptimizationSettings();
    }
  }

  Future<void> _openOemAutostart() async {
    setState(() => _oemVisited = true);
    final opened = await AppLifecycleHelper.openAutostartSettings();
    if (!opened) {
      await AppLifecycleHelper.openAppSettings();
    }
  }

  /// Requests missing native permissions back-to-back in 1–2 quick OS popups
  /// so the user finishes setup in seconds without tapping multiple cards.
  Future<void> _runQuickEnableAll() async {
    if (_isQuickEnabling) return;
    setState(() => _isQuickEnabling = true);
    try {
      if (!_notifGranted) {
        await _requestNotification();
      }
      if (!mounted) return;
      if (!_batteryExempt) {
        await _requestBattery();
      }
      if (!mounted) return;
      if (_notifGranted &&
          _batteryExempt &&
          _oemGuide.needsOemBackgroundStep &&
          !_oemGuide.batteryExemptCoversNeverSleep &&
          !_oemVisited) {
        await _openOemAutostart();
      }
    } finally {
      if (mounted) {
        setState(() => _isQuickEnabling = false);
      }
    }
  }

  Future<void> _handleProceedToApp() async {
    final settingsService = context.read<SettingsService>();
    await settingsService.setLanguage(_selectedLanguageCode);
    await settingsService.completeLanguageSetup();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _showSkipWarningDialog(BuildContext context, ThemeData theme) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Directionality(
          textDirection: _isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: AlertDialog(
            backgroundColor: theme.colorScheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              _isFa ? 'رد کردن تنظیمات پایداری؟' : 'Skip 24/7 setup?',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
            content: Text(
              _isFa
                  ? 'بدون مجوز اعلان و معافیت باتری، ممکن است گوشی شما در زمان قفل بودن صفحه هشدارهای قیمت را با تاخیر نشان دهد. هر زمان خواستید از «تنظیمات ← پایداری ۲۴/۷» می‌توانید فعال کنید.'
                  : 'Without notification permission and battery exemption, your phone may delay price alerts while locked. You can enable them anytime in Settings -> 24/7 Reliability.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _handleProceedToApp();
                },
                child: Text(
                  _isFa ? 'فعلاً رد شو' : 'Skip for now',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(
                  _isFa ? 'بازگشت و فعال‌سازی' : 'Back to Enable',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settingsService = context.watch<SettingsService>();

    return Directionality(
      textDirection: _isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 760),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _currentStep == 0
                  ? _buildLanguageStep(context, theme, settingsService)
                  : _buildOptimizationStep(context, theme),
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // STEP 1: LANGUAGE SELECTION
  // -------------------------------------------------------------
  Widget _buildLanguageStep(
    BuildContext context,
    ThemeData theme,
    SettingsService settingsService,
  ) {
    return Padding(
      key: const ValueKey('step_language'),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.language_rounded,
                  color: theme.colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.get('onboarding_welcome_title', _selectedLanguageCode),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppStrings.get('onboarding_welcome_desc', _selectedLanguageCode),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: theme.dividerColor),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _languages.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final lang = _languages[index];
                final isSelected = lang['code'] == _selectedLanguageCode;
                final isPersian = lang['code'] == 'fa';

                return InkWell(
                  onTap: () {
                    setState(() => _selectedLanguageCode = lang['code']!);
                    settingsService.setLanguage(lang['code']!);
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? theme.colorScheme.primary.withValues(alpha: 0.1)
                          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected ? theme.colorScheme.primary : theme.dividerColor,
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(lang['flag']!, style: const TextStyle(fontSize: 22)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                runSpacing: 2,
                                children: [
                                  Text(
                                    lang['native']!,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  if (isPersian)
                                    Directionality(
                                      textDirection: TextDirection.rtl,
                                      child: Text(
                                        '· شامل بورس ایران، طلا و ارز',
                                        key: const Key('onboarding_fa_iran_markets_note'),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 1),
                              Text(
                                lang['name']!,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Icon(
                            Icons.check_circle_rounded,
                            color: theme.colorScheme.primary,
                            size: 20,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: theme.dividerColor),
          const SizedBox(height: 12),
          SizedBox(
            height: 46,
            child: FilledButton(
              key: const Key('onboarding_continue_to_setup_btn'),
              onPressed: () {
                setState(() => _currentStep = 1);
                _refreshLivePermissions();
              },
              style: FilledButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      AppStrings.get('onboarding_continue_btn', _selectedLanguageCode),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _isRtl ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // STEP 2: FAST, BRAND-AWARE 24/7 KEEP-ALIVE SETUP
  // -------------------------------------------------------------
  Widget _buildOptimizationStep(BuildContext context, ThemeData theme) {
    final showOemStep = _oemGuide.needsOemBackgroundStep;
    final bool oemStepSatisfied =
        _oemVisited || (_batteryExempt && _oemGuide.batteryExemptCoversNeverSleep);
    final int totalSteps = showOemStep ? 3 : 2;
    final int completedSteps = (_notifGranted ? 1 : 0) +
        (_batteryExempt ? 1 : 0) +
        (showOemStep && oemStepSatisfied ? 1 : 0);
    final bool allCoreDone = _notifGranted && _batteryExempt;
    final bool allDone = allCoreDone && (!showOemStep || oemStepSatisfied);
    final double progress = (completedSteps / totalSteps).clamp(0.0, 1.0);

    return Padding(
      key: const ValueKey('step_optimization'),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact Header with Detected Brand & Progress
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: (allCoreDone ? AppTokens.positive : theme.colorScheme.primary)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(
                  allCoreDone ? Icons.verified_user_rounded : Icons.bolt_rounded,
                  color: allCoreDone ? AppTokens.positive : theme.colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isFa ? 'فعال‌سازی سریع هشدار ۲۴/۷' : 'Quick 24/7 Alert Setup',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_oemGuide.deviceLabel(isFa: _isFa)} · ${_isFa ? "$completedSteps از $totalSteps آماده" : "$completedSteps/$totalSteps ready"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(
                allCoreDone ? AppTokens.positive : theme.colorScheme.primary,
              ),
            ),
          ),

          const SizedBox(height: 10),
          Text(
            _isFa
                ? 'فقط با چند کلیک کوتاه، دریافت فوری هشدارها را حتی هنگام قفل بودن صفحه تضمین کنید:'
                : 'Just a few quick taps so live price alerts always arrive instantly even while locked:',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
            ),
          ),

          const SizedBox(height: 12),

          // Compact Actionable Checklist
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildQuickRow(
                    key: const Key('onboarding_step_notification'),
                    theme: theme,
                    icon: Icons.notifications_active_rounded,
                    title: _isFa ? '۱. مجوز اعلان‌ها' : '1. Allow Notifications',
                    subtitle: _isFa
                        ? 'نمایش هشدار قیمت و آژیر روی صفحه قفل'
                        : 'Show instant price alerts & alarms on lock screen',
                    isDone: _notifGranted,
                    actionLabel: _notifGranted
                        ? (_isFa ? 'فعال' : 'Done')
                        : (_isFa ? 'فعال‌سازی' : 'Allow'),
                    onTap: _requestNotification,
                  ),
                  const SizedBox(height: 8),
                  _buildQuickRow(
                    key: const Key('onboarding_step_battery'),
                    theme: theme,
                    icon: Icons.battery_charging_full_rounded,
                    title: _isFa ? '۲. بدون محدودیت باتری' : '2. Unrestricted Battery',
                    subtitle: _isFa
                        ? 'جلوگیری از قطع اینترنت پس‌زمینه هنگام قفل گوشی'
                        : 'Prevents Android Doze from delaying live alerts',
                    isDone: _batteryExempt,
                    actionLabel: _batteryExempt
                        ? (_isFa ? 'فعال' : 'Done')
                        : (_isFa ? 'تایید' : 'Allow'),
                    onTap: _requestBattery,
                  ),
                  if (showOemStep) ...[
                    const SizedBox(height: 8),
                    _buildQuickRow(
                      key: const Key('onboarding_step_autostart'),
                      theme: theme,
                      icon: Icons.power_settings_new_rounded,
                      title: _isFa
                          ? '۳. ${_oemGuide.autostartTitle(isFa: true)}'
                          : '3. ${_oemGuide.autostartTitle(isFa: false)}',
                      subtitle: _oemGuide.autostartInstruction(
                        isFa: _isFa,
                        batteryExempt: _batteryExempt,
                      ),
                      isDone: oemStepSatisfied,
                      actionLabel: _oemVisited
                          ? (_isFa ? 'باز شد' : 'Opened')
                          : (oemStepSatisfied
                              ? (_isFa ? 'آماده' : 'Covered')
                              : (_isFa ? 'باز کردن' : 'Open')),
                      onTap: _openOemAutostart,
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),
          Divider(height: 1, color: theme.dividerColor),
          const SizedBox(height: 12),

          // Primary CTA: either 1-tap Quick Enable (if core permissions missing) or Launch App
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              key: const Key('onboarding_primary_cta'),
              onPressed: _isQuickEnabling
                  ? null
                  : (allDone ? _handleProceedToApp : _runQuickEnableAll),
              icon: _isQuickEnabling
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      allDone ? Icons.check_circle_rounded : Icons.bolt_rounded,
                      size: 18,
                    ),
              label: Text(
                allDone
                    ? (_isFa ? 'همه‌چیز آماده است • ورود به برنامه' : 'All Set • Launch App')
                    : (!allCoreDone
                        ? (_isFa ? 'فعال‌سازی سریع مجوزها' : 'Quick Enable Permissions')
                        : (_isFa
                            ? _oemGuide.autostartButtonLabel(isFa: true)
                            : _oemGuide.autostartButtonLabel(isFa: false))),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              style: FilledButton.styleFrom(
                backgroundColor:
                    allDone ? AppTokens.positive : theme.colorScheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),

          const SizedBox(height: 6),

          // Secondary action: direct enter if core done, or gentle skip warning if not
          TextButton(
            key: const Key('onboarding_secondary_cta'),
            onPressed: allCoreDone
                ? _handleProceedToApp
                : () => _showSkipWarningDialog(context, theme),
            child: Text(
              allCoreDone
                  ? (_isFa ? 'ورود به برنامه' : 'Enter App')
                  : (_isFa ? 'فعلاً رد شو و وارد برنامه شو' : 'Skip for now & enter app'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: allCoreDone ? FontWeight.w700 : FontWeight.w500,
                color: allCoreDone
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface.withValues(alpha: 0.58),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickRow({
    Key? key,
    required ThemeData theme,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isDone,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: isDone
              ? AppTokens.positive.withValues(alpha: 0.07)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDone
                ? AppTokens.positive.withValues(alpha: 0.45)
                : theme.dividerColor,
            width: isDone ? 1.2 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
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
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 36,
              child: isDone
                  ? OutlinedButton(
                      onPressed: onTap,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTokens.positive,
                        side: BorderSide(color: AppTokens.positive.withValues(alpha: 0.45)),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      child: Text(
                        actionLabel,
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    )
                  : FilledButton.tonal(
                      onPressed: onTap,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      child: Text(
                        actionLabel,
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
