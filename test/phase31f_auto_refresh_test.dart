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
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'fa'})
      : _fakeSettings = AppSettings(
          language: language,
          showMarketEventsBanner: false,
        ),
        super('');

  @override
  AppSettings get settings => _fakeSettings;

  @override
  Future<void> updateSettings(AppSettings newSettings) async {
    _fakeSettings = newSettings;
    notifyListeners();
  }
}

class _NoopNotificationService implements NotificationServiceInterface {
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
    bool waitForSpeech = true,
    Duration maxWait = const Duration(seconds: 6),
  }) async {
    return AlertDispatchResult.shown;
  }
}

class _InMemoryAlertRuleRepository extends JsonAlertRuleRepository {
  final List<AlertRule> _seededRules;

  _InMemoryAlertRuleRepository(List<AlertRule> rules)
      : _seededRules = List<AlertRule>.from(rules),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_seededRules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_seededRules));

  @override
  int consumeRemovedCoinExNoticeCount() => 0;

  @override
  Future<bool> updateRule(
    String uuid,
    AlertRule Function(AlertRule current) mutate, {
    bool syncToServer = false,
  }) async {
    final idx = _seededRules.indexWhere((r) => r.uuid == uuid);
    if (idx < 0) return false;
    _seededRules[idx] = mutate(_seededRules[idx]);
    return true;
  }
}

AlertRule _makeRule({
  required String uuid,
  String exchangeId = 'global_stocks',
  String baseCurrency = 'AAPL',
  String counterCurrency = 'USD',
  String marketSymbol = 'AAPL',
  bool isActive = true,
  bool? serverMarketOpen,
  String? serverMarketState,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 250.0,
    basePrice: 220.0,
    lastCheckedPrice: 225.0,
    previousPrice: 220.0,
    isActive: isActive,
    serverMarketOpen: serverMarketOpen,
    serverMarketState: serverMarketState,
    createdAt: DateTime.utc(2026, 11, 29, 10, 0, 0),
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(440, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _flushAsyncRefresh(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pump();
}

Widget _buildTestApp({
  required _InMemoryAlertRuleRepository repo,
  required DateTime Function() clock,
  String language = 'fa',
}) {
  ServerAlertService.registerLoadFailedProvider(() => true);
  final registry = ExchangeRegistry();
  final settingsService = _FakeSettingsService(language: language);
  final scheduler = SchedulerService(
    alertRuleRepository: repo,
    exchangeRegistry: registry,
    notificationService: _NoopNotificationService(),
    settingsService: settingsService,
  );
  final isRtl = AppStrings.isRtl(language);

  return MultiProvider(
    key: UniqueKey(),
    providers: [
      Provider<JsonAlertRuleRepository>.value(value: repo),
      Provider<ExchangeRegistry>.value(value: registry),
      Provider<SchedulerService>.value(value: scheduler),
      ChangeNotifierProvider<SettingsService>.value(value: settingsService),
    ],
    child: MaterialApp(
      home: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: WatchlistPage(clock: clock),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;

  setUpAll(() async {
    testDir = Directory.systemTemp.createTempSync('phase31f_auto_refresh_');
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
    await FCMNotificationService.setCustomToken(
      'phase31f_test_fcm_token_0123456789abcdefghijklmnopqrstuvwxyz',
    );
  });

  tearDownAll(() {
    try {
      if (testDir.existsSync()) {
        testDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.resetServerStatusRefreshForTesting();
    ServerAlertService.setBaseUrlForTesting('https://example.invalid');
  });

  tearDown(() {
    ServerAlertService.resetSyncStateForTesting();
    ServerAlertService.resetServerStatusRefreshForTesting();
  });

  group('Phase 31f — WatchlistPage automatic server status refresh', () {
    testWidgets(
        '1. Opening WatchlistPage with an active rule fires exactly one GET after first frame',
        (tester) async {
      _setPhoneViewport(tester);
      final currentNow = DateTime.utc(2026, 12, 1, 12, 0, 0);
      final repo = _InMemoryAlertRuleRepository([
        _makeRule(uuid: 'rule-31f-open', isActive: true),
      ]);

      int getCount = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.startsWith('/api/alerts/')) {
          getCount++;
          return http.Response(
            jsonEncode([
              {
                'id': 'rule-31f-open',
                'exchange': 'global_stocks',
                'market_open': true,
                'market_state': 'OPEN',
                'last_checked_at': 1795950000.0,
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      await tester.pumpWidget(
        _buildTestApp(repo: repo, clock: () => currentNow),
      );
      await _flushAsyncRefresh(tester);

      expect(getCount, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '2. AppLifecycleState.resumed throttles before 60s and fires GET at >= 60s (and pull-to-refresh also triggers after 60s)',
        (tester) async {
      _setPhoneViewport(tester);
      var currentNow = DateTime.utc(2026, 12, 1, 12, 0, 0);
      final repo = _InMemoryAlertRuleRepository([
        _makeRule(uuid: 'rule-31f-resume', isActive: true),
      ]);

      int getCount = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.startsWith('/api/alerts/')) {
          getCount++;
          return http.Response(
            jsonEncode([
              {
                'id': 'rule-31f-resume',
                'exchange': 'global_stocks',
                'market_open': true,
                'market_state': 'OPEN',
                'last_checked_at': 1795950000.0 + getCount,
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      await tester.pumpWidget(
        _buildTestApp(repo: repo, clock: () => currentNow),
      );
      await _flushAsyncRefresh(tester);
      expect(getCount, 1);

      // Resume at +30s (< 60s) -> throttled, no new GET
      currentNow = currentNow.add(const Duration(seconds: 30));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushAsyncRefresh(tester);
      expect(getCount, 1);

      // Resume at +59s (< 60s) -> still throttled, no new GET
      currentNow = DateTime.utc(2026, 12, 1, 12, 0, 59);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushAsyncRefresh(tester);
      expect(getCount, 1);

      // Resume at +60s (>= 60s) -> fires 2nd GET
      currentNow = DateTime.utc(2026, 12, 1, 12, 1, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushAsyncRefresh(tester);
      expect(getCount, 2);

      // Pull-to-refresh (RefreshIndicator) after another 60s -> fires 3rd GET
      currentNow = DateTime.utc(2026, 12, 1, 12, 2, 5);
      await tester.fling(
        find.byType(ReorderableListView),
        const Offset(0, 320),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _flushAsyncRefresh(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(getCount, 3);
    });

    testWidgets(
        '3. Network error during auto-refresh fails silently without breaking WatchlistPage',
        (tester) async {
      _setPhoneViewport(tester);
      var currentNow = DateTime.utc(2026, 12, 1, 12, 0, 0);
      final repo = _InMemoryAlertRuleRepository([
        _makeRule(uuid: 'rule-31f-neterr', isActive: true),
      ]);

      int getAttempts = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        getAttempts++;
        throw const SocketException('Simulated offline network failure');
      });

      await tester.pumpWidget(
        _buildTestApp(repo: repo, clock: () => currentNow),
      );
      await _flushAsyncRefresh(tester);

      expect(getAttempts, 1);
      expect(tester.takeException(), isNull);
      expect(find.text('AAPL / USD'), findsOneWidget);

      // Resume after 65s with network failure still fails silently
      currentNow = currentNow.add(const Duration(seconds: 65));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushAsyncRefresh(tester);

      expect(getAttempts, 2);
      expect(tester.takeException(), isNull);
      expect(find.text('AAPL / USD'), findsOneWidget);
    });

    testWidgets(
        '4. No active rules (empty list or only inactive rules) sends zero GET requests on open, resume, or pull-to-refresh',
        (tester) async {
      _setPhoneViewport(tester);
      var currentNow = DateTime.utc(2026, 12, 1, 12, 0, 0);

      int getCount = 0;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        getCount++;
        return http.Response('[]', 200);
      });

      // Case A: Empty repository
      final emptyRepo = _InMemoryAlertRuleRepository(const []);
      await tester.pumpWidget(
        _buildTestApp(repo: emptyRepo, clock: () => currentNow),
      );
      await _flushAsyncRefresh(tester);
      expect(getCount, 0);

      // Case B: Repository with only inactive rules
      final inactiveRepo = _InMemoryAlertRuleRepository([
        _makeRule(uuid: 'rule-31f-inactive', isActive: false),
      ]);
      await tester.pumpWidget(
        _buildTestApp(repo: inactiveRepo, clock: () => currentNow),
      );
      await _flushAsyncRefresh(tester);
      expect(getCount, 0);

      // Resume after 120s with only inactive rules -> still 0 GETs
      currentNow = currentNow.add(const Duration(seconds: 120));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushAsyncRefresh(tester);
      expect(getCount, 0);

      // Pull-to-refresh with only inactive rules -> still 0 GETs
      await tester.fling(
        find.byType(ReorderableListView),
        const Offset(0, 320),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _flushAsyncRefresh(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(getCount, 0);
    });

    testWidgets(
        '5. Mock response market_open=true renders live dot and market_open=false renders closed dot on card',
        (tester) async {
      _setPhoneViewport(tester);
      var currentNow = DateTime.utc(2026, 12, 1, 12, 0, 0);
      final repo = _InMemoryAlertRuleRepository([
        _makeRule(
          uuid: 'rule-31f-dot',
          isActive: true,
          serverMarketOpen: null,
        ),
      ]);

      bool nextServerMarketOpen = true;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.startsWith('/api/alerts/')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'rule-31f-dot',
                'exchange': 'global_stocks',
                'market_open': nextServerMarketOpen,
                'market_state': nextServerMarketOpen ? 'OPEN' : 'CLOSED',
                'last_checked_at': currentNow.millisecondsSinceEpoch / 1000.0,
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      // Initial mount -> post-frame refresh returns market_open: true => live dot
      await tester.pumpWidget(
        _buildTestApp(repo: repo, clock: () => currentNow),
      );
      await _flushAsyncRefresh(tester);

      expect(find.byKey(const Key('alert_status_dot_live')), findsOneWidget);
      expect(find.byKey(const Key('alert_status_dot_closed')), findsNothing);

      // Advance 61s, flip server response to market_open: false, and resume app => closed dot
      nextServerMarketOpen = false;
      currentNow = currentNow.add(const Duration(seconds: 61));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushAsyncRefresh(tester);

      expect(find.byKey(const Key('alert_status_dot_closed')), findsOneWidget);
      expect(find.byKey(const Key('alert_status_dot_live')), findsNothing);
    });
  });
}
