import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/device_health_service.dart';
import 'package:bitcoin_checker/core/utils/oem_reliability_guide.dart';

Future<List<String>> _captureHealthLogs(Future<void> Function() action) async {
  final captured = <String>[];
  final previous = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null && message.contains('[health] heartbeat')) {
      captured.add(message);
    }
  };
  try {
    await action();
  } finally {
    debugPrint = previous;
  }
  return captured;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceHealthService', () {
    setUp(() {
      DeviceHealthService.postOverride = null;
      DeviceHealthService.getOverride = null;
    });

    tearDown(() {
      DeviceHealthService.postOverride = null;
      DeviceHealthService.getOverride = null;
    });

    test('sendHeartbeat constructs and sends device health payload', () async {
      Map<String, dynamic>? capturedPayload;

      DeviceHealthService.postOverride = (payload) async {
        capturedPayload = payload;
        return true;
      };

      final ok = await DeviceHealthService.sendHeartbeat(userId: 'trader_test_1');
      expect(ok, isTrue);
      expect(capturedPayload, isNotNull);
      expect(capturedPayload!['user_id'], 'trader_test_1');
      expect(capturedPayload!['app_version'], '3.6.1');
      expect(capturedPayload!.containsKey('ts_ms'), isTrue);
      expect(capturedPayload!.containsKey('notifications_enabled'), isTrue);
      expect(capturedPayload!.containsKey('battery_unrestricted'), isTrue);
      expect(capturedPayload!.containsKey('fgs_running'), isTrue);
    });

    test('sendHeartbeat returns false without calling network when userId is blank', () async {
      var called = false;
      DeviceHealthService.postOverride = (payload) async {
        called = true;
        return true;
      };

      final ok = await DeviceHealthService.sendHeartbeat(userId: '   ');
      expect(ok, isFalse);
      expect(called, isFalse);
    });

    test('getDeviceHealth returns map when user health exists', () async {
      DeviceHealthService.getOverride = (uid) async {
        return {
          'status': 'ok',
          'data': {
            'user_id': uid,
            'fcm_token_tail': 'abcdef',
            'battery_unrestricted': true,
          },
          'age_seconds': 120,
        };
      };

      final res = await DeviceHealthService.getDeviceHealth(userId: 'trader_test_1');
      expect(res, isNotNull);
      expect(res!['status'], 'ok');
      expect(res['age_seconds'], 120);
      expect(res['data']['fcm_token_tail'], 'abcdef');
    });

    test('getDeviceHealth returns null for blank userId without calling network', () async {
      var called = false;
      DeviceHealthService.getOverride = (uid) async {
        called = true;
        return {'status': 'ok'};
      };

      final res = await DeviceHealthService.getDeviceHealth(userId: '   ');
      expect(res, isNull);
      expect(called, isFalse);
    });

    test('isSilent flags devices with heartbeat older than 45 minutes', () {
      expect(DeviceHealthService.isSilent(null), isFalse);
      expect(DeviceHealthService.isSilent(0), isFalse);
      expect(DeviceHealthService.isSilent(2699), isFalse); // 44m 59s
      expect(DeviceHealthService.isSilent(2700), isFalse); // exactly 45m
      expect(DeviceHealthService.isSilent(2701), isTrue);  // 45m 1s -> silent!
      expect(DeviceHealthService.isSilent(3600), isTrue);  // 60m -> silent!
    });

    test('NR2: sendHeartbeatDetailed logs one line per success/failure outcome', () async {
      // 1. Success
      DeviceHealthService.postOverride = (_) async => true;
      late HeartbeatSendResult okRes;
      final okLogs = await _captureHealthLogs(() async {
        okRes = await DeviceHealthService.sendHeartbeatDetailed(userId: 'u_ok');
      });
      expect(okRes.ok, isTrue);
      expect(okRes.statusCode, 200);
      expect(okLogs.length, 1);
      expect(okLogs.single, contains('heartbeat OK status=200'));

      // 2. Missing userId
      late HeartbeatSendResult noUserRes;
      final noUserLogs = await _captureHealthLogs(() async {
        noUserRes = await DeviceHealthService.sendHeartbeatDetailed(userId: '  ');
      });
      expect(noUserRes.ok, isFalse);
      expect(noUserRes.errorReasonKey, 'nh_hb_err_no_user');
      expect(noUserLogs.length, 1);
      expect(noUserLogs.single, contains('heartbeat FAIL missing_user_id'));

      // 3. Rejected (false)
      DeviceHealthService.postOverride = (_) async => false;
      late HeartbeatSendResult failRes;
      final failLogs = await _captureHealthLogs(() async {
        failRes = await DeviceHealthService.sendHeartbeatDetailed(userId: 'u_fail');
      });
      expect(failRes.ok, isFalse);
      expect(failRes.errorReasonKey, 'nh_hb_err_unknown');
      expect(failLogs.length, 1);
      expect(failLogs.single, contains('heartbeat FAIL rejected'));

      // 4. Timeout
      DeviceHealthService.postOverride = (_) async => throw TimeoutException('slow');
      late HeartbeatSendResult timeoutRes;
      final timeoutLogs = await _captureHealthLogs(() async {
        timeoutRes = await DeviceHealthService.sendHeartbeatDetailed(userId: 'u_to');
      });
      expect(timeoutRes.ok, isFalse);
      expect(timeoutRes.errorReasonKey, 'nh_hb_err_timeout');
      expect(timeoutLogs.length, 1);
      expect(timeoutLogs.single, contains('heartbeat FAIL timeout'));

      // 5. Network / unexpected exception
      DeviceHealthService.postOverride = (_) async => throw Exception('offline');
      late HeartbeatSendResult netRes;
      final netLogs = await _captureHealthLogs(() async {
        netRes = await DeviceHealthService.sendHeartbeatDetailed(userId: 'u_net');
      });
      expect(netRes.ok, isFalse);
      expect(netRes.errorReasonKey, 'nh_hb_err_network');
      expect(netLogs.length, 1);
      expect(netLogs.single, contains('heartbeat FAIL'));
    });

    test('NR2: formatHeartbeatFeedback localizes idle/sending/success/failed in fa & en', () {
      final ts = DateTime(2026, 12, 22, 9, 5);
      for (final lang in const ['fa', 'en']) {
        expect(
          DeviceHealthService.formatHeartbeatFeedback(
            status: HeartbeatSendStatus.idle,
            lang: lang,
          ),
          isEmpty,
        );
        expect(
          DeviceHealthService.formatHeartbeatFeedback(
            status: HeartbeatSendStatus.sending,
            lang: lang,
          ),
          AppStrings.get('nh_hb_sending', lang),
        );
        final okText = DeviceHealthService.formatHeartbeatFeedback(
          status: HeartbeatSendStatus.success,
          lang: lang,
          result: HeartbeatSendResult(ok: true, timestamp: ts, statusCode: 200),
        );
        expect(okText, contains('09:05'));
        expect(okText.contains('{time}'), isFalse);

        final serverFail = DeviceHealthService.formatHeartbeatFeedback(
          status: HeartbeatSendStatus.failed,
          lang: lang,
          result: HeartbeatSendResult(
            ok: false,
            timestamp: ts,
            statusCode: 503,
            errorReasonKey: 'nh_hb_err_server',
          ),
        );
        expect(serverFail, contains('503'));
        expect(serverFail.contains('{code}'), isFalse);
        expect(serverFail.contains('{reason}'), isFalse);

        final timeoutFail = DeviceHealthService.formatHeartbeatFeedback(
          status: HeartbeatSendStatus.failed,
          lang: lang,
          result: HeartbeatSendResult(
            ok: false,
            timestamp: ts,
            errorReasonKey: 'nh_hb_err_timeout',
          ),
        );
        expect(timeoutFail, contains(AppStrings.get('nh_hb_err_timeout', lang)));
      }
    });

    test('NR2: parseLastBackgroundWakeup picks latest fcm/heartbeat/ack entry', () {
      expect(DeviceHealthService.parseLastBackgroundWakeup(''), isNull);
      const sample = '''
[2026-12-22T08:00:00.000] [fcm] [fcm.bg] handler entered messageId=m1
[2026-12-22T08:15:00.000] [ui] [health] heartbeat FAIL timeout
[2026-12-22T08:30:00.000] [fcm] [alert.ack] acked delivery_id=d1 source=fcm sent=1
[2026-12-22T08:45:00.000] [service] [health] heartbeat OK status=200
[2026-12-22T09:00:00.000] [ui] [other] unrelated log
''';
      final wakeup = DeviceHealthService.parseLastBackgroundWakeup(sample);
      expect(wakeup, isNotNull);
      expect(wakeup!.hour, 8);
      expect(wakeup.minute, 45);

      final serverTime = DeviceHealthService.parseLastHeartbeatTime({
        'data': {
          'received_at': DateTime(2026, 12, 22, 9, 10).millisecondsSinceEpoch ~/ 1000,
        },
      });
      expect(
        DeviceHealthService.latestWakeupTime(wakeup, serverTime),
        equals(serverTime),
      );
    });

    test('NR2: batteryGuideKeyForOem maps Xiaomi, OPPO, Samsung and generic fallback', () {
      expect(DeviceHealthService.batteryGuideKeyForOem(OemFamily.xiaomi), 'nh_battery_guide_xiaomi');
      expect(DeviceHealthService.batteryGuideKeyForOem(OemFamily.oppo), 'nh_battery_guide_oppo');
      expect(DeviceHealthService.batteryGuideKeyForOem(OemFamily.samsung), 'nh_battery_guide_samsung');
      expect(DeviceHealthService.batteryGuideKeyForOem(OemFamily.stock), 'nh_battery_guide_generic');
    });
  });
}
