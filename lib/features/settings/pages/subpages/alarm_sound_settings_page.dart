import 'package:flutter/material.dart';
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

/// Dedicated sub-page for Alarm Sound, Volume, Global Master Switches, Quiet Hours, and Audio/Voice Tests.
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
    String currentSoundId,
    String lang,
  ) {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(lang);

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Directionality(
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
                      child: Row(
                        children: [
                          Icon(Icons.music_note_rounded, size: 20, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              AppStrings.get('select_alarm_sound', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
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
                        Navigator.pop(ctx);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: SoundManager.presets.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                    itemBuilder: (context, index) {
                      final preset = SoundManager.presets[index];
                      final isSelected = settingsService.settings.soundName == preset.id;
                      final isPlaying = SoundManager().isSoundPlaying(preset.id);
                      final title = preset.getTitle(lang);

                      return InkWell(
                        onTap: () async {
                          await SoundManager().playPreset(preset.id, volume: settingsService.settings.alarmVolume);
                          await settingsService.setSoundName(preset.id);
                          if (ctx.mounted) {
                            setModalState(() {});
                          }
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? theme.colorScheme.primary.withValues(alpha: 0.1)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: isSelected
                                ? Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.35))
                                : null,
                          ),
                          child: Row(
                            children: [
                              Text(preset.icon, style: const TextStyle(fontSize: 22)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: isSelected ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                                  color: isPlaying ? AppTokens.negative : theme.colorScheme.primary,
                                  size: 28,
                                ),
                                onPressed: () async {
                                  if (isPlaying) {
                                    await SoundManager().stop();
                                  } else {
                                    await SoundManager().playPreset(
                                      preset.id,
                                      volume: settingsService.settings.alarmVolume,
                                    );
                                  }
                                  if (ctx.mounted) setModalState(() {});
                                },
                              ),
                              if (isSelected)
                                Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary, size: 22),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      SoundManager().stop();
                      Navigator.pop(ctx);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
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
        ),
      ),
    ).whenComplete(() {
      SoundManager().stop();
      if (mounted) setState(() {});
    });
  }

  Future<void> _testAlarm(BuildContext context, String lang) async {
    final notifService = context.read<NotificationService>();
    final settingsService = context.read<SettingsService>();
    final theme = Theme.of(context);

    await notifService.requestPermissions();
    await notifService.showCriticalAlert(
      id: 99999,
      title: '🟢 BTC/USDT +3.52% \$87,420.00 ▲',
      body: '📝 ${AppStrings.get('test_alert_body', lang)}',
      soundName: settingsService.settings.soundName,
      volume: settingsService.settings.alarmVolume,
      soundEnabled: settingsService.settings.soundEnabled,
      vibrationEnabled: settingsService.settings.vibrationEnabled,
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

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    final theme = Theme.of(context);

    final currentPreset = SoundManager.presets.firstWhere(
      (p) => p.id == settings.soundName,
      orElse: () => SoundManager.presets.first,
    );
    final soundTitle = currentPreset.getTitle(lang);
    final isPlaying = SoundManager().isSoundPlaying(currentPreset.id);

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
                  InkWell(
                    onTap: () => _showSoundPicker(context, settingsService, settings.soundName, lang),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.24)),
                      ),
                      child: Row(
                        children: [
                          Text(currentPreset.icon, style: const TextStyle(fontSize: 22)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  AppStrings.get('selected_sound_label', lang),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  soundTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                              color: isPlaying ? AppTokens.negative : theme.colorScheme.primary,
                              size: 28,
                            ),
                            onPressed: () async {
                              if (isPlaying) {
                                await SoundManager().stop();
                              } else {
                                await SoundManager().playPreset(
                                  currentPreset.id,
                                  volume: settings.alarmVolume,
                                );
                              }
                              if (mounted) setState(() {});
                            },
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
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
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.volume_up_rounded, size: 18, color: theme.colorScheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            AppStrings.get('alarm_volume_label', lang),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${(settings.alarmVolume * 100).toInt()}%',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: theme.colorScheme.primary,
                      thumbColor: theme.colorScheme.primary,
                      inactiveTrackColor: theme.dividerColor,
                      trackHeight: 4,
                    ),
                    child: Slider(
                      value: settings.alarmVolume,
                      min: 0.1,
                      max: 1.0,
                      divisions: 9,
                      onChanged: (val) => settingsService.setAlarmVolume(val),
                    ),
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
                  onPressed: () => _testAlarm(context, lang),
                  icon: const Icon(Icons.notifications_active_rounded, size: 16),
                  label: Text(
                    AppStrings.get('test_sound_button', lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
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
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
