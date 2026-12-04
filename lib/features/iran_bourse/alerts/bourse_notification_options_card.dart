import 'package:flutter/material.dart';

import '../../../core/services/tts_service.dart';
import '../../../core/theme/tokens.dart';
import '../../settings/services/sound_manager.dart';
import '../localization/bourse_strings.dart';
import '../theme/bourse_text.dart';

/// Unified notification & alarm delivery card for Bourse alerts, matching the
/// compact Crypto & Global Stocks alert creation style:
/// - Single-row 4-button icon toggle bar (`صدا` / `لرزش` / `فلاش` / `گویا`).
/// - Conditional inline TTS voice test strip when voice announcer is enabled.
/// - Compact ringtone selector tile with instant play/stop audition & bottom-sheet picker.
///
/// Important: [SoundManager] is only touched on user tap (never inside [build] or [initState])
/// so headless widget tests run cleanly without platform audio plugins.
class BourseNotificationOptionsCard extends StatefulWidget {
  final String selectedSound;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final bool flashEnabled;
  final bool ttsEnabled;
  final bool breakThroughQuiet;
  final bool enabled;
  final bool collapsible;
  final bool initiallyExpanded;
  final ValueChanged<String> onSoundChanged;
  final ValueChanged<bool> onSoundEnabledChanged;
  final ValueChanged<bool> onVibrationEnabledChanged;
  final ValueChanged<bool> onFlashEnabledChanged;
  final ValueChanged<bool> onTtsEnabledChanged;
  final ValueChanged<bool>? onBreakThroughQuietChanged;

  const BourseNotificationOptionsCard({
    super.key,
    required this.selectedSound,
    required this.soundEnabled,
    required this.vibrationEnabled,
    required this.flashEnabled,
    required this.ttsEnabled,
    required this.onSoundChanged,
    required this.onSoundEnabledChanged,
    required this.onVibrationEnabledChanged,
    required this.onFlashEnabledChanged,
    required this.onTtsEnabledChanged,
    this.breakThroughQuiet = false,
    this.onBreakThroughQuietChanged,
    this.enabled = true,
    this.collapsible = false,
    this.initiallyExpanded = true,
  });

  @override
  State<BourseNotificationOptionsCard> createState() => _BourseNotificationOptionsCardState();
}

class _BourseNotificationOptionsCardState extends State<BourseNotificationOptionsCard> {
  String? _playingSoundId;
  late bool _expanded = widget.initiallyExpanded;

  @override
  void dispose() {
    if (_playingSoundId != null) {
      try {
        SoundManager().stop();
      } catch (_) {}
    }
    super.dispose();
  }

  AlarmSoundPreset get _currentSoundPreset => SoundManager.presets.firstWhere(
        (p) => p.id == widget.selectedSound,
        orElse: () => SoundManager.presets.first,
      );

  Future<void> _togglePreview(String soundId, [void Function(VoidCallback)? setModalState]) async {
    final wasPlaying = _playingSoundId == soundId;
    try {
      if (wasPlaying) {
        await SoundManager().stop();
      } else {
        await SoundManager().playPreset(soundId);
      }
    } catch (_) {
      // Ignore platform audio failures in headless test environments.
    }
    if (!mounted) return;
    final next = wasPlaying ? null : soundId;
    setState(() => _playingSoundId = next);
    setModalState?.call(() {});
  }

  Future<void> _stopPreview() async {
    if (_playingSoundId == null) return;
    try {
      await SoundManager().stop();
    } catch (_) {}
    if (mounted) {
      setState(() => _playingSoundId = null);
    }
  }

  void _openSoundPicker(BuildContext context) {
    if (!widget.enabled) return;
    final theme = Theme.of(context);
    final accent = BourseText.accentColor(context);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.music_note_rounded, size: 20, color: accent),
                          const SizedBox(width: 8),
                          Text(
                            BourseStrings.notifSelectSoundTitle,
                            style: BourseText.header(context),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: BourseText.mutedColor(context)),
                        onPressed: () {
                          _stopPreview();
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: SoundManager.presets.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: BourseText.borderColor(context)),
                      itemBuilder: (context, index) {
                        final preset = SoundManager.presets[index];
                        final isSelected = widget.selectedSound == preset.id;
                        final isPlaying = _playingSoundId == preset.id;

                        return InkWell(
                          key: Key('bourse_sound_option_${preset.id}'),
                          borderRadius: BorderRadius.circular(BourseText.inputRadius),
                          onTap: () {
                            widget.onSoundChanged(preset.id);
                            setModalState(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected ? accent.withValues(alpha: 0.1) : Colors.transparent,
                              borderRadius: BorderRadius.circular(BourseText.inputRadius),
                              border: isSelected ? Border.all(color: accent.withValues(alpha: 0.35)) : null,
                            ),
                            child: Row(
                              children: [
                                Text(preset.icon, style: const TextStyle(fontSize: 20)),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    preset.titleFa,
                                    style: BourseText.body(context).copyWith(
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                                    color: isPlaying ? AppTokens.negative : accent,
                                    size: 26,
                                  ),
                                  onPressed: () => _togglePreview(preset.id, setModalState),
                                ),
                                if (isSelected)
                                  Icon(Icons.check_circle_rounded, color: accent, size: 20),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(BourseText.inputRadius),
                      ),
                    ),
                    onPressed: () {
                      _stopPreview();
                      Navigator.pop(ctx);
                    },
                    child: const Text(BourseStrings.notifConfirmSound),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(_stopPreview);
  }

  String _summaryText(AlarmSoundPreset currentSound) {
    final parts = <String>[];
    if (widget.soundEnabled) {
      parts.add('${BourseStrings.notifSummarySound}: ${currentSound.titleFa}');
    }
    if (widget.vibrationEnabled) {
      parts.add(BourseStrings.notifSummaryVibrate);
    }
    if (!widget.soundEnabled && !widget.vibrationEnabled && !widget.flashEnabled && !widget.ttsEnabled) {
      parts.add(BourseStrings.notifSummarySilent);
    }
    if (widget.flashEnabled) parts.add('SOS');
    if (widget.ttsEnabled) parts.add('TTS');
    return parts.join(' · ');
  }

  Widget _buildCompactToggle({
    required BuildContext context,
    required Key key,
    required IconData icon,
    required String label,
    required bool active,
    required Color accent,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.14)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? accent : BourseText.borderColor(context),
              width: active ? 1.2 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: active ? accent : BourseText.secondaryColor(context),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: active ? FontWeight.bold : FontWeight.w500,
                    color: active ? accent : BourseText.secondaryColor(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = BourseText.accentColor(context);
    final currentSound = _currentSoundPreset;
    final isPlaying = _playingSoundId == currentSound.id;
    final showBody = !widget.collapsible || _expanded;

    return Material(
      key: const Key('bourse_form_notif_card'),
      color: BourseText.cardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BourseText.cardRadius),
        side: BorderSide(color: BourseText.borderColor(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.collapsible)
            InkWell(
              key: const Key('bourse_notif_expand'),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.notifications_active_outlined, size: 17, color: accent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            BourseStrings.alertSectionNotification,
                            style: BourseText.sectionLabel(context).copyWith(fontSize: 12.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _summaryText(currentSound),
                            key: const Key('bourse_notif_summary'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BourseText.caption(context),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _expanded ? BourseStrings.notifCollapse : BourseStrings.notifEdit,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: accent),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      _expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ],
                ),
              ),
            ),
          if (showBody)
            Padding(
              padding: widget.collapsible
                  ? const EdgeInsets.fromLTRB(14, 0, 14, 14)
                  : const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.collapsible) ...[
                    Row(
                      children: [
                        Icon(Icons.notifications_active_outlined, size: 17, color: accent),
                        const SizedBox(width: 6),
                        Text(
                          BourseStrings.alertSectionNotification,
                          style: BourseText.sectionLabel(context).copyWith(fontSize: 12.5),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ] else ...[
                    Divider(height: 1, color: BourseText.borderColor(context)),
                    const SizedBox(height: 10),
                  ],

                  // 1. Compact 4-Button Single-Row Icon Toggle Bar (exact match to Crypto & Global Stocks)
                  Row(
                    key: const Key('bourse_alert_toggles_bar'),
                    children: [
                      _buildCompactToggle(
                        context: context,
                        key: const Key('bourse_form_sound_enabled'),
                        icon: widget.soundEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                        label: BourseStrings.notifToggleSound,
                        active: widget.soundEnabled,
                        accent: accent,
                        onTap: widget.enabled
                            ? () => widget.onSoundEnabledChanged(!widget.soundEnabled)
                            : null,
                      ),
                      const SizedBox(width: 6),
                      _buildCompactToggle(
                        context: context,
                        key: const Key('bourse_form_vibration_enabled'),
                        icon: Icons.vibration_rounded,
                        label: BourseStrings.notifToggleVibrate,
                        active: widget.vibrationEnabled,
                        accent: accent,
                        onTap: widget.enabled
                            ? () => widget.onVibrationEnabledChanged(!widget.vibrationEnabled)
                            : null,
                      ),
                      const SizedBox(width: 6),
                      _buildCompactToggle(
                        context: context,
                        key: const Key('bourse_form_flash_enabled'),
                        icon: widget.flashEnabled ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                        label: BourseStrings.notifToggleFlash,
                        active: widget.flashEnabled,
                        accent: accent,
                        onTap: widget.enabled
                            ? () => widget.onFlashEnabledChanged(!widget.flashEnabled)
                            : null,
                      ),
                      const SizedBox(width: 6),
                      _buildCompactToggle(
                        context: context,
                        key: const Key('bourse_form_tts_enabled'),
                        icon: Icons.record_voice_over_rounded,
                        label: BourseStrings.notifToggleVoice,
                        active: widget.ttsEnabled,
                        accent: accent,
                        onTap: widget.enabled
                            ? () => widget.onTtsEnabledChanged(!widget.ttsEnabled)
                            : null,
                      ),
                    ],
                  ),

                  // 2. Conditional inline Voice Test strip (only visible when Voice/TTS is active)
                  if (widget.ttsEnabled) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: accent.withValues(alpha: 0.22)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.record_voice_over_rounded, size: 15, color: accent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              BourseStrings.notifTtsSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BourseText.caption(context).copyWith(fontSize: 10.5),
                            ),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            key: const Key('bourse_form_tts_test'),
                            onPressed: widget.enabled
                                ? () {
                                    try {
                                      TtsService.instance.testVoice();
                                    } catch (_) {}
                                  }
                                : null,
                            icon: const Icon(Icons.volume_up_rounded, size: 13),
                            label: const Text(BourseStrings.notifTtsTest, style: TextStyle(fontSize: 10.5)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 2b. Important alert switch (breaks through scheduled Quiet Hours only)
                  if (widget.onBreakThroughQuietChanged != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('bourse_form_break_through_quiet_tile'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: widget.breakThroughQuiet
                            ? accent.withValues(alpha: 0.08)
                            : BourseText.borderColor(context).withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: widget.breakThroughQuiet
                              ? accent.withValues(alpha: 0.35)
                              : BourseText.borderColor(context),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.priority_high_rounded,
                            size: 16,
                            color: widget.breakThroughQuiet
                                ? accent
                                : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'هشدار مهم',
                                  style: BourseText.caption(context).copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Theme.of(context).colorScheme.onSurface,
                                  ),
                                ),
                                Text(
                                  'در ساعت سکوت برنامه‌ریزی‌شده نیز با صدا پخش شود (حالت سکوت دستی را دور نمی‌زند)',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: BourseText.caption(context).copyWith(fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            key: const Key('bourse_form_break_through_quiet_switch'),
                            value: widget.breakThroughQuiet,
                            onChanged: widget.enabled
                                ? widget.onBreakThroughQuietChanged
                                : null,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 3. Compact Ringtone Selector Tile (exact match to Crypto & Global Stocks)
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: widget.soundEnabled ? 1.0 : 0.45,
                    child: InkWell(
                      key: const Key('bourse_form_sound_picker'),
                      onTap: (widget.enabled && widget.soundEnabled) ? () => _openSoundPicker(context) : null,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: widget.soundEnabled
                                ? accent.withValues(alpha: 0.28)
                                : BourseText.borderColor(context),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(currentSound.icon, style: const TextStyle(fontSize: 15)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    BourseStrings.notifSoundTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: accent,
                                    ),
                                  ),
                                  Text(
                                    widget.soundEnabled ? currentSound.titleFa : BourseStrings.notifSoundMuted,
                                    key: const Key('bourse_form_sound_name'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: BourseText.body(context).copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (widget.soundEnabled)
                              IconButton(
                                key: const Key('bourse_form_sound_preview'),
                                padding: const EdgeInsets.all(4),
                                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                icon: Icon(
                                  isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_filled_rounded,
                                  color: isPlaying ? AppTokens.negative : accent,
                                  size: 22,
                                ),
                                onPressed: widget.enabled ? () => _togglePreview(currentSound.id) : null,
                              ),
                            Icon(
                              Icons.chevron_left_rounded,
                              size: 18,
                              color: BourseText.secondaryColor(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
