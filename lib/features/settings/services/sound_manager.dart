import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/localization/app_strings.dart';
import '../models/app_settings.dart';

class AlarmSoundPreset {
  final String id;
  final String titleFa;
  final String titleEn;
  final String icon;
  final int baseFreq;
  final int secondaryFreq;
  final double durationSec;

  const AlarmSoundPreset({
    required this.id,
    required this.titleFa,
    required this.titleEn,
    required this.icon,
    required this.baseFreq,
    required this.secondaryFreq,
    this.durationSec = 2.5,
  });

  String getTitle(String lang) {
    return AppStrings.get('sound_${id}_title', lang);
  }
}

class DeviceRingtone {
  final String uri;
  final String title;
  final String type; // 'alarm' | 'notification' | 'ringtone'

  const DeviceRingtone({
    required this.uri,
    required this.title,
    required this.type,
  });

  String get soundId => 'system:$uri';

  String get icon {
    switch (type) {
      case 'alarm':
        return '⏰';
      case 'notification':
        return '🔔';
      default:
        return '📱';
    }
  }
}

/// High-Performance Audio Engine for Market Alerts.
/// Supports built-in presets, device ringtones (`system:<uri>`), and user-imported
/// custom audio files (`custom:<path>`). Loudness always follows device alarm volume.
class SoundManager {
  static final SoundManager _instance = SoundManager._internal();
  factory SoundManager() => _instance;
  SoundManager._internal();

  static const MethodChannel _nativeChannel =
      MethodChannel('com.faridamp.anipricealert/app_lifecycle');

  static const int kMaxCustomSounds = 5;
  static const int kMaxCustomSoundBytes = 3 * 1024 * 1024; // 3 MB

  AudioPlayer? _playerInstance;
  AudioPlayer get _player => _playerInstance ??= AudioPlayer();
  bool _isPlaying = false;
  String? _currentlyPlayingId;
  Timer? _nativePreviewTimer;

  static const List<AlarmSoundPreset> presets = [
    AlarmSoundPreset(
      id: 'alarm_siren',
      titleFa: '🚨 آژیر اضطراری نوسان (Siren)',
      titleEn: 'Emergency Market Siren',
      icon: '🚨',
      baseFreq: 880,
      secondaryFreq: 1760,
      durationSec: 3.0,
    ),
    AlarmSoundPreset(
      id: 'radar_pulse',
      titleFa: '📡 پالس رادار و تارگت (Radar)',
      titleEn: 'Radar Target Pulse',
      icon: '📡',
      baseFreq: 1200,
      secondaryFreq: 600,
      durationSec: 2.5,
    ),
    AlarmSoundPreset(
      id: 'cyber_chime',
      titleFa: '⚡ چایم سایبری بایننس (Cyber)',
      titleEn: 'Cyber Trading Chime',
      icon: '⚡',
      baseFreq: 1046,
      secondaryFreq: 1318,
      durationSec: 2.0,
    ),
    AlarmSoundPreset(
      id: 'crystal_ping',
      titleFa: '💎 پینگ کریستالی شفاف (Crystal)',
      titleEn: 'Crystal Clear Ping',
      icon: '💎',
      baseFreq: 1568,
      secondaryFreq: 2093,
      durationSec: 1.8,
    ),
    AlarmSoundPreset(
      id: 'bullish_rise',
      titleFa: '📈 صعود شارپ و بولیش (Ascend)',
      titleEn: 'Bullish Price Surge',
      icon: '📈',
      baseFreq: 523,
      secondaryFreq: 1046,
      durationSec: 2.5,
    ),
    AlarmSoundPreset(
      id: 'coin_drop',
      titleFa: '🪙 صدای تراکنش و سکه (Coin)',
      titleEn: 'Digital Coin Drop',
      icon: '🪙',
      baseFreq: 1400,
      secondaryFreq: 1800,
      durationSec: 1.5,
    ),
    AlarmSoundPreset(
      id: 'alert_horn',
      titleFa: '🎺 شیپور اعلام خطر (Horn)',
      titleEn: 'Market Alert Horn',
      icon: '🎺',
      baseFreq: 440,
      secondaryFreq: 660,
      durationSec: 3.0,
    ),
    AlarmSoundPreset(
      id: 'classic_bell',
      titleFa: '⏰ زنگ کلاسیک وال‌استریت (Bell)',
      titleEn: 'Wall Street Bell',
      icon: '⏰',
      baseFreq: 784,
      secondaryFreq: 988,
      durationSec: 2.0,
    ),
  ];

  static bool isSystemSound(String soundId) => soundId.startsWith('system:');
  static bool isCustomSound(String soundId) => soundId.startsWith('custom:');

  /// Preserves `system:` URIs and `custom:` file paths verbatim while normalizing raw preset names.
  static String normalizeSoundId(String? rawSound) {
    final trimmed = (rawSound ?? '').trim();
    if (trimmed.isEmpty) return 'alarm_siren';
    if (isSystemSound(trimmed) || isCustomSound(trimmed)) {
      return trimmed;
    }
    return trimmed.replaceAll('.wav', '').replaceAll('.mp3', '').toLowerCase();
  }

  static String resolveSoundTitle(
    String soundId,
    String lang, {
    String? savedDisplayName,
    List<CustomAlarmSound> customSounds = const [],
  }) {
    if (isCustomSound(soundId)) {
      for (final c in customSounds) {
        if (c.id == soundId) return c.name;
      }
      if (savedDisplayName != null && savedDisplayName.trim().isNotEmpty) {
        return savedDisplayName.trim();
      }
      return AppStrings.get('sound_custom_fallback_title', lang);
    }
    if (isSystemSound(soundId)) {
      if (savedDisplayName != null && savedDisplayName.trim().isNotEmpty) {
        return savedDisplayName.trim();
      }
      return AppStrings.get('sound_system_fallback_title', lang);
    }
    final preset = presets.firstWhere(
      (p) => p.id == soundId,
      orElse: () => presets.first,
    );
    return preset.getTitle(lang);
  }

  static String resolveSoundIcon(String soundId) {
    if (isCustomSound(soundId)) return '🎵';
    if (isSystemSound(soundId)) return '📱';
    final preset = presets.firstWhere(
      (p) => p.id == soundId,
      orElse: () => presets.first,
    );
    return preset.icon;
  }

  bool isSoundPlaying(String id) => _isPlaying && _currentlyPlayingId == id;

  /// Lists device alarm, notification, and ringtone entries via Android RingtoneManager.
  Future<List<DeviceRingtone>> getDeviceRingtones() async {
    try {
      final raw = await _nativeChannel.invokeMethod<List<dynamic>>('getDeviceRingtones');
      if (raw == null) return const [];
      final out = <DeviceRingtone>[];
      for (final item in raw) {
        if (item is Map) {
          final uri = item['uri']?.toString() ?? '';
          final title = item['title']?.toString() ?? '';
          final type = item['type']?.toString() ?? 'alarm';
          if (uri.isNotEmpty && title.isNotEmpty) {
            out.add(DeviceRingtone(uri: uri, title: title, type: type));
          }
        }
      }
      return out;
    } catch (e) {
      debugPrint('getDeviceRingtones note: $e');
      return const [];
    }
  }

  /// Opens Android ACTION_OPEN_DOCUMENT for audio files, copies the selected file
  /// safely into internal app storage, and returns the resulting [CustomAlarmSound].
  /// Throws a [PlatformException] with codes `FILE_TOO_LARGE` / `INVALID_AUDIO` on rejection.
  Future<CustomAlarmSound?> pickCustomSound() async {
    final res = await _nativeChannel.invokeMethod<Map<dynamic, dynamic>>('pickCustomSound');
    if (res == null) return null;
    final map = Map<String, dynamic>.from(res);
    final sound = CustomAlarmSound.fromJson(map);
    if (sound.path.isEmpty) return null;
    return sound;
  }

  Future<bool> deleteCustomSoundFile(String soundIdOrPath) async {
    try {
      final ok = await _nativeChannel.invokeMethod<bool>('deleteCustomSound', {
        'path': soundIdOrPath,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openSystemSoundSettings() async {
    try {
      final ok = await _nativeChannel.invokeMethod<bool>('openSoundSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Plays any preset, device ringtone (`system:`), or custom audio (`custom:`)
  /// using the device's own alarm volume setting (1.0 internal stream multiplier).
  Future<void> playPreset(String soundId, {double volume = 1.0, bool loop = false}) async {
    try {
      await stop();
      await HapticFeedback.mediumImpact();

      // Route device ringtones and custom imported files through the native
      // STREAM_ALARM MediaPlayer so content:// URIs and internal files work identically
      // to real triggered alarms.
      if (isSystemSound(soundId) || isCustomSound(soundId)) {
        _isPlaying = true;
        _currentlyPlayingId = soundId;
        await _nativeChannel.invokeMethod('playAlarm', {
          'sound': soundId,
          'vibrate': false,
          'soundEnabled': true,
          'volume': 1.0,
        });
        _nativePreviewTimer = Timer(const Duration(seconds: 20), () {
          if (_currentlyPlayingId == soundId) {
            _isPlaying = false;
            _currentlyPlayingId = null;
          }
        });
        return;
      }

      final preset = presets.firstWhere(
        (p) => p.id == soundId,
        orElse: () => presets.first,
      );

      // Configure AudioContext for direct alarm speaker routing
      await _player.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: true,
          stayAwake: true,
          contentType: AndroidContentType.music,
          usageType: AndroidUsageType.alarm,
          audioFocus: AndroidAudioFocus.gainTransientExclusive,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {
            AVAudioSessionOptions.duckOthers,
          },
        ),
      ));

      // Always 1.0 so loudness strictly follows the device's own alarm volume.
      await _player.setVolume(1.0);
      await _player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release);

      _isPlaying = true;
      _currentlyPlayingId = soundId;

      try {
        await _player.play(AssetSource('sounds/${preset.id}.wav'));
      } catch (assetErr) {
        debugPrint('Asset playback error: $assetErr, trying file synthesis...');
        final tempDir = await getTemporaryDirectory();
        final soundFile = File('${tempDir.path}/anipricealert_${preset.id}.wav');
        if (!await soundFile.exists()) {
          final wavBytes = _generateWavBytes(
            freq1: preset.baseFreq,
            freq2: preset.secondaryFreq,
            durationSeconds: preset.durationSec,
          );
          await soundFile.writeAsBytes(wavBytes, flush: true);
        }
        await _player.play(DeviceFileSource(soundFile.path));
      }

      _player.onPlayerComplete.listen((_) {
        _isPlaying = false;
        _currentlyPlayingId = null;
      });
    } catch (e) {
      debugPrint('Error in SoundManager: $e');
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
      _isPlaying = false;
      _currentlyPlayingId = null;
    }
  }

  Future<void> stop() async {
    _nativePreviewTimer?.cancel();
    _nativePreviewTimer = null;
    if (_currentlyPlayingId != null &&
        (isSystemSound(_currentlyPlayingId!) || isCustomSound(_currentlyPlayingId!))) {
      try {
        await _nativeChannel.invokeMethod('stopAlarm');
      } catch (_) {}
    }
    try {
      await _playerInstance?.stop();
    } catch (_) {}
    _isPlaying = false;
    _currentlyPlayingId = null;
  }

  /// Generates pristine CD-Quality (44.1kHz 16-bit Mono) WAV PCM Audio Buffer
  static Uint8List _generateWavBytes({
    required int freq1,
    required int freq2,
    required double durationSeconds,
    int sampleRate = 44100,
  }) {
    final numSamples = (durationSeconds * sampleRate).toInt();
    final dataSize = numSamples * 2;
    final fileSize = 44 + dataSize;

    final buffer = ByteData(fileSize);

    // RIFF chunk descriptor
    buffer.setUint8(0, 0x52); // 'R'
    buffer.setUint8(1, 0x49); // 'I'
    buffer.setUint8(2, 0x46); // 'F'
    buffer.setUint8(3, 0x46); // 'F'
    buffer.setUint32(4, fileSize - 8, Endian.little);
    buffer.setUint8(8, 0x57); // 'W'
    buffer.setUint8(9, 0x41); // 'A'
    buffer.setUint8(10, 0x56); // 'V'
    buffer.setUint8(11, 0x45); // 'E'

    // 'fmt ' subchunk
    buffer.setUint8(12, 0x66); // 'f'
    buffer.setUint8(13, 0x6D); // 'm'
    buffer.setUint8(14, 0x74); // 't'
    buffer.setUint8(15, 0x20); // ' '
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little);
    buffer.setUint16(22, 1, Endian.little);
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little);
    buffer.setUint16(32, 2, Endian.little);
    buffer.setUint16(34, 16, Endian.little);

    // 'data' subchunk
    buffer.setUint8(36, 0x64); // 'd'
    buffer.setUint8(37, 0x61); // 'a'
    buffer.setUint8(38, 0x74); // 't'
    buffer.setUint8(39, 0x61); // 'a'
    buffer.setUint32(40, dataSize, Endian.little);

    int offset = 44;
    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final currentFreq = ((t * 5).toInt() % 2 == 0) ? freq1 : freq2;
      final wave = (sin(2 * pi * currentFreq * t) + 0.3 * sin(4 * pi * currentFreq * t)) / 1.3;
      final pulsePhase = (t * 5) - (t * 5).floor();
      final env = (sin(pi * pulsePhase)).clamp(0.0, 1.0);
      final sample = (wave * 30000 * env).toInt().clamp(-32768, 32767);
      buffer.setInt16(offset, sample, Endian.little);
      offset += 2;
    }

    return buffer.buffer.asUint8List();
  }
}
