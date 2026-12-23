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
import 'package:bitcoin_checker/core/services/catalog_sync_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/auth/widgets/sign_in_sheet.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';

class _FakeAuthSecureStorage implements AuthSecureStorage {
  final Map<String, String> data = <String, String>{};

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

  @override
  Future<void> delete({required String key}) async => data.remove(key);
}

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;

  _InMemoryRepo(List<AlertRule> seed)
      : _rules = List<AlertRule>.from(seed),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_rules));

  @override
  Future<void> saveRule(AlertRule rule, {bool syncToServer = true}) async {
    final idx = _rules.indexWhere((r) => r.uuid == rule.uuid);
    if (idx >= 0) {
      _rules[idx] = rule;
    } else {
      _rules.add(rule);
    }
  }

  @override
  int consumeRemovedCoinExNoticeCount() => 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;

  setUpAll(() {
    testDir = Directory.systemTemp.createTempSync('ac6a_sign_in_sheet_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'getApplicationDocumentsDirectory') {
          return testDir.path;
        }
        return null;
      },
    );
  });

  tearDownAll(() {
    try {
      if (testDir.existsSync()) {
        testDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  tearDown(() {
    CatalogSyncService.instance.resetForTesting();
    ServerAlertService.resetSyncStateForTesting();
  });

  group('AC6a SignInSheet eligibility rules & dismissal persistence', () {
    test('guest sees prompt on 1st alert, skips 2nd, permits one follow-up at 3rd alert or after 7 days, then stops; signed-in never sees it', () async {
      final dir = Directory.systemTemp.createTempSync('ac6a_settings_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final settingsService = SettingsService(dir.path);
      await settingsService.load();

      final t0 = DateTime.utc(2026, 12, 6, 10, 0, 0);

      // Signed-in user NEVER sees the prompt.
      expect(
        SignInSheet.shouldPromptOnAlertCreation(
          authState: AuthState.signedIn(
            acctId: 'acct_1',
            providers: const ['telegram'],
          ),
          settings: settingsService.settings,
          totalAlertCount: 1,
          nowUtc: t0,
        ),
        isFalse,
      );

      // Guest on 1st alert sees the prompt.
      expect(
        SignInSheet.shouldPromptOnAlertCreation(
          authState: const AuthState.guest(),
          settings: settingsService.settings,
          totalAlertCount: 1,
          nowUtc: t0,
        ),
        isTrue,
      );

      // Dismiss on 1st alert -> saved to settings.json and reloaded cleanly.
      await settingsService.markSignInPromptDismissed(
        totalAlertCount: 1,
        nowUtc: t0,
      );

      final reloadedSettings = SettingsService(dir.path);
      await reloadedSettings.load();
      expect(reloadedSettings.settings.signInPromptDismissedAtUtc, t0);
      expect(reloadedSettings.settings.signInPromptDismissCount, 1);
      expect(reloadedSettings.settings.signInPromptDismissedAtAlertCount, 1);

      // 2nd alert within 7 days -> suppressed.
      expect(
        SignInSheet.shouldPromptOnAlertCreation(
          authState: const AuthState.guest(),
          settings: reloadedSettings.settings,
          totalAlertCount: 2,
          nowUtc: t0.add(const Duration(days: 2)),
        ),
        isFalse,
      );

      // 3rd alert -> allowed once.
      expect(
        SignInSheet.shouldPromptOnAlertCreation(
          authState: const AuthState.guest(),
          settings: reloadedSettings.settings,
          totalAlertCount: SignInSheet.kSecondPromptAlertCountThreshold,
          nowUtc: t0.add(const Duration(days: 2)),
        ),
        isTrue,
      );

      // Or 7 days later (even at 2 alerts) -> allowed once.
      expect(
        SignInSheet.shouldPromptOnAlertCreation(
          authState: const AuthState.guest(),
          settings: reloadedSettings.settings,
          totalAlertCount: 2,
          nowUtc: t0.add(SignInSheet.kReminderCooldown),
        ),
        isTrue,
      );

      // Dismiss the follow-up prompt -> NEVER shown again automatically.
      await reloadedSettings.markSignInPromptDismissed(
        totalAlertCount: 3,
        nowUtc: t0.add(SignInSheet.kReminderCooldown),
      );
      expect(
        SignInSheet.shouldPromptOnAlertCreation(
          authState: const AuthState.guest(),
          settings: reloadedSettings.settings,
          totalAlertCount: 5,
          nowUtc: t0.add(const Duration(days: 60)),
        ),
        isFalse,
      );
    });
  });

  group('AC6a SignInSheet widget behavior', () {
    testWidgets('hides Google button when not configured, supports Telegram recheck, and fits RTL 360px cleanly', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dir = Directory.systemTemp.createTempSync('ac6a_widget_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final settingsService = SettingsService(dir.path);
      await settingsService.load();
      await settingsService.updateSettings(
        settingsService.settings.copyWith(language: 'fa'),
      );

      var pollCalls = 0;
      final auth = AuthService(
        storage: _FakeAuthSecureStorage(),
        urlLauncher: (_) async => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_sheet_1',
                'poll_secret': 'secret_sheet_1',
                'deep_link': 'https://t.me/ANIPriceAlert_bot?start=login_nonce_sheet_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (req.url.path == '/api/auth/telegram/poll') {
            pollCalls++;
            return http.Response(
              jsonEncode({
                'status': 'ok',
                'session_token': 'sheet_tg_sess_1',
                'acct_id': 'acct_sheet_1',
                'providers': ['telegram'],
                'created': true,
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
        fcmTokenProvider: () async => 'fcm_sheet_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'api_key',
        googleServerClientId: '',
        telegramPollInterval: const Duration(minutes: 5),
      );
      await auth.init();

      bool? sheetResult;
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settingsService,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const Key('open_sheet_btn'),
                    onPressed: () async {
                      sheetResult = await SignInSheet.show(
                        ctx,
                        authService: auth,
                        settingsService: settingsService,
                      );
                    },
                    child: const Text('OPEN_SHEET'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_sheet_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sign_in_sheet')), findsOneWidget);
      expect(
        find.text(AppStrings.get('auth_signin_sheet_body', 'fa')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('sign_in_google_btn')), findsNothing);
      expect(find.byKey(const Key('sign_in_telegram_btn')), findsOneWidget);
      expect(find.byKey(const Key('sign_in_not_now_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap Telegram -> enters waitingForBot with "بررسی دوباره" & "لغو".
      await tester.tap(find.byKey(const Key('sign_in_telegram_btn')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();

      expect(find.byKey(const Key('sign_in_telegram_recheck_btn')), findsOneWidget);
      expect(find.byKey(const Key('sign_in_telegram_cancel_btn')), findsOneWidget);
      expect(pollCalls, 0);

      // Tap "بررسی دوباره" -> polls once, signs in, closes sheet returning true.
      await tester.tap(find.byKey(const Key('sign_in_telegram_recheck_btn')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();

      expect(pollCalls, 1);
      expect(sheetResult, isTrue);
      expect(auth.isSignedIn, isTrue);
      expect(find.byKey(const Key('sign_in_sheet')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('AC6a CreateAlertFlow integration', () {
    Future<void> launchCreateAlertFlowAndFillTarget(
      WidgetTester tester, {
      required _InMemoryRepo repo,
      required SettingsService settings,
      required AuthService authService,
      required void Function(bool? res) onPopped,
    }) async {
      tester.view.physicalSize = const Size(400, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ServerAlertService.authServiceForTesting = authService;
      ServerAlertService.httpClientForTesting = MockClient(
        (_) async => http.Response('{}', 200),
      );
      ServerAlertService.registerLoadFailedProvider(() => true);
      ServerAlertService.tripCircuitBreakerForTesting();
      CatalogSyncService.instance.resetForTesting(
        items: [
          CatalogItem(
            id: 'NVDA',
            symbol: 'NVDA',
            nameEn: 'NVIDIA Corporation',
            nameFa: 'سهام انویدیا',
            category: 'stock',
            marketName: 'NASDAQ',
            unit: r'$',
          ),
        ],
      );

      final registry = ExchangeRegistry();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AuthService>.value(value: authService),
            Provider<JsonAlertRuleRepository>.value(value: repo),
            Provider<ExchangeRegistry>.value(value: registry),
            ChangeNotifierProvider<SettingsService>.value(value: settings),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const Key('launch_flow_btn'),
                    onPressed: () async {
                      final res = await CreateAlertFlow.open(
                        ctx,
                        registry: registry,
                        repository: repo,
                      );
                      onPopped(res);
                    },
                    child: const Text('LAUNCH'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('launch_flow_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.ensureVisible(find.byKey(const Key('market_card_macro')));
      await tester.tap(find.byKey(const Key('market_card_macro')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.ensureVisible(find.text('NVDA · NASDAQ'));
      await tester.tap(find.text('NVDA · NASDAQ'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.ensureVisible(find.byKey(const Key('condition_tab_price_target')));
      await tester.tap(find.byKey(const Key('condition_tab_price_target')));
      await tester.pump();

      final aboveLabel = AppStrings.get('above_only', settings.settings.language);
      await tester.ensureVisible(find.text(aboveLabel));
      await tester.tap(find.text(aboveLabel));
      await tester.pump();

      final field = find.byKey(const Key('target_price_single_field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, '180');
      await tester.pump();
    }

    testWidgets('guest sees SignInSheet on 1st alert, dismissing saves choice and does not block 2nd alert', (tester) async {
      final dir = Directory.systemTemp.createTempSync('ac6a_flow_guest_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final settings = SettingsService(dir.path);
      await settings.load();
      await settings.updateSettings(
        const AppSettings(
          language: 'fa',
          showMarketEventsBanner: false,
        ),
      );

      final auth = AuthService(storage: _FakeAuthSecureStorage());
      await auth.init();
      final repo = _InMemoryRepo([]);
      bool? firstResult;

      await launchCreateAlertFlowAndFillTarget(
        tester,
        repo: repo,
        settings: settings,
        authService: auth,
        onPopped: (r) => firstResult = r,
      );

      await tester.tap(find.byKey(const Key('sticky_save_alert_btn')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Alert saved immediately and SignInSheet shown once.
      expect(repo.allRules.length, 1);
      expect(find.byKey(const Key('sign_in_sheet')), findsOneWidget);

      // Dismiss with "فعلاً نه" -> pops sheet & flow with true.
      await tester.tap(find.byKey(const Key('sign_in_not_now_btn')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      expect(firstResult, isTrue);
      expect(find.byKey(const Key('sign_in_sheet')), findsNothing);
      expect(settings.settings.signInPromptDismissCount, 1);
      expect(settings.settings.signInPromptDismissedAtUtc, isNotNull);

      // Creating 2nd alert immediately must NOT show SignInSheet and must succeed cleanly.
      bool? secondResult;
      await launchCreateAlertFlowAndFillTarget(
        tester,
        repo: repo,
        settings: settings,
        authService: auth,
        onPopped: (r) => secondResult = r,
      );
      await tester.tap(find.byKey(const Key('sticky_save_alert_btn')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      expect(repo.allRules.length, 2);
      expect(secondResult, isTrue);
      expect(find.byKey(const Key('sign_in_sheet')), findsNothing);
      final guestErr = tester.takeException();
      expect(
        guestErr,
        isNull,
        reason: guestErr is FlutterError
            ? guestErr.diagnostics.join('\n')
            : '$guestErr',
      );
    });

    testWidgets('signed-in user never sees SignInSheet when creating 1st alert', (tester) async {
      final dir = Directory.systemTemp.createTempSync('ac6a_flow_signed_in_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final settings = SettingsService(dir.path);
      await settings.load();
      await settings.updateSettings(
        const AppSettings(
          language: 'en',
          showMarketEventsBanner: false,
        ),
      );

      final auth = AuthService(storage: _FakeAuthSecureStorage());
      await auth.init();
      await auth.setSession('sess_signed_1', 'acct_signed_1', const ['google']);
      final repo = _InMemoryRepo([]);
      bool? createResult;

      await launchCreateAlertFlowAndFillTarget(
        tester,
        repo: repo,
        settings: settings,
        authService: auth,
        onPopped: (r) => createResult = r,
      );

      await tester.tap(find.byKey(const Key('sticky_save_alert_btn')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      expect(repo.allRules.length, 1);
      expect(createResult, isTrue);
      expect(find.byKey(const Key('sign_in_sheet')), findsNothing);
      final signedErr = tester.takeException();
      expect(
        signedErr,
        isNull,
        reason: signedErr is FlutterError
            ? signedErr.diagnostics.join('\n')
            : '$signedErr',
      );
    });
  });
}
