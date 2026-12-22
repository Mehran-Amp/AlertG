import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:permission_handler/permission_handler.dart';

import '../localization/app_strings.dart';
import '../utils/oem_reliability_guide.dart';
import 'fcm_notification_service.dart';
import 'server_alert_service.dart';
import 'service_logger.dart';

/// UI feedback state for the manual "Send heartbeat" action (NR2).
enum HeartbeatSendStatus { idle, sending, success, failed }

/// Detailed outcome of a [DeviceHealthService.sendHeartbeatDetailed] call (NR2).
class HeartbeatSendResult {
  final bool ok;
  final DateTime timestamp;
  final int? statusCode;
  final String? errorReasonKey;

  const HeartbeatSendResult({
    required this.ok,
    required this.timestamp,
    this.statusCode,
    this.errorReasonKey,
  });
}

/// Periodic device health indicators reporter (Phase 3A-2).
/// Runs from the service isolate and reports notification, battery,
/// and foreground service state to the server every 15 minutes.
class DeviceHealthService {
  @visibleForTesting
  static Future<bool> Function(Map<String, dynamic> payload)? postOverride;

  @visibleForTesting
  static Future<Map<String, dynamic>?> Function(String userId)? getOverride;

  static const String appVersion = '3.6.1';

  static final RegExp _logTsRe = RegExp(r'^\[([^\]]+)\]');

  /// Determines if a device heartbeat is considered silent (> 45 minutes old)
  /// as defined by Phase 3A-3 rules.
  static bool isSilent(int? ageSeconds) {
    if (ageSeconds == null) return false;
    return ageSeconds > 45 * 60;
  }

  /// Parses the most recent background wakeup timestamp from `service_log.txt` (NR2).
  /// Recognizes FCM background entry, successful heartbeats, and confirmed ACKs.
  static DateTime? parseLastBackgroundWakeup(String logContent) {
    if (logContent.trim().isEmpty) return null;
    DateTime? latest;
    for (final line in LineSplitter.split(logContent)) {
      if (!line.contains('[fcm.bg] handler entered') &&
          !line.contains('[health] heartbeat OK') &&
          !line.contains('[alert.ack] acked')) {
        continue;
      }
      final match = _logTsRe.firstMatch(line.trim());
      if (match == null) continue;
      final parsed = DateTime.tryParse(match.group(1)!);
      if (parsed == null) continue;
      final local = parsed.toLocal();
      if (latest == null || local.isAfter(latest)) {
        latest = local;
      }
    }
    return latest;
  }

  /// Extracts the server-recorded heartbeat timestamp (`received_at` or `received_at_iso`).
  static DateTime? parseLastHeartbeatTime(Map<String, dynamic>? healthRecord) {
    if (healthRecord == null) return null;
    final data = healthRecord['data'];
    if (data is! Map) return null;
    final rawEpoch = data['received_at'];
    if (rawEpoch is num && rawEpoch.isFinite && rawEpoch > 0) {
      return DateTime.fromMillisecondsSinceEpoch(
        rawEpoch.round() * 1000,
        isUtc: true,
      ).toLocal();
    }
    final rawIso = data['received_at_iso'];
    if (rawIso is String && rawIso.trim().isNotEmpty) {
      return DateTime.tryParse(rawIso.trim())?.toLocal();
    }
    return null;
  }

  /// Returns whichever timestamp is newer between local service log and server heartbeat.
  static DateTime? latestWakeupTime(DateTime? fromLog, DateTime? fromServer) {
    if (fromLog == null) return fromServer;
    if (fromServer == null) return fromLog;
    return fromServer.isAfter(fromLog) ? fromServer : fromLog;
  }

  /// Localization key for the OEM-specific battery guide card (NR2).
  static String batteryGuideKeyForOem(OemFamily family) {
    switch (family) {
      case OemFamily.xiaomi:
        return 'nh_battery_guide_xiaomi';
      case OemFamily.oppo:
        return 'nh_battery_guide_oppo';
      case OemFamily.samsung:
        return 'nh_battery_guide_samsung';
      default:
        return 'nh_battery_guide_generic';
    }
  }

  /// Formats a [DateTime] as zero-padded `HH:mm`.
  static String formatClockTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Formats localized feedback text for the manual "Send heartbeat" button (NR2).
  static String formatHeartbeatFeedback({
    required HeartbeatSendStatus status,
    required String lang,
    HeartbeatSendResult? result,
  }) {
    switch (status) {
      case HeartbeatSendStatus.idle:
        return '';
      case HeartbeatSendStatus.sending:
        return AppStrings.get('nh_hb_sending', lang);
      case HeartbeatSendStatus.success:
        final dt = result?.timestamp ?? DateTime.now();
        return AppStrings.tr('nh_hb_success', lang, {'time': formatClockTime(dt)});
      case HeartbeatSendStatus.failed:
        final key = result?.errorReasonKey ?? 'nh_hb_err_unknown';
        final String reason;
        if (key == 'nh_hb_err_server') {
          if (result?.statusCode != null) {
            reason = AppStrings.tr('nh_hb_err_server', lang, {
              'code': '${result!.statusCode}',
            });
          } else {
            reason = AppStrings.get('nh_hb_err_unknown', lang);
          }
        } else {
          reason = AppStrings.get(key, lang);
        }
        return AppStrings.tr('nh_hb_failed', lang, {'reason': reason});
    }
  }

  /// Retrieves the latest device health record for a user from the server.
  /// Returns null if not found (404) or on network failure.
  static Future<Map<String, dynamic>?> getDeviceHealth({String? userId}) async {
    try {
      final uid = (userId ?? '').trim();
      if (uid.isEmpty) {
        return null;
      }

      final override = getOverride;
      if (override != null) {
        return await override(uid);
      }

      final res = await ServerAlertService.get('/api/device/health/$uid');
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic> && decoded['status'] == 'ok') {
          return decoded;
        }
      }
      return null;
    } catch (e, st) {
      await ServiceLogger.logError('health.getDeviceHealth', e, st);
      return null;
    }
  }

  /// Sends a single heartbeat with current device indicators and returns a
  /// structured [HeartbeatSendResult] (NR2). Always writes exactly one summary
  /// line (`[health] heartbeat OK ...` or `[health] heartbeat FAIL ...`) to
  /// `service_log.txt`.
  static Future<HeartbeatSendResult> sendHeartbeatDetailed({
    String? userId,
    bool? fgsRunning,
  }) async {
    final now = DateTime.now();
    try {
      final uid = (userId ?? '').trim();
      if (uid.isEmpty) {
        await ServiceLogger.log('health', 'heartbeat FAIL missing_user_id');
        return HeartbeatSendResult(
          ok: false,
          timestamp: now,
          errorReasonKey: 'nh_hb_err_no_user',
        );
      }

      String? fcmTail;
      try {
        final token = FCMNotificationService.currentToken;
        if (token != null && token.trim().isNotEmpty) {
          final trimmed = token.trim();
          fcmTail = trimmed.length > 6 ? trimmed.substring(trimmed.length - 6) : trimmed;
        }
      } catch (e, st) {
        await ServiceLogger.logError('health.fcmTail', e, st);
      }

      bool? notificationsEnabled;
      try {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          notificationsEnabled = await Permission.notification.status.isGranted;
        }
      } catch (e, st) {
        await ServiceLogger.logError('health.notificationsPermission', e, st);
      }

      bool? batteryUnrestricted;
      try {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          batteryUnrestricted = await Permission.ignoreBatteryOptimizations.status.isGranted;
        }
      } catch (e, st) {
        await ServiceLogger.logError('health.batteryPermission', e, st);
      }

      // DEV-1: use the caller-provided value when present; only the UI
      // isolate queries FlutterBackgroundService().isRunning().
      bool? effectiveFgsRunning = fgsRunning;
      if (effectiveFgsRunning == null && !kIsWeb) {
        try {
          effectiveFgsRunning = await FlutterBackgroundService().isRunning();
        } catch (e, st) {
          await ServiceLogger.logError('health.fgsRunning', e, st);
        }
      }

      final payload = <String, dynamic>{
        'user_id': uid,
        'fcm_token_tail': fcmTail,
        'app_version': appVersion,
        'notifications_enabled': notificationsEnabled,
        'battery_unrestricted': batteryUnrestricted,
        'fgs_running': effectiveFgsRunning,
        'ts_ms': now.millisecondsSinceEpoch,
      };

      final override = postOverride;
      if (override != null) {
        final ok = await override(payload);
        final ts = DateTime.now();
        if (ok) {
          await ServiceLogger.log('health', 'heartbeat OK status=200');
          return HeartbeatSendResult(ok: true, timestamp: ts, statusCode: 200);
        }
        await ServiceLogger.log('health', 'heartbeat FAIL rejected');
        return HeartbeatSendResult(
          ok: false,
          timestamp: ts,
          errorReasonKey: 'nh_hb_err_unknown',
        );
      }

      final res = await ServerAlertService.post('/api/device/heartbeat', body: payload);
      final ts = DateTime.now();
      final ok = res.statusCode == 200;
      if (ok) {
        await ServiceLogger.log('health', 'heartbeat OK status=200');
        return HeartbeatSendResult(ok: true, timestamp: ts, statusCode: 200);
      }
      await ServiceLogger.log('health', 'heartbeat FAIL status=${res.statusCode}');
      return HeartbeatSendResult(
        ok: false,
        timestamp: ts,
        statusCode: res.statusCode,
        errorReasonKey: 'nh_hb_err_server',
      );
    } on TimeoutException {
      await ServiceLogger.log('health', 'heartbeat FAIL timeout');
      return HeartbeatSendResult(
        ok: false,
        timestamp: DateTime.now(),
        errorReasonKey: 'nh_hb_err_timeout',
      );
    } catch (e) {
      await ServiceLogger.log('health', 'heartbeat FAIL ${e.runtimeType}');
      return HeartbeatSendResult(
        ok: false,
        timestamp: DateTime.now(),
        errorReasonKey: 'nh_hb_err_network',
      );
    }
  }

  /// Sends a single heartbeat with current device indicators.
  /// If an indicator cannot be determined, it sends null (do not guess).
  ///
  /// DEV-1: [fgsRunning] is optional. When the caller knows the foreground
  /// service state (the service isolate passes `true`), it is used directly
  /// and `FlutterBackgroundService().isRunning()` is NOT called. Only the UI
  /// isolate (fgsRunning == null) falls back to isRunning().
  static Future<bool> sendHeartbeat({String? userId, bool? fgsRunning}) async {
    final result = await sendHeartbeatDetailed(userId: userId, fgsRunning: fgsRunning);
    return result.ok;
  }
}