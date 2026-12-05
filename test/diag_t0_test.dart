import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bitcoin_checker/core/services/fcm_notification_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/condition_evaluator.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/exchanges/base/exchange.dart';
import 'package:bitcoin_checker/features/exchanges/base/models/market_ticker.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/repositories/notification_repository.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';

class _CapturingNotificationService implements NotificationServiceInterface {
  int? lastId;

  @override
  Future<AlertDispatchResult> enqueueCriticalAlert({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? soundName,
    double volume = 1.0,
    bool soundEnabled = true,
    bool vibrationEnabled = true,
    bool flashEnabled = false,
    bool ttsEnabled = false,
    String? speechText,
    bool inAppFeedback = true,
    bool waitForSpeech = false,
    Duration maxWait = const Duration(seconds: 12),
  }) async {
    lastId = id;
    return AlertDispatchResult.shown;
  }
}

class _FakeExchange extends Exchange {
  final double price;
  _FakeExchange(this.price);

  @override
  String get id => 'binance';

  @override
  String get name => 'Fake Binance';

  @override
  String get defaultCounterCurrency => 'USDT';

  @override
  Future<MarketTicker> fetchTicker(CurrencyPair pair) async {
    return MarketTicker(
      exchangeId: id,
      pair: pair,
      lastPrice: price,
      volume24h: 0.0,
      timestamp: DateTime.now(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeExchangeRegistry implements ExchangeRegistry {
  final Exchange exchange;
  _FakeExchangeRegistry(this.exchange);

  @override
  Exchange? get(String exchangeId) =>
      exchangeId == exchange.id ? exchange : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

AlertRule _makeRule({
  required String uuid,
  AlertConditionType conditionType = AlertConditionType.priceThreshold,
  AlertDirection direction = AlertDirection.above,
  TriggerMode triggerMode = TriggerMode.oneShot,
  double? targetPrice = 50000.0,
  double? deltaAbsolute,
  double? basePrice,
  bool isActive = true,
  bool isTriggered = false,
  DateTime? lastTriggeredAt,
  DateTime? createdAt,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'BTC',
    counterCurrency: 'USDT',
    marketSymbol: 'BTCUSDT',
    exchangeId: 'binance',
    checkIntervalSeconds: 60,
    conditionType: conditionType,
    direction: direction,
    triggerMode: triggerMode,
    targetPrice: targetPrice,
    deltaAbsolute: deltaAbsolute,
    basePrice: basePrice,
    isActive: isActive,
    isTriggered: isTriggered,
    lastTriggeredAt: lastTriggeredAt,
    createdAt: createdAt ?? DateTime.utc(2026, 12, 1, 8, 0, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docsDir;

  setUpAll(() {
    docsDir = Directory.systemTemp.createTempSync('diag_t0_docs_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'getApplicationDocumentsDirectory') {
          return docsDir.path;
        }
        return null;
      },
    );
  });

  tearDownAll(() {
    try {
      if (docsDir.existsSync()) {
        docsDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() async {
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.resetServerStatusRefreshForTesting();
    ServerAlertService.setBaseUrlForTesting('https://example.invalid');
    ServerAlertService.httpClientForTesting = MockClient(
      (_) async => http.Response('{"ok":true}', 200),
    );
  });

  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    NotificationService.showBannerOverride = null;
    NotificationService.areNotificationsEnabledOverride = null;
    notificationSettingsDirOverride = null;
    AlertDedup.baseDirOverride = null;
    FCMNotificationService.sharedNotificationRepository = null;
    await ServerAlertService.clearPendingSyncStateForReset();
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.resetServerStatusRefreshForTesting();
  });

  group('Phase T0 Diagnostic Tests (no product edits)', () {
    // ادعا ۱: هر دو مسیر «شناسه‌ی نوتیفیکیشن» سرور و SchedulerService برای ruleهایی که hashCode منفی دارند، شناسه‌ی یکسان بدهند.
    test(
      'Claim 1 — Server FCM path and SchedulerService must emit the same notification ID even for negative hashCode rules',
      () async {
        final tmp = docsDir.createTempSync('claim1_');
        final repo = JsonAlertRuleRepository(tmp.path);
        await repo.load(syncToServer: false);

        String? negUuid;
        for (var i = 0; i < 2000; i++) {
          final candidate = 'diag-t0-neg-uuid-$i';
          if (candidate.hashCode < 0) {
            negUuid = candidate;
            break;
          }
        }
        final targetUuid = negUuid ?? '00000000-0000-4000-8000-000000000001';

        final rule = _makeRule(uuid: targetUuid, targetPrice: 50000.0);
        await repo.saveRule(rule, syncToServer: false);

        final capturingNotif = _CapturingNotificationService();
        final scheduler = SchedulerService(
          alertRuleRepository: repo,
          exchangeRegistry: _FakeExchangeRegistry(_FakeExchange(60000.0)),
          notificationService: capturingNotif,
        );

        await scheduler.evaluateSingleRule(rule, DateTime.now());
        final schedulerId = capturingNotif.lastId;

        int? serverId;
        NotificationService.areNotificationsEnabledOverride = true;
        AlertDedup.baseDirOverride = tmp;
        notificationSettingsDirOverride = tmp;
        FCMNotificationService.sharedNotificationRepository =
            NotificationRepository(tmp.path);
        NotificationService.showBannerOverride = ({
          required int id,
          required String title,
          required String body,
          String? payload,
        }) async {
          serverId = id;
        };

        await handleAlertDataMap(
          <String, dynamic>{
            'alert_id': targetUuid,
            'symbol': 'BTCUSDT',
            'exchange': 'binance',
            'price': '60000',
            'title': 'BTCUSDT alert',
            'body': 'Triggered',
            'tts_enabled': 'false',
            'sound_enabled': 'false',
            'vibration_enabled': 'false',
          },
          inApp: false,
          source: 'fcm',
        );

        expect(schedulerId, isNotNull);
        expect(serverId, isNotNull);
        expect(
          serverId,
          equals(schedulerId),
          reason:
              'Server notification ID ($serverId) and SchedulerService notification ID ($schedulerId) must match for uuid=$targetUuid (hashCode=${targetUuid.hashCode})',
        );
      },
    );

    // ادعا ۲: refreshServerAlertStatuses وقتی سرور is_active=false بدهد، قانون محلی را غیرفعال کند.
    test(
      'Claim 2 — refreshServerAlertStatuses must deactivate local rule when server returns is_active=false',
      () async {
        final tmp = docsDir.createTempSync('claim2_');
        final repo = JsonAlertRuleRepository(tmp.path);
        await repo.load(syncToServer: false);

        final rule = _makeRule(
          uuid: 'diag-t0-server-inactive',
          isActive: true,
          isTriggered: false,
        );
        await repo.saveRule(rule, syncToServer: false);

        ServerAlertService.httpClientForTesting = MockClient((request) async {
          return http.Response(
            jsonEncode([
              {
                'id': 'diag-t0-server-inactive',
                'is_active': false,
                'is_triggered': true,
                'last_triggered_at': 1795948500.0,
                'needs_attention': false,
                'needs_attention_reason': null,
                'last_checked_at': 1795948500.0,
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        await ServerAlertService.refreshServerAlertStatuses(
          repo,
          userId: 'diag@example.com',
          now: () => DateTime.utc(2026, 12, 1, 12, 0, 0),
        );

        final after = repo.allRules
            .firstWhere((r) => r.uuid == 'diag-t0-server-inactive');
        expect(
          after.isActive,
          isFalse,
          reason:
              'Local rule must be deactivated when server reports is_active=false',
        );
      },
    );

    // ادعا ۳: ConditionEvaluator برای absolutePriceChange با triggerMode=oneShot قانون را ببندد.
    test(
      'Claim 3 — ConditionEvaluator must close absolutePriceChange rule when triggerMode is oneShot',
      () {
        final rule = _makeRule(
          uuid: 'diag-t0-abs-oneshot',
          conditionType: AlertConditionType.absolutePriceChange,
          direction: AlertDirection.above,
          triggerMode: TriggerMode.oneShot,
          targetPrice: null,
          basePrice: 100.0,
          deltaAbsolute: 10.0,
          isActive: true,
          isTriggered: false,
        );

        final result = ConditionEvaluator.evaluate(
          rule: rule,
          currentPrice: 115.0,
        );

        expect(result.isTriggered, isTrue);
        expect(
          result.newIsActive,
          isFalse,
          reason:
              'oneShot absolutePriceChange must close the rule (newIsActive=false) on trigger',
        );
        expect(
          result.newIsTriggered,
          isTrue,
          reason:
              'oneShot absolutePriceChange must mark newIsTriggered=true on trigger',
        );
      },
    );

    // ادعا ۴: rearmRule و setCooldown هنگام نوشتن هم‌زمان با saveRule تغییر را گم نکنند.
    test(
      'Claim 4 — rearmRule and setCooldown must not lose updates during concurrent saveRule',
      () async {
        // Subcase A: rearmRule vs saveRule
        final tmpRearm = docsDir.createTempSync('claim4_rearm_');
        final repoUiRearm = JsonAlertRuleRepository(tmpRearm.path);
        final repoBgRearm = JsonAlertRuleRepository(tmpRearm.path);

        final r1 = _makeRule(
          uuid: 'diag-rearm-race',
          targetPrice: 50000.0,
          isActive: false,
          isTriggered: true,
        );
        await repoUiRearm.load(syncToServer: false);
        await repoUiRearm.saveRule(r1, syncToServer: false);
        await repoBgRearm.load(syncToServer: false);

        await Future.wait([
          repoUiRearm.saveRule(
            r1.copyWith(targetPrice: 60000.0),
            syncToServer: false,
          ),
          repoBgRearm.rearmRule('diag-rearm-race'),
        ]);

        final verifyRearm = JsonAlertRuleRepository(tmpRearm.path);
        await verifyRearm.load(syncToServer: false);
        final afterRearm = verifyRearm.allRules
            .firstWhere((r) => r.uuid == 'diag-rearm-race');

        expect(
          afterRearm.targetPrice,
          equals(60000.0),
          reason: 'saveRule targetPrice edit must survive concurrent rearmRule',
        );
        expect(
          afterRearm.isActive,
          isTrue,
          reason: 'rearmRule isActive=true must survive concurrent saveRule',
        );
        expect(
          afterRearm.isTriggered,
          isFalse,
          reason: 'rearmRule isTriggered=false must survive concurrent saveRule',
        );

        // Subcase B: setCooldown vs saveRule
        final tmpCooldown = docsDir.createTempSync('claim4_cooldown_');
        final repoUiCooldown = JsonAlertRuleRepository(tmpCooldown.path);
        final repoBgCooldown = JsonAlertRuleRepository(tmpCooldown.path);

        final r2 = _makeRule(
          uuid: 'diag-cooldown-race',
          targetPrice: 50000.0,
          isActive: true,
          isTriggered: false,
          lastTriggeredAt: null,
        );
        await repoUiCooldown.load(syncToServer: false);
        await repoUiCooldown.saveRule(r2, syncToServer: false);
        await repoBgCooldown.load(syncToServer: false);

        await Future.wait([
          repoUiCooldown.saveRule(
            r2.copyWith(targetPrice: 70000.0),
            syncToServer: false,
          ),
          repoBgCooldown.setCooldown(
            uuid: 'diag-cooldown-race',
            cooldownDuration: const Duration(minutes: 5),
          ),
        ]);

        final verifyCooldown = JsonAlertRuleRepository(tmpCooldown.path);
        await verifyCooldown.load(syncToServer: false);
        final afterCooldown = verifyCooldown.allRules
            .firstWhere((r) => r.uuid == 'diag-cooldown-race');

        expect(
          afterCooldown.targetPrice,
          equals(70000.0),
          reason:
              'saveRule targetPrice edit must survive concurrent setCooldown',
        );
        expect(
          afterCooldown.lastTriggeredAt,
          isNotNull,
          reason:
              'setCooldown lastTriggeredAt must survive concurrent saveRule',
        );
      },
    );

    // ادعا ۵: restoreUserAlertsFromCloud با وجود sync_pending.flag، قانون جدیدتر محلی را بازنویسی نکند.
    test(
      'Claim 5 — restoreUserAlertsFromCloud must not overwrite newer local rule when sync_pending.flag is present',
      () async {
        final tmp = docsDir.createTempSync('claim5_');
        final repo = JsonAlertRuleRepository(tmp.path);
        await repo.load(syncToServer: false);

        final syncFlag = File('${docsDir.path}/sync_pending.flag');
        syncFlag.writeAsStringSync(
          DateTime.utc(2026, 12, 1, 10, 0, 0).toIso8601String(),
          flush: true,
        );
        await ServerAlertService.refreshSyncPending();
        expect(ServerAlertService.syncPending, isTrue);

        final localNewerRule = _makeRule(
          uuid: 'diag-t0-pending-rule',
          targetPrice: 99000.0,
          createdAt: DateTime.utc(2026, 12, 1, 10, 0, 0),
        );
        await repo.saveRule(localNewerRule, syncToServer: false);

        final staleCloudRaw = _makeRule(
          uuid: 'diag-t0-pending-rule',
          targetPrice: 50000.0,
          createdAt: DateTime.utc(2026, 11, 1, 8, 0, 0),
        ).toJson();

        ServerAlertService.httpClientForTesting = MockClient((request) async {
          return http.Response(
            jsonEncode([
              {
                'id': 'diag-t0-pending-rule',
                'exchange': 'binance',
                'symbol': 'BTCUSDT',
                'raw_rule': staleCloudRaw,
                'needs_attention': false,
                'last_checked_at': 1795948465.0,
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        await ServerAlertService.restoreUserAlertsFromCloud(
          repository: repo,
          userEmail: 'owner@example.com',
        );

        final after = repo.allRules
            .firstWhere((r) => r.uuid == 'diag-t0-pending-rule');
        expect(
          after.targetPrice,
          equals(99000.0),
          reason:
              'Newer local rule protected by sync_pending.flag must not be overwritten by stale cloud restore',
        );
      },
    );

    // ادعا ۶: تایمر ۱۰ ثانیه‌ای load() قیمت تازه‌ی ویجت را پاک نکند.
    // وضعیت: غیرقابل تست در flutter test و چرا:
    // ۱) تایمر ۱۰ ثانیه‌ای داخل تابع خصوصی/ایزوله‌محور onBackgroundServiceStart(ServiceInstance)
    //    (lib/features/notifications/background/background_service_manager.dart:555-567) اجرا می‌شود و
    //    به سرویس پس‌زمینه‌ی واقعی اندروید (FlutterBackgroundService / ServiceInstance) وابسته است.
    // ۲) «قیمت تازه‌ی ویجت» در SharedPreferences اندروید ("FlutterSharedPreferences", کلید "flutter.widget_alerts_json")
    //    توسط کد کاتلین AlarmerAppWidgetProvider.kt نوشته می‌شود و بازنویسی آن داخل handler کاتلینی
    //    updateWidgetList در AlarmerNativePlugin.kt:217-240 و MainActivity.kt:166 انجام می‌گردد که در Dart VM
    //    (flutter test) قابل اجرا و راستی‌آزمایی end-to-end نیست؛ نیاز به Android Instrumented Test یا دستگاه واقعی دارد.
  });
}
