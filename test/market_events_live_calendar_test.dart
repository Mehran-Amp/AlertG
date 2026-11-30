import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/market_events/models/market_event.dart';
import 'package:bitcoin_checker/features/market_events/services/market_events_service.dart';
import 'package:bitcoin_checker/features/market_events/utils/event_schedule_formatter.dart';
import 'package:bitcoin_checker/features/market_events/widgets/market_event_banner.dart';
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
        'تا ۳ ساعت و ۳۰ دقیقه دیگر',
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
        await tester.tap(find.text('کریپتو'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('آزادسازی توکن ARB (\$45.0M)'), findsWidgets);
        expect(find.text('پیش‌بینی: 0.3%'), findsNothing);
      } finally {
        safeDeleteDir(runDir);
      }
    });
  });
}
