import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitcoin_checker/core/services/delivery_ack_service.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';

Future<List<String>> _captureAckLogs(Future<void> Function() action) async {
  final captured = <String>[];
  final previous = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null && message.contains('[alert.ack]')) {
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

  group('DeliveryAckService', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ack_test_');
      DeliveryAckService.baseDirOverride = tmp;
      DeliveryAckService.postOverride = null;
      DeliveryAckService.timeoutOverride = null;
    });

    tearDown(() {
      try { tmp.deleteSync(recursive: true); } catch (_) {}
      DeliveryAckService.baseDirOverride = null;
      DeliveryAckService.postOverride = null;
      DeliveryAckService.timeoutOverride = null;
    });

    test('enqueueAck writes one file per deliveryId', () async {
      await DeliveryAckService.enqueueAck('abc-123');
      final f = File('${tmp.path}/acks/abc-123.json');
      expect(f.existsSync(), isTrue);
      final parsed = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect(parsed['delivery_id'], 'abc-123');
      expect(parsed['shown'], isTrue);
    });

    test('flush removes file on successful POST', () async {
      var called = 0;
      DeliveryAckService.postOverride = (id) async { called++; return true; };
      await DeliveryAckService.enqueueAck('abc-1');
      await DeliveryAckService.enqueueAck('abc-2');
      await DeliveryAckService.flush();
      expect(called, 2);
      expect(File('${tmp.path}/acks/abc-1.json').existsSync(), isFalse);
      expect(File('${tmp.path}/acks/abc-2.json').existsSync(), isFalse);
    });

    test('flush keeps file on failed POST', () async {
      DeliveryAckService.postOverride = (id) async => false;
      await DeliveryAckService.enqueueAck('abc-3');
      await DeliveryAckService.flush();
      expect(File('${tmp.path}/acks/abc-3.json').existsSync(), isTrue);
    });

    test('flush is single-flight', () async {
      var concurrent = 0;
      var maxConcurrent = 0;
      DeliveryAckService.postOverride = (id) async {
        concurrent++;
        if (concurrent > maxConcurrent) maxConcurrent = concurrent;
        await Future.delayed(const Duration(milliseconds: 20));
        concurrent--;
        return true;
      };
      await DeliveryAckService.enqueueAck('abc-sf');
      final f1 = DeliveryAckService.flush();
      final f2 = DeliveryAckService.flush();
      await Future.wait([f1, f2]);
      expect(maxConcurrent, 1, reason: 'flush must be single-flight');
    });

    test('flush gracefully handles unexpected post exceptions', () async {
      DeliveryAckService.postOverride = (id) async => throw Exception('network down');
      await DeliveryAckService.enqueueAck('abc-err');
      expect(() async => await DeliveryAckService.flush(), returnsNormally);
      expect(File('${tmp.path}/acks/abc-err.json').existsSync(), isTrue);
    });

    test('NR1: shared ackTimeout defaults to 8 seconds', () {
      expect(DeliveryAckService.ackTimeout, const Duration(seconds: 8));
      expect(DeliveryAckService.effectiveTimeout, const Duration(seconds: 8));
    });

    test('NR1: flush returns accurate counts and timedOut flag', () async {
      DeliveryAckService.postOverride = (_) async => true;
      await DeliveryAckService.enqueueAck('res-ok-1');
      await DeliveryAckService.enqueueAck('res-ok-2');
      final okResult = await DeliveryAckService.flush();
      expect(okResult.sent, 2);
      expect(okResult.remaining, 0);
      expect(okResult.timedOut, isFalse);
      expect(okResult.allSent, isTrue);

      DeliveryAckService.postOverride = (_) async => false;
      await DeliveryAckService.enqueueAck('res-fail');
      final failResult = await DeliveryAckService.flush();
      expect(failResult.sent, 0);
      expect(failResult.remaining, 1);
      expect(failResult.timedOut, isFalse);
      expect(failResult.allSent, isFalse);
      expect(File('${tmp.path}/acks/res-fail.json').existsSync(), isTrue);
      File('${tmp.path}/acks/res-fail.json').deleteSync();

      DeliveryAckService.postOverride = (_) async => throw TimeoutException('slow');
      await DeliveryAckService.enqueueAck('res-to');
      final toResult = await DeliveryAckService.flush();
      expect(toResult.sent, 0);
      expect(toResult.remaining, 1);
      expect(toResult.timedOut, isTrue);
      expect(toResult.allSent, isFalse);
      expect(File('${tmp.path}/acks/res-to.json').existsSync(), isTrue);
    });

    test('NR1 (a): successful flush logs acked and removes file', () async {
      DeliveryAckService.postOverride = (_) async => true;
      late DeliveryAckFlushResult result;
      final logs = await _captureAckLogs(() async {
        result = await FCMNotificationService.enqueueFlushAndLogAck(
          'nr1-ok',
          source: 'fcm',
        );
      });
      expect(result.allSent, isTrue);
      expect(result.sent, 1);
      expect(result.remaining, 0);
      expect(result.timedOut, isFalse);
      expect(logs.any((l) => l.contains('[alert.ack] acked delivery_id=nr1-ok')), isTrue);
      expect(logs.any((l) => l.contains('ack.timeout') || l.contains('ack.deferred')), isFalse);
      expect(File('${tmp.path}/acks/nr1-ok.json').existsSync(), isFalse);
    });

    test('NR1 (b1): TimeoutException logs ack.timeout, never acked, and keeps file', () async {
      DeliveryAckService.postOverride = (_) async => throw TimeoutException('ack timed out');
      late DeliveryAckFlushResult result;
      final logs = await _captureAckLogs(() async {
        result = await FCMNotificationService.enqueueFlushAndLogAck(
          'nr1-to',
          source: 'fcm',
        );
      });
      expect(result.timedOut, isTrue);
      expect(result.allSent, isFalse);
      expect(result.sent, 0);
      expect(result.remaining, 1);
      expect(logs.any((l) => l.contains('[alert.ack] ack.timeout delivery_id=nr1-to')), isTrue);
      expect(logs.any((l) => l.contains('[alert.ack] acked')), isFalse);
      expect(File('${tmp.path}/acks/nr1-to.json').existsSync(), isTrue);
    });

    test('NR1 (b2): slow flush exceeding timeout logs ack.timeout, never acked, and keeps file', () async {
      DeliveryAckService.timeoutOverride = const Duration(milliseconds: 50);
      final gate = Completer<bool>();
      DeliveryAckService.postOverride = (_) => gate.future;
      try {
        late DeliveryAckFlushResult result;
        final logs = await _captureAckLogs(() async {
          result = await FCMNotificationService.enqueueFlushAndLogAck(
            'nr1-slow',
            source: 'fcm',
          );
        });
        expect(result.timedOut, isTrue);
        expect(result.allSent, isFalse);
        expect(logs.any((l) => l.contains('[alert.ack] ack.timeout delivery_id=nr1-slow')), isTrue);
        expect(logs.any((l) => l.contains('[alert.ack] acked')), isFalse);
        expect(File('${tmp.path}/acks/nr1-slow.json').existsSync(), isTrue);
      } finally {
        if (!gate.isCompleted) gate.complete(false);
        await DeliveryAckService.flush();
      }
      expect(File('${tmp.path}/acks/nr1-slow.json').existsSync(), isTrue);
    });

    test('NR1 (c): network error logs ack.deferred, never acked, and keeps file', () async {
      DeliveryAckService.postOverride = (_) async => throw Exception('socket closed');
      late DeliveryAckFlushResult result;
      final logs = await _captureAckLogs(() async {
        result = await FCMNotificationService.enqueueFlushAndLogAck(
          'nr1-err',
          source: 'fcm',
        );
      });
      expect(result.timedOut, isFalse);
      expect(result.allSent, isFalse);
      expect(result.sent, 0);
      expect(result.remaining, 1);
      expect(logs.any((l) => l.contains('[alert.ack] ack.deferred delivery_id=nr1-err')), isTrue);
      expect(logs.any((l) => l.contains('[alert.ack] acked')), isFalse);
      expect(logs.any((l) => l.contains('ack.timeout')), isFalse);
      expect(File('${tmp.path}/acks/nr1-err.json').existsSync(), isTrue);
    });

    test('NR1 (d): false HTTP response logs ack.deferred, never acked, and keeps file', () async {
      DeliveryAckService.postOverride = (_) async => false;
      late DeliveryAckFlushResult result;
      final logs = await _captureAckLogs(() async {
        result = await FCMNotificationService.enqueueFlushAndLogAck(
          'nr1-500',
          source: 'fcm',
        );
      });
      expect(result.timedOut, isFalse);
      expect(result.allSent, isFalse);
      expect(result.sent, 0);
      expect(result.remaining, 1);
      expect(logs.any((l) => l.contains('[alert.ack] ack.deferred delivery_id=nr1-500')), isTrue);
      expect(logs.any((l) => l.contains('[alert.ack] acked')), isFalse);
      expect(File('${tmp.path}/acks/nr1-500.json').existsSync(), isTrue);
    });
  });
}