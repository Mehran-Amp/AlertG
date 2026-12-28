import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:anipricealert/core/services/auth_service.dart';
import 'package:anipricealert/features/settings/models/app_settings.dart';
import 'package:anipricealert/features/settings/services/settings_service.dart';
import 'package:anipricealert/features/subscription/models/subscription_tier.dart';
import 'package:anipricealert/features/subscription/pages/subscription_plans_page.dart';
import 'package:anipricealert/features/subscription/services/billing_adapter.dart';
import 'package:anipricealert/features/subscription/services/billing_verification_client.dart';

class _InMemoryAuthStorage implements AuthSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }
}

class _FakePoolakeyGateway implements PoolakeyGateway {
  final List<String> purchasedSkus = [];
  final List<String> subscribedSkus = [];
  final List<String> consumedTokens = [];

  PoolakeyPurchaseInfo? nextPurchaseInfo;
  List<PoolakeyPurchaseInfo> purchasedInventory = const [];
  List<PoolakeyPurchaseInfo> subscribedInventory = const [];

  @override
  Future<void> connect(String rsaPublicKey) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<List<PoolakeySkuDetail>> getSkuDetails(
    List<String> skuIds, {
    required PoolakeyProductType productType,
  }) async =>
      const [];

  @override
  Future<PoolakeyPurchaseInfo> purchase(
    String productId, {
    String? payload,
  }) async {
    purchasedSkus.add(productId);
    return nextPurchaseInfo!;
  }

  @override
  Future<PoolakeyPurchaseInfo> subscribe(
    String productId, {
    String? payload,
  }) async {
    subscribedSkus.add(productId);
    return nextPurchaseInfo!;
  }

  @override
  Future<bool> consume(String purchaseToken) async {
    consumedTokens.add(purchaseToken);
    return true;
  }

  @override
  Future<List<PoolakeyPurchaseInfo>> getAllPurchasedProducts() async =>
      purchasedInventory;

  @override
  Future<List<PoolakeyPurchaseInfo>> getAllSubscribedProducts() async =>
      subscribedInventory;
}

class _RecordingVerifier extends BillingVerificationClient {
  BillingVerifyResult verifyResult;
  BillingEntitlementResult entitlementResult;
  int verifyCalls = 0;

  _RecordingVerifier({
    required this.verifyResult,
    this.entitlementResult = const BillingEntitlementResult(
      ok: true,
      tier: SubscriptionTier.free,
    ),
  });

  @override
  Future<BillingVerifyResult> verifyPurchase({
    required String sessionToken,
    required StoreChannel store,
    required String skuId,
    required String purchaseToken,
    String? orderId,
    String? productType,
  }) async {
    verifyCalls++;
    return verifyResult;
  }

  @override
  Future<BillingEntitlementResult> fetchEntitlement({
    required String sessionToken,
  }) async =>
      entitlementResult;
}

Future<void> _pumpUntilIdle(WidgetTester tester) async {
  for (int i = 0; i < 40; i++) {
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BillingVerificationClient BILL-C2 parsing', () {
    test('maps 409 lower_tier_active (nested detail and top-level status)', () async {
      for (final payload in const [
        {
          'detail': {'status': 'lower_tier_active'},
        },
        {
          'status': 'lower_tier_active',
        },
      ]) {
        final client = BillingVerificationClient(
          baseUrlProvider: () => 'https://example.com',
          apiKeyProvider: () => 'k1',
          httpClient: MockClient(
            (_) async => http.Response(jsonEncode(payload), 409),
          ),
        );

        final res = await client.verifyPurchase(
          sessionToken: 'sess_fake',
          store: StoreChannel.cafeBazaar,
          skuId: SubscriptionProduct.skuPlusQuarterly,
          purchaseToken: 'tok_fake_409',
        );

        expect(res.status, BillingVerifyStatus.lowerTierActive);
        expect(res.errorCode, 'lower_tier_active');
        expect(res.isVerified, isFalse);
        expect(res.shouldConsume, isFalse);
      }
    });

    test('parses optional previous_tier and replaced_days safely when present or absent', () async {
      final withFieldsClient = BillingVerificationClient(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k1',
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'verified': true,
              'tier': 'premium',
              'expires_at': '2027-03-28T00:00:00Z',
              'should_consume': true,
              'previous_tier': 'plus',
              'replaced_days': 10,
            }),
            200,
          ),
        ),
      );
      final resWithFields = await withFieldsClient.verifyPurchase(
        sessionToken: 'sess_fake',
        store: StoreChannel.cafeBazaar,
        skuId: SubscriptionProduct.skuPremiumQuarterly,
        purchaseToken: 'tok_fake_upgrade',
      );
      expect(resWithFields.status, BillingVerifyStatus.verified);
      expect(resWithFields.tier, SubscriptionTier.premium);
      expect(resWithFields.previousTier, 'plus');
      expect(resWithFields.replacedDays, 10);

      final withoutFieldsClient = BillingVerificationClient(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k1',
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'verified': true,
              'tier': 'plus',
              'expires_at': '2027-03-28T00:00:00Z',
              'should_consume': true,
            }),
            200,
          ),
        ),
      );
      final resWithoutFields = await withoutFieldsClient.verifyPurchase(
        sessionToken: 'sess_fake',
        store: StoreChannel.cafeBazaar,
        skuId: SubscriptionProduct.skuPlusQuarterly,
        purchaseToken: 'tok_fake_new',
      );
      expect(resWithoutFields.status, BillingVerifyStatus.verified);
      expect(resWithoutFields.tier, SubscriptionTier.plus);
      expect(resWithoutFields.previousTier, isNull);
      expect(resWithoutFields.replacedDays, isNull);
    });
  });

  group('SubscriptionPlansPage BILL-C2 upgrade/downgrade/renewal', () {
    late Directory tempDir;

    setUpAll(() {
      tempDir = Directory.systemTemp.createTempSync('sub_upgrade_confirm_');
    });

    tearDownAll(() {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> pumpPlansPage(
      WidgetTester tester, {
      required SettingsService settings,
      required AuthService auth,
      required CafeBazaarBillingAdapter adapter,
      required BillingVerificationClient verifier,
      SubscriptionTier? initialSelectedTier,
    }) async {
      tester.view.physicalSize = const Size(360 * 2, 780 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: SubscriptionPlansPage(
              billingAdapter: adapter,
              authService: auth,
              billingVerifier: verifier,
              initialSelectedTier: initialSelectedTier,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('(1) upgrade keeps Continue disabled until checkbox is ticked, then calls purchase', (tester) async {
      final runDir = tempDir.createTempSync('upgrade_ok_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await settings.setSubscriptionTier(
          SubscriptionTier.plus,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 10)),
          storeChannel: StoreChannel.cafeBazaar,
        );
        await auth.setSession('sess_fake', 'acct_fake', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway()
        ..nextPurchaseInfo = const PoolakeyPurchaseInfo(
          productId: SubscriptionProduct.skuPremiumQuarterly,
          purchaseToken: 'tok_fake_up',
        );
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: BillingVerifyResult(
          status: BillingVerifyStatus.verified,
          tier: SubscriptionTier.premium,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 90)),
          shouldConsume: true,
          previousTier: 'plus',
          replacedDays: 10,
        ),
      );

      await pumpPlansPage(
        tester,
        settings: settings,
        auth: auth,
        adapter: adapter,
        verifier: verifier,
        initialSelectedTier: SubscriptionTier.premium,
      );

      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      await tester.pumpAndSettle();

      // Dialog must appear with remaining days message and disabled Continue button.
      expect(find.byKey(const Key('sub_upgrade_confirm_dialog')), findsOneWidget);
      expect(find.textContaining('جایگزین می‌شود'), findsOneWidget);
      expect(find.textContaining('پلاس'), findsWidgets);
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const Key('sub_upgrade_confirm_continue_btn')),
            )
            .onPressed,
        isNull,
      );
      expect(gw.purchasedSkus, isEmpty);

      // Tick checkbox -> Continue becomes enabled.
      await tester.tap(find.byKey(const Key('sub_upgrade_confirm_checkbox')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const Key('sub_upgrade_confirm_continue_btn')),
            )
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key('sub_upgrade_confirm_continue_btn')));
      await _pumpUntilIdle(tester);

      expect(gw.purchasedSkus, [SubscriptionProduct.skuPremiumQuarterly]);
      expect(verifier.verifyCalls, 1);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.premium);
      expect(gw.consumedTokens, ['tok_fake_up']);
    });

    testWidgets('(2) cancelling upgrade dialog calls purchase 0 times', (tester) async {
      final runDir = tempDir.createTempSync('upgrade_cancel_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await settings.setSubscriptionTier(
          SubscriptionTier.plus,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 12)),
          storeChannel: StoreChannel.cafeBazaar,
        );
        await auth.setSession('sess_fake', 'acct_fake', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway();
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: const BillingVerifyResult(
          status: BillingVerifyStatus.rejected,
        ),
      );

      await pumpPlansPage(
        tester,
        settings: settings,
        auth: auth,
        adapter: adapter,
        verifier: verifier,
        initialSelectedTier: SubscriptionTier.premium,
      );

      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sub_upgrade_confirm_dialog')), findsOneWidget);

      await tester.tap(find.byKey(const Key('sub_upgrade_confirm_cancel_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sub_upgrade_confirm_dialog')), findsNothing);
      expect(gw.purchasedSkus, isEmpty);
      expect(verifier.verifyCalls, 0);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.plus);
    });

    testWidgets('(3) downgrade disables purchase button with explanation and calls purchase 0 times', (tester) async {
      final runDir = tempDir.createTempSync('downgrade_block_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await settings.setSubscriptionTier(
          SubscriptionTier.premium,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 20)),
          storeChannel: StoreChannel.cafeBazaar,
        );
        await auth.setSession('sess_fake', 'acct_fake', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway();
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: const BillingVerifyResult(
          status: BillingVerifyStatus.rejected,
        ),
      );

      await pumpPlansPage(
        tester,
        settings: settings,
        auth: auth,
        adapter: adapter,
        verifier: verifier,
        initialSelectedTier: SubscriptionTier.plus,
      );

      expect(find.byKey(const Key('sub_downgrade_blocked_text')), findsOneWidget);
      expect(
        find.text('تا پایان پلن فعلی امکان خرید پلن پایین‌تر نیست'),
        findsOneWidget,
      );
      final cta = tester.widget<ElevatedButton>(
        find.byKey(const Key('sub_primary_cta_btn')),
      );
      expect(cta.onPressed, isNull);

      await tester.tap(
        find.byKey(const Key('sub_primary_cta_btn')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      expect(gw.purchasedSkus, isEmpty);
      expect(verifier.verifyCalls, 0);
    });

    testWidgets('(4) renewing the same active tier opens NO dialog and calls purchase directly', (tester) async {
      final runDir = tempDir.createTempSync('renew_same_tier_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await settings.setSubscriptionTier(
          SubscriptionTier.plus,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 15)),
          storeChannel: StoreChannel.cafeBazaar,
        );
        await auth.setSession('sess_fake', 'acct_fake', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway()
        ..nextPurchaseInfo = const PoolakeyPurchaseInfo(
          productId: SubscriptionProduct.skuPlusQuarterly,
          purchaseToken: 'tok_fake_renew',
        );
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: BillingVerifyResult(
          status: BillingVerifyStatus.verified,
          tier: SubscriptionTier.plus,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 105)),
          shouldConsume: true,
        ),
      );

      await pumpPlansPage(
        tester,
        settings: settings,
        auth: auth,
        adapter: adapter,
        verifier: verifier,
        initialSelectedTier: SubscriptionTier.plus,
      );

      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      await _pumpUntilIdle(tester);

      expect(find.byKey(const Key('sub_upgrade_confirm_dialog')), findsNothing);
      expect(gw.purchasedSkus, [SubscriptionProduct.skuPlusQuarterly]);
      expect(verifier.verifyCalls, 1);
      expect(gw.consumedTokens, ['tok_fake_renew']);
    });

    testWidgets('(5) 409 lower_tier_active shows support message without changing local tier or consuming token', (tester) async {
      final runDir = tempDir.createTempSync('lower_tier_409_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await auth.setSession('sess_fake', 'acct_fake', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway()
        ..nextPurchaseInfo = const PoolakeyPurchaseInfo(
          productId: SubscriptionProduct.skuPlusQuarterly,
          purchaseToken: 'tok_fake_lower',
        );
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: const BillingVerifyResult(
          status: BillingVerifyStatus.lowerTierActive,
          errorCode: 'lower_tier_active',
        ),
      );

      await pumpPlansPage(
        tester,
        settings: settings,
        auth: auth,
        adapter: adapter,
        verifier: verifier,
        initialSelectedTier: SubscriptionTier.plus,
      );

      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      await _pumpUntilIdle(tester);

      expect(verifier.verifyCalls, 1);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.free);
      expect(gw.consumedTokens, isEmpty);
      expect(
        find.text('خرید اعمال نشد و مصرف نشده؛ با پشتیبانی تماس بگیرید'),
        findsOneWidget,
      );
    });

    testWidgets('restore skips duplicate lower_tier_active tokens and shows support message only once', (tester) async {
      final runDir = tempDir.createTempSync('restore_lower_tier_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await settings.setSubscriptionTier(
          SubscriptionTier.premium,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 30)),
          storeChannel: StoreChannel.cafeBazaar,
        );
        await auth.setSession('sess_fake', 'acct_fake', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway()
        ..purchasedInventory = const [
          PoolakeyPurchaseInfo(
            productId: SubscriptionProduct.skuPlusQuarterly,
            purchaseToken: 'tok_dup_1',
          ),
          PoolakeyPurchaseInfo(
            productId: SubscriptionProduct.skuPlusQuarterly,
            purchaseToken: 'tok_dup_1',
          ),
          PoolakeyPurchaseInfo(
            productId: SubscriptionProduct.skuPlusSemiannual,
            purchaseToken: 'tok_other_2',
          ),
        ];
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: const BillingVerifyResult(
          status: BillingVerifyStatus.lowerTierActive,
          errorCode: 'lower_tier_active',
        ),
        entitlementResult: BillingEntitlementResult(
          ok: true,
          tier: SubscriptionTier.premium,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 30)),
        ),
      );

      await pumpPlansPage(
        tester,
        settings: settings,
        auth: auth,
        adapter: adapter,
        verifier: verifier,
      );

      await tester.tap(find.byKey(const Key('sub_restore_btn')));
      await _pumpUntilIdle(tester);

      // Duplicate token sent only once (2 distinct tokens total), no consume, tier unchanged.
      expect(verifier.verifyCalls, 2);
      expect(gw.consumedTokens, isEmpty);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.premium);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('خرید اعمال نشد و مصرف نشده؛ با پشتیبانی تماس بگیرید'),
        findsOneWidget,
      );
    });
  });

  group('Token logging hygiene', () {
    test('billing verification client and plans page do not call print or debugPrint', () {
      for (final path in const [
        'lib/features/subscription/services/billing_verification_client.dart',
        'lib/features/subscription/pages/subscription_plans_page.dart',
      ]) {
        final content = File(path).readAsStringSync();
        expect(content, isNot(contains('print(')), reason: path);
        expect(content, isNot(contains('debugPrint(')), reason: path);
      }
    });
  });
}
