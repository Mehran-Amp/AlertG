import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/config.dart';
import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/notifications/models/notification_log.dart';
import 'package:bitcoin_checker/features/notifications/repositories/notification_repository.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/settings/widgets/first_launch_onboarding_wizard.dart';

const String _kInitialToken =
    'fcm_test_delete_data_initial_token_1111222233334444555566667777';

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

NotificationLog _makeLog(String uuid) {
  return NotificationLog(
    uuid: uuid,
    ruleUuid: 'rule_$uuid',
    exchangeId: 'binance',
    marketSymbol: 'BTCUSDT',
    title: 'BTC Alert',
    message: 'BTC crossed 100,000',
    triggeredPrice: 100500,
    timestamp: DateTime.utc(2026, 12, 1, 12, 0, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
  const lifecycleChannel = MethodChannel('com.example.bitcoin_checker/app_lifecycle');

  late Directory rootTempDir;
  late Directory activeDocsDir;
  final List<String> openedExternalUrls = <String>[];

  setUpAll(() {
    rootTempDir = Directory.systemTemp.createTempSync('anipricealert_d1_d2_test_');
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
    messenger.setMockMethodCallHandler(widgetChannel, (call) async {
      if (call.method == 'openExternalUrl') {
        final args = call.arguments as Map?;
        final url = args?['url'] as String?;
        if (url != null) {
          openedExternalUrls.add(url);
        }
        return true;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(lifecycleChannel, (call) async {
      if (call.method == 'openExternalUrl') {
        final args = call.arguments as Map?;
        final url = args?['url'] as String?;
        if (url != null) {
          openedExternalUrls.add(url);
        }
        return true;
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
    messenger.setMockMethodCallHandler(widgetChannel, null);
    messenger.setMockMethodCallHandler(lifecycleChannel, null);
    ServerAlertService.resetSyncStateForTesting();
    try {
      if (rootTempDir.existsSync()) {
        rootTempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    activeDocsDir = rootTempDir.createTempSync('case_');
    openedExternalUrls.clear();
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.httpClientForTesting = MockClient(
      (_) async => http.Response(jsonEncode({'status': 'ok'}), 200),
    );
    await FCMNotificationService.setCustomToken(_kInitialToken);
  });

  tearDown(() {
    ServerAlertService.httpClientForTesting = null;
    ServerAlertService.resetSyncStateForTesting();
  });

  Widget buildSettingsApp({
    required SettingsService settingsService,
    required JsonAlertRuleRepository ruleRepo,
    required NotificationRepository notifRepo,
    String? privacyPolicyUrlOverride,
    String? termsUrlOverride,
    String? supportEmailOverride,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        Provider<JsonAlertRuleRepository>.value(value: ruleRepo),
        Provider<NotificationRepository>.value(value: notifRepo),
      ],
      child: MaterialApp(
        home: SettingsPage(
          privacyPolicyUrlOverride: privacyPolicyUrlOverride,
          termsUrlOverride: termsUrlOverride,
          supportEmailOverride: supportEmailOverride,
        ),
      ),
    );
  }

  group('Phase D1 — About section in SettingsPage', () {
    test('AppConfig defaults have empty legal URLs, owner supportEmail, and appVersionBuild', () {
      expect(AppConfig.privacyPolicyUrl, isEmpty);
      expect(AppConfig.termsUrl, isEmpty);
      expect(AppConfig.deleteAccountUrl, isEmpty);
      expect(AppConfig.supportEmail, equals('mehran.aminpoor@gmail.com'));
      expect(AppConfig.appVersionBuild, equals('3.7.0+35'));
    });

    testWidgets(
      'Empty URLs and supportEmail hide Privacy Policy, Terms, and Support rows while showing App Version',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settingsService = SettingsService(activeDocsDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'fa',
            hasCompletedLanguageSetup: true,
          ),
        );
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load();
        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();

        await tester.pumpWidget(
          buildSettingsApp(
            settingsService: settingsService,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
            supportEmailOverride: '',
          ),
        );
        await tester.pumpAndSettle();

        final versionFinder = find.byKey(const Key('settings_about_app_version'));
        await tester.scrollUntilVisible(
          versionFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(versionFinder, findsOneWidget);
        expect(find.text(AppConfig.appVersionBuild), findsOneWidget);
        expect(find.byKey(const Key('settings_about_privacy_policy')), findsNothing);
        expect(find.byKey(const Key('settings_about_terms')), findsNothing);
        expect(find.byKey(const Key('settings_about_delete_account')), findsNothing);
        expect(find.byKey(const Key('settings_about_support_email')), findsNothing);
      },
    );

    testWidgets(
      'Non-empty Privacy Policy, Terms, and Support email rows render and launch external URLs on tap',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settingsService = SettingsService(activeDocsDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'fa',
            hasCompletedLanguageSetup: true,
          ),
        );
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load();
        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();

        await tester.pumpWidget(
          buildSettingsApp(
            settingsService: settingsService,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
            privacyPolicyUrlOverride: 'https://example.org/privacy',
            termsUrlOverride: 'https://example.org/terms',
            supportEmailOverride: 'support@example.org',
          ),
        );
        await tester.pumpAndSettle();

        final privacyFinder = find.byKey(const Key('settings_about_privacy_policy'));
        await tester.scrollUntilVisible(
          privacyFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(privacyFinder, findsOneWidget);
        expect(find.byKey(const Key('settings_about_terms')), findsOneWidget);
        expect(find.byKey(const Key('settings_about_support_email')), findsOneWidget);
        expect(find.byKey(const Key('settings_about_app_version')), findsOneWidget);

        await tester.tap(privacyFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings_about_terms')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings_about_support_email')));
        await tester.pumpAndSettle();

        expect(
          openedExternalUrls,
          equals([
            'https://example.org/privacy',
            'https://example.org/terms',
            'mailto:support@example.org',
          ]),
        );
      },
    );
  });

  group('Phase D2 — ServerAlertService.eraseDeviceDataOnServer & SettingsPage Delete All Data flow', () {
    test('eraseDeviceDataOnServer sends POST /api/device/erase with fcm_token and parses counts', () async {
      Map<String, dynamic>? capturedBody;
      String? capturedPath;

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        capturedPath = request.url.path;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'status': 'erased',
            'alerts_removed': 3,
            'outbox_removed': 1,
            'journal_removed': 2,
            'transfer_records_removed': 1,
          }),
          200,
        );
      });

      final res = await ServerAlertService.eraseDeviceDataOnServer();
      expect(res.ok, isTrue);
      expect(res.alertsRemoved, equals(3));
      expect(capturedPath, equals('/api/device/erase'));
      expect(capturedBody?['fcm_token'], equals(_kInitialToken));
    });

    test('eraseDeviceDataOnServer returns isNetworkError on exception and ok:false on HTTP 500', () async {
      ServerAlertService.httpClientForTesting = MockClient((_) async {
        throw const SocketException('Connection refused');
      });
      final netRes = await ServerAlertService.eraseDeviceDataOnServer();
      expect(netRes.ok, isFalse);
      expect(netRes.isNetworkError, isTrue);

      ServerAlertService.httpClientForTesting = MockClient((_) async {
        return http.Response(jsonEncode({'detail': 'Internal error'}), 500);
      });
      final errRes = await ServerAlertService.eraseDeviceDataOnServer();
      expect(errRes.ok, isFalse);
      expect(errRes.statusCode, equals(500));
    });

    testWidgets(
      'Cancel at Step 1 or Step 2 does not call server or delete local data',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int eraseCalls = 0;
        ServerAlertService.httpClientForTesting = MockClient((request) async {
          if (request.url.path == '/api/device/erase') {
            eraseCalls++;
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        });

        final settingsService = SettingsService(activeDocsDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'fa',
            hasCompletedLanguageSetup: true,
          ),
        );
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load();
        await ruleRepo.saveRule(_makeRule(uuid: 'rule_keep_1'));
        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();
        await notifRepo.saveLog(_makeLog('log_keep_1'));

        await tester.pumpWidget(
          buildSettingsApp(
            settingsService: settingsService,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('settings_nav_transfer_device')), findsNothing);
        expect(find.byKey(const Key('settings_action_clear_history')), findsNothing);

        final deleteRow = find.byKey(const Key('settings_action_delete_all_data'));
        await tester.scrollUntilVisible(
          deleteRow,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // 1. Open Step 1 and cancel
        await tester.tap(deleteRow);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delete_all_data_step1_dialog')), findsOneWidget);

        await tester.tap(find.byKey(const Key('delete_all_data_step1_cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delete_all_data_step1_dialog')), findsNothing);
        expect(eraseCalls, equals(0));
        expect(ruleRepo.allRules.length, equals(1));

        // 2. Open Step 1 -> continue to Step 2 -> cancel at Step 2
        await tester.tap(deleteRow);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step1_continue')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delete_all_data_step2_dialog')), findsOneWidget);

        await tester.tap(find.byKey(const Key('delete_all_data_step2_cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delete_all_data_step2_dialog')), findsNothing);
        expect(eraseCalls, equals(0));
        expect(ruleRepo.allRules.length, equals(1));
        expect((await notifRepo.getAllLogs()).length, equals(1));
        expect(settingsService.settings.hasCompletedLanguageSetup, isTrue);
        ServerAlertService.resetSyncStateForTesting();
      },
    );

    testWidgets(
      'Offline / server unreachable on Step 2 confirm shows retry snackbar and preserves all local data',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settingsService = SettingsService(activeDocsDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'fa',
            hasCompletedLanguageSetup: true,
            telegramChatId: '123456789',
          ),
        );
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load();
        await ruleRepo.saveRule(_makeRule(uuid: 'rule_offline_1'));
        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();
        await notifRepo.saveLog(_makeLog('log_offline_1'));

        ServerAlertService.httpClientForTesting = MockClient((request) async {
          if (request.url.path == '/api/device/erase') {
            throw const SocketException('Server unreachable');
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        });

        await tester.pumpWidget(
          buildSettingsApp(
            settingsService: settingsService,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
          ),
        );
        await tester.pumpAndSettle();

        final deleteRow = find.byKey(const Key('settings_action_delete_all_data'));
        await tester.scrollUntilVisible(
          deleteRow,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(deleteRow);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step1_continue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step2_confirm')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('delete_all_data_offline_snackbar')), findsOneWidget);
        // Local data MUST remain untouched when server is unreachable
        expect(ruleRepo.allRules.length, equals(1));
        expect((await notifRepo.getAllLogs()).length, equals(1));
        expect(settingsService.settings.hasCompletedLanguageSetup, isTrue);
        expect(settingsService.settings.telegramChatId, equals('123456789'));
        expect(await FCMNotificationService.getFCMToken(), equals(_kInitialToken));
        expect(find.byType(FirstLaunchOnboardingWizard), findsNothing);
        ServerAlertService.resetSyncStateForTesting();
      },
    );

    testWidgets(
      'Success on Step 2 confirm calls /api/device/erase, wipes rules/history/settings, rotates FCM token, and opens FirstLaunchOnboardingWizard',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settingsService = SettingsService(activeDocsDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'fa',
            hasCompletedLanguageSetup: true,
            telegramChatId: '987654321',
          ),
        );
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load();
        await ruleRepo.saveRule(_makeRule(uuid: 'rule_erase_1'));
        await ruleRepo.saveRule(_makeRule(uuid: 'rule_erase_2', symbol: 'ETHUSDT', base: 'ETH'));

        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();
        await notifRepo.saveLog(_makeLog('log_erase_1'));

        final baselineFile = File('${activeDocsDir.path}/sync_baseline.json');
        baselineFile.writeAsStringSync(jsonEncode(['rule_erase_1', 'rule_erase_2']));
        final telegramCacheFile = File('${activeDocsDir.path}/last_telegram_chat.txt');
        telegramCacheFile.writeAsStringSync('987654321');

        String? erasedTokenSentToServer;
        ServerAlertService.httpClientForTesting = MockClient((request) async {
          if (request.url.path == '/api/device/erase') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            erasedTokenSentToServer = body['fcm_token'] as String?;
            return http.Response(
              jsonEncode({
                'status': 'erased',
                'alerts_removed': 2,
                'outbox_removed': 0,
                'journal_removed': 0,
                'transfer_records_removed': 0,
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        });

        await tester.pumpWidget(
          buildSettingsApp(
            settingsService: settingsService,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
          ),
        );
        await tester.pumpAndSettle();

        final deleteRow = find.byKey(const Key('settings_action_delete_all_data'));
        await tester.scrollUntilVisible(
          deleteRow,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(deleteRow);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step1_continue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step2_confirm')));
        await tester.pumpAndSettle();

        expect(erasedTokenSentToServer, equals(_kInitialToken));
        expect(ruleRepo.allRules, isEmpty);
        expect(await notifRepo.getAllLogs(), isEmpty);
        expect(baselineFile.existsSync(), isFalse);
        expect(telegramCacheFile.existsSync(), isFalse);

        // FCM token rotated to a brand new token
        final newToken = await FCMNotificationService.getFCMToken();
        expect(newToken, isNotEmpty);
        expect(newToken, isNot(equals(_kInitialToken)));

        // Settings reset to factory defaults
        expect(settingsService.settings.hasCompletedLanguageSetup, isFalse);
        expect(settingsService.settings.telegramChatId ?? '', isEmpty);

        // First-launch onboarding wizard opened
        expect(find.byType(FirstLaunchOnboardingWizard), findsOneWidget);
        ServerAlertService.resetSyncStateForTesting();
      },
    );

    testWidgets(
      'Background isolate repo with stale in-memory rules cannot resurrect alerts or re-sync after Delete All My Data',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settingsService = SettingsService(activeDocsDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'fa',
            hasCompletedLanguageSetup: true,
          ),
        );

        final uiRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await uiRepo.load(syncToServer: false);
        await uiRepo.saveRule(_makeRule(uuid: 'resurrect_guard_1'), syncToServer: false);
        await uiRepo.saveRule(_makeRule(uuid: 'resurrect_guard_2', symbol: 'ETHUSDT', base: 'ETH'), syncToServer: false);

        // Simulated separate Android FGS isolate holding the alerts in memory.
        final bgRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await bgRepo.load(syncToServer: false);
        expect(bgRepo.allRules.length, 2);

        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();

        int eraseCalls = 0;
        int syncCallsAfterErase = 0;
        bool erased = false;
        ServerAlertService.httpClientForTesting = MockClient((request) async {
          if (request.url.path == '/api/device/erase') {
            eraseCalls++;
            erased = true;
            return http.Response(jsonEncode({'status': 'erased'}), 200);
          }
          if (request.url.path == '/api/alerts/sync' && erased) {
            syncCallsAfterErase++;
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        });

        await tester.pumpWidget(
          buildSettingsApp(
            settingsService: settingsService,
            ruleRepo: uiRepo,
            notifRepo: notifRepo,
          ),
        );
        await tester.pumpAndSettle();

        final deleteRow = find.byKey(const Key('settings_action_delete_all_data'));
        await tester.scrollUntilVisible(
          deleteRow,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(deleteRow);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step1_continue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_all_data_step2_confirm')));
        await tester.pumpAndSettle();

        expect(eraseCalls, 1);

        // Simulate background FGS timers firing after UI wipe:
        // 1) 1s scheduler tick trying to update price on a previously loaded rule
        final bgUpdated = await bgRepo.updateRule(
          'resurrect_guard_1',
          (r) => r.copyWith(lastCheckedPrice: 101000),
        );
        expect(bgUpdated, isFalse);

        // 2) 10s periodic tick calling load(syncToServer: false) and even load()
        await bgRepo.load(syncToServer: false);
        await bgRepo.load();

        expect(bgRepo.allRules, isEmpty);
        expect(File('${activeDocsDir.path}/alerts.json').existsSync(), isFalse);
        expect(File('${activeDocsDir.path}/alerts.json.bak').existsSync(), isFalse);
        expect(syncCallsAfterErase, 0);

        ServerAlertService.resetSyncStateForTesting();
      },
    );
  });

  group('Phase D1 & D2 — 10-locale parity check', () {
    const locales = ['fa', 'en', 'ar', 'ckb', 'de', 'es', 'fr', 'ru', 'tr', 'zh'];
    const keys = [
      'about_privacy_policy_title',
      'about_terms_title',
      'about_support_email_title',
      'about_app_version_title',
      'delete_all_data_title',
      'delete_all_data_subtitle',
      'delete_all_data_step1_title',
      'delete_all_data_step1_body',
      'delete_all_data_step1_continue',
      'delete_all_data_step2_title',
      'delete_all_data_step2_body',
      'delete_all_data_confirm_btn',
      'delete_all_data_offline_error',
      'delete_all_data_success',
    ];

    test('All 14 D1/D2 localization keys exist and are non-empty across all 10 locales', () {
      for (final lang in locales) {
        for (final key in keys) {
          final value = AppStrings.get(key, lang);
          expect(
            value.trim().isNotEmpty && value != key,
            isTrue,
            reason: 'Missing or untranslated key "$key" in locale "$lang"',
          );
        }
      }
    });
  });
}
