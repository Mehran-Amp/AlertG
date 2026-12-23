import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/market_events/models/market_event.dart';
import 'package:bitcoin_checker/features/market_events/services/market_events_service.dart';
import 'package:bitcoin_checker/features/market_events/utils/event_schedule_formatter.dart';
import 'package:bitcoin_checker/features/market_events/widgets/market_event_banner.dart';
import 'package:bitcoin_checker/features/notifications/background/persistent_notification_text.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  void safeDeleteDir(Directory dir) {
    try {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } catch (_) {}
  }

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('market_events_live_');
  });

  tearDown(() {
    MarketEventsService.instance.resetForTest();
  });

  tearDownAll(() {
    safeDeleteDir(tempDir);
  });

  group('MarketEvent model & expiry', () {
    test('parses live payload fields and detects expired events (>2h past)', () {
      final nowUtc = DateTime.utc(2026, 11, 6, 15, 0);
      final futureEpoch = DateTime.utc(2026, 11, 6, 18, 30).millisecondsSinceEpoch ~/ 1000;
      final expiredEpoch = DateTime.utc(2026, 11, 6, 12, 0).millisecondsSinceEpoch ~/ 1000;

      final liveEvent = MarketEvent.fromJson({
        'id': 'ff_usd_cpi',
        'category': 'macro',
        'market': 'USD · Forex',
        'title': 'US CPI m/m',
        'summary': 'USD high-impact release — Forecast: 0.3% | Previous: 0.2%',
        'impact': 'high',
        'time_utc': '2026-11-06 18:30 UTC',
        'start_utc': futureEpoch,
        'badge_color': '#0284C7',
        'symbol': 'USD',
        'forecast': '0.3%',
        'previous': '0.2%',
        'source': 'faireconomy',
        'lang': 'en',
      });

      expect(liveEvent.startUtc, futureEpoch);
      expect(liveEvent.forecast, '0.3%');
      expect(liveEvent.previous, '0.2%');
      expect(liveEvent.source, 'faireconomy');
      expect(liveEvent.lang, 'en');
      expect(liveEvent.isExpired(nowUtc), isFalse);

      final expiredEvent = MarketEvent.fromJson({
        'id': 'ff_old',
        'category': 'macro',
        'start_utc': expiredEpoch,
      });
      expect(expiredEvent.isExpired(nowUtc), isTrue);
    });
  });

  group('EventScheduleFormatter (user-selected calendar)', () {
    final sampleEvent = MarketEvent(
      id: 'ev_cal',
      category: 'macro',
      market: 'USD',
      title: 'US CPI',
      summary: 'Summary',
      impact: 'high',
      timeUtc: '2026-11-06 18:30 UTC',
      badgeColorHex: '#0284C7',
      symbol: 'USD',
      startUtc: DateTime.utc(2026, 11, 6, 18, 30).millisecondsSinceEpoch ~/ 1000,
    );

    final fixedLocal = DateTime(2026, 11, 6, 18, 30);

    test('formats Jalali date with Persian digits when language=fa and calendar=jalali', () {
      const settings = AppSettings(language: 'fa', notificationCalendar: 'jalali');
      final formatted = EventScheduleFormatter.formatFullDateTime(
        sampleEvent,
        settings,
        localDateOverride: fixedLocal,
      );
      expect(formatted, contains('۱۵ آبان ۱۴۰۵'));
      expect(formatted, contains('۱۸:۳۰'));
    });

    test('formats Gregorian date when calendar=gregorian', () {
      const settings = AppSettings(language: 'en', notificationCalendar: 'gregorian');
      final formatted = EventScheduleFormatter.formatFullDateTime(
        sampleEvent,
        settings,
        localDateOverride: fixedLocal,
      );
      expect(formatted, 'Friday · 6 Nov 2026 · 18:30');
    });

    test('formats Hijri date and respects hijriOffsetDays', () {
      const settings0 = AppSettings(language: 'en', notificationCalendar: 'hijri', hijriOffsetDays: 0);
      const settingsPlus1 = AppSettings(language: 'en', notificationCalendar: 'hijri', hijriOffsetDays: 1);

      final d0 = EventScheduleFormatter.formatFullDateTime(
        sampleEvent,
        settings0,
        localDateOverride: fixedLocal,
      );
      final d1 = EventScheduleFormatter.formatFullDateTime(
        sampleEvent,
        settingsPlus1,
        localDateOverride: fixedLocal,
      );

      expect(d0, contains('26 Jumada I 1448'));
      expect(d1, contains('27 Jumada I 1448'));
      expect(d0, isNot(equals(d1)));
    });

    test('formats localized countdown strings in Persian and English', () {
      final nowUtc = DateTime.utc(2026, 11, 6, 15, 0);
      const faSettings = AppSettings(language: 'fa');
      const enSettings = AppSettings(language: 'en');

      expect(
        EventScheduleFormatter.formatCountdown(sampleEvent, faSettings, nowUtcOverride: nowUtc),
        'در ۳h ۳۰m دیگر',
      );
      expect(
        EventScheduleFormatter.formatCountdown(sampleEvent, enSettings, nowUtcOverride: nowUtc),
        'in 3h 30m',
      );

      final liveNow = DateTime.utc(2026, 11, 6, 18, 45);
      expect(
        EventScheduleFormatter.formatCountdown(sampleEvent, faSettings, nowUtcOverride: liveNow),
        'در حال برگزاری',
      );
      expect(
        EventScheduleFormatter.formatCountdown(sampleEvent, enSettings, nowUtcOverride: liveNow),
        'Live now',
      );
    });
  });

  group('MarketEventsService filtering', () {
    test('prunes expired events and respects category toggles', () {
      final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      MarketEventsService.instance.setTestEvents(
        [
          MarketEvent(
            id: 'expired_macro',
            category: 'macro',
            market: 'USD',
            title: 'Old Macro',
            summary: 'Old',
            impact: 'high',
            timeUtc: 'Past',
            badgeColorHex: '#0284C7',
            symbol: 'USD',
            startUtc: nowSec - 10800, // 3h ago -> expired
          ),
          MarketEvent(
            id: 'future_macro',
            category: 'macro',
            market: 'USD',
            title: 'Upcoming CPI',
            summary: 'Future',
            impact: 'high',
            timeUtc: 'Soon',
            badgeColorHex: '#0284C7',
            symbol: 'USD',
            startUtc: nowSec + 7200,
          ),
          MarketEvent(
            id: 'future_crypto',
            category: 'crypto',
            market: 'Crypto',
            title: 'ARB Token Unlock',
            summary: 'Unlock',
            impact: 'high',
            timeUtc: 'Tomorrow',
            badgeColorHex: '#10B981',
            symbol: 'ARB',
            startUtc: nowSec + 86400,
          ),
        ],
        lang: 'en',
        sourceMode: 'live',
      );

      const onlyMacro = AppSettings(
        eventsMacroEnabled: true,
        eventsCryptoEnabled: false,
        eventsEnergyEnabled: true,
        eventsStocksEnabled: true,
      );

      final filtered = MarketEventsService.instance.getFilteredEvents(onlyMacro);
      expect(filtered.map((e) => e.id).toList(), ['future_macro']);
    });
  });

  group('MarketEventBanner & Live Modal Sheet widget tests', () {
    testWidgets('renders translated Persian events, Forecast/Previous chips, and category filters without overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final runDir = tempDir.createTempSync('banner_fa_');
      final settingsService = SettingsService(runDir.path);
      await tester.runAsync(() async {
        await settingsService.setLanguage('fa');
        await settingsService.setNotificationCalendar('jalali');
      });

      final futureEpoch1 = DateTime.now().toUtc().add(const Duration(hours: 4)).millisecondsSinceEpoch ~/ 1000;
      final futureEpoch2 = DateTime.now().toUtc().add(const Duration(days: 2)).millisecondsSinceEpoch ~/ 1000;

      MarketEventsService.instance.setTestEvents(
        [
          MarketEvent(
            id: 'fa_cpi',
            category: 'macro',
            market: 'دلار آمریکا · فارکس',
            title: 'شاخص قیمت مصرف‌کننده آمریکا (CPI)',
            summary: 'انتشار داده مهم دلار آمریکا — پیش‌بینی: 0.3% | قبلی: 0.2%',
            impact: 'high',
            timeUtc: '2026-11-06 18:30 UTC',
            badgeColorHex: '#0284C7',
            symbol: 'USD',
            startUtc: futureEpoch1,
            forecast: '0.3%',
            previous: '0.2%',
            source: 'faireconomy',
            lang: 'fa',
          ),
          MarketEvent(
            id: 'fa_unlock',
            category: 'crypto',
            market: 'بازار رمزارز',
            title: 'آزادسازی توکن ARB (\$45.0M)',
            summary: 'آزادسازی برنامه‌ریزی‌شده ۴۵ میلیون دلار توکن ARB.',
            impact: 'high',
            timeUtc: '2026-11-08 12:00 UTC',
            badgeColorHex: '#10B981',
            symbol: 'ARB',
            startUtc: futureEpoch2,
            source: 'defillama',
            lang: 'fa',
          ),
        ],
        lang: 'fa',
        sourceMode: 'live',
      );

      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settingsService,
            child: const MaterialApp(
              home: Scaffold(
                body: SafeArea(
                  child: Column(
                    children: [
                      MarketEventBanner(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Do NOT call pumpAndSettle on MarketEventBanner because the marquee ticks continuously.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        // Side calendar button is removed; the entire banner acts as the tap target.
        expect(find.text('📅'), findsNothing);
        expect(find.byKey(const Key('market_event_banner_open_sheet')), findsOneWidget);

        // Tap anywhere on the marquee banner to open the upgraded Market Catalysts & Events modal sheet.
        await tester.tap(find.byKey(const Key('market_event_banner_open_sheet')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('رویدادها و کاتالیست‌های بازار'), findsOneWidget);
        expect(find.text('شاخص قیمت مصرف‌کننده آمریکا (CPI)'), findsWidgets);
        expect(find.text('پیش‌بینی: 0.3%'), findsOneWidget);
        expect(find.text('قبلی: 0.2%'), findsOneWidget);
        expect(find.byKey(const Key('market_events_refresh_btn')), findsOneWidget);

        // Switch category filter to Crypto ('کریپتو')
        await tester.ensureVisible(find.text('کریپتو'));
        await tester.pump();
        await tester.tap(find.text('کریپتو'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('آزادسازی توکن ARB (\$45.0M)'), findsWidgets);
        expect(find.text('پیش‌بینی: 0.3%'), findsNothing);
      } finally {
        safeDeleteDir(runDir);
      }
    });

    test('Iran market event model and strict showIranMarkets visibility gating', () {
      final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final iranEv = MarketEvent.fromJson({
        'id': 'iran_budget_1406',
        'category': 'iran',
        'market': 'اقتصاد کلان و بودجه ایران',
        'title': 'ارائه لایحه بودجه ۱۴۰۶ به مجلس',
        'summary': 'تقدیم لایحه بودجه کل کشور به مجلس.',
        'impact': 'high',
        'time_utc': '2026-12-07 05:30 UTC',
        'start_utc': nowSec + 86400,
        'badge_color': '#D97706',
        'symbol': 'BUDGET',
        'source': 'Roshdeto',
        'url': 'https://roshdeto.ir/calendar/economic-political/iran-budget-proposal-1406',
        'sub_type': 'economic',
      });

      expect(iranEv.categoryEmoji, '🇮🇷');
      expect(iranEv.categoryLabel, 'IRAN');
      expect(iranEv.categoryColor, const Color(0xFFD97706));
      expect(iranEv.source, 'Roshdeto');
      expect(iranEv.subType, 'economic');

      final macroEv = MarketEvent(
        id: 'macro_cpi',
        category: 'macro',
        market: 'US Macro',
        title: 'US CPI',
        summary: 'CPI release',
        impact: 'high',
        timeUtc: '2026-12-08 13:30 UTC',
        badgeColorHex: '#0284C7',
        symbol: 'USD',
        startUtc: nowSec + 172800,
      );

      MarketEventsService.instance.setTestEvents(
        [iranEv, macroEv],
        lang: 'en',
        includeIran: true,
        sourceMode: 'live',
      );

      // 1. Non-Persian without opt-in -> Iran event MUST be hidden
      const enDefault = AppSettings(language: 'en', iranMarketsEnabledForNonPersian: false);
      expect(
        MarketEventsService.instance.getFilteredEvents(enDefault).map((e) => e.id).toList(),
        ['macro_cpi'],
      );

      // 2. Non-Persian WITH opt-in -> Iran event is visible
      const enOptIn = AppSettings(language: 'en', iranMarketsEnabledForNonPersian: true);
      expect(
        MarketEventsService.instance.getFilteredEvents(enOptIn).map((e) => e.id).toList(),
        ['iran_budget_1406', 'macro_cpi'],
      );

      // 3. Persian -> Iran event is visible by default
      const faDefault = AppSettings(language: 'fa');
      expect(
        MarketEventsService.instance.getFilteredEvents(faDefault).map((e) => e.id).toList(),
        ['iran_budget_1406', 'macro_cpi'],
      );

      // 4. Persian with Iran radar category disabled -> Iran event is hidden
      const faMutedIran = AppSettings(language: 'fa', eventsIranEnabled: false);
      expect(
        MarketEventsService.instance.getFilteredEvents(faMutedIran).map((e) => e.id).toList(),
        ['macro_cpi'],
      );
    });

    testWidgets('Iran events filter chip is hidden for non-Persian default users and visible for Persian/opt-in users',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final futureEpoch = DateTime.now().toUtc().add(const Duration(days: 2)).millisecondsSinceEpoch ~/ 1000;
      final sampleEvents = [
        MarketEvent(
          id: 'ev_macro_1',
          category: 'macro',
          market: 'US Macro',
          title: 'US CPI Release',
          summary: 'Consumer price index release.',
          impact: 'high',
          timeUtc: '2026-12-08 13:30 UTC',
          badgeColorHex: '#0284C7',
          symbol: 'USD',
          startUtc: futureEpoch,
          source: 'ForexFactory',
        ),
        MarketEvent(
          id: 'ev_iran_1',
          category: 'iran',
          market: 'بورس و فرابورس تهران',
          title: 'ارائه لایحه بودجه ۱۴۰۶ به مجلس',
          summary: 'تقدیم لایحه بودجه به مجلس شورای اسلامی.',
          impact: 'high',
          timeUtc: '2026-12-07 05:30 UTC',
          badgeColorHex: '#D97706',
          symbol: 'BUDGET',
          startUtc: futureEpoch + 3600,
          source: 'Roshdeto',
        ),
      ];

      // Case A: English without Iran Markets opt-in -> Iran chip & event MUST NOT appear
      final enDir = tempDir.createTempSync('banner_en_no_iran_');
      final enSettings = SettingsService(enDir.path);
      await tester.runAsync(() async {
        await enSettings.update(const AppSettings(
          language: 'en',
          iranMarketsEnabledForNonPersian: false,
        ));
      });
      MarketEventsService.instance.setTestEvents(
        sampleEvents,
        lang: 'en',
        includeIran: false,
        sourceMode: 'live',
      );

      try {
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: enSettings,
            child: const MaterialApp(
              home: Scaffold(
                body: SafeArea(
                  child: Column(children: [MarketEventBanner()]),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        await tester.tap(find.byKey(const Key('market_event_banner_open_sheet')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byKey(const Key('events_filter_chip_iran')), findsNothing);
        expect(find.text('ارائه لایحه بودجه ۱۴۰۶ به مجلس'), findsNothing);
        expect(find.text('US CPI Release'), findsWidgets);

        // Close modal sheet
        Navigator.of(tester.element(find.byKey(const Key('events_filter_chip_all')))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // Case B: Enable Iran Markets for English user -> Iran chip & event MUST appear
        await tester.runAsync(() async {
          await enSettings.update(const AppSettings(
            language: 'en',
            iranMarketsEnabledForNonPersian: true,
          ));
        });
        MarketEventsService.instance.setTestEvents(
          sampleEvents,
          lang: 'en',
          includeIran: true,
          sourceMode: 'live',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        await tester.tap(find.byKey(const Key('market_event_banner_open_sheet')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byKey(const Key('events_filter_chip_iran')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('events_filter_chip_iran')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('events_filter_chip_iran')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('ارائه لایحه بودجه ۱۴۰۶ به مجلس'), findsWidgets);
        expect(find.text('Roshdeto'), findsOneWidget);
        final iranTitleFinder = find.text('ارائه لایحه بودجه ۱۴۰۶ به مجلس').last;
        expect(
          Directionality.of(tester.element(iranTitleFinder)),
          TextDirection.rtl,
        );
      } finally {
        safeDeleteDir(enDir);
      }
    });
  });

  group('Multi-calendar widget helpers & AppSettings', () {
    final sampleDate = DateTime(2026, 11, 6, 14, 30);

    test('returns exact remaining 2 calendars for each primary calendar', () {
      expect(
        PersistentNotificationText.secondaryCalendars(NotificationCalendar.jalali),
        equals(const [NotificationCalendar.gregorian, NotificationCalendar.hijri]),
      );
      expect(
        PersistentNotificationText.secondaryCalendars(NotificationCalendar.gregorian),
        equals(const [NotificationCalendar.jalali, NotificationCalendar.hijri]),
      );
      expect(
        PersistentNotificationText.secondaryCalendars(NotificationCalendar.hijri),
        equals(const [NotificationCalendar.jalali, NotificationCalendar.gregorian]),
      );
    });

    test('formats secondary dates with Latin Gregorian numerals in fa, compact fallback, and Hijri offset', () {
      final faSecondary = PersistentNotificationText.secondaryDateLabels(
        sampleDate,
        primary: NotificationCalendar.jalali,
        lang: 'fa',
        hijriOffsetDays: 0,
      );
      expect(faSecondary, equals(['6 Nov 2026', '۲۶ جمادی‌الاول ۱۴۴۸']));

      final faCompact = PersistentNotificationText.secondaryDateLabels(
        sampleDate,
        primary: NotificationCalendar.jalali,
        lang: 'fa',
        hijriOffsetDays: 1,
        compact: true,
      );
      expect(faCompact, equals(['6 Nov', '۲۷ جمادی‌الاول']));

      final enGregorianSecondary = PersistentNotificationText.secondaryDateLabels(
        sampleDate,
        primary: NotificationCalendar.gregorian,
        lang: 'en',
        hijriOffsetDays: 0,
      );
      expect(enGregorianSecondary, equals(['15 Aba 1405', '26 Jumada I 1448']));
    });

    test('AppSettings showSecondaryCalendarsInWidget defaults true and round-trips through JSON', () {
      const defaults = AppSettings();
      expect(defaults.showSecondaryCalendarsInWidget, isTrue);

      final toggledOff = defaults.copyWith(showSecondaryCalendarsInWidget: false);
      expect(toggledOff.showSecondaryCalendarsInWidget, isFalse);

      final decodedOff = AppSettings.fromJson(toggledOff.toJson());
      expect(decodedOff.showSecondaryCalendarsInWidget, isFalse);

      final decodedMissing = AppSettings.fromJson(const {});
      expect(decodedMissing.showSecondaryCalendarsInWidget, isTrue);
    });
  });
}
