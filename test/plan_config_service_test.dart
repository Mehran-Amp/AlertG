import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/subscription/models/subscription_tier.dart';
import 'package:bitcoin_checker/features/subscription/pages/subscription_plans_page.dart';
import 'package:bitcoin_checker/features/subscription/services/billing_adapter.dart';
import 'package:bitcoin_checker/features/subscription/services/plan_config_service.dart';
import 'package:bitcoin_checker/features/subscription/services/subscription_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    PlanEntitlements.clearRemoteOverrides();
  });

  group('PlanEntitlements.fromJson & remote overrides', () {
    test('merges valid overrides and ignores invalid/out-of-range fields', () {
      final parsed = PlanEntitlements.fromJson(
        SubscriptionTier.plus,
        <String, dynamic>{
          'max_active_alerts': 30,
          'allow_tts_voice': true,
          'min_crypto_interval_seconds': -10, // invalid -> fallback 30
          'max_event_reminders': 10,
          'all_themes_access': true,
        },
      );
      expect(parsed.maxActiveAlerts, 30);
      expect(parsed.allowTtsVoice, isTrue);
      expect(parsed.minCryptoIntervalSeconds, 30);
      expect(parsed.maxEventReminders, 10);
      expect(parsed.allowedThemePalettes.length, 10);
    });

    test('SubscriptionPolicy honors dynamic remote limits immediately', () {
      PlanEntitlements.applyRemoteOverrides(<SubscriptionTier, PlanEntitlements>{
        SubscriptionTier.plus: PlanEntitlements.fromJson(
          SubscriptionTier.plus,
          <String, dynamic>{'max_active_alerts': 30},
        ),
      });

      final allowed26th = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 25,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 30,
        enforceOverride: true,
      );
      expect(allowed26th.allowed, isTrue);

      final denied31st = SubscriptionPolicy.checkCreateOrEnableAlert(
        tier: SubscriptionTier.plus,
        currentActiveAlertCount: 30,
        isEditingActiveRule: false,
        isCrypto: true,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        bothWayBehavior: BothWayBehavior.oco,
        triggerMode: TriggerMode.recurring,
        checkIntervalSeconds: 30,
        enforceOverride: true,
      );
      expect(denied31st.allowed, isFalse);
      expect(denied31st.limitValue, 30);
    });
  });

  group('PlanConfigService fetch & disk cache', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('plan_cfg_test_');
    });

    tearDown(() {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('fetches server plans, saves cache, and restores offline on restart', () async {
      final svc = PlanConfigService(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k_test',
        cacheDirPath: tempDir.path,
        httpClient: MockClient((req) async {
          expect(req.url.path, '/api/billing/plans');
          expect(req.headers['X-API-Key'], 'k_test');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'schema_version': 1,
              'version': 4,
              'plans': <String, dynamic>{
                'plus': <String, dynamic>{'max_active_alerts': 32},
              },
            }),
            200,
          );
        }),
      );

      final ok = await svc.refreshFromServer(force: true);
      expect(ok, isTrue);
      expect(svc.activeVersion, 4);
      expect(PlanEntitlements.forTier(SubscriptionTier.plus).maxActiveAlerts, 32);

      // Simulate cold app restart offline: load directly from disk cache.
      PlanEntitlements.clearRemoteOverrides();
      expect(PlanEntitlements.forTier(SubscriptionTier.plus).maxActiveAlerts, 25);

      final offlineSvc = PlanConfigService(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k_test',
        httpClient: MockClient((_) async => http.Response('offline', 503)),
      );
      await offlineSvc.initialize(tempDir.path, refreshInBackground: false);
      expect(offlineSvc.activeVersion, 4);
      expect(PlanEntitlements.forTier(SubscriptionTier.plus).maxActiveAlerts, 32);

      // Failed refresh must keep existing cached overrides untouched.
      final refreshOk = await offlineSvc.refreshFromServer(force: true);
      expect(refreshOk, isFalse);
      expect(PlanEntitlements.forTier(SubscriptionTier.plus).maxActiveAlerts, 32);
    });

    testWidgets('SubscriptionPlansPage updates displayed alert count when server config refreshes', (tester) async {
      final settings = SettingsService(tempDir.path);
      await tester.runAsync(() => settings.setLanguage('en'));

      final cfgSvc = PlanConfigService(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k_test',
        cacheDirPath: tempDir.path,
        httpClient: MockClient((_) async => http.Response(
              jsonEncode(<String, dynamic>{
                'schema_version': 1,
                'version': 2,
                'plans': <String, dynamic>{
                  'plus': <String, dynamic>{'max_active_alerts': 30},
                },
              }),
              200,
            )),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: SubscriptionPlansPage(
              billingAdapter: StoreBillingRegistry.adapterFor(StoreChannel.cafeBazaar),
              planConfigService: cfgSvc,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('30'), findsOneWidget);
      expect(find.textContaining('Up to 30'), findsWidgets);
    });
  });
}
