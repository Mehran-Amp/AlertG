import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_api.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_form_page.dart';
import 'package:bitcoin_checker/features/iran_bourse/localization/bourse_strings.dart';
import 'package:bitcoin_checker/features/iran_bourse/models/bourse_quote.dart';
import 'package:bitcoin_checker/features/iran_bourse/pages/bourse_symbol_workspace_page.dart';
import 'package:bitcoin_checker/features/iran_bourse/services/iran_bourse_service.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

const String _foladId = '46348559193224090';

BourseQuote _liveQuote() => BourseQuote.tryParse({
      'price': 5400,
      'state': 'LIVE',
      'alert_eligible': true,
      'asOf': 1794726798,
      'symbol': _foladId,
      'ticker': 'فولاد',
      'name': 'فولاد مبارکه اصفهان',
      'prev_close': 5200,
      'close': 5350,
      'upper_limit': 5460,
      'lower_limit': 4940,
      'volume': 12500000,
      'unit': 'IRR',
    })!;

http.Response _okResponse() => http.Response.bytes(
      utf8.encode(jsonEncode({'status': 'ok'})),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

AlertRule _existingBourseRule({
  String uuid = 'bourse-edit-uuid-1',
  AlertConditionType conditionType = AlertConditionType.priceThreshold,
  AlertDirection direction = AlertDirection.above,
  BothWayBehavior bothWayBehavior = BothWayBehavior.oco,
  TriggerMode triggerMode = TriggerMode.oneShot,
  double? targetPrice = 5800.0,
  double? upperTargetPrice,
  String? upperNote,
  double? lowerTargetPrice,
  String? lowerNote,
  double? percent,
  double? deltaAbsolute,
  double? minQueueVolume,
  double? currentVolume,
  String? priceField,
  int checkIntervalSeconds = 300,
  String? customNote = 'یادداشت قبلی',
  String customSound = 'alarm_bell',
  bool soundEnabled = true,
  bool vibrationEnabled = false,
  bool flashEnabled = true,
  bool ttsEnabled = true,
  bool isActive = true,
  bool? serverNeedsAttention = false,
  String? serverNeedsAttentionReason,
  DateTime? serverLastCheckedAt,
  bool? serverMarketOpen = true,
  String? serverMarketState = 'OPEN',
  String? serverMarketNextOpenFa,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: 'فولاد',
    counterCurrency: bourseCurrency,
    marketSymbol: _foladId,
    exchangeId: bourseExchangeId,
    checkIntervalSeconds: checkIntervalSeconds,
    conditionType: conditionType,
    direction: direction,
    bothWayBehavior: bothWayBehavior,
    triggerMode: triggerMode,
    targetPrice: targetPrice,
    upperTargetPrice: upperTargetPrice,
    upperNote: upperNote,
    lowerTargetPrice: lowerTargetPrice,
    lowerNote: lowerNote,
    percent: percent,
    deltaAbsolute: deltaAbsolute,
    basePrice: 5200.0,
    lastCheckedPrice: 5400.0,
    previousPrice: 5200.0,
    currentVolume: currentVolume,
    customNote: customNote,
    customSound: customSound,
    language: 'fa',
    soundEnabled: soundEnabled,
    vibrationEnabled: vibrationEnabled,
    flashEnabled: flashEnabled,
    ttsEnabled: ttsEnabled,
    preferServerProxy: true,
    priceField: priceField,
    minQueueVolume: minQueueVolume,
    isActive: isActive,
    isTriggered: true,
    triggerCount: 2,
    serverNeedsAttention: serverNeedsAttention,
    serverNeedsAttentionReason: serverNeedsAttentionReason,
    serverLastCheckedAt: serverLastCheckedAt ?? DateTime.utc(2026, 11, 29, 11, 55),
    serverMarketOpen: serverMarketOpen,
    serverMarketState: serverMarketState,
    serverMarketNextOpenFa: serverMarketNextOpenFa,
    createdAt: DateTime.utc(2026, 11, 20, 8, 30),
  );
}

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

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;

  _InMemoryRepo(List<AlertRule> rules)
      : _rules = List<AlertRule>.from(rules),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_rules));

  @override
  int consumeRemovedCoinExNoticeCount() => 0;

  @override
  Future<void> saveRule(AlertRule rule, {bool syncToServer = true}) async {
    final idx = _rules.indexWhere((r) => r.uuid == rule.uuid);
    if (idx >= 0) {
      _rules[idx] = rule;
    } else {
      _rules.add(rule);
    }
  }
}

Future<void> _tapVisible(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');

  setUpAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
  });

  tearDownAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
  });

  group('BourseAlertDraft.toRule edit mode (existingRule)', () {
    test('preserves uuid, createdAt, isActive, and server status while clearing stale condition fields', () {
      final original = _existingBourseRule(
        uuid: 'keep-this-uuid-42',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.dualActive,
        targetPrice: null,
        upperTargetPrice: 5900,
        upperNote: 'فروش بالا',
        lowerTargetPrice: 4900,
        lowerNote: 'حمایت پایین',
        priceField: 'close',
        isActive: false,
        serverNeedsAttention: true,
        serverNeedsAttentionReason: 'unknown_symbol',
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenFa: 'شنبه ۰۸:۳۰',
      );

      final draft = BourseAlertDraft.fromQuote(
        _liveQuote(),
        kind: BourseAlertKind.queueBuy,
        direction: AlertDirection.above,
        amount: null,
        minQueueVolume: 2000000,
        note: 'صف خرید جدید',
        recurring: true,
        checkIntervalSeconds: 600,
      );

      final updated = draft.toRule(
        existingRule: original,
        customSound: 'alarm_siren',
        soundEnabled: true,
        vibrationEnabled: true,
      );

      expect(updated.uuid, 'keep-this-uuid-42');
      expect(updated.createdAt, original.createdAt);
      expect(updated.isActive, isFalse);
      expect(updated.triggerCount, 2);
      expect(updated.isTriggered, isFalse);
      expect(updated.serverNeedsAttention, isTrue);
      expect(updated.serverNeedsAttentionReason, 'unknown_symbol');
      expect(updated.serverLastCheckedAt, original.serverLastCheckedAt);
      expect(updated.serverMarketOpen, isFalse);
      expect(updated.serverMarketState, 'CLOSED');
      expect(updated.serverMarketNextOpenFa, 'شنبه ۰۸:۳۰');

      expect(updated.conditionType, AlertConditionType.queueBuy);
      expect(updated.minQueueVolume, 2000000.0);
      expect(updated.customNote, 'صف خرید جدید');
      expect(updated.checkIntervalSeconds, 600);
      expect(updated.triggerMode, TriggerMode.recurring);

      // Stale fields from previous two-way price condition are cleared.
      expect(updated.targetPrice, isNull);
      expect(updated.upperTargetPrice, isNull);
      expect(updated.lowerTargetPrice, isNull);
      expect(updated.upperNote, isNull);
      expect(updated.lowerNote, isNull);
      expect(updated.priceField, isNull);
      expect(updated.percent, isNull);
      expect(updated.deltaAbsolute, isNull);
    });
  });

  group('BourseAlertFormPage edit mode', () {
    testWidgets('prefills price rule with close price basis, hours interval, note & submits with same uuid', (t) async {
      final requests = <http.Request>[];
      final saved = <AlertRule>[];
      final api = BourseAlertApi(
        client: MockClient((r) async {
          requests.add(r);
          return _okResponse();
        }),
        baseUrl: () => 'https://srv.test',
        apiKey: () => 'k',
        userId: () async => 'u1',
        fcmToken: () async => 'tok',
      );

      final existing = _existingBourseRule(
        uuid: 'price-edit-uuid',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.below,
        targetPrice: 5100,
        priceField: 'close',
        checkIntervalSeconds: 7200, // 2 hours
        triggerMode: TriggerMode.recurring,
        customNote: 'حمایت مهم',
        customSound: 'alarm_bell',
        soundEnabled: true,
        vibrationEnabled: false,
        flashEnabled: true,
        ttsEnabled: true,
      );

      await t.pumpWidget(
        MaterialApp(
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: existing,
            api: api,
            onCreated: (r) async => saved.add(r),
          ),
        ),
      );

      expect(find.text('${BourseStrings.editAlert} • فولاد'), findsOneWidget);
      expect(find.text(BourseStrings.alertUpdateSubmit), findsOneWidget);
      expect(find.text(BourseStrings.alertSubmit), findsNothing);

      final amountField = t.widget<TextField>(find.byKey(const Key('bourse_form_amount')));
      expect(amountField.controller?.text, '5100');

      final intervalField = t.widget<TextField>(find.byKey(const Key('bourse_form_interval_value')));
      expect(intervalField.controller?.text, '2');

      final noteField = t.widget<TextField>(find.byKey(const Key('bourse_form_note')));
      expect(noteField.controller?.text, 'حمایت مهم');

      await t.enterText(find.byKey(const Key('bourse_form_amount')), '5050');
      await t.pump();

      await _tapVisible(t, find.byKey(const Key('bourse_form_submit')));
      expect(requests, hasLength(1));
      final body = jsonDecode(utf8.decode(requests.single.bodyBytes)) as Map<String, dynamic>;
      expect(body['id'], 'price-edit-uuid');
      expect(body['target_price'], 5050.0);
      expect(body['direction'], 'below');
      expect(body['check_interval_seconds'], 7200);
      expect(body['trigger_mode'], 'recurring');

      expect(saved, hasLength(1));
      expect(saved.single.uuid, 'price-edit-uuid');
      expect(saved.single.targetPrice, 5050.0);
      expect(saved.single.priceField, 'close');
      expect(saved.single.flashEnabled, isTrue);
      expect(saved.single.ttsEnabled, isTrue);
      expect(saved.single.vibrationEnabled, isFalse);
    });

    testWidgets('prefills all remaining Bourse kinds: two-way price, percent, absolute, queueBuy, queueSell, volumeAbove', (t) async {
      // 1. Two-way price
      final twoWay = _existingBourseRule(
        uuid: 'two-way-uuid',
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        bothWayBehavior: BothWayBehavior.dualActive,
        targetPrice: null,
        upperTargetPrice: 5600,
        upperNote: 'سقف',
        lowerTargetPrice: 5000,
        lowerNote: 'کف',
      );
      await t.pumpWidget(
        MaterialApp(
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: twoWay,
            onCreated: (_) async {},
          ),
        ),
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_upper_amount'))).controller?.text,
        '5600',
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_lower_amount'))).controller?.text,
        '5000',
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_upper_note'))).controller?.text,
        'سقف',
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_lower_note'))).controller?.text,
        'کف',
      );

      // 2. Percent change
      final pctRule = _existingBourseRule(
        uuid: 'pct-uuid',
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.above,
        targetPrice: null,
        percent: 3.5,
      );
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: pctRule,
            onCreated: (_) async {},
          ),
        ),
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_amount'))).controller?.text,
        '3.5',
      );

      // 3. Absolute change
      final absRule = _existingBourseRule(
        uuid: 'abs-uuid',
        conditionType: AlertConditionType.absolutePriceChange,
        direction: AlertDirection.below,
        targetPrice: null,
        deltaAbsolute: 250,
      );
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: absRule,
            onCreated: (_) async {},
          ),
        ),
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_amount'))).controller?.text,
        '250',
      );

      // 4. Queue Buy with minQueueVolume
      final qBuyRule = _existingBourseRule(
        uuid: 'qbuy-uuid',
        conditionType: AlertConditionType.queueBuy,
        direction: AlertDirection.above,
        targetPrice: null,
        minQueueVolume: 1500000,
      );
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: qBuyRule,
            onCreated: (_) async {},
          ),
        ),
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_min_queue_volume'))).controller?.text,
        '1500000',
      );

      // 5. Queue Sell
      final qSellRule = _existingBourseRule(
        uuid: 'qsell-uuid',
        conditionType: AlertConditionType.queueSell,
        direction: AlertDirection.below,
        targetPrice: null,
        minQueueVolume: 500000,
      );
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: qSellRule,
            onCreated: (_) async {},
          ),
        ),
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_min_queue_volume'))).controller?.text,
        '500000',
      );

      // 6. Volume Above
      final volRule = _existingBourseRule(
        uuid: 'vol-uuid',
        conditionType: AlertConditionType.volumeAbove,
        direction: AlertDirection.above,
        targetPrice: 25000000,
        currentVolume: 12500000,
      );
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: volRule,
            onCreated: (_) async {},
          ),
        ),
      );
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_amount'))).controller?.text,
        '25000000',
      );
    });

    testWidgets('local save failure in edit mode does NOT delete existing alert on server', (t) async {
      final methods = <String>[];
      final api = BourseAlertApi(
        client: MockClient((r) async {
          methods.add(r.method);
          return _okResponse();
        }),
        baseUrl: () => 'https://srv.test',
        apiKey: () => 'k',
        userId: () async => 'u1',
        fcmToken: () async => 'tok',
      );

      final existing = _existingBourseRule(uuid: 'no-delete-on-edit-fail');
      await t.pumpWidget(
        MaterialApp(
          home: BourseAlertFormPage(
            quote: _liveQuote(),
            initialRule: existing,
            api: api,
            onCreated: (_) async => throw Exception('disk full'),
          ),
        ),
      );

      await _tapVisible(t, find.byKey(const Key('bourse_form_submit')));

      expect(methods, ['POST']); // Must NOT send DELETE!
      expect(find.text(BourseStrings.alertUpdateFailed), findsOneWidget);
    });
  });

  group('BourseSymbolWorkspacePage edit fallback & WatchlistPage routing', () {
    testWidgets('opens BourseAlertFormPage immediately in edit mode even when live quote fetch fails', (t) async {
      final failingService = IranBourseService(
        client: MockClient((_) async => http.Response('error', 503)),
        baseUrl: () => 'https://srv.test',
        apiKey: () => 'k',
      );
      final existing = _existingBourseRule(
        uuid: 'offline-edit-uuid',
        targetPrice: 6100,
      );

      await t.pumpWidget(
        MaterialApp(
          home: BourseSymbolWorkspacePage(
            instrumentId: existing.marketSymbol,
            title: existing.baseCurrency,
            initialRule: existing,
            service: failingService,
            onCreated: (_) async {},
          ),
        ),
      );
      await t.pumpAndSettle();

      // Form is immediately accessible with prefilled value and non-blocking refresh error.
      expect(find.byType(BourseAlertFormPage), findsOneWidget);
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_amount'))).controller?.text,
        '6100',
      );
      expect(find.byKey(const Key('bourse_refresh_failure')), findsOneWidget);
    });

    Widget wrapWatchlist(List<AlertRule> rules) {
      ServerAlertService.registerLoadFailedProvider(() => true);
      final repo = _InMemoryRepo(rules);
      final registry = ExchangeRegistry();
      final settings = _FakeSettingsService(language: 'fa');
      final scheduler = SchedulerService(
        alertRuleRepository: repo,
        exchangeRegistry: registry,
        notificationService: _NoopNotificationService(),
        settingsService: settings,
      );
      return MultiProvider(
        key: UniqueKey(),
        providers: [
          Provider<JsonAlertRuleRepository>.value(value: repo),
          Provider<ExchangeRegistry>.value(value: registry),
          Provider<SchedulerService>.value(value: scheduler),
          ChangeNotifierProvider<SettingsService>.value(value: settings),
        ],
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: WatchlistPage(clock: () => DateTime.utc(2026, 11, 29, 12, 0)),
          ),
        ),
      );
    }

    testWidgets('tapping a Bourse card in WatchlistPage opens BourseAlertFormPage in edit mode', (t) async {
      t.view.physicalSize = const Size(440, 840);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      final bourseRule = _existingBourseRule(
        uuid: 'wl-bourse-1',
        targetPrice: 5950,
      );

      await t.pumpWidget(wrapWatchlist([bourseRule]));
      await t.pump();

      await t.tap(find.text('فولاد / IRR'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));

      expect(find.byType(BourseAlertFormPage), findsOneWidget);
      expect(find.byType(CreateAlertFlow), findsNothing);
      expect(find.text('${BourseStrings.editAlert} • فولاد'), findsOneWidget);
      expect(find.text(BourseStrings.alertUpdateSubmit), findsOneWidget);
      expect(
        t.widget<TextField>(find.byKey(const Key('bourse_form_amount'))).controller?.text,
        '5950',
      );
    });

    testWidgets('tapping a crypto card in WatchlistPage opens CreateAlertFlow (not BourseAlertFormPage)', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      final cryptoRule = AlertRule(
        uuid: 'wl-crypto-1',
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        triggerMode: TriggerMode.oneShot,
        targetPrice: 120000,
        basePrice: 90000,
        lastCheckedPrice: 95000,
        previousPrice: 90000,
        serverMarketOpen: true,
        createdAt: DateTime.utc(2026, 11, 29, 10, 0),
      );

      await t.pumpWidget(wrapWatchlist([cryptoRule]));
      await t.pump();

      await t.tap(find.text('BTC / USDT'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));

      expect(find.byType(CreateAlertFlow), findsOneWidget);
      expect(find.byType(BourseAlertFormPage), findsNothing);
    });
  });
}
