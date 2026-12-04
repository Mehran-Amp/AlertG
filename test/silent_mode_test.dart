import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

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

  _InMemoryAlertRuleRepository([List<AlertRule>? rules])
      : _seededRules = List<AlertRule>.from(rules ?? const []),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_seededRules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_seededRules));

  @override
  int consumeRemovedCoinExNoticeCount() => 0;
}

class _InMemorySettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _InMemorySettingsService({
    String language = 'fa',
    bool persianPriceDigits = true,
    DateTime? silentModeUntilUtc,
  })  : _fakeSettings = AppSettings(
          language: language,
          persianPriceDigits: persianPriceDigits,
          showMarketEventsBanner: false,
          silentModeUntilUtc: silentModeUntilUtc,
        ),
        super('');

  @override
  AppSettings get settings => _fakeSettings;

  @override
  Future<void> update(AppSettings newSettings) async {
    _fakeSettings = newSettings;
    notifyListeners();
  }
}

Widget _wrapWatchlistPage({
  required _InMemorySettingsService settingsService,
  required DateTime Function() clock,
  List<AlertRule> rules = const [],
}) {
  ServerAlertService.registerLoadFailedProvider(() => true);
  final repo = _InMemoryAlertRuleRepository(rules);
  final registry = ExchangeRegistry();
  final scheduler = SchedulerService(
    alertRuleRepository: repo,
    exchangeRegistry: registry,
    notificationService: _NoopNotificationService(),
    settingsService: settingsService,
  );
  final isRtl = AppStrings.isRtl(settingsService.settings.language);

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

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(440, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppSettings Silent Mode model & serialization', () {
    test('defaults to inactive and round-trips UTC expiry', () {
      const defaults = AppSettings();
      final now = DateTime.utc(2026, 12, 3, 10, 0, 0);
      expect(defaults.silentModeUntilUtc, isNull);
      expect(defaults.isSilentModeActiveAt(now), isFalse);
      expect(defaults.silentModeRemainingAt(now), isNull);

      final until = now.add(const Duration(hours: 3, minutes: 30));
      final active = defaults.copyWith(silentModeUntilUtc: until);
      expect(active.isSilentModeActiveAt(now), isTrue);
      expect(
        active.silentModeRemainingAt(now),
        const Duration(hours: 3, minutes: 30),
      );
      expect(active.isSilentModeActiveAt(until), isFalse);
      expect(active.silentModeRemainingAt(until), isNull);

      final decoded = AppSettings.fromJson(active.toJson());
      expect(decoded.silentModeUntilUtc, until);
      expect(decoded.isSilentModeActiveAt(now), isTrue);

      final cleared = decoded.copyWith(silentModeUntilUtc: null);
      expect(cleared.silentModeUntilUtc, isNull);
      expect(cleared.isSilentModeActiveAt(now), isFalse);
    });

    test('isSilentUntilMapActive handles valid, malformed, and expired raw maps', () {
      final now = DateTime.utc(2026, 12, 3, 12, 0, 0);
      expect(AppSettings.isSilentUntilMapActive(const {}, nowUtc: now), isFalse);
      expect(
        AppSettings.isSilentUntilMapActive(
          {'silentModeUntilUtc': 'not-a-date'},
          nowUtc: now,
        ),
        isFalse,
      );
      expect(
        AppSettings.isSilentUntilMapActive(
          {'silentModeUntilUtc': now.subtract(const Duration(seconds: 1)).toIso8601String()},
          nowUtc: now,
        ),
        isFalse,
      );
      expect(
        AppSettings.isSilentUntilMapActive(
          {'silentModeUntilUtc': now.add(const Duration(hours: 2)).toIso8601String()},
          nowUtc: now,
        ),
        isTrue,
      );
    });
  });

  group('SettingsService local-only Silent Mode persistence & zero server load', () {
    late Directory tmpDir;
    late int httpCalls;

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('silent_mode_settings_');
      httpCalls = 0;
      ServerAlertService.resetSyncStateForTesting();
      ServerAlertService.setBaseUrlForTesting('https://example.invalid');
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        httpCalls++;
        return http.Response('{}', 200);
      });
    });

    tearDown(() {
      ServerAlertService.resetSyncStateForTesting();
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('clamps hours 1..12, persists locally to settings.json, disables without HTTP calls', () async {
      final service = SettingsService(tmpDir.path);
      final base = DateTime.utc(2026, 12, 3, 8, 0, 0);

      await service.enableSilentMode(hours: 0, nowUtc: base);
      expect(
        service.settings.silentModeUntilUtc,
        base.add(const Duration(hours: 1)),
      );

      await service.enableSilentMode(hours: 99, nowUtc: base);
      expect(
        service.settings.silentModeUntilUtc,
        base.add(const Duration(hours: 12)),
      );

      await service.enableSilentMode(hours: 5, nowUtc: base);
      final expectedUntil = base.add(const Duration(hours: 5));
      expect(service.settings.silentModeUntilUtc, expectedUntil);

      final reloaded = SettingsService(tmpDir.path);
      await reloaded.load();
      expect(reloaded.settings.silentModeUntilUtc, expectedUntil);

      await service.disableSilentMode();
      expect(service.settings.silentModeUntilUtc, isNull);

      final rawDisk = jsonDecode(
        await File('${tmpDir.path}/settings.json').readAsString(),
      ) as Map<String, dynamic>;
      expect(rawDisk['silentModeUntilUtc'], isNull);
      expect(httpCalls, 0);
    });
  });

  group('NotificationService Silent Mode gate', () {
    late Directory tmpDir;
    int bannerCalls = 0;
    final List<Map<String, bool>> recordedFeedback = [];

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('silent_mode_notif_');
      bannerCalls = 0;
      recordedFeedback.clear();
      notificationSettingsDirOverride = tmpDir;
      AlertDedup.baseDirOverride = tmpDir;
      NotificationService.areNotificationsEnabledOverride = true;
      NotificationService.showBannerOverride = ({
        required int id,
        required String title,
        required String body,
        String? payload,
      }) async {
        bannerCalls++;
      };
      NotificationService.onDispatchFeedbackForTesting = ({
        required bool soundEnabled,
        required bool vibrationEnabled,
        required bool flashEnabled,
        required bool ttsEnabled,
        required bool silentModeActive,
      }) {
        recordedFeedback.add({
          'sound': soundEnabled,
          'vibration': vibrationEnabled,
          'flash': flashEnabled,
          'tts': ttsEnabled,
          'silent': silentModeActive,
        });
      };
    });

    tearDown(() {
      notificationSettingsDirOverride = null;
      AlertDedup.baseDirOverride = null;
      NotificationService.areNotificationsEnabledOverride = null;
      NotificationService.showBannerOverride = null;
      NotificationService.onDispatchFeedbackForTesting = null;
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('suppresses sound, vibration, flash, and TTS while keeping banner visible', () async {
      final until = DateTime.now().toUtc().add(const Duration(hours: 2));
      await File('${tmpDir.path}/settings.json').writeAsString(
        jsonEncode(
          AppSettings(
            soundEnabled: true,
            vibrationEnabled: true,
            ttsEnabled: true,
            silentModeUntilUtc: until,
          ).toJson(),
        ),
      );

      final result = await NotificationService().enqueueCriticalAlert(
        id: 501,
        title: 'BTC > 100,000',
        body: 'Target reached',
        payload: 'silent-rule-1',
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'Bitcoin reached 100000',
      );

      expect(result, AlertDispatchResult.shown);
      expect(bannerCalls, 1);
      expect(recordedFeedback, hasLength(1));
      expect(recordedFeedback.single['silent'], isTrue);
      expect(recordedFeedback.single['sound'], isFalse);
      expect(recordedFeedback.single['vibration'], isFalse);
      expect(recordedFeedback.single['flash'], isFalse);
      expect(recordedFeedback.single['tts'], isFalse);
    });

    test('respectSilentMode=false bypasses silent suppression for manual sound test', () async {
      final until = DateTime.now().toUtc().add(const Duration(hours: 2));
      await File('${tmpDir.path}/settings.json').writeAsString(
        jsonEncode(
          AppSettings(
            soundEnabled: true,
            vibrationEnabled: true,
            ttsEnabled: true,
            silentModeUntilUtc: until,
          ).toJson(),
        ),
      );

      final result = await NotificationService().enqueueCriticalAlert(
        id: 502,
        title: 'Alarm Sound Preview',
        body: 'Testing ringtone',
        payload: 'silent-preview-1',
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: false,
        ttsEnabled: false,
        respectSilentMode: false,
      );

      expect(result, AlertDispatchResult.shown);
      expect(bannerCalls, 1);
      expect(recordedFeedback.single['silent'], isFalse);
      expect(recordedFeedback.single['sound'], isTrue);
      expect(recordedFeedback.single['vibration'], isTrue);
    });

    test('auto-restores all feedback channels once silentModeUntilUtc expires', () async {
      final expiredUntil = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      await File('${tmpDir.path}/settings.json').writeAsString(
        jsonEncode(
          AppSettings(
            soundEnabled: true,
            vibrationEnabled: true,
            ttsEnabled: true,
            silentModeUntilUtc: expiredUntil,
          ).toJson(),
        ),
      );

      final result = await NotificationService().enqueueCriticalAlert(
        id: 503,
        title: 'ETH > 4,000',
        body: 'Target reached after silent expired',
        payload: 'silent-expired-rule-1',
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'Ethereum alert',
      );

      expect(result, AlertDispatchResult.shown);
      expect(bannerCalls, 1);
      expect(recordedFeedback.single['silent'], isFalse);
      expect(recordedFeedback.single['sound'], isTrue);
      expect(recordedFeedback.single['vibration'], isTrue);
      expect(recordedFeedback.single['flash'], isTrue);
      expect(recordedFeedback.single['tts'], isTrue);
    });
  });

  group('WatchlistPage AppBar Silent Mode widget behavior', () {
    late int httpCalls;

    setUp(() {
      httpCalls = 0;
      ServerAlertService.resetSyncStateForTesting();
      ServerAlertService.resetServerStatusRefreshForTesting();
      ServerAlertService.setBaseUrlForTesting('https://example.invalid');
      ServerAlertService.httpClientForTesting = MockClient((request) async {
        httpCalls++;
        return http.Response('[]', 200);
      });
    });

    tearDown(() {
      ServerAlertService.resetSyncStateForTesting();
      ServerAlertService.resetServerStatusRefreshForTesting();
    });

    testWidgets(
      'replaces My Alerts & alarm icon with Silent Mode toggle, 1..12h picker, 1-tap off, and silent expiration',
      (tester) async {
        _setPhoneViewport(tester);
        var currentNow = DateTime.utc(2026, 12, 3, 10, 0, 0);
        final settingsService = _InMemorySettingsService(
          language: 'fa',
          persianPriceDigits: true,
        );

        await tester.pumpWidget(
          _wrapWatchlistPage(
            settingsService: settingsService,
            clock: () => currentNow,
          ),
        );
        await tester.pump();

        // Old alarm icon + My Alerts title removed from Watchlist AppBar.
        expect(find.byIcon(Icons.alarm_on_rounded), findsNothing);
        expect(find.text(AppStrings.get('my_alerts', 'fa')), findsNothing);
        expect(find.text(AppStrings.get('smart_alerts_desc', 'fa')), findsNothing);

        final toggleFinder = find.byKey(const Key('watchlist_silent_mode_button'));
        expect(toggleFinder, findsOneWidget);
        expect(
          find.byKey(const Key('watchlist_silent_mode_remaining')),
          findsNothing,
        );

        // Tap when OFF -> opens 1..12h duration bottom sheet.
        await tester.tap(toggleFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byKey(const Key('silent_mode_duration_sheet')), findsOneWidget);
        expect(find.byKey(const Key('silent_preset_1h')), findsOneWidget);
        expect(find.byKey(const Key('silent_preset_12h')), findsOneWidget);

        // Select 6h preset, then decrement once to 5h.
        await tester.ensureVisible(find.byKey(const Key('silent_preset_6h')));
        await tester.tap(find.byKey(const Key('silent_preset_6h')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('silent_duration_minus')));
        await tester.tap(find.byKey(const Key('silent_duration_minus')));
        await tester.pump();

        final selectedText = tester.widget<Text>(
          find.byKey(const Key('silent_duration_selected_label')),
        );
        expect(selectedText.data, contains('۵'));

        // Confirm -> activates Silent Mode with live countdown and 0 server calls.
        await tester.ensureVisible(find.byKey(const Key('silent_duration_confirm_btn')));
        await tester.tap(find.byKey(const Key('silent_duration_confirm_btn')));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byKey(const Key('silent_mode_duration_sheet')), findsNothing);
        expect(
          settingsService.settings.silentModeUntilUtc,
          currentNow.add(const Duration(hours: 5)),
        );
        expect(
          find.byKey(const Key('watchlist_silent_mode_remaining')),
          findsOneWidget,
        );
        final countdownText = tester.widget<Text>(
          find.byKey(const Key('watchlist_silent_mode_remaining')),
        );
        expect(countdownText.data, '۰۵:۰۰');
        expect(httpCalls, 0);

        // Tap active toggle once -> immediately turns OFF in 1 tap (no confirmation dialog).
        await tester.tap(toggleFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(settingsService.settings.silentModeUntilUtc, isNull);
        expect(
          find.byKey(const Key('watchlist_silent_mode_remaining')),
          findsNothing,
        );
        expect(find.byKey(const Key('silent_mode_duration_sheet')), findsNothing);

        // Re-enable for 1 hour and verify silent automatic expiration when clock advances.
        await settingsService.enableSilentMode(hours: 1, nowUtc: currentNow);
        await tester.pump();
        expect(
          find.byKey(const Key('watchlist_silent_mode_remaining')),
          findsOneWidget,
        );

        currentNow = currentNow.add(const Duration(hours: 1, seconds: 2));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(
          find.byKey(const Key('watchlist_silent_mode_remaining')),
          findsNothing,
        );
        expect(httpCalls, 0);
      },
    );
  });

  group('10-language Silent Mode localization parity', () {
    const requiredKeys = [
      'silent_mode_title',
      'silent_mode_off_hint',
      'silent_mode_active_badge',
      'silent_mode_duration_title',
      'silent_mode_sheet_desc',
      'silent_mode_hour_singular',
      'silent_mode_hours_label',
      'silent_mode_until_prefix',
      'silent_mode_confirm_btn',
      'my_alerts',
      'smart_alerts_desc',
    ];

    test('all 10 locales contain non-empty silent mode keys and preserve bottom nav keys', () {
      for (final lang in AppStrings.supportedLanguages) {
        final map = AppStrings.allLocales[lang];
        expect(map, isNotNull, reason: 'Missing locale map for $lang');
        for (final key in requiredKeys) {
          final value = map![key];
          expect(
            value,
            isNotNull,
            reason: 'Locale "$lang" is missing key "$key"',
          );
          expect(
            value!.trim(),
            isNotEmpty,
            reason: 'Locale "$lang" has empty value for "$key"',
          );
        }
      }
    });
  });
}
