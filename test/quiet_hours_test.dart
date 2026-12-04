import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_notification_options_card.dart';
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/pages/subpages/alarm_sound_settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/settings/utils/quiet_hours.dart';

AlertRule _makeRule({
  required String uuid,
  bool breakThroughQuiet = false,
}) {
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
    targetPrice: 100000,
    basePrice: 95000,
    lastCheckedPrice: 95000,
    soundEnabled: true,
    vibrationEnabled: true,
    flashEnabled: true,
    ttsEnabled: true,
    breakThroughQuiet: breakThroughQuiet,
    createdAt: DateTime.utc(2026, 12, 1, 0, 0, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase B1 — AppSettings Quiet Hours serialization & backward compatibility', () {
    test('defaults match 23:00-07:00 all days disabled and omit keys in JSON', () {
      const defaults = AppSettings();
      expect(defaults.quietHoursEnabled, isFalse);
      expect(defaults.quietStartMinutes, kDefaultQuietStartMinutes);
      expect(defaults.quietEndMinutes, kDefaultQuietEndMinutes);
      expect(defaults.quietDaysMask, kQuietDaysAllMask);

      final json = defaults.toJson();
      expect(json.containsKey('quietHoursEnabled'), isFalse);
      expect(json.containsKey('quietStartMinutes'), isFalse);
      expect(json.containsKey('quietEndMinutes'), isFalse);
      expect(json.containsKey('quietDaysMask'), isFalse);

      final parsed = AppSettings.fromJson(const {'language': 'fa'});
      expect(parsed.quietHoursEnabled, isFalse);
      expect(parsed.quietStartMinutes, 23 * 60);
      expect(parsed.quietEndMinutes, 7 * 60);
      expect(parsed.quietDaysMask, kQuietDaysAllMask);
    });

    test('writes only non-default quiet-hours keys and round-trips cleanly', () {
      final custom = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 22 * 60 + 30,
        quietEndMinutes: 6 * 60 + 15,
        quietDaysMask: quietDayBit(DateTime.friday) | quietDayBit(DateTime.saturday),
      );
      final json = custom.toJson();
      expect(json['quietHoursEnabled'], isTrue);
      expect(json['quietStartMinutes'], 22 * 60 + 30);
      expect(json['quietEndMinutes'], 6 * 60 + 15);
      expect(
        json['quietDaysMask'],
        quietDayBit(DateTime.friday) | quietDayBit(DateTime.saturday),
      );

      final decoded = AppSettings.fromJson(json);
      expect(decoded.quietHoursEnabled, isTrue);
      expect(decoded.quietStartMinutes, 22 * 60 + 30);
      expect(decoded.quietEndMinutes, 6 * 60 + 15);
      expect(decoded.quietDaysMask, custom.quietDaysMask);
    });
  });

  group('Phase B1 — Pure isQuietNow & isSilentNow logic', () {
    test('same-day window: start inclusive, end exclusive', () {
      final s = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 13 * 60, // 13:00
        quietEndMinutes: 15 * 60, // 15:00
        quietDaysMask: kQuietDaysAllMask,
      );
      // 2026-12-03 is Thursday
      expect(isQuietNow(s, DateTime(2026, 12, 3, 12, 59)), isFalse);
      expect(isQuietNow(s, DateTime(2026, 12, 3, 13, 0)), isTrue);
      expect(isQuietNow(s, DateTime(2026, 12, 3, 14, 30)), isTrue);
      expect(isQuietNow(s, DateTime(2026, 12, 3, 14, 59)), isTrue);
      expect(isQuietNow(s, DateTime(2026, 12, 3, 15, 0)), isFalse);
    });

    test('overnight window across midnight: boundaries & day-of-start semantics', () {
      // Only Friday is enabled in the mask (2026-12-04 is Friday, 2026-12-05 is Saturday).
      final fridayOnly = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 23 * 60, // 23:00
        quietEndMinutes: 7 * 60, // 07:00
        quietDaysMask: quietDayBit(DateTime.friday),
      );
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 4, 22, 59)), isFalse);
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 4, 23, 0)), isTrue);
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 4, 23, 59)), isTrue);
      // Saturday 00:00 and 02:00 belong to the window that STARTED Friday 23:00!
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 5, 0, 0)), isTrue);
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 5, 2, 0)), isTrue);
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 5, 6, 59)), isTrue);
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 5, 7, 0)), isFalse);
      // Saturday 23:00 is NOT active because Saturday bit is OFF.
      expect(isQuietNow(fridayOnly, DateTime(2026, 12, 5, 23, 0)), isFalse);

      // Sunday -> Monday wrap: 2026-12-06 is Sunday, 2026-12-07 is Monday.
      final sundayOnly = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 23 * 60,
        quietEndMinutes: 7 * 60,
        quietDaysMask: quietDayBit(DateTime.sunday),
      );
      expect(isQuietNow(sundayOnly, DateTime(2026, 12, 6, 23, 30)), isTrue);
      expect(isQuietNow(sundayOnly, DateTime(2026, 12, 7, 2, 0)), isTrue);
      expect(isQuietNow(sundayOnly, DateTime(2026, 12, 7, 7, 0)), isFalse);
      expect(isQuietNow(sundayOnly, DateTime(2026, 12, 7, 23, 30)), isFalse);
    });

    test('disabled flag, start == end, empty mask, and out-of-range values return false', () {
      final base = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 23 * 60,
        quietEndMinutes: 7 * 60,
      );
      final sample = DateTime(2026, 12, 4, 23, 30);

      expect(isQuietNow(base.copyWith(quietHoursEnabled: false), sample), isFalse);
      expect(
        isQuietNow(
          base.copyWith(quietStartMinutes: 600, quietEndMinutes: 600),
          DateTime(2026, 12, 4, 10, 0),
        ),
        isFalse,
      );
      expect(isQuietNow(base.copyWith(quietDaysMask: 0), sample), isFalse);
      expect(isQuietNow(base.copyWith(quietStartMinutes: -1), sample), isFalse);
      expect(isQuietNow(base.copyWith(quietStartMinutes: 1440), sample), isFalse);
      expect(isQuietNow(base.copyWith(quietEndMinutes: -10), sample), isFalse);
      expect(isQuietNow(base.copyWith(quietEndMinutes: 1500), sample), isFalse);
    });

    test('DST jump dates follow local wall clock cleanly (US & EU spring/fall)', () {
      // Simulation note: Dart's DateTime(...) constructs wall-clock local times directly
      // without hardcoding a host timezone. On a device observing US or EU DST,
      // DateTime.now() jumps from 01:59 -> 03:00 on spring-forward and repeats 01:xx/02:xx
      // on fall-back. Because isQuietNow reads nowLocal.hour/minute/weekday directly,
      // every wall-clock timestamp on DST transition nights matches the user's configured
      // wall-clock quiet window automatically.
      final overnight = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 23 * 60,
        quietEndMinutes: 7 * 60,
        quietDaysMask: kQuietDaysAllMask,
      );

      // US spring-forward (2026-03-08): 01:59 -> 03:00
      expect(isQuietNow(overnight, DateTime(2026, 3, 8, 1, 59)), isTrue);
      expect(isQuietNow(overnight, DateTime(2026, 3, 8, 3, 0)), isTrue);
      expect(isQuietNow(overnight, DateTime(2026, 3, 8, 7, 0)), isFalse);

      // US fall-back (2026-11-01): 01:30 repeated hour
      expect(isQuietNow(overnight, DateTime(2026, 11, 1, 1, 30)), isTrue);
      expect(isQuietNow(overnight, DateTime(2026, 11, 1, 6, 59)), isTrue);
      expect(isQuietNow(overnight, DateTime(2026, 11, 1, 7, 0)), isFalse);

      // EU spring-forward (2026-03-29): 01:59 -> 03:00
      expect(isQuietNow(overnight, DateTime(2026, 3, 29, 3, 0)), isTrue);
      expect(isQuietNow(overnight, DateTime(2026, 3, 29, 7, 0)), isFalse);

      // EU fall-back (2026-10-25): 02:30 repeated hour
      expect(isQuietNow(overnight, DateTime(2026, 10, 25, 2, 30)), isTrue);
      expect(isQuietNow(overnight, DateTime(2026, 10, 25, 7, 0)), isFalse);
    });

    test('isSilentNow enforces manual Silent Mode precedence over breakThroughQuiet', () {
      final nowLocal = DateTime(2026, 12, 4, 23, 30);
      final scheduledOnly = const AppSettings().copyWith(
        quietHoursEnabled: true,
        quietStartMinutes: 23 * 60,
        quietEndMinutes: 7 * 60,
      );
      expect(isSilentNow(scheduledOnly, nowLocal), isTrue);
      expect(isSilentNow(scheduledOnly, nowLocal, breakThroughQuiet: true), isFalse);

      final manualActive = scheduledOnly.copyWith(
        silentModeUntilUtc: nowLocal.toUtc().add(const Duration(hours: 2)),
      );
      expect(isSilentNow(manualActive, nowLocal), isTrue);
      // Important alerts NEVER bypass manual Silent Mode.
      expect(isSilentNow(manualActive, nowLocal, breakThroughQuiet: true), isTrue);

      final daytime = DateTime(2026, 12, 4, 14, 0);
      expect(isSilentNow(scheduledOnly, daytime), isFalse);
      expect(isSilentNow(scheduledOnly, daytime, breakThroughQuiet: true), isFalse);
    });
  });

  group('Phase B2 — AlertRule.breakThroughQuiet & NotificationService gate', () {
    late Directory tmpDir;
    int bannerCalls = 0;
    final List<Map<String, bool>> recordedFeedback = [];

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('quiet_hours_notif_');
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
      NotificationService.nowProviderOverride = null;
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('AlertRule.breakThroughQuiet defaults false, omits false in JSON, round-trips true', () {
      final normal = _makeRule(uuid: 'rule-normal');
      expect(normal.breakThroughQuiet, isFalse);
      expect(normal.toJson().containsKey('breakThroughQuiet'), isFalse);

      final important = normal.copyWith(breakThroughQuiet: true);
      expect(important.breakThroughQuiet, isTrue);
      final encoded = important.toJson();
      expect(encoded['breakThroughQuiet'], isTrue);

      final decoded = AlertRule.fromJson(encoded);
      expect(decoded.breakThroughQuiet, isTrue);

      final snakeDecoded = AlertRule.fromJson({
        ...normal.toJson(),
        'break_through_quiet': true,
      });
      expect(snakeDecoded.breakThroughQuiet, isTrue);

      final created = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'ETH',
          counterCurrency: 'USDT',
          marketSymbol: 'ETHUSDT',
        ),
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        targetPrice: 4000,
        breakThroughQuiet: true,
      );
      expect(created.breakThroughQuiet, isTrue);
    });

    test('exempt alert sounds during scheduled quiet hours; normal & missing rules stay silent', () async {
      final quietNight = DateTime(2026, 12, 4, 23, 30);
      NotificationService.nowProviderOverride = () => quietNight;

      await File('${tmpDir.path}/settings.json').writeAsString(
        jsonEncode(
          const AppSettings(
            soundEnabled: true,
            vibrationEnabled: true,
            ttsEnabled: true,
            quietHoursEnabled: true,
            quietStartMinutes: 23 * 60,
            quietEndMinutes: 7 * 60,
            quietDaysMask: kQuietDaysAllMask,
          ).toJson(),
        ),
      );

      final normalRule = _makeRule(uuid: 'rule-normal-qh', breakThroughQuiet: false);
      final importantRule = _makeRule(uuid: 'rule-important-qh', breakThroughQuiet: true);
      await File('${tmpDir.path}/alerts.json').writeAsString(
        jsonEncode({
          'rules': [normalRule.toJson(), importantRule.toJson()],
        }),
      );

      // 1) Normal alert -> silent during scheduled quiet hours.
      final resNormal = await NotificationService().enqueueCriticalAlert(
        id: 701,
        title: 'BTC Normal',
        body: 'Normal alert during quiet hours',
        payload: normalRule.uuid,
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'Bitcoin normal',
      );
      expect(resNormal, AlertDispatchResult.shown);
      expect(recordedFeedback.last['silent'], isTrue);
      expect(recordedFeedback.last['sound'], isFalse);
      expect(recordedFeedback.last['vibration'], isFalse);
      expect(recordedFeedback.last['flash'], isFalse);
      expect(recordedFeedback.last['tts'], isFalse);

      // 2) Exempt (important) alert -> breaks through scheduled quiet hours.
      final resImportant = await NotificationService().enqueueCriticalAlert(
        id: 702,
        title: 'BTC Important',
        body: 'Important alert breaks through quiet hours',
        payload: importantRule.uuid,
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'Bitcoin important',
      );
      expect(resImportant, AlertDispatchResult.shown);
      expect(recordedFeedback.last['silent'], isFalse);
      expect(recordedFeedback.last['sound'], isTrue);
      expect(recordedFeedback.last['vibration'], isTrue);
      expect(recordedFeedback.last['flash'], isTrue);
      expect(recordedFeedback.last['tts'], isTrue);

      // 3) Missing alert_id / unknown rule -> treated as normal (silent).
      final resUnknown = await NotificationService().enqueueCriticalAlert(
        id: 703,
        title: 'Unknown Rule',
        body: 'Rule not found on disk',
        payload: 'non-existent-uuid',
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'Unknown alert',
      );
      expect(resUnknown, AlertDispatchResult.shown);
      expect(recordedFeedback.last['silent'], isTrue);
      expect(recordedFeedback.last['sound'], isFalse);

      final resNullPayload = await NotificationService().enqueueCriticalAlert(
        id: 704,
        title: 'No Payload',
        body: 'Missing alert id',
        payload: null,
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'No payload',
      );
      expect(resNullPayload, AlertDispatchResult.shown);
      expect(recordedFeedback.last['silent'], isTrue);
      expect(recordedFeedback.last['sound'], isFalse);
      expect(bannerCalls, 4);
    });

    test('exempt alert is STILL silent when manual Silent Mode is active', () async {
      final quietNight = DateTime(2026, 12, 4, 23, 30);
      NotificationService.nowProviderOverride = () => quietNight;

      await File('${tmpDir.path}/settings.json').writeAsString(
        jsonEncode(
          AppSettings(
            soundEnabled: true,
            vibrationEnabled: true,
            ttsEnabled: true,
            silentModeUntilUtc: quietNight.toUtc().add(const Duration(hours: 3)),
            quietHoursEnabled: true,
            quietStartMinutes: 23 * 60,
            quietEndMinutes: 7 * 60,
          ).toJson(),
        ),
      );

      final importantRule = _makeRule(uuid: 'rule-important-manual', breakThroughQuiet: true);
      await File('${tmpDir.path}/alerts.json').writeAsString(
        jsonEncode({
          'rules': [importantRule.toJson()],
        }),
      );

      final res = await NotificationService().enqueueCriticalAlert(
        id: 705,
        title: 'BTC Important During Manual Silent',
        body: 'Must remain silent',
        payload: importantRule.uuid,
        soundEnabled: true,
        vibrationEnabled: true,
        flashEnabled: true,
        ttsEnabled: true,
        speechText: 'Must remain silent',
      );
      expect(res, AlertDispatchResult.shown);
      expect(bannerCalls, 1);
      expect(recordedFeedback.single['silent'], isTrue);
      expect(recordedFeedback.single['sound'], isFalse);
      expect(recordedFeedback.single['vibration'], isFalse);
      expect(recordedFeedback.single['flash'], isFalse);
      expect(recordedFeedback.single['tts'], isFalse);
    });
  });

  group('Phase B3 — UI, persistence, Persian digits, Bourse toggle & 10-locale parity', () {
    late Directory tmpDir;

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('quiet_hours_ui_');
    });

    tearDown(() {
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets(
      'AlarmSoundSettingsPage toggles Quiet Hours, picks times, toggles days, respects Persian digits, and persists',
      (tester) async {
        tester.view.physicalSize = const Size(440, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settingsService = SettingsService(tmpDir.path);
        await tester.runAsync(() async {
          await settingsService.update(
            const AppSettings(
              language: 'fa',
              persianPriceDigits: true,
            ),
          );
        });

        final queuedPicks = <TimeOfDay>[
          const TimeOfDay(hour: 22, minute: 30),
          const TimeOfDay(hour: 6, minute: 15),
        ];

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settingsService,
            child: MaterialApp(
              home: AlarmSoundSettingsPage(
                timePickerOverride: (_, __) async => queuedPicks.removeAt(0),
              ),
            ),
          ),
        );
        await tester.pump();

        // Initially disabled: pickers hidden, Telegram note visible.
        expect(find.byKey(const Key('quiet_hours_enable_switch')), findsOneWidget);
        expect(find.byKey(const Key('quiet_hours_start_btn')), findsNothing);
        expect(find.byKey(const Key('quiet_hours_telegram_note')), findsOneWidget);

        // Enable Quiet Hours.
        await tester.ensureVisible(find.byKey(const Key('quiet_hours_enable_switch')));
        await tester.tap(find.byKey(const Key('quiet_hours_enable_switch')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(settingsService.settings.quietHoursEnabled, isTrue);
        expect(find.byKey(const Key('quiet_hours_start_btn')), findsOneWidget);
        expect(find.byKey(const Key('quiet_hours_end_btn')), findsOneWidget);

        // Default 23:00 / 07:00 displayed with Persian digits.
        expect(
          tester.widget<Text>(find.byKey(const Key('quiet_hours_start_text'))).data,
          '۲۳:۰۰',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('quiet_hours_end_text'))).data,
          '۰۷:۰۰',
        );

        // Pick new start (22:30) and end (06:15).
        await tester.ensureVisible(find.byKey(const Key('quiet_hours_start_btn')));
        await tester.tap(find.byKey(const Key('quiet_hours_start_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.ensureVisible(find.byKey(const Key('quiet_hours_end_btn')));
        await tester.tap(find.byKey(const Key('quiet_hours_end_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          tester.widget<Text>(find.byKey(const Key('quiet_hours_start_text'))).data,
          '۲۲:۳۰',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('quiet_hours_end_text'))).data,
          '۰۶:۱۵',
        );

        // Toggle Friday chip off.
        await tester.ensureVisible(find.byKey(const Key('quiet_day_chip_5')));
        await tester.tap(find.byKey(const Key('quiet_day_chip_5')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          isQuietDayEnabled(settingsService.settings.quietDaysMask, DateTime.friday),
          isFalse,
        );

        // Flush queued disk writes cleanly, then toggle Persian digits OFF.
        await tester.runAsync(() async {
          await settingsService.flushPendingWrites();
          await settingsService.setPersianPriceDigits(false);
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.widget<Text>(find.byKey(const Key('quiet_hours_start_text'))).data,
          '22:30',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('quiet_hours_end_text'))).data,
          '06:15',
        );

        // Verify persistence by reloading a brand-new SettingsService from disk.
        final reloaded = SettingsService(tmpDir.path);
        await tester.runAsync(() async {
          await settingsService.flushPendingWrites();
          await reloaded.load();
        });
        expect(reloaded.settings.quietHoursEnabled, isTrue);
        expect(reloaded.settings.quietStartMinutes, 22 * 60 + 30);
        expect(reloaded.settings.quietEndMinutes, 6 * 60 + 15);
        expect(
          isQuietDayEnabled(reloaded.settings.quietDaysMask, DateTime.friday),
          isFalse,
        );
      },
    );

    testWidgets(
      'BourseNotificationOptionsCard exposes Important Alert switch and BourseAlertDraft preserves it',
      (tester) async {
        bool breakThrough = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => BourseNotificationOptionsCard(
                  selectedSound: 'alarm_siren',
                  soundEnabled: true,
                  vibrationEnabled: true,
                  flashEnabled: false,
                  ttsEnabled: false,
                  breakThroughQuiet: breakThrough,
                  onSoundChanged: (_) {},
                  onSoundEnabledChanged: (_) {},
                  onVibrationEnabledChanged: (_) {},
                  onFlashEnabledChanged: (_) {},
                  onTtsEnabledChanged: (_) {},
                  onBreakThroughQuietChanged: (v) => setState(() => breakThrough = v),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final swFinder = find.byKey(const Key('bourse_form_break_through_quiet_switch'));
        expect(swFinder, findsOneWidget);
        expect(tester.widget<Switch>(swFinder).value, isFalse);

        await tester.tap(swFinder);
        await tester.pumpAndSettle();
        expect(breakThrough, isTrue);
        expect(tester.widget<Switch>(swFinder).value, isTrue);

        final draft = const BourseAlertDraft(
          instrumentId: '46348559193224090',
          ticker: 'فولاد',
          name: 'فولاد مبارکه',
          kind: BourseAlertKind.price,
          direction: AlertDirection.above,
          amount: 5000,
          lastPrice: 4500,
        );
        final rule = draft.toRule(breakThroughQuiet: breakThrough);
        expect(rule.breakThroughQuiet, isTrue);
      },
    );

    test('all 10 locales contain all 16 Quiet Hours & Important Alert keys', () {
      const requiredKeys = [
        'quiet_hours_section_title',
        'quiet_hours_enable_title',
        'quiet_hours_enable_desc',
        'quiet_hours_start_label',
        'quiet_hours_end_label',
        'quiet_hours_days_label',
        'quiet_hours_telegram_note',
        'quiet_day_mon',
        'quiet_day_tue',
        'quiet_day_wed',
        'quiet_day_thu',
        'quiet_day_fri',
        'quiet_day_sat',
        'quiet_day_sun',
        'important_alert_title',
        'important_alert_desc',
      ];
      for (final lang in AppStrings.supportedLanguages) {
        final map = AppStrings.allLocales[lang];
        expect(map, isNotNull, reason: 'Missing locale map for $lang');
        for (final key in requiredKeys) {
          final val = map![key];
          expect(val, isNotNull, reason: 'Locale "$lang" missing "$key"');
          expect(val!.trim(), isNotEmpty, reason: 'Locale "$lang" empty "$key"');
        }
      }
    });
  });
}
