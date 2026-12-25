import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/tts_service.dart';
import '../../../../core/theme/tokens.dart';
import '../../../notifications/services/notification_service.dart';
import '../../models/app_settings.dart';
import '../../services/settings_service.dart';
import '../../services/sound_manager.dart';
import '../../utils/quiet_hours.dart';
import '../../widgets/settings_group_widgets.dart';

/// Dedicated sub-page for Alarm Sound (Phone Tones, Custom Sounds, App Presets),
/// Global Master Switches, Quiet Hours, and Audio/Voice Tests.
/// Loudness strictly follows the phone's own alarm volume setting.
class AlarmSoundSettingsPage extends StatefulWidget {
  /// Optional override for [showTimePicker] used in widget tests.
  final Future<TimeOfDay?> Function(BuildContext context, TimeOfDay initialTime)?
      timePickerOverride;

  const AlarmSoundSettingsPage({super.key, this.timePickerOverride});

  @override
  State<AlarmSoundSettingsPage> createState() => _AlarmSoundSettingsPageState();
}

class _AlarmSoundSettingsPageState extends State<AlarmSoundSettingsPage> {
  static const List<String> _dayKeys = [
    'quiet_day_mon',
    'quiet_day_tue',
    'quiet_day_wed',
    'quiet_day_thu',
    'quiet_day_fri',
    'quiet_day_sat',
    'quiet_day_sun',
  ];

  @override
  void dispose() {
    SoundManager().stop();
    super.dispose();
  }

  Future<void> _pickQuietTime({
    required BuildContext context,
    required SettingsService settingsService,
    required bool isStart,
    required int currentMinutes,
  }) async {
    final safe = currentMinutes.clamp(0, 1439).toInt();
    final initial = TimeOfDay(hour: safe ~/ 60, minute: safe % 60);
    final picker = widget.timePickerOverride;
    final picked = picker != null
        ? await picker(context, initial)
        : await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;
    final minutes = picked.hour * 60 + picked.minute;
    if (isStart) {
      await settingsService.setQuietStartMinutes(minutes);
    } else {
      await settingsService.setQuietEndMinutes(minutes);
    }
  }

  Widget _buildQuietHoursSection(
    BuildContext context,
    SettingsService settingsService,
    AppSettings settings,
    ThemeData theme,
    String lang,
    bool isFa,
  ) {
    final useFaDigits = settings.usePersianPriceDigits;
    final startLabel = formatQuietMinutes(
      settings.quietStartMinutes,
      persianDigits: useFaDigits,
    );
    final endLabel = formatQuietMinutes(
      settings.quietEndMinutes,
      persianDigits: useFaDigits,
    );
    final dayOrder = isFa
        ? const [
            DateTime.saturday,
            DateTime.sunday,
            DateTime.monday,
            DateTime.tuesday,
            DateTime.wednesday,
            DateTime.thursday,
            DateTime.friday,
          ]
        : const [
            DateTime.monday,
            DateTime.tuesday,
            DateTime.wednesday,
            DateTime.thursday,
            DateTime.friday,
            DateTime.saturday,
            DateTime.sunday,
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSectionTitle(
          title: AppStrings.get('quiet_hours_section_title', lang),
        ),
        SettingsCardGroup(
          children: [
            SettingsSwitchRow(
              key: const Key('quiet_hours_enable_row'),
              switchKey: const Key('quiet_hours_enable_switch'),
              icon: Icons.bedtime_rounded,
              iconColor: theme.colorScheme.primary,
              title: AppStrings.get('quiet_hours_enable_title', lang),
              subtitle: AppStrings.get('quiet_hours_enable_desc', lang),
              value: settings.quietHoursEnabled,
              onChanged: (val) => settingsService.setQuietHoursEnabled(val),
            ),
            if (settings.quietHoursEnabled)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            key: const Key('quiet_hours_start_btn'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _pickQuietTime(
                              context: context,
                              settingsService: settingsService,
                              isStart: true,
                              currentMinutes: settings.quietStartMinutes,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary
                                    .withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.primary
                                      .withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    AppStrings.get(
                                      'quiet_hours_start_label',
                                      lang,
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.schedule_rounded,
                                        size: 16,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        startLabel,
                                        key: const Key(
                                          'quiet_hours_start_text',
                                        ),
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            key: const Key('quiet_hours_end_btn'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _pickQuietTime(
                              context: context,
                              settingsService: settingsService,
                              isStart: false,
                              currentMinutes: settings.quietEndMinutes,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary
                                    .withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.primary
                                      .withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    AppStrings.get(
                                      'quiet_hours_end_label',
                                      lang,
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.wb_sunny_outlined,
                                        size: 16,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        endLabel,
                                        key: const Key('quiet_hours_end_text'),
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      AppStrings.get('quiet_hours_days_label', lang),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface
                            .withValues(alpha: 0.68),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final weekday in dayOrder)
                          FilterChip(
                            key: Key('quiet_day_chip_$weekday'),
                            label: Text(
                              AppStrings.get(_dayKeys[weekday - 1], lang),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isQuietDayEnabled(
                                  settings.quietDaysMask,
                                  weekday,
                                )
                                    ? theme.colorScheme.onPrimary
                                    : theme.colorScheme.onSurface,
                              ),
                            ),
                            selected: isQuietDayEnabled(
                              settings.quietDaysMask,
                              weekday,
                            ),
                            showCheckmark: false,
                            selectedColor: theme.colorScheme.primary,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onSelected: (_) =>
                                settingsService.toggleQuietDay(weekday),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
          child: Text(
            AppStrings.get('quiet_hours_telegram_note', lang),
            key: const Key('quiet_hours_telegram_note'),
            style: TextStyle(
              fontSize: 11,
              height: 1.4,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.56),
            ),
          ),
        ),
      ],
    );
  }

  void _showSoundPicker(
    BuildContext context,
    SettingsService settingsService,
    String lang, {
    required bool isUpward,
    int initialTabIndex = 0,
  }) {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: _SoundPickerSheet(
          settingsService: settingsService,
          lang: lang,
          isUpward: isUpward,
          initialTabIndex: initialTabIndex,
        ),
      ),
    ).whenComplete(() {
      SoundManager().stop();
      if (mounted) setState(() {});
    });
  }

  Future<void> _testAlarm(
    BuildContext context,
    String lang, {
    required bool isUpward,
  }) async {
    final notifService = context.read<NotificationService>();
    final settingsService = context.read<SettingsService>();
    final theme = Theme.of(context);
    final settings = settingsService.settings;

    await notifService.requestPermissions();
    await notifService.showCriticalAlert(
      id: isUpward ? 99999 : 99998,
      title: isUpward
          ? '🟢 BTC/USDT +3.52% \$87,420.00 ▲'
          : '🔴 BTC/USDT -3.52% \$81,420.00 ▼',
      body: '📝 ${AppStrings.get('test_alert_body', lang)}',
      soundName: settings.resolveTrendSound(isUpward: isUpward),
      volume: 1.0,
      soundEnabled: settings.soundEnabled,
      vibrationEnabled: settings.vibrationEnabled,
      respectSilentMode: false,
    );

    if (context.mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.get('test_alert_body', lang)),
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Widget _buildTrendSoundCard({
    required BuildContext context,
    required Key cardKey,
    required Key playBtnKey,
    required bool isUpward,
    required String label,
    required String soundId,
    required String soundTitle,
    required String soundIcon,
    required Color accentColor,
    required SettingsService settingsService,
    required ThemeData theme,
    required String lang,
  }) {
    final isPlaying = SoundManager().isSoundPlaying(soundId);
    final initialTab = SoundManager.isCustomSound(soundId)
        ? 1
        : (SoundManager.isSystemSound(soundId) ? 0 : 2);

    return InkWell(
      key: cardKey,
      onTap: () => _showSoundPicker(
        context,
        settingsService,
        lang,
        isUpward: isUpward,
        initialTabIndex: initialTab,
      ),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accentColor.withValues(alpha: 0.28)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(
                isUpward
                    ? Icons.trending_up_rounded
                    : Icons.trending_down_rounded,
                color: accentColor,
                size: 21,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: accentColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(soundIcon, style: const TextStyle(fontSize: 14)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          soundTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              key: playBtnKey,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                isPlaying
                    ? Icons.stop_circle_rounded
                    : Icons.play_circle_filled_rounded,
                color: isPlaying ? AppTokens.negative : accentColor,
                size: 27,
              ),
              onPressed: () async {
                if (isPlaying) {
                  await SoundManager().stop();
                } else {
                  await SoundManager().playPreset(soundId);
                }
                if (mounted) setState(() {});
              },
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                AppStrings.get('change_sound_btn', lang),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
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

    final upSoundId = settings.resolveTrendSound(isUpward: true);
    final upSoundTitle = SoundManager.resolveSoundTitle(
      upSoundId,
      lang,
      savedDisplayName: settings.soundUpDisplayName,
      customSounds: settings.customSounds,
    );
    final upSoundIcon = SoundManager.resolveSoundIcon(upSoundId);

    final downSoundId = settings.resolveTrendSound(isUpward: false);
    final downSoundTitle = SoundManager.resolveSoundTitle(
      downSoundId,
      lang,
      savedDisplayName: settings.soundDownDisplayName,
      customSounds: settings.customSounds,
    );
    final downSoundIcon = SoundManager.resolveSoundIcon(downSoundId);

    return SettingsSubPageScaffold(
      title: AppStrings.get('sound_page_title', lang),
      lang: lang,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          SettingsSectionTitle(title: AppStrings.get('settings_ringtone_section', lang)),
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
                  _buildTrendSoundCard(
                    context: context,
                    cardKey: const Key('sound_up_card'),
                    playBtnKey: const Key('sound_up_play_btn'),
                    isUpward: true,
                    label: AppStrings.get('sound_trend_up_title', lang),
                    soundId: upSoundId,
                    soundTitle: upSoundTitle,
                    soundIcon: upSoundIcon,
                    accentColor: AppTokens.positive,
                    settingsService: settingsService,
                    theme: theme,
                    lang: lang,
                  ),
                  const SizedBox(height: 10),
                  _buildTrendSoundCard(
                    context: context,
                    cardKey: const Key('sound_down_card'),
                    playBtnKey: const Key('sound_down_play_btn'),
                    isUpward: false,
                    label: AppStrings.get('sound_trend_down_title', lang),
                    soundId: downSoundId,
                    soundTitle: downSoundTitle,
                    soundIcon: downSoundIcon,
                    accentColor: AppTokens.negative,
                    settingsService: settingsService,
                    theme: theme,
                    lang: lang,
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      AppStrings.get('sound_global_override_hint', lang),
                      key: const Key('sound_global_override_hint'),
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('sound_quick_phone_btn'),
                          onPressed: () => _showSoundPicker(
                            context,
                            settingsService,
                            lang,
                            isUpward: true,
                            initialTabIndex: 0,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.phone_android_rounded, size: 15),
                          label: Text(
                            AppStrings.get('sound_tab_phone', lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('sound_quick_custom_btn'),
                          onPressed: () => _showSoundPicker(
                            context,
                            settingsService,
                            lang,
                            isUpward: true,
                            initialTabIndex: 1,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.library_music_rounded, size: 15),
                          label: Text(
                            '${AppStrings.get('sound_tab_custom', lang)} (${settings.customSounds.length}/${SoundManager.kMaxCustomSounds})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.volume_up_outlined,
                        size: 16,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          AppStrings.get('sound_follows_device_volume', lang),
                          key: const Key('sound_follows_device_volume_note'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                          ),
                        ),
                      ),
                      TextButton(
                        key: const Key('sound_open_device_volume_btn'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => SoundManager().openSystemSoundSettings(),
                        child: Text(
                          AppStrings.get('sound_open_device_volume_btn', lang),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),
          SettingsSectionTitle(title: AppStrings.get('settings_master_switches_section', lang)),
          SettingsCardGroup(
            children: [
              SettingsSwitchRow(
                icon: Icons.vibration_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('vibrate_alert', lang),
                subtitle: AppStrings.get('vibrate_phone_label', lang),
                value: settings.vibrationEnabled,
                onChanged: (val) => settingsService.toggleVibration(val),
              ),
              SettingsSwitchRow(
                icon: Icons.volume_up_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('sound_alert', lang),
                subtitle: AppStrings.get('play_sound_label', lang),
                value: settings.soundEnabled,
                onChanged: (val) => settingsService.toggleSound(val),
              ),
              SettingsSwitchRow(
                icon: Icons.record_voice_over_rounded,
                iconColor: theme.colorScheme.primary,
                title: AppStrings.get('tts_voice_title', lang),
                subtitle: AppStrings.get('tts_voice_desc', lang),
                value: settings.ttsEnabled,
                onChanged: (val) => settingsService.toggleTts(val),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(
              isFa
                  ? 'با خاموش کردن هر کلید، آن مورد برای تمام آلارم‌ها متوقف شده و با روشن کردن مجدد، وضعیت قبلی هر آلارم بازیابی می‌شود.'
                  : 'Disabling a master switch mutes it across all alerts; re-enabling restores each alert\'s previous state.',
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.56),
              ),
            ),
          ),

          const SizedBox(height: 20),
          _buildQuietHoursSection(
            context,
            settingsService,
            settings,
            theme,
            lang,
            isFa,
          ),

          const SizedBox(height: 20),
          SettingsSectionTitle(title: AppStrings.get('settings_test_playback_section', lang)),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('sound_test_up_btn'),
                  onPressed: () => _testAlarm(context, lang, isUpward: true),
                  icon: const Icon(Icons.trending_up_rounded, size: 16),
                  label: Text(
                    AppStrings.get('sound_test_up_btn', lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTokens.positive,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('sound_test_down_btn'),
                  onPressed: () => _testAlarm(context, lang, isUpward: false),
                  icon: const Icon(Icons.trending_down_rounded, size: 16),
                  label: Text(
                    AppStrings.get('sound_test_down_btn', lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTokens.negative,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                await TtsService.instance.testVoice();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isFa
                            ? 'پخش گفتار صوتی: Bitcoin 87,420 dollars'
                            : 'Speaking voice announcement: Bitcoin 87,420 dollars',
                      ),
                      backgroundColor: theme.colorScheme.surfaceContainerHighest,
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.record_voice_over_rounded, size: 16),
              label: Text(
                AppStrings.get('tts_test_button', lang),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.primary,
                side: BorderSide(color: theme.colorScheme.primary),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SoundPickerSheet extends StatefulWidget {
  final SettingsService settingsService;
  final String lang;
  final bool isUpward;
  final int initialTabIndex;

  const _SoundPickerSheet({
    required this.settingsService,
    required this.lang,
    required this.isUpward,
    required this.initialTabIndex,
  });

  @override
  State<_SoundPickerSheet> createState() => _SoundPickerSheetState();
}

class _SoundPickerSheetState extends State<_SoundPickerSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  List<DeviceRingtone> _deviceRingtones = const [];
  bool _loadingRingtones = true;
  bool _isPickingCustom = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _loadRingtones();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadRingtones() async {
    final tones = await SoundManager().getDeviceRingtones();
    if (!mounted) return;
    setState(() {
      _deviceRingtones = tones;
      _loadingRingtones = false;
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTokens.negative : null,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _addCustomSound() async {
    final lang = widget.lang;
    final current = widget.settingsService.settings.customSounds;
    if (current.length >= SoundManager.kMaxCustomSounds) {
      _showSnack(AppStrings.get('sound_custom_limit_reached', lang), isError: true);
      return;
    }

    setState(() => _isPickingCustom = true);
    try {
      final picked = await SoundManager().pickCustomSound();
      if (picked == null) return;
      final added = await widget.settingsService.addCustomSound(
        picked,
        maxCount: SoundManager.kMaxCustomSounds,
        applyToUpward: widget.isUpward,
      );
      if (added) {
        _showSnack(AppStrings.get('sound_custom_added_snack', lang));
        await SoundManager().playPreset(picked.id);
      } else {
        await SoundManager().deleteCustomSoundFile(picked.path);
        _showSnack(AppStrings.get('sound_custom_limit_reached', lang), isError: true);
      }
      if (mounted) setState(() {});
    } on PlatformException catch (e) {
      if (e.code == 'FILE_TOO_LARGE') {
        _showSnack(AppStrings.get('sound_custom_too_large', lang), isError: true);
      } else {
        _showSnack(AppStrings.get('sound_custom_invalid', lang), isError: true);
      }
    } catch (_) {
      _showSnack(AppStrings.get('sound_custom_invalid', lang), isError: true);
    } finally {
      if (mounted) setState(() => _isPickingCustom = false);
    }
  }

  Future<void> _renameCustomSound(CustomAlarmSound sound) async {
    final controller = TextEditingController(text: sound.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text(AppStrings.get('sound_custom_rename_title', widget.lang)),
        content: TextField(
          controller: controller,
          maxLength: 40,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx),
            child: Text(MaterialLocalizations.of(dlgCtx).cancelButtonLabel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dlgCtx, controller.text.trim()),
            child: Text(MaterialLocalizations.of(dlgCtx).okButtonLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newName != null && newName.isNotEmpty) {
      await widget.settingsService.renameCustomSound(sound.id, newName);
      if (mounted) setState(() {});
    }
  }

  Future<void> _deleteCustomSound(CustomAlarmSound sound) async {
    await SoundManager().stop();
    await widget.settingsService.removeCustomSound(sound.id);
    await SoundManager().deleteCustomSoundFile(sound.path);
    _showSnack(AppStrings.get('sound_custom_deleted_snack', widget.lang));
    if (mounted) setState(() {});
  }

  String _ringtoneTypeLabel(String type) {
    switch (type) {
      case 'alarm':
        return AppStrings.get('sound_phone_type_alarm', widget.lang);
      case 'notification':
        return AppStrings.get('sound_phone_type_notification', widget.lang);
      default:
        return AppStrings.get('sound_phone_type_ringtone', widget.lang);
    }
  }

  Widget _buildSoundRow({
    required ThemeData theme,
    required String icon,
    required String title,
    String? subtitle,
    required String soundId,
    required bool isSelected,
    String? displayNameForSave,
    Widget? extraActions,
  }) {
    final accent = widget.isUpward ? AppTokens.positive : AppTokens.negative;
    final isPlaying = SoundManager().isSoundPlaying(soundId);
    return InkWell(
      onTap: () async {
        await widget.settingsService.setTrendSound(
          isUpward: widget.isUpward,
          soundId: soundId,
          displayName: displayNameForSave,
        );
        if (mounted) setState(() {});
        await SoundManager().playPreset(soundId);
        if (mounted) setState(() {});
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: isSelected
              ? Border.all(color: accent.withValues(alpha: 0.35))
              : null,
        ),
        child: Row(
          children: [
            Text(icon, style: const TextStyle(fontSize: 21)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                color: isPlaying ? AppTokens.negative : theme.colorScheme.primary,
                size: 26,
              ),
              onPressed: () async {
                if (isPlaying) {
                  await SoundManager().stop();
                } else {
                  await SoundManager().playPreset(soundId);
                }
                if (mounted) setState(() {});
              },
            ),
            if (extraActions != null) extraActions,
            if (isSelected)
              Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneTonesTab(ThemeData theme, String selectedSoundId) {
    if (_loadingRingtones) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (_deviceRingtones.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            AppStrings.get('sound_phone_empty', widget.lang),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              fontSize: 13,
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: _deviceRingtones.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
      itemBuilder: (context, index) {
        final tone = _deviceRingtones[index];
        return _buildSoundRow(
          theme: theme,
          icon: tone.icon,
          title: tone.title,
          subtitle: _ringtoneTypeLabel(tone.type),
          soundId: tone.soundId,
          displayNameForSave: tone.title,
          isSelected: selectedSoundId == tone.soundId,
        );
      },
    );
  }

  Widget _buildCustomSoundsTab(ThemeData theme, AppSettings settings) {
    final items = settings.customSounds;
    final canAddMore = items.length < SoundManager.kMaxCustomSounds;

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStrings.get('sound_custom_hint', widget.lang),
                style: TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                key: const Key('sound_add_custom_btn'),
                onPressed: _isPickingCustom
                    ? null
                    : () {
                        if (!canAddMore) {
                          _showSnack(
                            AppStrings.get('sound_custom_limit_reached', widget.lang),
                            isError: true,
                          );
                          return;
                        }
                        _addCustomSound();
                      },
                icon: _isPickingCustom
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.add_rounded, size: 18),
                label: Text(
                  '${AppStrings.get('sound_custom_add_btn', widget.lang)} (${items.length}/${SoundManager.kMaxCustomSounds})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(
                    AppStrings.get('sound_custom_empty', widget.lang),
                    style: TextStyle(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      fontSize: 13,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                  itemBuilder: (context, index) {
                    final sound = items[index];
                    final kb = (sound.sizeBytes / 1024).round();
                    final sizeLabel = kb >= 1024
                        ? '${(sound.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                        : '${kb > 0 ? kb : 1} KB';
                    return _buildSoundRow(
                      theme: theme,
                      icon: '🎵',
                      title: sound.name,
                      subtitle: sizeLabel,
                      soundId: sound.id,
                      displayNameForSave: sound.name,
                      isSelected: settings.resolveTrendSound(isUpward: widget.isUpward) == sound.id,
                      extraActions: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                            ),
                            onPressed: () => _renameCustomSound(sound),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: AppTokens.negative,
                            ),
                            onPressed: () => _deleteCustomSound(sound),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAppPresetsTab(ThemeData theme, String selectedSoundId) {
    return ListView.separated(
      itemCount: SoundManager.presets.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
      itemBuilder: (context, index) {
        final preset = SoundManager.presets[index];
        return _buildSoundRow(
          theme: theme,
          icon: preset.icon,
          title: preset.getTitle(widget.lang),
          soundId: preset.id,
          displayNameForSave: null,
          isSelected: selectedSoundId == preset.id,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lang = widget.lang;
    final settings = widget.settingsService.settings;
    final activeSoundId = settings.resolveTrendSound(isUpward: widget.isUpward);
    final accent = widget.isUpward ? AppTokens.positive : AppTokens.negative;
    final sheetTitle = AppStrings.get(
      widget.isUpward ? 'sound_trend_up_title' : 'sound_trend_down_title',
      lang,
    );

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        widget.isUpward
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        size: 21,
                        color: accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sheetTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                  onPressed: () {
                    SoundManager().stop();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            TabBar(
              controller: _tabController,
              key: const Key('sound_picker_tabs'),
              indicatorColor: accent,
              labelColor: accent,
              labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              unselectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              tabs: [
                Tab(text: AppStrings.get('sound_tab_phone', lang)),
                Tab(text: AppStrings.get('sound_tab_custom', lang)),
                Tab(text: AppStrings.get('sound_tab_app', lang)),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildPhoneTonesTab(theme, activeSoundId),
                  _buildCustomSoundsTab(theme, settings),
                  _buildAppPresetsTab(theme, activeSoundId),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  SoundManager().stop();
                  Navigator.pop(context);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: Text(
                  AppStrings.get('confirm_sound_btn', lang),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
