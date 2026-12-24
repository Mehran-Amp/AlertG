import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/utils/app_lifecycle_helper.dart';
import 'package:bitcoin_checker/features/notifications/models/notification_log.dart';
import 'package:bitcoin_checker/features/notifications/pages/notification_history_page.dart';
import 'package:bitcoin_checker/features/notifications/repositories/notification_repository.dart';
import 'package:bitcoin_checker/features/notifications/utils/history_log_presenter.dart';
import 'package:bitcoin_checker/features/notifications/utils/notification_banner_presenter.dart';
import 'package:bitcoin_checker/features/notifications/widgets/history_group_header.dart';
import 'package:bitcoin_checker/features/notifications/widgets/social_alert_card.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

void main() {
  group('NotificationLog backwards-compatible serialization & repo deduplication', () {
    test('parses legacy, snake_case, and enriched JSON logs safely', () {
      final legacy = NotificationLog.fromJson({
        'uuid': 'leg_1',
        'ruleUuid': 'rule_1',
        'exchangeId': 'binance',
        'marketSymbol': 'BTC/USDT',
        'title': '🟢 BTC/USDT Surged',
        'message': '🏛️ Binance',
        'triggeredPrice': 95000.0,
        'previousPrice': 90000.0,
        'timestamp': '2026-11-15T10:30:00.000Z',
      });
      expect(legacy.uuid, 'leg_1');
      expect(legacy.displayName, isNull);
      expect(legacy.isSuppressed, isFalse);

      final enriched = NotificationLog.fromJson({
        'uuid': 'push_dlv_42',
        'ruleUuid': 'rule_bourse_1',
        'exchangeId': 'tsetmc',
        'marketSymbol': 'IRO1FOLD0001',
        'display_name': 'فولاد مبارکه اصفهان',
        'ticker': 'فولاد',
        'counter_currency': 'IRR',
        'condition_type': 'queue_buy',
        'triggeredPrice': 693731,
        'target_value': 1000000,
        'triggered_volume': 25000000,
        'is_upward': true,
        'delivery_id': 'dlv_42',
        'source_channel': 'fcm',
        'title': 'صف خرید فولاد',
        'message': 'تشکیل صف خرید در سقف مجاز',
        'timestamp': '2026-11-15T06:30:00.000Z',
      });
      expect(enriched.ticker, 'فولاد');
      expect(enriched.displayName, 'فولاد مبارکه اصفهان');
      expect(enriched.counterCurrency, 'IRR');
      expect(enriched.triggeredVolume, 25000000);
      expect(enriched.deliveryId, 'dlv_42');
      expect(enriched.isUpward, isTrue);

      final roundTrip = NotificationLog.fromJson(enriched.toJson());
      expect(roundTrip, equals(enriched));
    });

    test('repository deduplicates by deliveryId and deletes individual entries', () async {
      final dir = Directory.systemTemp.createTempSync('alarmer_hist_repo_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final repo = NotificationRepository(dir.path);
      addTearDown(repo.dispose);
      await repo.load();

      final logA = NotificationLog(
        uuid: 'push_dlv_100',
        ruleUuid: 'r1',
        exchangeId: 'tsetmc',
        marketSymbol: 'IRO1FOLD0001',
        ticker: 'فولاد',
        title: 'فولاد',
        message: 'هشدار بورس',
        triggeredPrice: 7000,
        deliveryId: 'dlv_100',
        timestamp: DateTime.utc(2026, 11, 15, 9, 0),
      );
      final duplicateByDeliveryId = NotificationLog(
        uuid: 'ws_dlv_100',
        ruleUuid: 'r1',
        exchangeId: 'tsetmc',
        marketSymbol: 'IRO1FOLD0001',
        ticker: 'فولاد',
        title: 'فولاد',
        message: 'هشدار بورس',
        triggeredPrice: 7000,
        deliveryId: 'dlv_100',
        timestamp: DateTime.utc(2026, 11, 15, 9, 1),
      );

      await repo.saveLog(logA);
      await repo.saveLog(duplicateByDeliveryId);
      final afterInsert = await repo.getAllLogs();
      expect(afterInsert.length, 1);
      expect(afterInsert.first.uuid, 'push_dlv_100');

      await repo.deleteLog('push_dlv_100');
      final afterDelete = await repo.getAllLogs(forceReload: true);
      expect(afterDelete, isEmpty);
    });
  });

  group('HistoryLogPresenter multi-market & Iran Bourse normalization', () {
    test('presents tsetmc Rial price & buy queue cleanly with zero USD or raw ID leak', () {
      final bourseLog = NotificationLog(
        uuid: 'b1',
        ruleUuid: 'rb1',
        exchangeId: 'tsetmc',
        marketSymbol: 'IRO1FOLD0001',
        ticker: 'فولاد',
        displayName: 'فولاد مبارکه اصفهان',
        counterCurrency: 'IRR',
        conditionType: 'queue_buy',
        title: '🟢 فولاد | صف خرید',
        message: 'تشکیل صف خرید در سقف مجاز',
        triggeredPrice: 693731,
        triggeredVolume: 25400000,
        targetValue: 10000000,
        customNote: 'ورود پله‌ای روی شکست صف',
        timestamp: DateTime.utc(2026, 11, 6, 8, 30),
      );

      final vmFa = HistoryLogPresenter.present(bourseLog, lang: 'fa');
      expect(vmFa.isBourse, isTrue);
      expect(vmFa.currency, 'IRR');
      expect(vmFa.isUpward, isTrue);
      expect(vmFa.primarySymbol, 'فولاد');
      expect(vmFa.secondaryName, 'فولاد مبارکه اصفهان');
      expect(vmFa.exchangeLabel, 'بورس تهران');
      expect(vmFa.formattedTriggeredValue.contains('ریال'), isTrue);
      expect(vmFa.formattedTriggeredValue.contains('\$'), isFalse);
      expect(vmFa.formattedVolumeText, contains('سهم'));
      expect(vmFa.conditionHeadline.contains('صف خرید'), isTrue);
      expect(vmFa.cleanedNote, 'ورود پله‌ای روی شکست صف');

      final vmEn = HistoryLogPresenter.present(bourseLog, lang: 'en');
      expect(vmEn.exchangeLabel, 'Iran Bourse');
      expect(vmEn.formattedTriggeredValue.contains('IRR'), isTrue);
      expect(vmEn.formattedTriggeredValue.contains('\$'), isFalse);
      expect(vmEn.formattedVolumeText, contains('shares'));
    });

    test('presents tsetmc volumeAbove with target & actual share count cleanly', () {
      final volLog = NotificationLog(
        uuid: 'b2',
        ruleUuid: 'rb2',
        exchangeId: 'tsetmc',
        marketSymbol: '46348559193224090',
        ticker: 'وبملت',
        conditionType: 'volumeAbove',
        title: 'حجم معاملات وبملت',
        message: '',
        triggeredPrice: 2450,
        targetValue: 50000000,
        triggeredVolume: 72000000,
        timestamp: DateTime.utc(2026, 11, 6, 8, 45),
      );

      final vmFa = HistoryLogPresenter.present(volLog, lang: 'fa');
      expect(vmFa.primarySymbol, 'وبملت');
      expect(vmFa.primarySymbol.contains('46348559'), isFalse);
      expect(vmFa.formattedTriggeredValue.contains('ریال'), isTrue);
      expect(vmFa.formattedTargetText, contains('سهم'));
      expect(vmFa.formattedVolumeText, contains('سهم'));
      expect(vmFa.conditionBadge, 'حجم معاملات');
    });

    test('presents Iran domestic Toman asset with concise Persian & English names', () {
      final iranLog = NotificationLog(
        uuid: 'i1',
        ruleUuid: 'ri1',
        exchangeId: 'iran_market',
        marketSymbol: 'GERAM18',
        conditionType: 'priceThreshold',
        title: '🟢 طلای ۱۸ عیار صعود کرد',
        message: '🏛️ Iran Market\n📝 پله اول فروش',
        triggeredPrice: 26738000,
        previousPrice: 25900000,
        targetValue: 26500000,
        timestamp: DateTime.utc(2026, 11, 6, 10, 0),
      );

      final vmFa = HistoryLogPresenter.present(iranLog, lang: 'fa');
      expect(vmFa.isIranDomestic, isTrue);
      expect(vmFa.currency, 'TMN');
      expect(vmFa.formattedTriggeredValue, contains('تومان'));
      expect(vmFa.formattedTriggeredValue.contains('\$'), isFalse);
      expect(vmFa.cleanedNote, 'پله اول فروش');
    });

    test('presents global crypto alert distinctly separating Previous vs Target', () {
      final btcLog = NotificationLog(
        uuid: 'c1',
        ruleUuid: 'rc1',
        exchangeId: 'binance',
        marketSymbol: 'BTC/USDT',
        conditionType: 'priceThreshold',
        title: '🟢 BTC/USDT Crossed Above Target',
        message: '🏛️ Binance',
        triggeredPrice: 95250.0,
        previousPrice: 91000.0,
        targetValue: 95000.0,
        isUpward: true,
        timestamp: DateTime.utc(2026, 11, 6, 12, 0),
      );

      final vmEn = HistoryLogPresenter.present(btcLog, lang: 'en');
      expect(vmEn.primarySymbol, 'BTC/USDT');
      expect(vmEn.formattedPreviousPrice, contains('91,000'));
      expect(vmEn.formattedTargetText, contains('95,000'));
      expect(vmEn.formattedMovePercent, contains('▲ +'));
    });
  });

  group('HistoryGroupHeader Jalali calendar rendering', () {
    testWidgets('renders Jalali Persian date for older entries in fa', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HistoryGroupHeader(
              date: DateTime(2026, 11, 6), // 15 Aban 1405 (Friday)
              lang: 'fa',
              itemCount: 3,
            ),
          ),
        ),
      );

      expect(find.textContaining('آبان'), findsOneWidget);
      expect(find.text('۳'), findsOneWidget);
    });
  });

  group('SocialAlertCard 1:1 & 9:16 Visual Share Studio', () {
    final sampleBourseLog = NotificationLog(
      uuid: 's1',
      ruleUuid: 'rs1',
      exchangeId: 'tsetmc',
      marketSymbol: 'IRO1FOLD0001',
      ticker: 'فولاد',
      displayName: 'فولاد مبارکه اصفهان',
      counterCurrency: 'IRR',
      conditionType: 'priceThreshold',
      title: 'فولاد',
      message: '',
      triggeredPrice: 7250,
      previousPrice: 6900,
      targetValue: 7200,
      isUpward: true,
      customNote: 'عبور پرقدرت از مقاومت هفتگی',
      timestamp: DateTime.utc(2026, 11, 6, 8, 15),
    );

    testWidgets('renders 1:1 and 9:16 cards across Dark, Light, Accent & FA/EN without overflow', (tester) async {
      for (final ratio in ShareCardRatio.values) {
        for (final theme in ShareCardTheme.values) {
          for (final lang in const ['fa', 'en']) {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 360,
                      height: 600,
                      child: SocialAlertCard(
                        log: sampleBourseLog,
                        ratio: ratio,
                        cardTheme: theme,
                        cardLang: lang,
                      ),
                    ),
                  ),
                ),
              ),
            );
            expect(tester.takeException(), isNull, reason: 'Failed on $ratio / $theme / $lang');
            expect(find.text('@ANIPriceAlert_bot'), findsOneWidget);
            expect(find.text('فولاد'), findsAtLeastNWidgets(1));
            expect(
              find.text(AppStrings.get('share_card_download_cta', lang)),
              findsOneWidget,
            );
            expect(
              find.text(AppStrings.get('store_name_googleplay', lang)),
              findsOneWidget,
            );
            expect(
              find.text(AppStrings.get('store_name_appstore', lang)),
              findsOneWidget,
            );
            expect(
              find.text(AppStrings.get('share_card_live_alert', lang)),
              findsOneWidget,
            );
            if (lang == 'fa') {
              expect(find.text('PRICE RADAR'), findsNothing);
              expect(find.text('LIVE ALERT'), findsNothing);
              expect(find.text('Zero Delay Engine'), findsNothing);
              expect(find.text('Google Play'), findsNothing);
              expect(find.text('App Store'), findsNothing);
            }
          }
        }
      }
    });
  });

  group('NotificationHistoryPage integration & Visual Share Studio sheet', () {
    testWidgets('renders cards, filters suppressed, searches logs, and opens Share Studio', (tester) async {
      final dir = Directory.systemTemp.createTempSync('alarmer_hist_page_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final repo = NotificationRepository(dir.path);
      final settingsService = SettingsService(dir.path);
      addTearDown(repo.dispose);

      await tester.runAsync(() async {
        await repo.load();
        await settingsService.update(
          const AppSettings(
            language: 'fa',
            showMarketEventsBanner: false,
          ),
        );
        await repo.saveLog(
          NotificationLog(
            uuid: 'h1',
            ruleUuid: 'rh1',
            exchangeId: 'tsetmc',
            marketSymbol: 'IRO1FOLD0001',
            ticker: 'فولاد',
            displayName: 'فولاد مبارکه اصفهان',
            counterCurrency: 'IRR',
            conditionType: 'queueBuy',
            title: 'فولاد',
            message: '',
            triggeredPrice: 693731,
            triggeredVolume: 15000000,
            timestamp: DateTime.now().subtract(const Duration(minutes: 10)),
          ),
        );
        await repo.saveLog(
          NotificationLog(
            uuid: 'h2',
            ruleUuid: 'rh2',
            exchangeId: 'binance',
            marketSymbol: 'BTC/USDT',
            conditionType: 'priceThreshold',
            title: 'BTC',
            message: 'Suppressed during cooldown',
            isSuppressed: true,
            triggeredPrice: 92000,
            timestamp: DateTime.now().subtract(const Duration(minutes: 20)),
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            Provider<NotificationRepository>.value(value: repo),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: const NotificationHistoryPage(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('فولاد'), findsAtLeastNWidgets(1));
      expect(find.text('BTC/USDT'), findsOneWidget);

      // Filter by Suppressed
      await tester.tap(find.byKey(const Key('history_filter_suppressed')));
      await tester.pump();
      expect(find.text('BTC/USDT'), findsOneWidget);
      expect(find.text('فولاد'), findsNothing);

      // Back to All and Search
      await tester.tap(find.byKey(const Key('history_filter_all')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('history_search_toggle')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('history_search_field')), 'فولاد');
      await tester.pump();
      expect(find.text('فولاد'), findsAtLeastNWidgets(1));
      expect(find.text('BTC/USDT'), findsNothing);

      // Open Visual Share Studio by tapping Share Card CTA
      await tester.tap(find.text(AppStrings.get('history_share_card', 'fa')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text(AppStrings.get('share_studio_title', 'fa')), findsOneWidget);
      expect(find.byKey(const Key('share_studio_lang_segment')), findsNothing);
      expect(find.textContaining('ANI PriceAlert'), findsWidgets);
      expect(find.text('@ANIPriceAlert_bot'), findsOneWidget);
    });

    test('AppLifecycleHelper.shareAlertImage invokes MainActivity widget channel and falls back to app_lifecycle', () async {
      const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
      String? calledMethod;
      Map<dynamic, dynamic>? calledArgs;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(widgetChannel, (call) async {
        calledMethod = call.method;
        calledArgs = call.arguments as Map<dynamic, dynamic>?;
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(widgetChannel, null);
      });

      final ok = await AppLifecycleHelper.shareAlertImage('/tmp/alert_test.png', 'فولاد صف خرید');
      expect(ok, isTrue);
      expect(calledMethod, 'shareImage');
      expect(calledArgs?['filePath'], '/tmp/alert_test.png');
      expect(calledArgs?['text'], 'فولاد صف خرید');
    });

    test('NotificationBannerPresenter produces dynamic emerald/coral colors, clean terminal copy, and valid offline PNG largeIcon', () {
      final upBanner = NotificationBannerPresenter.present(
        title: '🟢 BTC/USDT +3.25% \$96,500 ▲',
        body: '🏛️ Binance\n🎯 Target: \$95,000\n📝 Take profit 25%',
        lang: 'en',
        persianDigits: false,
      );
      expect(upBanner.isUpward, isTrue);
      expect(upBanner.isDownward, isFalse);
      expect(upBanner.accentColor, NotificationBannerPresenter.emeraldUp);
      expect(upBanner.tickerSymbol, 'BTC');
      expect(upBanner.summarySubText, 'Binance');
      expect(upBanner.cleanTitle.startsWith('🟢'), isFalse);
      expect(upBanner.collapsedBody, contains('Target: \$95,000'));
      expect(upBanner.collapsedBody, contains('📝 Note: Take profit 25%'));
      expect(upBanner.expandedBody, isNot(contains('🏛️')));
      // Verify valid 8-byte PNG signature
      expect(upBanner.avatarPngBytes.length, greaterThan(100));
      expect(upBanner.avatarPngBytes.sublist(0, 8), equals([137, 80, 78, 71, 13, 10, 26, 10]));

      final downIranBanner = NotificationBannerPresenter.present(
        title: '🔴 طلای ۱۸ عیار -1.80% 26,100,000 تومان ▼',
        body: '🏛️ Iran Market\nکاهش قیمت زیر محدوده ۲۶,۵۰۰,۰۰۰ تومان\n📝 خرید پله اول',
        lang: 'fa',
        persianDigits: true,
      );
      expect(downIranBanner.isDownward, isTrue);
      expect(downIranBanner.isUpward, isFalse);
      expect(downIranBanner.accentColor, NotificationBannerPresenter.coralDown);
      expect(downIranBanner.tickerSymbol, 'GOLD');
      expect(downIranBanner.summarySubText, 'بازار ایران');
      expect(downIranBanner.cleanTitle.startsWith('🔴'), isFalse);
      expect(downIranBanner.expandedBody, contains('📝 یادداشت: خرید پله اول'));
      expect(downIranBanner.avatarPngBytes.sublist(0, 8), equals([137, 80, 78, 71, 13, 10, 26, 10]));

      // Cross-language: Persian alert rendered when app language is English ('en')
      final iranInEnglish = NotificationBannerPresenter.present(
        title: '🔴 طلای ۱۸ عیار -1.80% 26,100,000 تومان ▼',
        body: '🏛️ بازار ایران\nکاهش قیمت زیر محدوده ۲۶,۵۰۰,۰۰۰ تومان\n📝 Step 1 entry',
        lang: 'en',
        persianDigits: false,
      );
      expect(iranInEnglish.summarySubText, 'Iran Market');
      expect(iranInEnglish.cleanTitle, contains('18K Gold'));
      expect(iranInEnglish.cleanTitle, contains('TMN'));
      expect(iranInEnglish.cleanTitle, isNot(contains('تومان')));
      expect(iranInEnglish.collapsedBody, contains('Price dropped below'));
      expect(iranInEnglish.expandedBody, contains('📝 Note: Step 1 entry'));

      // Structured local scheduler alert (where raw body is only '🏛️ Binance')
      // rendered in Persian ('fa') with full localized target & previous price
      final structuredLog = NotificationLog(
        uuid: 'loc_1',
        ruleUuid: 'rule_btc_fa',
        exchangeId: 'binance',
        marketSymbol: 'BTC/USDT',
        title: '🟢 BTC/USDT +4.67% \$96,500 ▲',
        message: '🏛️ Binance',
        triggeredPrice: 96500,
        previousPrice: 92200,
        targetValue: 95000,
        conditionType: 'priceThreshold',
        isUpward: true,
        customNote: 'سیو سود پله اول',
        timestamp: DateTime.utc(2026, 11, 6, 12, 0),
      );
      NotificationBannerPresenter.registerPendingLog(
        structuredLog,
        ruleUuid: 'rule_btc_fa',
        rawTitle: structuredLog.title,
      );
      final structuredFaBanner = NotificationBannerPresenter.present(
        title: structuredLog.title,
        body: structuredLog.message,
        lang: 'fa',
        persianDigits: true,
        payload: 'rule_btc_fa',
      );
      expect(structuredFaBanner.cleanTitle, contains('BTC/USDT'));
      expect(structuredFaBanner.cleanTitle, isNot(contains('%')));
      expect(structuredFaBanner.collapsedBody, startsWith('📝 یادداشت: سیو سود پله اول'));
      expect(structuredFaBanner.expandedBody, isNot(contains('قیمت از تارگت')));
      expect(structuredFaBanner.expandedBody, startsWith('📝 یادداشت: سیو سود پله اول'));
      expect(structuredFaBanner.expandedBody, contains('🎯 هدف:'));
      expect(structuredFaBanner.expandedBody, contains('📊 قبلی:'));

      // Unified Smart Stack group summary: 1st alert stands alone, same rule updates in-place,
      // 2nd distinct rule creates localized InboxStyle group summary
      NotificationBannerPresenter.clearGroupSummaryHistory();
      final firstSummary = NotificationBannerPresenter.recordAlertForGroupSummary(
        notificationId: 1001,
        banner: upBanner,
        lang: 'fa',
      );
      expect(firstSummary, isNull);

      final repeatSameRule = NotificationBannerPresenter.recordAlertForGroupSummary(
        notificationId: 1001,
        banner: structuredFaBanner,
        lang: 'fa',
      );
      expect(repeatSameRule, isNull);

      final secondSummaryFa = NotificationBannerPresenter.recordAlertForGroupSummary(
        notificationId: 1002,
        banner: downIranBanner,
        lang: 'fa',
      );
      expect(secondSummaryFa, isNotNull);
      expect(secondSummaryFa!.activeCount, 2);
      expect(secondSummaryFa.summaryTitle, '🔔 ۲ هشدار جدید قیمت');
      expect(secondSummaryFa.summarySubtitle, contains('بازار ایران'));
      expect(secondSummaryFa.summarySubtitle, contains('Binance'));
      expect(secondSummaryFa.inboxLines.length, 2);
      expect(secondSummaryFa.inboxLines.first, downIranBanner.cleanTitle);
    });
  });
}
