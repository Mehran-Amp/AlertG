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
  int connectCount = 0;
  int disconnectCount = 0;
  final List<String> consumedTokens = [];
  final List<String> subscribedSkus = [];
  final List<String> purchasedSkus = [];

  List<PoolakeySkuDetail> skuDetails = const [];
  PoolakeyPurchaseInfo? nextPurchaseInfo;
  Object? nextError;
  List<PoolakeyPurchaseInfo> subscribedInventory = const [];
  List<PoolakeyPurchaseInfo> purchasedInventory = const [];

  @override
  Future<void> connect(String rsaPublicKey) async {
    connectCount++;
  }

  @override
  Future<void> disconnect() async {
    disconnectCount++;
  }

  @override
  Future<List<PoolakeySkuDetail>> getSkuDetails(
    List<String> skuIds, {
    required PoolakeyProductType productType,
  }) async =>
      skuDetails;

  @override
  Future<PoolakeyPurchaseInfo> purchase(String productId, {String? payload}) async {
    purchasedSkus.add(productId);
    if (nextError != null) throw nextError!;
    return nextPurchaseInfo!;
  }

  @override
  Future<PoolakeyPurchaseInfo> subscribe(String productId, {String? payload}) async {
    subscribedSkus.add(productId);
    if (nextError != null) throw nextError!;
    return nextPurchaseInfo!;
  }

  @override
  Future<bool> consume(String purchaseToken) async {
    consumedTokens.add(purchaseToken);
    return true;
  }

  @override
  Future<List<PoolakeyPurchaseInfo>> getAllPurchasedProducts() async => purchasedInventory;

  @override
  Future<List<PoolakeyPurchaseInfo>> getAllSubscribedProducts() async => subscribedInventory;
}

class _RecordingVerifier extends BillingVerificationClient {
  BillingVerifyResult verifyResult;
  int verifyCalls = 0;

  _RecordingVerifier({
    required this.verifyResult,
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
      const BillingEntitlementResult(
        ok: true,
        tier: SubscriptionTier.free,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CafeBazaarBillingAdapter (Poolakey)', () {
    test('canonicalCatalog exposes exact 6 prepaid SKUs and durationDays', () {
      expect(BillingPeriod.values, [
        BillingPeriod.quarterly,
        BillingPeriod.semiannual,
        BillingPeriod.yearly,
      ]);
      expect(BillingPeriod.quarterly.durationDays, 90);
      expect(BillingPeriod.semiannual.durationDays, 180);
      expect(BillingPeriod.yearly.durationDays, 365);
      expect(SubscriptionProduct.canonicalCatalog.length, 6);
      expect(
        SubscriptionProduct.canonicalCatalog.map((p) => p.skuId).toList(),
        const [
          'anipricealert_plus_quarterly',
          'anipricealert_plus_semiannual',
          'anipricealert_plus_yearly',
          'anipricealert_premium_quarterly',
          'anipricealert_premium_semiannual',
          'anipricealert_premium_yearly',
        ],
      );
      expect(
        SubscriptionProduct.forSelection(
          SubscriptionTier.plus,
          BillingPeriod.semiannual,
        ).durationDays,
        180,
      );
    });

    test('fails safe when RSA key or gateway is missing', () async {
      final noGateway = CafeBazaarBillingAdapter(rsaPublicKey: 'MIIBIjAN...');
      expect(noGateway.isConfigured, isFalse);
      final res1 = await noGateway.purchase(SubscriptionProduct.canonicalCatalog.first);
      expect(res1.status, PurchaseStatus.unavailable);

      final noKey = CafeBazaarBillingAdapter(
        rsaPublicKey: '',
        gateway: _FakePoolakeyGateway(),
      );
      expect(noKey.isConfigured, isFalse);
      final res2 = await noKey.purchase(SubscriptionProduct.canonicalCatalog.first);
      expect(res2.status, PurchaseStatus.unavailable);
    });

    test('fetches localized prices and disconnects cleanly', () async {
      final gw = _FakePoolakeyGateway()
        ..skuDetails = const [
          PoolakeySkuDetail(
            productId: SubscriptionProduct.skuPlusQuarterly,
            price: '249,000 تومان',
          ),
        ];
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.subscription,
        gateway: gw,
      );
      expect(adapter.isConfigured, isTrue);

      final products = await adapter.fetchProducts();
      final plusQuarterly = products.firstWhere(
        (p) => p.skuId == SubscriptionProduct.skuPlusQuarterly,
      );
      expect(plusQuarterly.localizedPrice, '249,000 تومان');
      expect(gw.connectCount, 1);
      expect(gw.disconnectCount, 1);
    });

    test('subscription purchase returns pendingVerification without granting client tier', () async {
      final gw = _FakePoolakeyGateway()
        ..nextPurchaseInfo = const PoolakeyPurchaseInfo(
          productId: SubscriptionProduct.skuPlusQuarterly,
          purchaseToken: 'bazaar_tok_123',
          orderId: 'ord_99',
        );
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.subscription,
        gateway: gw,
      );

      final out = await adapter.purchase(
        SubscriptionProduct.forSelection(SubscriptionTier.plus, BillingPeriod.quarterly),
        developerPayload: 'acct_1',
      );
      expect(out.status, PurchaseStatus.pendingVerification);
      expect(out.grantedTier, isNull);
      expect(out.receiptToken, 'bazaar_tok_123');
      expect(out.orderId, 'ord_99');
      expect(out.productType, 'subscription');
      expect(gw.subscribedSkus, [SubscriptionProduct.skuPlusQuarterly]);
      expect(gw.purchasedSkus, isEmpty);
      expect(gw.disconnectCount, 1);
    });

    test('consumable cancel maps to PurchaseStatus.cancelled', () async {
      final gw = _FakePoolakeyGateway()
        ..nextError = const PoolakeyException('user cancelled', isCancelled: true);
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );

      final out = await adapter.purchase(
        SubscriptionProduct.forSelection(SubscriptionTier.premium, BillingPeriod.yearly),
      );
      expect(out.status, PurchaseStatus.cancelled);
      expect(gw.purchasedSkus, [SubscriptionProduct.skuPremiumYearly]);
      expect(gw.disconnectCount, 1);
    });

    test('restorePurchases returns pendingReceipts from Poolakey inventory', () async {
      final gw = _FakePoolakeyGateway()
        ..subscribedInventory = const [
          PoolakeyPurchaseInfo(
            productId: SubscriptionProduct.skuPremiumQuarterly,
            purchaseToken: 'tok_restore_1',
          ),
        ];
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.subscription,
        gateway: gw,
      );

      final res = await adapter.restorePurchases();
      expect(res.restored, isFalse);
      expect(res.pendingReceipts.length, 1);
      expect(res.pendingReceipts.first.receiptToken, 'tok_restore_1');
      expect(gw.disconnectCount, 1);
    });
  });

  group('BillingVerificationClient', () {
    test('maps 200, 401, 409, and 503 responses accurately', () async {
      final okClient = BillingVerificationClient(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k1',
        httpClient: MockClient((req) async {
          expect(req.url.path, '/api/billing/verify');
          expect(req.headers['Authorization'], 'Bearer sess_1');
          expect(req.headers['X-API-Key'], 'k1');
          return http.Response(
            jsonEncode({
              'verified': true,
              'tier': 'plus',
              'expires_at': '2027-01-22T00:00:00Z',
              'should_consume': true,
            }),
            200,
          );
        }),
      );
      final okRes = await okClient.verifyPurchase(
        sessionToken: 'sess_1',
        store: StoreChannel.cafeBazaar,
        skuId: SubscriptionProduct.skuPlusQuarterly,
        purchaseToken: 'tok_1',
      );
      expect(okRes.status, BillingVerifyStatus.verified);
      expect(okRes.tier, SubscriptionTier.plus);
      expect(okRes.shouldConsume, isTrue);

      final replayClient = BillingVerificationClient(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k1',
        httpClient: MockClient((_) async => http.Response(
              jsonEncode({'detail': {'status': 'token_already_used'}}),
              409,
            )),
      );
      final replayRes = await replayClient.verifyPurchase(
        sessionToken: 'sess_1',
        store: StoreChannel.cafeBazaar,
        skuId: SubscriptionProduct.skuPlusQuarterly,
        purchaseToken: 'tok_1',
      );
      expect(replayRes.status, BillingVerifyStatus.rejected);
      expect(replayRes.errorCode, 'token_already_used');

      final pendingClient = BillingVerificationClient(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k1',
        httpClient: MockClient((_) async => http.Response('unavailable', 503)),
      );
      final pendingRes = await pendingClient.verifyPurchase(
        sessionToken: 'sess_1',
        store: StoreChannel.cafeBazaar,
        skuId: SubscriptionProduct.skuPlusQuarterly,
        purchaseToken: 'tok_1',
      );
      expect(pendingRes.status, BillingVerifyStatus.pendingVerification);

      final unauthClient = BillingVerificationClient(
        baseUrlProvider: () => 'https://example.com',
        apiKeyProvider: () => 'k1',
        httpClient: MockClient((_) async => http.Response('unauthorized', 401)),
      );
      final unauthRes = await unauthClient.verifyPurchase(
        sessionToken: 'sess_bad',
        store: StoreChannel.cafeBazaar,
        skuId: SubscriptionProduct.skuPlusQuarterly,
        purchaseToken: 'tok_1',
      );
      expect(unauthRes.status, BillingVerifyStatus.unauthorized);
    });
  });

  group('SubscriptionPlansPage CafeBazaar security guards', () {
    late Directory tempDir;

    setUpAll(() {
      tempDir = Directory.systemTemp.createTempSync('bazaar_billing_test_');
    });

    tearDownAll(() {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('consumable purchase grants tier and consumes ONLY after server verification', (tester) async {
      final runDir = tempDir.createTempSync('consume_ok_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await settings.setPalette(AppThemePalette.darkPurpleBlue);
        await auth.setSession('sess_ok', 'acct_ok', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway()
        ..nextPurchaseInfo = const PoolakeyPurchaseInfo(
          productId: SubscriptionProduct.skuPlusQuarterly,
          purchaseToken: 'tok_cons_99',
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
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 90)),
          shouldConsume: true,
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: SubscriptionPlansPage(
              billingAdapter: adapter,
              authService: auth,
              billingVerifier: verifier,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      for (int i = 0; i < 40; i++) {
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      await tester.pumpAndSettle();

      expect(verifier.verifyCalls, 1);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.plus);
      expect(gw.consumedTokens, ['tok_cons_99']);
    });

    testWidgets('pendingVerification from server NEVER grants tier or consumes token', (tester) async {
      final runDir = tempDir.createTempSync('pending_no_grant_');
      final settings = SettingsService(runDir.path);
      final auth = AuthService(storage: _InMemoryAuthStorage());
      await tester.runAsync(() async {
        await settings.setLanguage('fa');
        await auth.setSession('sess_ok', 'acct_ok', const ['telegram']);
      });

      final gw = _FakePoolakeyGateway()
        ..nextPurchaseInfo = const PoolakeyPurchaseInfo(
          productId: SubscriptionProduct.skuPlusQuarterly,
          purchaseToken: 'tok_pending_77',
        );
      final adapter = CafeBazaarBillingAdapter(
        rsaPublicKey: 'RSA_KEY_TEST',
        productType: PoolakeyProductType.consumable,
        gateway: gw,
      );
      final verifier = _RecordingVerifier(
        verifyResult: const BillingVerifyResult(
          status: BillingVerifyStatus.pendingVerification,
          errorCode: 'network_error',
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settings,
          child: MaterialApp(
            theme: settings.settings.buildThemeData(),
            home: SubscriptionPlansPage(
              billingAdapter: adapter,
              authService: auth,
              billingVerifier: verifier,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sub_primary_cta_btn')));
      for (int i = 0; i < 40; i++) {
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      await tester.pumpAndSettle();

      expect(verifier.verifyCalls, 1);
      expect(settings.settings.effectiveSubscriptionTier, SubscriptionTier.free);
      expect(gw.consumedTokens, isEmpty);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  group('CafeBazaar Poolakey static wiring', () {
    test('pubspec, Gradle, AndroidManifest, main.dart, and server.py are wired', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('flutter_poolakey:'));

      final rootGradle = File('android/build.gradle').readAsStringSync();
      expect(rootGradle, contains('https://jitpack.io'));
      expect(rootGradle, contains('androidExt.namespace = fallbackNs'));

      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(
        manifest,
        contains('com.farsitel.bazaar.permission.PAY_THROUGH_BAZAAR'),
      );
      expect(manifest, contains('android:name="com.farsitel.bazaar"'));

      final mainDart = File('lib/main.dart').readAsStringSync();
      expect(
        mainDart,
        contains('StoreBillingRegistry.registerPoolakeyGateway(FlutterPoolakeyGateway())'),
      );
      expect(mainDart, contains('StoreChannel.cafeBazaar'));
      expect(mainDart, contains('BillingVerificationClient.instance.fetchEntitlement'));

      final settingsService =
          File('lib/features/settings/services/settings_service.dart')
              .readAsStringSync();
      expect(settingsService, isNot(contains('isPremium: true')));

      final serverPy = File('server.py').readAsStringSync();
      expect(serverPy, contains('from app.routes.billing import router as billing_router'));
      expect(serverPy, contains('app.include_router(billing_router)'));
    });

    test('FlutterPoolakeyGateway does not log secrets or purchase tokens', () {
      final gatewayDart =
          File('lib/features/subscription/services/flutter_poolakey_gateway.dart')
              .readAsStringSync();
      expect(gatewayDart, isNot(contains('print(')));
      expect(gatewayDart, isNot(contains('debugPrint(')));
    });
  });
}
