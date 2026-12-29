import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:anipricealert/core/services/auth_service.dart';
import 'package:anipricealert/core/services/server_alert_service.dart';
import 'package:anipricealert/features/alert_engine/models/alert_rule.dart';
import 'package:anipricealert/features/settings/pages/subpages/telegram_settings_page.dart';
import 'package:anipricealert/features/settings/services/settings_service.dart';
import 'package:anipricealert/features/subscription/models/subscription_tier.dart';

class _MemAuthStorage implements AuthSecureStorage {
  final Map<String, String> _map = <String, String>{};

  @override
  Future<String?> read({required String key}) async => _map[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _map.remove(key);
    } else {
      _map[key] = value;
    }
  }

  @override
  Future<void> delete({required String key}) async => _map.remove(key);
}

AlertRule _makeRule({String uuid = 'rule_tg_policy_1'}) {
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
    targetPrice: 95000,
    basePrice: 90000,
    lastCheckedPrice: 90000,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const lifecycleChannel = MethodChannel('com.faridamp.anipricealert/app_lifecycle');
  const notificationsChannel = MethodChannel('dexterous.com/flutter_local_notifications');

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tg_auth_policy_test_');
    ServerAlertService.resetSyncStateForTesting();

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(lifecycleChannel, (_) async => true);
    messenger.setMockMethodCallHandler(notificationsChannel, (_) async => true);
  });

  tearDown(() async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(lifecycleChannel, null);
    messenger.setMockMethodCallHandler(notificationsChannel, null);
    ServerAlertService.httpClientForTesting = null;
    ServerAlertService.resetSyncStateForTesting();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Telegram Auth & Subscription-Gated Bot Alerts', () {
    test('Telegram sign-in enables bot alerts when entitled and passes flag to poll', () async {
      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();

      Map<String, dynamic>? capturedPollBody;
      final auth = AuthService(
        storage: _MemAuthStorage(),
        settingsService: settingsService,
        urlLauncher: (_) async => true,
        fcmTokenProvider: () async => 'fcm_tok_1',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'test_key',
        telegramPollInterval: const Duration(milliseconds: 5),
        telegramAlertsAllowedProvider: () => true,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_1',
                'poll_secret': 'sec_1',
                'deep_link': 'https://t.me/ANIPriceAlert_bot?start=login_nonce_1',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (req.url.path == '/api/auth/telegram/poll') {
            capturedPollBody = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'status': 'ok',
                'session_token': 'sess_tg_1',
                'acct_id': 'acct_tg_1',
                'providers': ['telegram'],
                'created': true,
                'telegram_chat_id': '555666777',
                'telegram_alerts_enabled': true,
              }),
              200,
            );
          }
          if (req.url.path == '/api/account') {
            return http.Response(
              jsonEncode({
                'acct_id': 'acct_tg_1',
                'providers': [
                  {'provider': 'telegram', 'username': 'trader_tg'}
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await auth.init();

      final res = await auth.signInWithTelegram();

      expect(res.status, AuthResultStatus.ok);
      expect(capturedPollBody?['telegram_alerts_allowed'], isTrue);
      expect(res.telegramChatId, '555666777');
      expect(res.telegramAlertsEnabled, isTrue);
      expect(settingsService.settings.telegramChatId, '555666777');
      expect(settingsService.settings.telegramAlertsEnabled, isTrue);
    });

    test('Telegram sign-in still succeeds when unentitled but suppresses bot alerts', () async {
      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();

      Map<String, dynamic>? capturedPollBody;
      final auth = AuthService(
        storage: _MemAuthStorage(),
        settingsService: settingsService,
        urlLauncher: (_) async => true,
        fcmTokenProvider: () async => 'fcm_tok_2',
        baseUrlProvider: () => 'https://test.aisocialfeed.com',
        apiKeyProvider: () => 'test_key',
        telegramPollInterval: const Duration(milliseconds: 5),
        telegramAlertsAllowedProvider: () => false,
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/telegram/start') {
            return http.Response(
              jsonEncode({
                'nonce': 'nonce_2',
                'poll_secret': 'sec_2',
                'deep_link': 'https://t.me/ANIPriceAlert_bot?start=login_nonce_2',
                'expires_in': 600,
              }),
              200,
            );
          }
          if (req.url.path == '/api/auth/telegram/poll') {
            capturedPollBody = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'status': 'ok',
                'session_token': 'sess_tg_2',
                'acct_id': 'acct_tg_2',
                'providers': ['telegram'],
                'created': true,
                'telegram_chat_id': null,
                'telegram_alerts_enabled': false,
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await auth.init();

      final res = await auth.signInWithTelegram();

      expect(res.status, AuthResultStatus.ok);
      expect(capturedPollBody?['telegram_alerts_allowed'], isFalse);
      expect(res.telegramAlertsEnabled, isFalse);
      expect(settingsService.settings.telegramChatId, isNull);
      expect(settingsService.settings.telegramAlertsEnabled, isFalse);
    });

    test('syncTelegramAlertsFromAuth enforces SubscriptionPolicy checkTelegram', () async {
      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      final signedInAuth = AuthState.signedIn(
        acctId: 'acct_sync_1',
        providers: const <String>['telegram'],
      );

      await settingsService.syncTelegramAlertsFromAuth(
        chatId: '987654321',
        alertsEnabled: true,
        authState: signedInAuth,
        tierOverride: SubscriptionTier.free,
        enforceOverride: true,
      );
      expect(settingsService.settings.telegramChatId, '987654321');
      expect(settingsService.settings.telegramAlertsEnabled, isTrue);

      await settingsService.syncTelegramAlertsFromAuth(
        chatId: '987654321',
        alertsEnabled: true,
        authState: signedInAuth,
        tierOverride: SubscriptionTier.plus,
        enforceOverride: true,
      );
      expect(settingsService.settings.telegramChatId, '987654321');
      expect(settingsService.settings.telegramAlertsEnabled, isTrue);
    });

    test('createAlertOnServer and syncAllRulesToServer attach telegram_chat_id only when telegramAlertsEnabled is true', () async {
      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      await settingsService.update(
        settingsService.settings.copyWith(
          telegramChatId: '11223344',
          telegramAlertsEnabled: false,
        ),
      );

      Map<String, dynamic>? createBody;
      Map<String, dynamic>? syncBody;
      ServerAlertService.httpClientForTesting = MockClient((req) async {
        if (req.url.path == '/api/alerts') {
          createBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        if (req.url.path == '/api/alerts/sync') {
          syncBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'status': 'synced'}), 200);
        }
        return http.Response('{}', 200);
      });

      await ServerAlertService.createAlertOnServer(
        ruleId: 'rule_tg_policy_1',
        userId: 'acct_create_1',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 95000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      expect(createBody, isNotNull);
      expect(createBody!.containsKey('telegram_chat_id'), isFalse);

      await ServerAlertService.syncAllRulesToServer(
        [_makeRule(uuid: 'rule_tg_policy_1')],
        userId: 'acct_create_1',
      );
      final syncListOff = syncBody?['alerts'] as List?;
      expect(syncListOff, isNotNull);
      expect((syncListOff!.first as Map).containsKey('telegram_chat_id'), isFalse);

      await settingsService.update(
        settingsService.settings.copyWith(
          telegramChatId: '11223344',
          telegramAlertsEnabled: true,
        ),
      );

      createBody = null;
      syncBody = null;
      await ServerAlertService.createAlertOnServer(
        ruleId: 'rule_tg_policy_2',
        userId: 'acct_create_1',
        exchange: 'binance',
        symbol: 'BTCUSDT',
        targetPrice: 96000,
        condition: 'ABOVE',
        checkIntervalSeconds: 60,
      );
      expect(createBody?['telegram_chat_id'], '11223344');

      await ServerAlertService.syncAllRulesToServer(
        [_makeRule(uuid: 'rule_tg_policy_2')],
        userId: 'acct_create_1',
      );
      final syncListOn = syncBody?['alerts'] as List?;
      expect((syncListOn?.first as Map?)?['telegram_chat_id'], '11223344');
    });

    testWidgets('TelegramSettingsPage allows Free under TG-FREE1 and gates when disabled remotely', (tester) async {
      addTearDown(PlanEntitlements.clearRemoteOverrides);

      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      await settingsService.setSubscriptionTier(SubscriptionTier.free);

      final auth = AuthService(
        storage: _MemAuthStorage(),
        settingsService: settingsService,
      );
      await auth.setSession('tok_widget_1', 'acct_widget_1', const ['telegram']);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            Provider<AuthService>.value(value: auth),
          ],
          child: const MaterialApp(
            home: TelegramSettingsPage(subscriptionEnforceOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // TG-FREE1: Free users may configure Telegram (up to 2 alerts).
      expect(find.byKey(const Key('telegram_subscription_gate_card')), findsNothing);
      final freeSaveBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('telegram_save_connect_button')),
      );
      expect(freeSaveBtn.onPressed, isNotNull);

      // Remote override disabling Free Telegram alerts still triggers the gate card.
      PlanEntitlements.applyRemoteOverrides(<SubscriptionTier, PlanEntitlements>{
        SubscriptionTier.free: PlanEntitlements.fromJson(
          SubscriptionTier.free,
          const <String, dynamic>{'allow_telegram_alerts': false, 'max_telegram_alerts': 0},
        ),
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            Provider<AuthService>.value(value: auth),
          ],
          child: const MaterialApp(
            home: TelegramSettingsPage(subscriptionEnforceOverride: true),
          ),
        ),
      );
      // Force rebuild with updated remote override.
      await settingsService.setSubscriptionTier(SubscriptionTier.free);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('telegram_subscription_gate_card')), findsOneWidget);
      final gatedSaveBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('telegram_save_connect_button')),
      );
      expect(gatedSaveBtn.onPressed, isNull);

      await settingsService.setSubscriptionTier(
        SubscriptionTier.plus,
        expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 30)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('telegram_subscription_gate_card')), findsNothing);
      final enabledSaveBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('telegram_save_connect_button')),
      );
      expect(enabledSaveBtn.onPressed, isNotNull);
    });
  });
}
