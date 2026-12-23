import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/notifications/models/notification_log.dart';
import 'package:bitcoin_checker/features/notifications/repositories/notification_repository.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/account_page.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/device_transfer_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

const String _kInitialToken =
    'fcm_test_ac6b_initial_token_1111222233334444555566667777';
const String _kGoogleClientId =
    '1234567890-ac6b.apps.googleusercontent.com';

class _MemoryAuthStorage implements AuthSecureStorage {
  final Map<String, String> data = <String, String>{};

  @override
  Future<void> delete({required String key}) async {
    data.remove(key);
  }

  @override
  Future<String?> read({required String key}) async => data[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}

class _FakeGoogleClient implements GoogleSignInClient {
  GoogleSignInTokenPayload? nextResult;
  Object? nextError;
  int signInCalls = 0;

  @override
  Future<GoogleSignInTokenPayload?> signIn({
    required String serverClientId,
  }) async {
    signInCalls++;
    if (nextError != null) throw nextError!;
    return nextResult;
  }

  @override
  Future<void> signOut() async {}
}

AlertRule _makeRule(String uuid) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTCUSDT',
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 100000,
    basePrice: 95000,
    lastCheckedPrice: 95000,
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
  const permissionChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');

  late Directory rootTempDir;
  late Directory activeDocsDir;

  setUpAll(() {
    rootTempDir = Directory.systemTemp.createTempSync('anipricealert_ac6b_test_');
    activeDocsDir = rootTempDir.createTempSync('docs_init_');

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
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
  });

  tearDownAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    ServerAlertService.resetSyncStateForTesting();
    try {
      if (rootTempDir.existsSync()) {
        rootTempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    activeDocsDir = rootTempDir.createTempSync('case_');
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

  Future<SettingsService> createSettings({String lang = 'fa'}) async {
    final svc = SettingsService(activeDocsDir.path);
    await svc.load();
    await svc.update(
      svc.settings.copyWith(
        language: lang,
        hasCompletedLanguageSetup: true,
        telegramChatId: '987654321',
      ),
    );
    return svc;
  }

  Widget wrapAccountPage({
    required SettingsService settingsService,
    required AuthService authService,
    JsonAlertRuleRepository? ruleRepo,
    NotificationRepository? notifRepo,
    bool? googleEnabledOverride,
    bool autoRefreshOnInit = false,
    Future<void> Function(BuildContext context)? onPostDeleteNavigate,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        Provider<AuthService>.value(value: authService),
        if (ruleRepo != null)
          Provider<JsonAlertRuleRepository>.value(value: ruleRepo),
        if (notifRepo != null)
          Provider<NotificationRepository>.value(value: notifRepo),
      ],
      child: MaterialApp(
        home: AccountPage(
          authService: authService,
          googleEnabledOverride: googleEnabledOverride,
          autoRefreshOnInit: autoRefreshOnInit,
          onPostDeleteNavigate: onPostDeleteNavigate,
        ),
      ),
    );
  }

  group('AC6b AccountPage & SettingsPage entry', () {
    testWidgets(
      'SettingsPage shows Account row, keeps Subscription hidden (A4), and opens AccountPage',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = await createSettings(lang: 'fa');
        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: '',
        );
        await auth.init();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsService>.value(value: settings),
              Provider<AuthService>.value(value: auth),
            ],
            child: const MaterialApp(home: SettingsPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('settings_nav_account')), findsOneWidget);
        expect(
          find.byKey(const Key('settings_nav_subscription')),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('settings_nav_account')));
        await tester.pumpAndSettle();

        expect(find.byType(AccountPage), findsOneWidget);
        expect(find.byKey(const Key('account_guest_card')), findsOneWidget);
      },
    );

    testWidgets(
      'SettingsPage signed-in hero card renders masked email, Telegram handle, Connected badge, provider chips in 360px RTL Dark & opens AccountPage',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = await createSettings(lang: 'fa');
        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/account' && req.method == 'GET') {
              return http.Response(
                jsonEncode({
                  'acct_id': 'acct_hero_1',
                  'providers': ['google', 'telegram'],
                  'email_masked': 'f***@gmail.com',
                  'telegram_username': 'farid_trader',
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: _kGoogleClientId,
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_hero_1',
          'acct_hero_1',
          const ['google', 'telegram'],
          emailMasked: 'f***@gmail.com',
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsService>.value(value: settings),
              Provider<AuthService>.value(value: auth),
            ],
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: SettingsPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final heroFinder = find.byKey(const Key('settings_nav_account'));
        expect(heroFinder, findsOneWidget);
        expect(find.text('f***@gmail.com'), findsOneWidget);
        expect(find.text('@farid_trader'), findsOneWidget);
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text(
              AppStrings.get('auth_account_signed_in_badge', 'fa'),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(AppStrings.get('auth_account_guest_title', 'fa')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('settings_account_provider_chip_google')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_account_provider_chip_telegram')),
          findsOneWidget,
        );

        await tester.tap(heroFinder);
        await tester.pumpAndSettle();
        expect(find.byType(AccountPage), findsOneWidget);
        expect(find.byKey(const Key('account_signed_in_card')), findsOneWidget);
      },
    );

    testWidgets(
      'SettingsPage hero card renders cleanly in 360px EN LTR Light with subscriptionUiOverride enabled without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = await createSettings(lang: 'en');
        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: _kGoogleClientId,
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_hero_en',
          'acct_hero_en',
          const ['google'],
          emailMasked: 'm***@gmail.com',
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsService>.value(value: settings),
              Provider<AuthService>.value(value: auth),
            ],
            child: MaterialApp(
              theme: ThemeData.light(useMaterial3: true),
              home: const SettingsPage(subscriptionUiOverride: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final heroFinder = find.byKey(const Key('settings_nav_account'));
        expect(tester.takeException(), isNull);
        expect(heroFinder, findsOneWidget);
        expect(find.text('m***@gmail.com'), findsOneWidget);
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text(
              AppStrings.get('auth_account_signed_in_badge', 'en'),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: heroFinder,
            matching: find.text(AppStrings.get('sub_tier_free', 'en')),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_account_provider_chip_google')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Guest UI on 360px RTL hides unconfigured Google, shows Telegram + transfer code, and opens DeviceTransferPage without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = await createSettings(lang: 'fa');
        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: '',
        );
        await auth.init();

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            googleEnabledOverride: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('account_guest_card')), findsOneWidget);
        expect(find.byKey(const Key('account_google_btn')), findsNothing);
        expect(find.byKey(const Key('account_telegram_btn')), findsOneWidget);
        expect(
          find.byKey(const Key('account_transfer_code_row')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('account_transfer_code_row')));
        await tester.pumpAndSettle();
        expect(find.byType(DeviceTransferPage), findsOneWidget);
      },
    );

    testWidgets(
      'Signed-in user with 1 provider shows Telegram handle and disables removing last sign-in method',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = await createSettings(lang: 'fa');
        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: _kGoogleClientId,
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_single_1',
          'acct_tg_1',
          const ['telegram'],
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            googleEnabledOverride: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('account_signed_in_card')), findsOneWidget);
        expect(find.text('@farid_trader'), findsWidgets);
        expect(
          find.byKey(const Key('account_provider_row_telegram')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('account_last_method_hint')),
          findsOneWidget,
        );

        final unlinkBtn = tester.widget<IconButton>(
          find.byKey(const Key('account_unlink_telegram_btn')),
        );
        expect(unlinkBtn.onPressed, isNull);
        expect(
          find.byKey(const Key('account_link_google_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Linking 2nd provider (Google) sends Authorization Bearer, updates UI to 2 methods, and enables unlink buttons',
      (tester) async {
        final settings = await createSettings(lang: 'fa');
        final fakeGoogle = _FakeGoogleClient()
          ..nextResult = const GoogleSignInTokenPayload(
            idToken: 'google_id_tok_link_2',
            email: 'farid.trader@example.com',
          );

        http.Request? capturedLinkReq;
        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          googleClient: fakeGoogle,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/auth/google') {
              capturedLinkReq = req;
              return http.Response(
                jsonEncode({
                  'status': 'linked',
                  'acct_id': 'acct_tg_1',
                  'providers': ['telegram', 'google'],
                  'created': false,
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
          fcmTokenProvider: () async => _kInitialToken,
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: _kGoogleClientId,
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_link_bearer',
          'acct_tg_1',
          const ['telegram'],
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            googleEnabledOverride: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('account_link_google_btn')));
        await tester.pumpAndSettle();

        expect(capturedLinkReq, isNotNull);
        expect(
          capturedLinkReq!.headers['Authorization'],
          equals('Bearer sess_tok_link_bearer'),
        );
        expect(auth.state.value.providers, containsAll(['telegram', 'google']));
        expect(
          find.byKey(const Key('account_provider_row_google')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('account_last_method_hint')), findsNothing);
        expect(
          find.byKey(const Key('account_method_linked_snackbar')),
          findsOneWidget,
        );

        final unlinkTg = tester.widget<IconButton>(
          find.byKey(const Key('account_unlink_telegram_btn')),
        );
        final unlinkGoogle = tester.widget<IconButton>(
          find.byKey(const Key('account_unlink_google_btn')),
        );
        expect(unlinkTg.onPressed, isNotNull);
        expect(unlinkGoogle.onPressed, isNotNull);
      },
    );

    testWidgets(
      '409 already_linked conflict shows clear localized error banner and keeps active session',
      (tester) async {
        final settings = await createSettings(lang: 'fa');
        final fakeGoogle = _FakeGoogleClient()
          ..nextResult = const GoogleSignInTokenPayload(
            idToken: 'google_id_tok_conflict',
            email: 'taken@example.com',
          );

        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          googleClient: fakeGoogle,
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/auth/google') {
              return http.Response(
                jsonEncode({'status': 'already_linked'}),
                409,
              );
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
          fcmTokenProvider: () async => _kInitialToken,
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: _kGoogleClientId,
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_keep_alive',
          'acct_tg_conflict',
          const ['telegram'],
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            googleEnabledOverride: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('account_link_google_btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('account_error_banner')), findsOneWidget);
        expect(
          find.text(AppStrings.get('auth_err_already_linked', 'fa')),
          findsOneWidget,
        );
        expect(auth.isSignedIn, isTrue);
        expect(auth.state.value.providers, equals(const ['telegram']));
      },
    );

    testWidgets(
      'Sign out calls POST /api/auth/logout with Bearer token, clears session, and returns UI to guest mode',
      (tester) async {
        final settings = await createSettings(lang: 'fa');
        http.Request? capturedLogoutReq;

        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/auth/logout') {
              capturedLogoutReq = req;
              return http.Response(
                jsonEncode({'status': 'logged_out'}),
                200,
              );
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: '',
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_logout_1',
          'acct_logout_1',
          const ['telegram'],
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            googleEnabledOverride: false,
          ),
        );
        await tester.pumpAndSettle();

        final signOutBtn = find.byKey(const Key('account_sign_out_btn'));
        await tester.scrollUntilVisible(
          signOutBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(signOutBtn);
        await tester.pumpAndSettle();

        expect(capturedLogoutReq, isNotNull);
        expect(capturedLogoutReq!.method, equals('POST'));
        expect(
          capturedLogoutReq!.headers['Authorization'],
          equals('Bearer sess_tok_logout_1'),
        );
        expect(auth.isSignedIn, isFalse);
        expect(auth.state.value.isGuest, isTrue);
        expect(find.byKey(const Key('account_guest_card')), findsOneWidget);
        expect(
          find.byKey(const Key('account_signed_out_snackbar')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Delete account offline/server error does NOT wipe local data or sign out',
      (tester) async {
        final settings = await createSettings(lang: 'fa');
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load(syncToServer: false);
        await ruleRepo.saveRule(_makeRule('rule_keep_1'), syncToServer: false);
        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();
        await notifRepo.saveLog(_makeLog('log_keep_1'));

        final baselineFile = File('${activeDocsDir.path}/sync_baseline.json')
          ..writeAsStringSync(jsonEncode(['rule_keep_1']));
        final pendingFlag = File('${activeDocsDir.path}/sync_pending.flag')
          ..writeAsStringSync('1');

        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/account' && req.method == 'DELETE') {
              return http.Response(jsonEncode({'detail': 'server_error'}), 500);
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: '',
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_del_fail',
          'acct_del_fail',
          const ['telegram'],
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
            googleEnabledOverride: false,
          ),
        );
        await tester.pumpAndSettle();

        final deleteBtn = find.byKey(const Key('account_delete_btn'));
        await tester.scrollUntilVisible(
          deleteBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('account_delete_step1_dialog')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('account_delete_step1_continue')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('account_delete_step2_dialog')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('account_delete_step2_confirm')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('account_delete_error_snackbar')),
          findsOneWidget,
        );
        expect(auth.isSignedIn, isTrue);
        expect(ruleRepo.allRules.length, equals(1));
        expect((await notifRepo.getAllLogs()).length, equals(1));
        expect(baselineFile.existsSync(), isTrue);
        expect(pendingFlag.existsSync(), isTrue);
      },
    );

    testWidgets(
      'Delete account 200 calls DELETE /api/account, wipes local files/repos, rotates FCM token, resets settings, and returns to guest',
      (tester) async {
        final settings = await createSettings(lang: 'fa');
        final ruleRepo = JsonAlertRuleRepository(activeDocsDir.path);
        await ruleRepo.load(syncToServer: false);
        await ruleRepo.saveRule(_makeRule('rule_del_1'), syncToServer: false);
        final notifRepo = NotificationRepository(activeDocsDir.path);
        await notifRepo.load();
        await notifRepo.saveLog(_makeLog('log_del_1'));

        final baselineFile = File('${activeDocsDir.path}/sync_baseline.json')
          ..writeAsStringSync(jsonEncode(['rule_del_1']));
        final pendingFlag = File('${activeDocsDir.path}/sync_pending.flag')
          ..writeAsStringSync('1');
        final telegramCacheFile =
            File('${activeDocsDir.path}/last_telegram_chat.txt')
              ..writeAsStringSync('987654321');
        final profileFile = File(
          '${activeDocsDir.path}/account_profile_user@example.com.json',
        )..writeAsStringSync('{}');

        http.Request? capturedDeleteReq;
        var postDeleteNavCalled = false;

        final auth = AuthService(
          storage: _MemoryAuthStorage(),
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/account' && req.method == 'DELETE') {
              capturedDeleteReq = req;
              return http.Response(jsonEncode({'status': 'deleted'}), 200);
            }
            return http.Response(jsonEncode({'status': 'ok'}), 200);
          }),
          baseUrlProvider: () => 'https://test.aisocialfeed.com',
          apiKeyProvider: () => 'api_key_ac6b',
          googleServerClientId: '',
        );
        await auth.init();
        await auth.setSession(
          'sess_tok_del_ok',
          'acct_del_ok',
          const ['telegram'],
          telegramUsername: 'farid_trader',
        );

        await tester.pumpWidget(
          wrapAccountPage(
            settingsService: settings,
            authService: auth,
            ruleRepo: ruleRepo,
            notifRepo: notifRepo,
            googleEnabledOverride: false,
            onPostDeleteNavigate: (_) async {
              postDeleteNavCalled = true;
            },
          ),
        );
        await tester.pumpAndSettle();

        final deleteBtn = find.byKey(const Key('account_delete_btn'));
        await tester.scrollUntilVisible(
          deleteBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_delete_step1_continue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_delete_step2_confirm')));
        await tester.pumpAndSettle();

        expect(capturedDeleteReq, isNotNull);
        expect(capturedDeleteReq!.method, equals('DELETE'));
        expect(
          capturedDeleteReq!.headers['Authorization'],
          equals('Bearer sess_tok_del_ok'),
        );
        expect(auth.isSignedIn, isFalse);
        expect(auth.state.value.isGuest, isTrue);
        expect(ruleRepo.allRules, isEmpty);
        expect(await notifRepo.getAllLogs(), isEmpty);
        expect(baselineFile.existsSync(), isFalse);
        expect(pendingFlag.existsSync(), isFalse);
        expect(telegramCacheFile.existsSync(), isFalse);
        expect(profileFile.existsSync(), isFalse);

        final newToken = await FCMNotificationService.getFCMToken();
        expect(newToken, isNotEmpty);
        expect(newToken, isNot(equals(_kInitialToken)));

        expect(settings.settings.hasCompletedLanguageSetup, isFalse);
        expect(settings.settings.telegramChatId ?? '', isEmpty);
        expect(postDeleteNavCalled, isTrue);
        expect(find.byKey(const Key('account_guest_card')), findsOneWidget);
      },
    );
  });
}
