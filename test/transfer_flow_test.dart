import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/device_transfer_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

const String _kOldPhoneToken =
    'fcm_test_old_phone_token_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String _kNewPhoneToken =
    'fcm_test_new_phone_token_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

AlertRule _makeRule({
  required String uuid,
  String symbol = 'BTCUSDT',
  String base = 'BTC',
  double targetPrice = 100000,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: base,
    counterCurrency: 'USDT',
    marketSymbol: symbol,
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: targetPrice,
    basePrice: targetPrice * 0.95,
    lastCheckedPrice: targetPrice * 0.95,
    soundEnabled: true,
    vibrationEnabled: true,
    flashEnabled: false,
    ttsEnabled: false,
    createdAt: DateTime.utc(2026, 12, 1, 0, 0, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
  const clipboardChannel = SystemChannels.platform;

  late Directory rootTempDir;
  late Directory activeDocsDir;
  String? lastClipboardText;

  setUpAll(() {
    rootTempDir = Directory.systemTemp.createTempSync('anipricealert_transfer_test_');
    activeDocsDir = rootTempDir.createTempSync('docs_init_');

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return activeDocsDir.path;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      return null;
    });
    messenger.setMockMethodCallHandler(clipboardChannel, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map?;
        lastClipboardText = args?['text'] as String?;
        return null;
      }
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': lastClipboardText};
      }
      return null;
    });
  });

  tearDownAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    messenger.setMockMethodCallHandler(clipboardChannel, null);
    ServerAlertService.resetSyncStateForTesting();
    try {
      if (rootTempDir.existsSync()) {
        rootTempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    activeDocsDir = rootTempDir.createTempSync('case_');
    lastClipboardText = null;
    ServerAlertService.resetSyncStateForTesting();
    FCMNotificationService.deleteTokenOverrideForTesting = null;
    FCMNotificationService.getTokenOverrideForTesting = null;
    FCMNotificationService.onTokenChanged = null;
    ServerAlertService.httpClientForTesting = MockClient(
      (_) async => http.Response(jsonEncode({'status': 'ok'}), 200),
    );
    await FCMNotificationService.setCustomToken(_kOldPhoneToken);
  });

  tearDown(() {
    FCMNotificationService.deleteTokenOverrideForTesting = null;
    FCMNotificationService.getTokenOverrideForTesting = null;
    FCMNotificationService.onTokenChanged = null;
    ServerAlertService.resetSyncStateForTesting();
  });

  group('Phase C3 — Transfer normalization & sync protocol', () {
    test('normalizeTransferCode & formatTransferCode handle lowercase, spaces, and dashes', () {
      expect(ServerAlertService.normalizeTransferCode(' ab cd-23 45 '), 'ABCD2345');
      expect(ServerAlertService.formatTransferCode('abcd2345'), 'ABCD-2345');
      expect(ServerAlertService.formatTransferCode('xy-z9'), 'XYZ9');
    });

    test('new device without baseline sends sync_mode=merge on first sync', () async {
      await FCMNotificationService.setCustomToken(_kNewPhoneToken);
      await ServerAlertService.deleteBaseline();
      expect(await ServerAlertService.hasBaseline(), isFalse);

      final capturedModes = <String>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        if (req.url.path.endsWith('/api/alerts/sync')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          capturedModes.add(body['sync_mode'] as String);
          return http.Response(
            jsonEncode({'status': 'synced', 'count': 1, 'mode': body['sync_mode']}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final rule = _makeRule(uuid: 'new-device-rule-1');
      final firstOk = await ServerAlertService.syncAllRulesToServer([rule]);
      expect(firstOk, isTrue);
      expect(capturedModes, ['merge']);
      expect(await ServerAlertService.hasBaseline(), isTrue);

      // Once baseline exists, subsequent sync uses mirror.
      final secondOk = await ServerAlertService.syncAllRulesToServer([rule]);
      expect(secondOk, isTrue);
      expect(capturedModes, ['merge', 'mirror']);
    });

    test('old phone receiving 409 transferred clears local rules, deletes baseline, triggers one-time notice, rotates FCM token, and resets skip flags for fresh start (Phase C3 + X1)', () async {
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.load(syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'old-r1'), syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'old-r2', symbol: 'ETHUSDT', base: 'ETH'), syncToServer: false);
      await ServerAlertService.writeBaselineForTesting();
      expect(repo.allRules.length, 2);
      expect(await ServerAlertService.hasBaseline(), isTrue);

      const rotatedToken =
          'fcm_test_old_phone_fresh_token_cccccccccccccccccccccccccccccccc';
      int deleteTokenCalls = 0;
      int getTokenCalls = 0;
      String? registeredViaCallback;
      FCMNotificationService.deleteTokenOverrideForTesting = () async {
        deleteTokenCalls++;
      };
      FCMNotificationService.getTokenOverrideForTesting = () async {
        getTokenCalls++;
        return rotatedToken;
      };
      FCMNotificationService.onTokenChanged = (t) {
        registeredViaCallback = t;
      };
      addTearDown(() {
        FCMNotificationService.onTokenChanged = null;
      });

      final sentTokens = <String>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final tok = (body['fcm_token'] as String?) ?? '';
        sentTokens.add(tok);
        if (tok == _kOldPhoneToken) {
          return http.Response(jsonEncode({'status': 'transferred'}), 409);
        }
        return http.Response(jsonEncode({'status': 'ok', 'id': body['id'] ?? 'old-r3'}), 200);
      });

      final syncResult = await ServerAlertService.syncAllRulesToServer(repo.allRules);
      expect(syncResult, isFalse);
      expect(sentTokens, [_kOldPhoneToken]);
      expect(deleteTokenCalls, 1);
      expect(getTokenCalls, 1);
      expect(registeredViaCallback, rotatedToken);
      expect(await FCMNotificationService.getFCMToken(), rotatedToken);
      expect(ServerAlertService.isDeviceTransferred, isFalse);
      expect(repo.allRules, isEmpty);
      expect(await ServerAlertService.hasBaseline(), isFalse);
      expect(ServerAlertService.transferredNoticePending.value, isTrue);

      // Reload from disk to confirm alerts.json itself was cleared.
      final repoReloaded = JsonAlertRuleRepository(activeDocsDir.path);
      await repoReloaded.load(syncToServer: false);
      expect(repoReloaded.allRules, isEmpty);

      // Phase X1: Subsequent createAlertOnServer and syncAllRulesToServer are NOT
      // skipped and use the newly rotated FCM token.
      final createRes = await ServerAlertService.createAlertOnServer(
        ruleId: 'old-r3',
        userId: 'user_default',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 100000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      final secondSync = await ServerAlertService.syncAllRulesToServer([_makeRule(uuid: 'old-r3')]);
      expect(createRes, isTrue);
      expect(secondSync, isTrue);
      expect(sentTokens, [_kOldPhoneToken, rotatedToken, rotatedToken]);

      // Consuming the one-time notice prevents repeating.
      ServerAlertService.markTransferredNoticeConsumed();
      expect(ServerAlertService.transferredNoticePending.value, isFalse);
    });

    test('Phase X1 Test 1: 409 on createAlert rotates token via deleteToken+getToken, preserves transferred server alerts, and sends next createAlert with new token without skip', () async {
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.load(syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'old-transferred-1'), syncToServer: false);
      await ServerAlertService.writeBaselineForTesting();

      const freshToken =
          'fcm_test_fresh_source_token_1111111111111111111111111111111111';
      int deleteCalls = 0;
      int getCalls = 0;
      final tokenChangedEvents = <String>[];
      FCMNotificationService.deleteTokenOverrideForTesting = () async {
        deleteCalls++;
      };
      FCMNotificationService.getTokenOverrideForTesting = () async {
        getCalls++;
        return freshToken;
      };
      FCMNotificationService.onTokenChanged = tokenChangedEvents.add;
      addTearDown(() {
        FCMNotificationService.onTokenChanged = null;
      });

      final createRequests = <Map<String, dynamic>>[];
      final deletedAlertEndpoints = <String>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        if (req.method == 'DELETE') {
          deletedAlertEndpoints.add(req.url.path);
          return http.Response('{}', 200);
        }
        if (req.url.path.endsWith('/api/alerts')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          createRequests.add(body);
          if (body['fcm_token'] == _kOldPhoneToken) {
            return http.Response(jsonEncode({'status': 'transferred'}), 409);
          }
          return http.Response(jsonEncode({'id': body['id'], 'status': 'created'}), 201);
        }
        return http.Response('{}', 404);
      });

      // 1) First createAlert with the old transferred token gets 409
      final firstCreate = await ServerAlertService.createAlertOnServer(
        ruleId: 'post-transfer-alert-1',
        userId: 'user_default',
        exchange: 'binance',
        symbol: 'SOLUSDT',
        targetPrice: 220,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      expect(firstCreate, isFalse);
      expect(deleteCalls, 1);
      expect(getCalls, 1);
      expect(tokenChangedEvents, [freshToken]);
      expect(FCMNotificationService.currentToken, freshToken);
      expect(ServerAlertService.isDeviceTransferred, isFalse);
      expect(ServerAlertService.transferTokenRefreshAttempts, 1);
      expect(repo.allRules, isEmpty);
      expect(deletedAlertEndpoints, isEmpty,
          reason: 'Server-side alerts transferred from old token must never be deleted');

      // 2) Next createAlert is NOT skipped and sends the new token
      final secondCreate = await ServerAlertService.createAlertOnServer(
        ruleId: 'post-transfer-alert-2',
        userId: 'user_default',
        exchange: 'binance',
        symbol: 'SOLUSDT',
        targetPrice: 230,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      expect(secondCreate, isTrue);
      expect(createRequests.length, 2);
      expect(createRequests[0]['fcm_token'], _kOldPhoneToken);
      expect(createRequests[1]['fcm_token'], freshToken);
      expect(ServerAlertService.transferTokenRefreshAttempts, 0,
          reason: 'Successful createAlert resets the 409 recovery counter');
    });

    test('Phase X1 Test 2: repeated 409 transferred does not loop — retries token rotation only once more and then stops', () async {
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.load(syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'old-r1'), syncToServer: false);

      final rotatedTokens = <String>[
        'fcm_test_rotated_token_attempt1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'fcm_test_rotated_token_attempt2_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        'fcm_test_rotated_token_attempt3_should_never_be_requested_cccccc',
      ];
      int deleteCalls = 0;
      int getCalls = 0;
      FCMNotificationService.deleteTokenOverrideForTesting = () async {
        deleteCalls++;
      };
      FCMNotificationService.getTokenOverrideForTesting = () async {
        final tok = rotatedTokens[getCalls];
        getCalls++;
        return tok;
      };

      // Also wire onTokenChanged to attempt a sync to prove re-entrant onTokenChanged
      // cannot trigger an infinite recursion loop during 409 handling.
      FCMNotificationService.onTokenChanged = (_) {
        ServerAlertService.syncAllRulesToServer([_makeRule(uuid: 'reentrant-probe')]);
      };
      addTearDown(() {
        FCMNotificationService.onTokenChanged = null;
      });

      final seenTokensOnNetwork = <String>[];
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        seenTokensOnNetwork.add((body['fcm_token'] as String?) ?? '');
        return http.Response(jsonEncode({'status': 'transferred'}), 409);
      });

      // 1st 409 (with _kOldPhoneToken) -> rotates to rotatedTokens[0] (attempt 1/2), skip reset
      final res1 = await ServerAlertService.syncAllRulesToServer([_makeRule(uuid: 'r1')]);
      expect(res1, isFalse);
      expect(deleteCalls, 1);
      expect(getCalls, 1);
      expect(FCMNotificationService.currentToken, rotatedTokens[0]);
      expect(ServerAlertService.transferTokenRefreshAttempts, 1);
      expect(ServerAlertService.isDeviceTransferred, isFalse);

      // 2nd 409 (new token rotatedTokens[0] ALSO got 409) -> tries one more time (attempt 2/2 -> rotatedTokens[1])
      final res2 = await ServerAlertService.createAlertOnServer(
        ruleId: 'r2',
        userId: 'user_default',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 100000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      expect(res2, isFalse);
      expect(deleteCalls, 2);
      expect(getCalls, 2);
      expect(FCMNotificationService.currentToken, rotatedTokens[1]);
      expect(ServerAlertService.transferTokenRefreshAttempts, 2);
      expect(ServerAlertService.isDeviceTransferred, isFalse);

      // 3rd 409 (rotatedTokens[1] ALSO got 409) -> stops! No 3rd rotation, sets isDeviceTransferred = true
      final res3 = await ServerAlertService.createAlertOnServer(
        ruleId: 'r3',
        userId: 'user_default',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 100000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      expect(res3, isFalse);
      expect(deleteCalls, 2, reason: 'Must not rotate token a 3rd time');
      expect(getCalls, 2, reason: 'Must not fetch token a 3rd time');
      expect(ServerAlertService.isDeviceTransferred, isTrue);

      // 4th call (both createAlert and sync) is skipped in memory without hitting network
      final res4Create = await ServerAlertService.createAlertOnServer(
        ruleId: 'r4',
        userId: 'user_default',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 100000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      final res4Sync = await ServerAlertService.syncAllRulesToServer([_makeRule(uuid: 'r4')]);
      expect(res4Create, isFalse);
      expect(res4Sync, isFalse);
      expect(seenTokensOnNetwork, [
        _kOldPhoneToken,
        rotatedTokens[0],
        rotatedTokens[1],
      ]);
    });

    test('network error or non-transferred HTTP error NEVER deletes local rules or baseline', () async {
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await repo.load(syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'keep-1'), syncToServer: false);
      await repo.saveRule(_makeRule(uuid: 'keep-2'), syncToServer: false);
      await ServerAlertService.writeBaselineForTesting();

      final scenarios = <Future<http.Response> Function(http.Request)>[
        (_) async => throw const SocketException('offline'),
        (_) async => http.Response(jsonEncode({'detail': 'Internal error'}), 500),
        (_) async => http.Response(jsonEncode({'detail': 'Bad request'}), 400),
        (_) async => http.Response(jsonEncode({'status': 'other_conflict'}), 409),
      ];

      for (final handler in scenarios) {
        ServerAlertService.httpClientForTesting = MockClient(handler);
        final ok = await ServerAlertService.syncAllRulesToServer(repo.allRules);
        expect(ok, isFalse);
        expect(ServerAlertService.isDeviceTransferred, isFalse);
        expect(ServerAlertService.transferredNoticePending.value, isFalse);
        expect(repo.allRules.length, 2);
        expect(await ServerAlertService.hasBaseline(), isTrue);
      }
    });
  });

  group('Phase C3 — Settings & DeviceTransferPage widget tests', () {
    testWidgets('SettingsPage shows "انتقال به گوشی جدید" and opens DeviceTransferPage', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = SettingsService(activeDocsDir.path);
      await tester.runAsync(() => settings.setLanguage('fa'));
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await tester.runAsync(() => repo.load());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settings),
            Provider<JsonAlertRuleRepository>.value(value: repo),
          ],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final tileFinder = find.byKey(const Key('settings_nav_transfer_device'));
      await tester.scrollUntilVisible(tileFinder, 300);
      expect(tileFinder, findsOneWidget);
      expect(find.text('انتقال به گوشی جدید'), findsOneWidget);

      await tester.tap(tileFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(DeviceTransferPage), findsOneWidget);
      expect(find.byKey(const Key('transfer_create_code_btn')), findsOneWidget);
      expect(find.byKey(const Key('transfer_redeem_btn')), findsOneWidget);
    });

    testWidgets('Create code shows large formatted code, live Persian-digit countdown, and copy button', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = SettingsService(activeDocsDir.path);
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPersianPriceDigits(true);
      });
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await tester.runAsync(() => repo.load());

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        if (req.url.path.endsWith('/api/transfer/create')) {
          return http.Response(
            jsonEncode({'code': 'ABCD2345', 'expires_in': 600}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settings),
            Provider<JsonAlertRuleRepository>.value(value: repo),
          ],
          child: const MaterialApp(home: DeviceTransferPage()),
        ),
      );
      await tester.pump();

      final createBtn = find.byKey(const Key('transfer_create_code_btn'));
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final codeFinder = find.byKey(const Key('transfer_code_display'));
      expect(codeFinder, findsOneWidget);
      expect(tester.widget<SelectableText>(codeFinder).data, 'ABCD-2345');
      expect(
        tester.widget<Text>(find.byKey(const Key('transfer_code_countdown'))).data,
        contains('۱۰:۰۰'),
      );

      // Countdown ticks down by 1 second.
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<Text>(find.byKey(const Key('transfer_code_countdown'))).data,
        contains('۰۹:۵۹'),
      );

      // Copy button copies formatted code to clipboard.
      final copyBtn = find.byKey(const Key('transfer_copy_code_btn'));
      await tester.ensureVisible(copyBtn);
      await tester.tap(copyBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(lastClipboardText, 'ABCD-2345');
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('Redeem normalizes code, runs guest restore, reloads repo, and shows "۲ هشدار منتقل شد"', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() => FCMNotificationService.setCustomToken(_kNewPhoneToken));
      final settings = SettingsService(activeDocsDir.path);
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPersianPriceDigits(true);
      });
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await tester.runAsync(() => repo.load());
      expect(repo.allRules, isEmpty);

      String? sentCode;
      bool restoreCalled = false;
      final restoredRule1 = _makeRule(uuid: 'moved-1', symbol: 'BTCUSDT', base: 'BTC');
      final restoredRule2 = _makeRule(uuid: 'moved-2', symbol: 'ETHUSDT', base: 'ETH', targetPrice: 3500);

      ServerAlertService.httpClientForTesting = MockClient((req) async {
        if (req.url.path.endsWith('/api/transfer/redeem')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          sentCode = body['code'] as String?;
          return http.Response(
            jsonEncode({'status': 'transferred', 'moved_count': 2}),
            200,
          );
        }
        if (req.url.path.endsWith('/api/alerts/user_default')) {
          restoreCalled = true;
          return http.Response(
            jsonEncode([
              {'id': restoredRule1.uuid, 'raw_rule': restoredRule1.toJson()},
              {'id': restoredRule2.uuid, 'raw_rule': restoredRule2.toJson()},
            ]),
            200,
          );
        }
        if (req.url.path.endsWith('/api/alerts/sync')) {
          return http.Response(jsonEncode({'status': 'synced'}), 200);
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settings),
            Provider<JsonAlertRuleRepository>.value(value: repo),
          ],
          child: const MaterialApp(home: DeviceTransferPage()),
        ),
      );
      await tester.pump();

      final inputFinder = find.byKey(const Key('transfer_redeem_input'));
      await tester.ensureVisible(inputFinder);
      await tester.enterText(inputFinder, 'ab cd-2345');
      await tester.pump();
      // Uppercase input formatter uppercases typed text.
      expect(find.text('AB CD-2345'), findsOneWidget);

      final redeemBtn = find.byKey(const Key('transfer_redeem_btn'));
      await tester.ensureVisible(redeemBtn);
      await tester.tap(redeemBtn);
      await tester.pump();
      // Hop cleanly between real OS file I/O (restore + 2x saveRule + baseline + repo.load) and FakeAsync microtasks.
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
        if (find.byKey(const Key('transfer_redeem_success')).evaluate().isNotEmpty) {
          break;
        }
      }

      expect(sentCode, 'ABCD2345');
      expect(restoreCalled, isTrue);
      expect(repo.allRules.map((r) => r.uuid).toSet(), {'moved-1', 'moved-2'});
      expect(find.byKey(const Key('transfer_redeem_success')), findsOneWidget);
      expect(
        tester.widget<Text>(find.descendant(
          of: find.byKey(const Key('transfer_redeem_success')),
          matching: find.byType(Text),
        )).data,
        '۲ هشدار منتقل شد',
      );
      ServerAlertService.resetSyncStateForTesting();
    });

    testWidgets('One-time transferred dialog renders once and does not repeat after dismissal', (tester) async {
      final settings = SettingsService(activeDocsDir.path);
      await tester.runAsync(() => settings.setLanguage('fa'));

      int dialogShownCount = 0;
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            home: Builder(
              builder: (ctx) {
                return ValueListenableBuilder<bool>(
                  valueListenable: ServerAlertService.transferredNoticePending,
                  builder: (context, pending, _) {
                    if (pending) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!ServerAlertService.transferredNoticePending.value) return;
                        ServerAlertService.markTransferredNoticeConsumed();
                        dialogShownCount++;
                        showDialog<void>(
                          context: context,
                          builder: (dCtx) => AlertDialog(
                            key: const Key('device_transferred_dialog'),
                            title: Text(AppStrings.get('transfer_old_device_dialog_title', 'fa')),
                            content: Text(AppStrings.get('transfer_old_device_dialog_body', 'fa')),
                            actions: [
                              FilledButton(
                                key: const Key('device_transferred_dialog_ok'),
                                onPressed: () => Navigator.of(dCtx).pop(),
                                child: Text(AppStrings.get('transfer_old_device_dialog_ok', 'fa')),
                              ),
                            ],
                          ),
                        );
                      });
                    }
                    return const Scaffold(body: SizedBox.shrink());
                  },
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      ServerAlertService.transferredNoticePending.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('device_transferred_dialog')), findsOneWidget);
      expect(dialogShownCount, 1);
      expect(ServerAlertService.transferredNoticePending.value, isFalse);

      await tester.tap(find.byKey(const Key('device_transferred_dialog_ok')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('device_transferred_dialog')), findsNothing);
      expect(dialogShownCount, 1);
    });

    testWidgets('Distinct error messages shown for wrong/expired (400), rate-limited (429), offline, and nothing-to-transfer (404)', (tester) async {
      final settings = SettingsService(activeDocsDir.path);
      await tester.runAsync(() => settings.setLanguage('fa'));
      final repo = JsonAlertRuleRepository(activeDocsDir.path);
      await tester.runAsync(() => repo.load());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settings),
            Provider<JsonAlertRuleRepository>.value(value: repo),
          ],
          child: const MaterialApp(home: DeviceTransferPage()),
        ),
      );
      await tester.pump();

      // 1) 404 nothing to transfer on create
      ServerAlertService.httpClientForTesting = MockClient(
        (_) async => http.Response(jsonEncode({'detail': 'Nothing to transfer.'}), 404),
      );
      await tester.tap(find.byKey(const Key('transfer_create_code_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final nothingText = AppStrings.get('transfer_err_nothing_to_transfer', 'fa');
      expect(find.text(nothingText), findsOneWidget);

      // 2) 400 wrong/expired on redeem
      ServerAlertService.httpClientForTesting = MockClient(
        (_) async => http.Response(jsonEncode({'detail': 'Invalid or expired transfer code.'}), 400),
      );
      await tester.enterText(find.byKey(const Key('transfer_redeem_input')), 'ZZZZ2345');
      await tester.ensureVisible(find.byKey(const Key('transfer_redeem_btn')));
      await tester.tap(find.byKey(const Key('transfer_redeem_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final invalidText = AppStrings.get('transfer_err_invalid_or_expired', 'fa');
      expect(find.text(invalidText), findsOneWidget);

      // 3) 429 rate limited on redeem
      ServerAlertService.httpClientForTesting = MockClient(
        (_) async => http.Response(jsonEncode({'detail': 'Too many attempts'}), 429),
      );
      await tester.tap(find.byKey(const Key('transfer_redeem_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final rateLimitedText = AppStrings.get('transfer_err_rate_limited', 'fa');
      expect(find.text(rateLimitedText), findsOneWidget);

      // 4) Offline (SocketException) on redeem
      ServerAlertService.httpClientForTesting = MockClient(
        (_) async => throw const SocketException('No route to host'),
      );
      await tester.tap(find.byKey(const Key('transfer_redeem_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final offlineText = AppStrings.get('transfer_err_offline', 'fa');
      expect(find.text(offlineText), findsOneWidget);

      // All four error messages must be pairwise distinct.
      expect({nothingText, invalidText, rateLimitedText, offlineText}.length, 4);
    });

    test('All 10 locales contain non-empty values for every Phase C3 transfer key', () {
      const locales = ['fa', 'en', 'ar', 'ckb', 'de', 'es', 'fr', 'ru', 'tr', 'zh'];
      const keys = [
        'transfer_device_title',
        'transfer_device_subtitle',
        'transfer_create_section_title',
        'transfer_create_section_desc',
        'transfer_create_btn',
        'transfer_code_expires_in',
        'transfer_code_expired',
        'transfer_copy_code_btn',
        'transfer_code_copied',
        'transfer_redeem_section_title',
        'transfer_redeem_section_desc',
        'transfer_redeem_input_label',
        'transfer_redeem_btn',
        'transfer_redeem_success_msg',
        'transfer_err_invalid_or_expired',
        'transfer_err_nothing_to_transfer',
        'transfer_err_rate_limited',
        'transfer_err_offline',
        'transfer_err_server',
        'transfer_old_device_dialog_title',
        'transfer_old_device_dialog_body',
        'transfer_old_device_dialog_ok',
      ];
      for (final lang in locales) {
        for (final key in keys) {
          final val = AppStrings.get(key, lang);
          expect(val.trim().isNotEmpty, isTrue, reason: 'Empty $key in $lang');
          expect(val, isNot(equals(key)), reason: 'Missing translation for $key in $lang');
        }
      }
    });
  });
}
