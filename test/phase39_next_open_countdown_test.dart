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
import 'package:bitcoin_checker/core/utils/countdown_formatter.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_last_checked_helper.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/market_events/models/market_event.dart';
import 'package:bitcoin_checker/features/market_events/utils/event_schedule_formatter.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';
import 'package:bitcoin_checker/features/watchlist/utils/check_now_feedback_helper.dart';

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({
    String language = 'fa',
    bool persianPriceDigits = true,
  })  : _fakeSettings = AppSettings(
          language: language,
          persianPriceDigits: persianPriceDigits,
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
  bool? serverMarketOpen,
  String? serverMarketState,
  String? serverMarketNextOpenFa,
  int? serverMarketNextOpenUtc,
  int? serverNowUtc,
  DateTime? serverLastCheckedAt,
  DateTime? lastCheckedAt,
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
    serverMarketOpen: serverMarketOpen,
    serverMarketState: serverMarketState,
    serverMarketNextOpenFa: serverMarketNextOpenFa,
    serverMarketNextOpenUtc: serverMarketNextOpenUtc,
    serverNowUtc: serverNowUtc,
    serverLastCheckedAt: serverLastCheckedAt,
    lastCheckedAt: lastCheckedAt,
    createdAt: DateTime.utc(2026, 12, 4, 8, 0, 0),
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(440, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _wrapWatchlistPage({
  required List<AlertRule> rules,
  required DateTime Function() clock,
  String language = 'fa',
  bool persianPriceDigits = true,
}) {
  ServerAlertService.registerLoadFailedProvider(() => true);
  final repo = _InMemoryAlertRuleRepository(rules);
  final registry = ExchangeRegistry();
  final settingsService = _FakeSettingsService(
    language: language,
    persianPriceDigits: persianPriceDigits,
  );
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
    testDir = Directory.systemTemp.createTempSync('phase39_countdown_');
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
      'phase39_test_fcm_token_0123456789abcdefghijklmnopqrstuvwxyz',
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

  group('Phase E2 — AlertRule model + clock offset sync', () {
    test('AlertRule serializes, deserializes, and clears serverMarketNextOpenUtc and serverNowUtc', () {
      final rule = _makeRule(
        uuid: 'e2-rt-1',
        serverMarketOpen: false,
        serverMarketNextOpenUtc: 1796722200,
        serverNowUtc: 1796531400,
      );

      final jsonMap = rule.toJson();
      expect(jsonMap['serverMarketNextOpenUtc'], 1796722200);
      expect(jsonMap['serverNowUtc'], 1796531400);

      final parsed = AlertRule.fromJson(jsonMap);
      expect(parsed.serverMarketNextOpenUtc, 1796722200);
      expect(parsed.serverNowUtc, 1796531400);
      expect(parsed, equals(rule));

      final cleared = parsed.copyWith(
        clearServerMarketNextOpenUtc: true,
        clearServerNowUtc: true,
      );
      expect(cleared.serverMarketNextOpenUtc, isNull);
      expect(cleared.serverNowUtc, isNull);
      final clearedJson = cleared.toJson();
      expect(clearedJson.containsKey('serverMarketNextOpenUtc'), isFalse);
      expect(clearedJson.containsKey('serverNowUtc'), isFalse);
    });

    test('refreshServerAlertStatuses and restoreUserAlertsFromCloud populate fields and compute clockOffset = serverNow - deviceNow', () async {
      final repoDir = testDir.createTempSync('e2_sync_');
      final repo = JsonAlertRuleRepository(repoDir.path);
      ServerAlertService.registerLoadFailedProvider(() => true);

      final seeded = _makeRule(
        uuid: 'e2-refresh-rule',
        exchangeId: 'global_stocks',
        baseCurrency: 'AAPL',
        counterCurrency: 'USD',
        marketSymbol: 'AAPL',
      );
      await repo.saveRule(seeded, syncToServer: false);

      // True server time: 2026-12-05 12:00:00 UTC (1764936000)
      // Wrong device clock: 2 hours FAST -> 2026-12-05 14:00:00 UTC (1764943200)
      // Expected clockOffset = serverNow - deviceNow = -7200 seconds (-2h)
      final serverNowSec = DateTime.utc(2026, 12, 5, 12, 0, 0).millisecondsSinceEpoch ~/ 1000;
      final wrongDeviceNow = DateTime.utc(2026, 12, 5, 14, 0, 0);
      final nextOpenSec = serverNowSec + const Duration(days: 2, hours: 5).inSeconds;

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.startsWith('/api/alerts/')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'e2-refresh-rule',
                'exchange': 'global_stocks',
                'market_open': false,
                'market_state': 'WEEKEND_CLOSED',
                'market_next_open_fa': 'دوشنبه ساعت ۱۷:۰۰ به وقت تهران',
                'market_next_open_utc': nextOpenSec,
                'server_now_utc': serverNowSec,
                'raw_rule': seeded.toJson(),
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final count = await ServerAlertService.refreshServerAlertStatuses(
        repo,
        userId: 'user_default',
        now: () => wrongDeviceNow,
      );
      expect(count, 1);

      final updated = repo.allRules.single;
      expect(updated.serverMarketOpen, isFalse);
      expect(updated.serverMarketNextOpenUtc, nextOpenSec);
      expect(updated.serverNowUtc, serverNowSec);
      expect(ServerAlertService.serverClockOffsetSeconds, -7200);
      expect(
        ServerAlertService.adjustedNowUtc(wrongDeviceNow),
        DateTime.fromMillisecondsSinceEpoch(serverNowSec * 1000, isUtc: true),
      );

      // Also verify restoreUserAlertsFromCloud maps both fields and updates clockOffset
      ServerAlertService.resetSyncStateForTesting();
      final alertsFile = File('${testDir.path}/alerts.json');
      if (alertsFile.existsSync()) {
        alertsFile.deleteSync();
      }
      final wrongDeviceNow2 = DateTime.utc(2026, 12, 5, 11, 0, 0); // 1h SLOW
      final serverNowSec2 = serverNowSec;
      final nextOpenSec2 = serverNowSec2 + const Duration(days: 3, hours: 2).inSeconds;
      ServerAlertService.clockForTesting = () => wrongDeviceNow2;
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'id': 'e2-restore-rule',
              'exchange': 'global_stocks',
              'market_open': false,
              'market_state': 'WEEKEND_CLOSED',
              'market_next_open_utc': nextOpenSec2,
              'server_now_utc': serverNowSec2,
              'raw_rule': seeded.copyWith().toJson()..['uuid'] = 'e2-restore-rule',
            },
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final restoredCount = await ServerAlertService.restoreUserAlertsFromCloud(
        userEmail: 'user_default',
      );
      expect(restoredCount, 1);
      expect(ServerAlertService.serverClockOffsetSeconds, 3600);

      final restoredRepo = JsonAlertRuleRepository(testDir.path);
      await restoredRepo.load();
      final restoredRule = restoredRepo.allRules.singleWhere(
        (r) => r.uuid == 'e2-restore-rule',
      );
      expect(restoredRule.serverMarketNextOpenUtc, nextOpenSec2);
      expect(restoredRule.serverNowUtc, serverNowSec2);
    });
  });

  group('Phase E3 — Pure countdown formatter (formatCountdown)', () {
    test('negative and zero durations return empty string', () {
      expect(formatCountdown(const Duration(days: -3)), '');
      expect(formatCountdown(const Duration(seconds: -1)), '');
      expect(formatCountdown(Duration.zero), '');
    });

    test('every boundary: <1h, 1h, <24h, 24h, <=7d, 7d, >7d, and large values', () {
      // Sub-minute positive durations clamp to 1m
      expect(formatCountdown(const Duration(seconds: 1)), '1m');
      expect(formatCountdown(const Duration(seconds: 59)), '1m');

      // < 1h -> Xm
      expect(formatCountdown(const Duration(minutes: 45)), '45m');
      expect(formatCountdown(const Duration(minutes: 59, seconds: 59)), '59m');

      // Exact 1h boundary and < 24h -> Xh Ym
      expect(formatCountdown(const Duration(hours: 1)), '1h 0m');
      expect(formatCountdown(const Duration(hours: 5, minutes: 20)), '5h 20m');
      expect(formatCountdown(const Duration(hours: 23, minutes: 59)), '23h 59m');

      // Exact 24h boundary and <= 7d -> Xd Yh
      expect(formatCountdown(const Duration(hours: 24)), '1d 0h');
      expect(formatCountdown(const Duration(days: 2, hours: 5)), '2d 5h');
      expect(formatCountdown(const Duration(days: 6, hours: 23)), '6d 23h');
      expect(formatCountdown(const Duration(days: 7)), '7d 0h');

      // > 7d -> Xd (hours omitted)
      expect(formatCountdown(const Duration(days: 7, hours: 1)), '7d');
      expect(formatCountdown(const Duration(days: 10)), '10d');
      expect(formatCountdown(const Duration(days: 10, hours: 6)), '10d');

      // Large values
      expect(formatCountdown(const Duration(days: 365, hours: 12)), '365d');
    });

    test('digits follow the Persian-digit setting', () {
      expect(
        formatCountdown(const Duration(minutes: 45), lang: 'fa', persianDigits: true),
        '۴۵m',
      );
      expect(
        formatCountdown(const Duration(minutes: 45), lang: 'fa', persianDigits: false),
        '45m',
      );
      expect(
        formatCountdown(const Duration(hours: 5, minutes: 20), lang: 'fa', persianDigits: true),
        '۵h ۲۰m',
      );
      expect(
        formatCountdown(const Duration(days: 2, hours: 5), lang: 'fa', persianDigits: true),
        '۲d ۵h',
      );
      expect(
        formatCountdown(const Duration(days: 10), lang: 'fa', persianDigits: true),
        '۱۰d',
      );
      expect(
        formatCountdown(const Duration(days: 10), lang: 'fa', persianDigits: false),
        '10d',
      );
    });

    test('unit labels are localized across all 10 locales', () {
      const d = Duration(days: 2, hours: 5);
      final expectedByLocale = <String, String>{
        'fa': '۲d ۵h',
        'en': '2d 5h',
        'ar': '2ي 5س',
        'ckb': '2ڕ 5ک',
        'tr': '2g 5sa',
        'de': '2T 5Std',
        'es': '2d 5h',
        'fr': '2j 5h',
        'ru': '2д 5ч',
        'zh': '2天 5时',
      };

      for (final entry in expectedByLocale.entries) {
        expect(
          formatCountdown(d, lang: entry.key),
          entry.value,
          reason: 'Unexpected countdown unit format for locale ${entry.key}',
        );
      }
    });
  });

  group('Phase E4 — Display ("Check now" message & card line with clock offset)', () {
    test('Global market and Tehran Bourse format exact spec lines and compensate for wrong device clock', () {
      // Suppose true server UTC now is Friday 2026-12-04 04:30 UTC.
      // Global market opens Monday 2026-12-07 09:30 in device local time (let device local offset be UTC+00:00),
      // so nextOpenUtc = 2026-12-07 09:30 UTC (remaining = 3d 5h, or from Saturday 2026-12-05 04:30 UTC -> 2d 5h!).
      final trueServerNowUtc = DateTime.utc(2026, 12, 5, 4, 30, 0);
      final globalNextOpenUtc = DateTime.utc(2026, 12, 7, 9, 30, 0); // Monday 09:30 UTC (2d 5h after trueServerNowUtc)

      // Wrong device clock is 3 hours behind server time (2026-12-05 01:30:00 UTC).
      final wrongDeviceClock = DateTime.utc(2026, 12, 5, 1, 30, 0);
      final serverNowSec = trueServerNowUtc.millisecondsSinceEpoch ~/ 1000;
      final globalNextOpenSec = globalNextOpenUtc.millisecondsSinceEpoch ~/ 1000;

      // Record clockOffset = serverNow - wrongDeviceClock = +10800s (+3h)
      ServerAlertService.updateServerClockOffset(
        serverNowSec,
        deviceNow: wrongDeviceClock,
      );
      expect(ServerAlertService.serverClockOffsetSeconds, 10800);

      final globalRule = _makeRule(
        uuid: 'e4-global',
        exchangeId: 'global_stocks',
        baseCurrency: 'AAPL',
        counterCurrency: 'USD',
        marketSymbol: 'AAPL',
        serverMarketOpen: false,
        serverMarketNextOpenUtc: globalNextOpenSec,
        serverNowUtc: serverNowSec,
      );

      final globalLineFa = formatAlertLastCheckedLine(
        globalRule,
        lang: 'fa',
        now: wrongDeviceClock,
        persianDigits: true,
        localOffsetOverride: Duration.zero,
      );
      expect(globalLineFa, 'در ۲d ۵h دیگر · دوشنبه ۰۹:۳۰');

      final globalCheckNowFa = CheckNowFeedbackHelper.buildMessage(
        outcome: CheckOutcome.marketClosed,
        rule: globalRule,
        lang: 'fa',
        now: wrongDeviceClock,
        persianDigits: true,
        localOffsetOverride: Duration.zero,
      );
      expect(
        globalCheckNowFa,
        'بازار بسته است؛ آخرین قیمت نگه داشته شد (در ۲d ۵h دیگر · دوشنبه ۰۹:۳۰)',
      );

      // Tehran Bourse: Saturday 2026-12-05 09:00 Tehran time = Saturday 2026-12-05 05:30 UTC.
      // Let true server UTC be Thursday 2026-12-03 00:30 UTC (so remaining is 2d 5h).
      final bourseServerNowUtc = DateTime.utc(2026, 12, 3, 0, 30, 0);
      final bourseNextOpenUtc = DateTime.utc(2026, 12, 5, 5, 30, 0); // Saturday 09:00 Tehran (UTC+03:30)
      // Wrong device clock is 4 hours FAST (2026-12-03 04:30 UTC).
      final wrongBourseDeviceClock = DateTime.utc(2026, 12, 3, 4, 30, 0);

      ServerAlertService.updateServerClockOffset(
        bourseServerNowUtc.millisecondsSinceEpoch ~/ 1000,
        deviceNow: wrongBourseDeviceClock,
      );
      expect(ServerAlertService.serverClockOffsetSeconds, -14400);

      final bourseRule = _makeRule(
        uuid: 'e4-bourse',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverMarketOpen: false,
        serverMarketNextOpenUtc: bourseNextOpenUtc.millisecondsSinceEpoch ~/ 1000,
        serverNowUtc: bourseServerNowUtc.millisecondsSinceEpoch ~/ 1000,
      );

      // Even if the user's phone is in Europe/Americas (localOffsetOverride: UTC-05:00),
      // Tehran Bourse always displays Tehran time with the "تهران" suffix!
      final bourseLineFa = formatAlertLastCheckedLine(
        bourseRule,
        lang: 'fa',
        now: wrongBourseDeviceClock,
        persianDigits: true,
        localOffsetOverride: const Duration(hours: -5),
      );
      expect(bourseLineFa, 'در ۲d ۵h دیگر · شنبه ۰۹:۰۰ تهران');

      final bourseCheckNowFa = CheckNowFeedbackHelper.buildMessage(
        outcome: CheckOutcome.marketClosed,
        rule: bourseRule,
        lang: 'fa',
        now: wrongBourseDeviceClock,
        persianDigits: true,
        localOffsetOverride: const Duration(hours: -5),
      );
      expect(
        bourseCheckNowFa,
        'بازار بسته است؛ آخرین قیمت نگه داشته شد (در ۲d ۵h دیگر · شنبه ۰۹:۰۰ تهران)',
      );
    });

    test('missing or past serverMarketNextOpenUtc falls back to existing text and never guesses', () {
      final refNow = DateTime.utc(2026, 12, 5, 12, 0, 0);
      final checkedAt = refNow.subtract(const Duration(minutes: 4));

      // 1. Missing serverMarketNextOpenUtc -> falls back to serverMarketNextOpenFa in CheckNow and relative time on card
      final missingFieldRule = _makeRule(
        uuid: 'e4-missing',
        exchangeId: 'global_stocks',
        serverMarketOpen: false,
        serverMarketNextOpenFa: 'دوشنبه ۰۰:۳۰ بامداد',
        serverMarketNextOpenUtc: null,
        serverLastCheckedAt: checkedAt,
      );
      expect(
        formatAlertLastCheckedLine(missingFieldRule, lang: 'fa', now: refNow),
        'آخرین بررسی ۴ دقیقه پیش',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: missingFieldRule,
          lang: 'fa',
          now: refNow,
          localOffsetOverride: const Duration(minutes: 210),
        ),
        'بازار بسته است؛ آخرین قیمت نگه داشته شد (دوشنبه ۰۰:۳۰ بامداد)',
      );

      // 2. Past serverMarketNextOpenUtc -> hides countdown and falls back to existing text
      final pastEpoch = refNow.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch ~/ 1000;
      final pastFieldRule = _makeRule(
        uuid: 'e4-past',
        exchangeId: 'global_stocks',
        serverMarketOpen: false,
        serverMarketNextOpenFa: 'دوشنبه ۰۰:۳۰ بامداد',
        serverMarketNextOpenUtc: pastEpoch,
        serverLastCheckedAt: checkedAt,
      );
      expect(
        formatAlertLastCheckedLine(pastFieldRule, lang: 'fa', now: refNow),
        'آخرین بررسی ۴ دقیقه پیش',
      );
      expect(
        CheckNowFeedbackHelper.buildMessage(
          outcome: CheckOutcome.marketClosed,
          rule: pastFieldRule,
          lang: 'fa',
          now: refNow,
          localOffsetOverride: const Duration(minutes: 210),
        ),
        'بازار بسته است؛ آخرین قیمت نگه داشته شد (دوشنبه ۰۰:۳۰ بامداد)',
      );
    });

    testWidgets('WatchlistPage widget test with a fake wrong device clock renders countdown on card and Check Now SnackBar', (tester) async {
      _setPhoneViewport(tester);

      // True server UTC: Thursday 2026-12-03 00:30:00 UTC.
      // Wrong device clock: 2 hours FAST -> Thursday 2026-12-03 02:30:00 UTC.
      // Tehran Bourse next open: Saturday 2026-12-05 05:30:00 UTC (Saturday 09:00 Tehran),
      // which is 2d 5h after true server UTC (would be 2d 3h if unadjusted device clock were used!).
      final trueServerNowUtc = DateTime.utc(2026, 12, 3, 0, 30, 0);
      final wrongDeviceClock = DateTime.utc(2026, 12, 3, 2, 30, 0);
      final bourseNextOpenUtc = DateTime.utc(2026, 12, 5, 5, 30, 0);

      final serverNowSec = trueServerNowUtc.millisecondsSinceEpoch ~/ 1000;
      final bourseNextOpenSec = bourseNextOpenUtc.millisecondsSinceEpoch ~/ 1000;

      ServerAlertService.httpClientForTesting = MockClient((request) async {
        return http.Response('[]', 200);
      });

      final closedBourseRule = _makeRule(
        uuid: 'widget-bourse-wrong-clock',
        exchangeId: bourseExchangeId,
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: '46348559193224090',
        serverMarketOpen: false,
        serverMarketState: 'CLOSED',
        serverMarketNextOpenUtc: bourseNextOpenSec,
        serverNowUtc: serverNowSec,
      );

      await tester.pumpWidget(
        _wrapWatchlistPage(
          rules: [closedBourseRule],
          clock: () => wrongDeviceClock,
          language: 'fa',
        ),
      );
      await tester.pump();

      // Card line shows 2d 5h (corrected by clockOffset = -2h) and Saturday 09:00 Tehran
      expect(
        find.text('در ۲d ۵h دیگر · شنبه ۰۹:۰۰ تهران'),
        findsOneWidget,
      );

      // Tap "Check now" button and verify SnackBar includes the corrected countdown
      await tester.tap(find.text(AppStrings.get('check_now', 'en')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.text(
          'بررسی این هشدار توسط سرور انجام می‌شود (در ۲d ۵h دیگر · شنبه ۰۹:۰۰ تهران)',
        ),
        findsOneWidget,
      );
    });
  });

  group('Phase E5 — Market events countdown uses unified compact formatter', () {
    MarketEvent makeEventAt(DateTime startUtc) {
      return MarketEvent(
        id: 'ev_e5',
        category: 'macro',
        market: 'USD',
        title: 'FOMC Rate Decision',
        summary: 'Summary',
        impact: 'high',
        timeUtc: '2026-12-10 19:00 UTC',
        badgeColorHex: '#0284C7',
        symbol: 'USD',
        startUtc: startUtc.millisecondsSinceEpoch ~/ 1000,
      );
    }

    test('formats <1h, <24h, <=7d (days+hours), and >7d (days only)', () {
      final nowUtc = DateTime.utc(2026, 12, 1, 10, 0, 0);
      const faSettings = AppSettings(language: 'fa', persianPriceDigits: true);
      const enSettings = AppSettings(language: 'en');

      // 45m
      final ev45m = makeEventAt(nowUtc.add(const Duration(minutes: 45)));
      expect(
        EventScheduleFormatter.formatCountdown(ev45m, faSettings, nowUtcOverride: nowUtc),
        'در ۴۵m دیگر',
      );
      expect(
        EventScheduleFormatter.formatCountdown(ev45m, enSettings, nowUtcOverride: nowUtc),
        'in 45m',
      );

      // 2d 5h (<= 7d includes hours instead of days-only)
      final ev2d5h = makeEventAt(nowUtc.add(const Duration(days: 2, hours: 5)));
      expect(
        EventScheduleFormatter.formatCountdown(ev2d5h, faSettings, nowUtcOverride: nowUtc),
        'در ۲d ۵h دیگر',
      );
      expect(
        EventScheduleFormatter.formatCountdown(ev2d5h, enSettings, nowUtcOverride: nowUtc),
        'in 2d 5h',
      );

      // 6d 6h (<= 7d includes hours)
      final ev6d6h = makeEventAt(nowUtc.add(const Duration(days: 6, hours: 6)));
      expect(
        EventScheduleFormatter.formatCountdown(ev6d6h, faSettings, nowUtcOverride: nowUtc),
        'در ۶d ۶h دیگر',
      );
      expect(
        EventScheduleFormatter.formatCountdown(ev6d6h, enSettings, nowUtcOverride: nowUtc),
        'in 6d 6h',
      );

      // 10d 6h (> 7d shows days only: 10d)
      final ev10d6h = makeEventAt(nowUtc.add(const Duration(days: 10, hours: 6)));
      expect(
        EventScheduleFormatter.formatCountdown(ev10d6h, faSettings, nowUtcOverride: nowUtc),
        'در ۱۰d دیگر',
      );
      expect(
        EventScheduleFormatter.formatCountdown(ev10d6h, enSettings, nowUtcOverride: nowUtc),
        'in 10d',
      );
    });
  });
}
