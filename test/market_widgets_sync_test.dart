import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anipricealert/core/services/native_widget_sync_service.dart';
import 'package:anipricealert/features/alert_engine/models/alert_rule.dart';
import 'package:anipricealert/features/market_events/models/market_event.dart';
import 'package:anipricealert/features/notifications/background/persistent_notification_text.dart';
import 'package:anipricealert/features/settings/models/app_settings.dart';
import 'package:anipricealert/features/subscription/models/subscription_tier.dart';

AlertRule _rule({
  String uuid = 'r1',
  String baseCurrency = 'BTC',
  String counterCurrency = 'USDT',
  String marketSymbol = 'BTCUSDT',
  String exchangeId = 'binance',
  AlertConditionType conditionType = AlertConditionType.priceThreshold,
  AlertDirection direction = AlertDirection.above,
  TriggerMode triggerMode = TriggerMode.oneShot,
  double? targetPrice = 100000,
  double? percent,
  double? deltaAbsolute,
  double? basePrice = 90000,
  double? lastCheckedPrice = 95000,
  bool isActive = true,
  bool isTriggered = false,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 60,
    conditionType: conditionType,
    direction: direction,
    triggerMode: triggerMode,
    targetPrice: targetPrice,
    percent: percent,
    deltaAbsolute: deltaAbsolute,
    basePrice: basePrice,
    lastCheckedPrice: lastCheckedPrice,
    isActive: isActive,
    isTriggered: isTriggered,
    createdAt: DateTime.utc(2026, 12, 4, 12, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeWidgetSyncService.resolveMarketGroup — 4 dedicated markets', () {
    test('classifies Crypto alerts including global exchanges, Tether, and CryptoMacro', () {
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'binance', marketSymbol: 'BTCUSDT')),
        NativeWidgetSyncService.marketCrypto,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'bybit', marketSymbol: 'SOLUSDT', baseCurrency: 'SOL')),
        NativeWidgetSyncService.marketCrypto,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'tabdeal', marketSymbol: 'BTCIRT', baseCurrency: 'BTC', counterCurrency: 'IRT')),
        NativeWidgetSyncService.marketCrypto,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'USDT_TABDEAL', baseCurrency: 'USDT_TABDEAL', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketCrypto,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'BTC.D', baseCurrency: 'BTC.D', counterCurrency: '%')),
        NativeWidgetSyncService.marketCrypto,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'TOTAL', baseCurrency: 'TOTAL', counterCurrency: 'B USD')),
        NativeWidgetSyncService.marketCrypto,
      );
    });

    test('classifies US & Global Stocks, ETFs, Indices, and non-precious Commodities', () {
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'AAPL', baseCurrency: 'AAPL', counterCurrency: 'USD')),
        NativeWidgetSyncService.marketUsStocks,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'NVDA', baseCurrency: 'NVDA', counterCurrency: 'USD')),
        NativeWidgetSyncService.marketUsStocks,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'SPY', baseCurrency: 'SPY', counterCurrency: 'USD')),
        NativeWidgetSyncService.marketUsStocks,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'CL=F', baseCurrency: 'OIL_WTI', counterCurrency: 'USD')),
        NativeWidgetSyncService.marketUsStocks,
      );
    });

    test('classifies Tehran Bourse (tsetmc + Bourse leaders/funds on iran_market)', () {
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'tsetmc', marketSymbol: '46348559193224090', baseCurrency: 'فولاد', counterCurrency: 'IRR')),
        NativeWidgetSyncService.marketTehranBourse,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_bourse', marketSymbol: 'شستا', baseCurrency: 'شستا', counterCurrency: 'IRR')),
        NativeWidgetSyncService.marketTehranBourse,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'TEDPIX', baseCurrency: 'TEDPIX', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketTehranBourse,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'FOOLAD', baseCurrency: 'FOOLAD', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketTehranBourse,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'AHRAM', baseCurrency: 'AHRAM', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketTehranBourse,
      );
    });

    test('classifies Gold, Coins, Digital Gold & FX (both Iran free market and global)', () {
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'GERAM18', baseCurrency: 'GERAM18', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketGoldFx,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'COIN_EMAMI', baseCurrency: 'COIN_EMAMI', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketGoldFx,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'USD_TMN', baseCurrency: 'USD_TMN', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketGoldFx,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'iran_market', marketSymbol: 'GOLD_TABDEAL', baseCurrency: 'GOLD_TABDEAL', counterCurrency: 'TMN')),
        NativeWidgetSyncService.marketGoldFx,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'GC=F', baseCurrency: 'GOLD', counterCurrency: 'USD')),
        NativeWidgetSyncService.marketGoldFx,
      );
      expect(
        NativeWidgetSyncService.resolveMarketGroup(_rule(exchangeId: 'global_stocks', marketSymbol: 'EURUSD=X', baseCurrency: 'EURUSD', counterCurrency: 'USD')),
        NativeWidgetSyncService.marketGoldFx,
      );
    });
  });

  group('NativeWidgetSyncService — active-only flag & single shared payload sync', () {
    const lifecycleChannel = MethodChannel('com.faridamp.anipricealert/app_lifecycle');
    const widgetChannel = MethodChannel('com.faridamp.anipricealert/widget');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(lifecycleChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(widgetChannel, null);
    });

    test('emits isTrulyActive, marketGroup, and calendar prefs in single shared broadcast', () async {
      final List<Map<dynamic, dynamic>> calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(lifecycleChannel, (call) async {
        calls.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        return true;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(widgetChannel, (_) async => true);

      final rules = [
        _rule(uuid: 'active-btc', exchangeId: 'binance', marketSymbol: 'BTCUSDT', isActive: true, isTriggered: false),
        _rule(
          uuid: 'recurring-usd',
          exchangeId: 'iran_market',
          marketSymbol: 'USD_TMN',
          baseCurrency: 'USD_TMN',
          counterCurrency: 'TMN',
          conditionType: AlertConditionType.percentChange,
          direction: AlertDirection.bothSides,
          triggerMode: TriggerMode.recurring,
          targetPrice: null,
          percent: 1.5,
          isActive: true,
          isTriggered: false,
        ),
        _rule(uuid: 'triggered-aapl', exchangeId: 'global_stocks', marketSymbol: 'AAPL', baseCurrency: 'AAPL', counterCurrency: 'USD', isActive: false, isTriggered: true),
        _rule(uuid: 'paused-bourse', exchangeId: 'tsetmc', marketSymbol: 'فولاد', baseCurrency: 'فولاد', counterCurrency: 'IRR', isActive: false, isTriggered: false),
      ];

      await NativeWidgetSyncService.syncAlerts(
        rules,
        themePalette: AppThemePalette.darkGreen,
        subscriptionTier: SubscriptionTier.plus,
        calendarPref: PersistentNotificationText.prefHijri,
        hijriOffsetDays: 1,
        lang: 'fa',
      );

      // Zero extra calls — exactly 1 broadcast updates all 7 home screen widgets
      expect(calls.length, 1);
      final args = calls.single;
      expect(args['calendarExplicit'], isTrue);
      expect(args['calendarPref'], 'hijri');
      expect(args['hijriOffsetExplicit'], isTrue);
      expect(args['hijriOffsetDays'], 1);
      expect(args['langExplicit'], isTrue);
      expect(args['lang'], 'fa');

      final payload = jsonDecode(args['json'] as String) as Map<String, dynamic>;
      expect(payload['activeCount'], 2);
      expect(payload['calendarPref'], 'hijri');
      expect(payload['hijriOffsetDays'], 1);
      expect(payload['lang'], 'fa');

      final items = (payload['items'] as List).cast<Map<String, dynamic>>();
      expect(items[0]['marketGroup'], 'crypto');
      expect(items[0]['isTrulyActive'], isTrue);
      expect(items[1]['marketGroup'], 'gold_fx');
      expect(items[1]['isTrulyActive'], isTrue);
      expect(items[2]['marketGroup'], 'us_stocks');
      expect(items[2]['isTrulyActive'], isFalse);
      expect(items[3]['marketGroup'], 'tehran_bourse');
      expect(items[3]['isTrulyActive'], isFalse);
      expect(payload['upcomingEvents'], isA<List<dynamic>>());
    });

    test('resolveUpcomingEventsForWidget filters expired events, sorts ascending by startUtc, and honors category toggles', () {
      final nowUtc = DateTime.utc(2026, 12, 5, 12, 0, 0);
      final nowSec = nowUtc.millisecondsSinceEpoch ~/ 1000;

      final sampleEvents = [
        MarketEvent(
          id: 'expired_ev',
          category: 'macro',
          market: 'USD',
          title: 'Expired Event',
          summary: '',
          impact: 'high',
          timeUtc: '2026-12-05 11:00 UTC',
          badgeColorHex: '#0284C7',
          symbol: 'USD',
          startUtc: nowSec - 60,
        ),
        MarketEvent(
          id: 'later_macro',
          category: 'macro',
          market: 'USD',
          title: 'FOMC Rate Decision',
          summary: '',
          impact: 'high',
          timeUtc: '2026-12-07 18:00 UTC',
          badgeColorHex: '#0284C7',
          symbol: 'USD',
          startUtc: nowSec + 7200,
        ),
        MarketEvent(
          id: 'nearest_crypto',
          category: 'crypto',
          market: 'ETH',
          title: 'Ethereum Upgrade',
          summary: '',
          impact: 'high',
          timeUtc: '2026-12-05 13:00 UTC',
          badgeColorHex: '#10B981',
          symbol: 'ETH',
          startUtc: nowSec + 1800,
        ),
        MarketEvent(
          id: 'disabled_energy',
          category: 'energy',
          market: 'WTI',
          title: 'EIA Crude Inventory',
          summary: '',
          impact: 'high',
          timeUtc: '2026-12-05 12:30 UTC',
          badgeColorHex: '#F59E0B',
          symbol: 'WTI',
          startUtc: nowSec + 900,
        ),
      ];

      final resolved = NativeWidgetSyncService.resolveUpcomingEventsForWidget(
        events: sampleEvents,
        nowUtc: nowUtc,
        showBanner: true,
        cryptoEnabled: true,
        macroEnabled: true,
        energyEnabled: false,
      );

      expect(resolved.length, 2);
      expect(resolved[0]['id'], 'nearest_crypto');
      expect(resolved[0]['title'], 'Ethereum Upgrade');
      expect(resolved[0]['startUtc'], nowSec + 1800);
      expect(resolved[1]['id'], 'later_macro');
      expect(resolved[1]['startUtc'], nowSec + 7200);

      // When showBanner is false, returns empty list so widget falls back to active alerts meta
      final disabledBanner = NativeWidgetSyncService.resolveUpcomingEventsForWidget(
        events: sampleEvents,
        nowUtc: nowUtc,
        showBanner: false,
      );
      expect(disabledBanner, isEmpty);

      // Known fallback event IDs are localized to the active app language ('fa' vs 'en')
      final fallbackFa = NativeWidgetSyncService.resolveUpcomingEventsForWidget(
        nowUtc: nowUtc,
        showBanner: true,
        lang: 'fa',
      );
      expect(fallbackFa, isNotEmpty);
      expect(
        fallbackFa.any((e) => (e['title'] as String).contains('فدرال رزرو') || (e['title'] as String).contains('اتریوم') || (e['title'] as String).contains('نفت خام') || (e['title'] as String).contains('انویدیا')),
        isTrue,
      );

      final fallbackEn = NativeWidgetSyncService.resolveUpcomingEventsForWidget(
        nowUtc: nowUtc,
        showBanner: true,
        lang: 'en',
      );
      expect(fallbackEn, isNotEmpty);
      expect(
        fallbackEn.any((e) => (e['title'] as String).contains('FOMC') || (e['title'] as String).contains('Ethereum') || (e['title'] as String).contains('Crude Oil') || (e['title'] as String).contains('NVIDIA')),
        isTrue,
      );
    });
  });

  group('Android 5 New AppWidgets wiring, zero-extra-load & calendar table parity', () {
    test('all 5 providers are registered in Manifest, strings, XML infos, layouts & shared updateAllWidgets', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final strings = File('android/app/src/main/res/values/strings.xml').readAsStringSync();
      final listProvider = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertAppWidgetProvider.kt',
      ).readAsStringSync();
      final marketSupport = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/MarketWidgetSupport.kt',
      ).readAsStringSync();
      final dateTickerProvider = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertDateTickerWidgetProvider.kt',
      ).readAsStringSync();
      final marketLayout = File(
        'android/app/src/main/res/layout/anipricealert_market_widget_layout.xml',
      ).readAsStringSync();
      final dateTickerLayout = File(
        'android/app/src/main/res/layout/anipricealert_date_ticker_widget_layout.xml',
      ).readAsStringSync();

      const expectedProviders = [
        '.AniPriceAlertCryptoWidgetProvider',
        '.AniPriceAlertStocksWidgetProvider',
        '.AniPriceAlertBourseWidgetProvider',
        '.AniPriceAlertGoldFxWidgetProvider',
        '.AniPriceAlertDateTickerWidgetProvider',
      ];
      for (final p in expectedProviders) {
        expect(listProvider, contains('${p.substring(1)}.updateAllWidgets(context)'));
      }
      // Only the Calendar & Ticker widget is exposed in the Android widget picker.
      expect(manifest, contains('android:name=".AniPriceAlertDateTickerWidgetProvider"'));
      expect(manifest, isNot(contains('android:name=".AniPriceAlertAppWidgetProvider"')));
      expect(manifest, isNot(contains('android:name=".AniPriceAlertBentoWidgetProvider"')));
      expect(manifest, isNot(contains('android:name=".AniPriceAlertCryptoWidgetProvider"')));
      expect(manifest, isNot(contains('android:name=".AniPriceAlertStocksWidgetProvider"')));
      expect(manifest, isNot(contains('android:name=".AniPriceAlertBourseWidgetProvider"')));
      expect(manifest, isNot(contains('android:name=".AniPriceAlertGoldFxWidgetProvider"')));
      expect(dateTickerProvider, contains('readShowDateTimeEnabled'));
      expect(dateTickerProvider, contains('View.INVISIBLE'));

      const allSevenXmlInfos = [
        'android/app/src/main/res/xml/anipricealert_widget_info.xml',
        'android/app/src/main/res/xml/anipricealert_bento_widget_info.xml',
        'android/app/src/main/res/xml/anipricealert_crypto_widget_info.xml',
        'android/app/src/main/res/xml/anipricealert_stocks_widget_info.xml',
        'android/app/src/main/res/xml/anipricealert_bourse_widget_info.xml',
        'android/app/src/main/res/xml/anipricealert_gold_fx_widget_info.xml',
        'android/app/src/main/res/xml/anipricealert_date_ticker_widget_info.xml',
      ];
      for (final path in allSevenXmlInfos) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: '$path must exist');
        final xml = file.readAsStringSync();
        expect(xml, isNot(contains('@mipmap/ic_launcher')), reason: '$path must not use adaptive icon @mipmap/ic_launcher as previewImage');
        expect(xml, contains('android:previewImage="@drawable/widget_preview_'), reason: '$path must define vector drawable previewImage');
        expect(xml, contains('android:previewLayout="@layout/'), reason: '$path must define previewLayout for Android 12+ widget picker');
      }

      expect(File('android/app/src/main/res/drawable/widget_preview_date_ticker.xml').existsSync(), isTrue);
      expect(File('android/app/src/main/res/drawable/widget_preview_bento.xml').existsSync(), isTrue);
      expect(File('android/app/src/main/res/layout/anipricealert_date_ticker_widget_preview.xml').existsSync(), isTrue);
      expect(File('android/app/src/main/res/layout/anipricealert_appwidget_preview.xml').existsSync(), isTrue);

      expect(strings, contains('widget_crypto_name'));
      expect(strings, contains('widget_stocks_name'));
      expect(strings, contains('widget_bourse_name'));
      expect(strings, contains('widget_gold_fx_name'));
      expect(strings, contains('widget_date_ticker_name'));

      // Shared zero-extra-load refresh cooldown & active-only filtering
      expect(marketSupport, contains('isTrulyActiveItem'));
      expect(marketSupport, contains('AniPriceAlertAppWidgetProvider.refreshPricesInBackground'));
      expect(marketSupport, contains('AniPriceAlertAppWidgetProvider.remainingManualCooldownSec'));
      expect(marketSupport, isNot(contains('HttpURLConnection')));

      expect(dateTickerProvider, contains('AniPriceAlertCalendarHelper.formatTodayTitle'));
      expect(dateTickerProvider, contains('AniPriceAlertAppWidgetProvider.refreshPricesInBackground'));
      expect(dateTickerProvider, contains('AniPriceAlertAppWidgetProvider.remainingManualCooldownSec'));
      expect(dateTickerProvider, contains('resolveNearestUpcomingEvent'));
      expect(dateTickerProvider, contains('formatCompactEventCountdown'));
      expect(dateTickerProvider, contains('localizeKnownEventTitle'));
      expect(dateTickerProvider, contains('upcomingEvents'));
      // Natural localized countdown phrases (Persian: "روز و ... ساعت دیگر", English: "days and ... hours")
      expect(dateTickerProvider, contains('روز و'));
      expect(dateTickerProvider, contains('ساعت دیگر'));
      expect(dateTickerProvider, contains('دقیقه دیگر'));
      expect(dateTickerProvider, contains(r'$dStr $dWord and $hStr $hWord'));
      expect(dateTickerProvider, isNot(contains('HttpURLConnection')));

      expect(marketLayout, contains('@+id/mkt_grid_container'));
      expect(marketLayout, contains('@+id/mkt_listview'));
      expect(marketLayout, contains('@+id/mkt_empty_container'));
      expect(marketLayout, contains('@+id/mkt_locked_container'));
      expect(marketLayout, isNot(contains('mkt_pager_group')));

      final dateTickerRowItem = File(
        'android/app/src/main/res/layout/anipricealert_date_ticker_row_item.xml',
      ).readAsStringSync();
      final widgetServiceSrc = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertWidgetService.kt',
      ).readAsStringSync();

      expect(dateTickerLayout, contains('@+id/dt_clock'));
      expect(dateTickerLayout, contains('@+id/dt_date_title'));
      expect(dateTickerLayout, contains('@+id/dt_secondary_dates_row'));
      expect(dateTickerLayout, contains('@+id/dt_sec_date_left'));
      expect(dateTickerLayout, contains('@+id/dt_sec_date_sep'));
      expect(dateTickerLayout, contains('@+id/dt_sec_date_right'));
      expect(dateTickerLayout, contains('@+id/dt_rows_container'));
      expect(dateTickerLayout, contains('@+id/dt_listview'));
      expect(dateTickerLayout, isNot(contains('dt_pager_group')));

      expect(dateTickerProvider, contains('AniPriceAlertCalendarHelper.readSecondaryCalendarsEnabled'));
      expect(dateTickerProvider, contains('AniPriceAlertCalendarHelper.formatSecondaryDateParts'));
      expect(dateTickerProvider, contains('onAppWidgetOptionsChanged'));
      expect(dateTickerProvider, contains('R.id.dt_secondary_dates_row'));

      final nativePluginSrc = File(
        'plugins/alarmer_native/android/src/main/kotlin/com/faridamp/anipricealert_native/AniPriceAlertNativePlugin.kt',
      ).readAsStringSync();
      final mainActivitySrc = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/MainActivity.kt',
      ).readAsStringSync();
      expect(nativePluginSrc, contains('flutter.widget_show_secondary_calendars'));
      expect(nativePluginSrc, contains('showSecondaryCalendarsExplicit'));
      expect(mainActivitySrc, contains('flutter.widget_show_secondary_calendars'));
      expect(mainActivitySrc, contains('showSecondaryCalendarsExplicit'));

      expect(dateTickerRowItem, contains('@+id/dt_row_root'));
      expect(dateTickerRowItem, contains('@+id/dt_row_accent'));
      expect(dateTickerRowItem, contains('@+id/dt_row_symbol'));
      expect(dateTickerRowItem, contains('@+id/dt_row_price'));
      expect(dateTickerRowItem, contains('@+id/dt_row_badge'));
      expect(dateTickerRowItem, contains('android:layout_height="28dp"'));
      expect(dateTickerRowItem, contains('android:textSize="12sp"'));
      expect(dateTickerRowItem, contains('android:textSize="15.5sp"'));
      expect(dateTickerRowItem, contains('android:textSize="9.5sp"'));

      expect(widgetServiceSrc, contains('MODE_DATE_TICKER'));
      expect(widgetServiceSrc, contains('DateTickerRemoteViewsFactory'));
    });

    test('AniPriceAlertCalendarHelper.kt keeps exact Umm al-Qura and Jalali lookup tables synced with Dart', () {
      final dartSrc = File(
        'lib/features/notifications/background/persistent_notification_text.dart',
      ).readAsStringSync();
      final ktSrc = File(
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertCalendarHelper.kt',
      ).readAsStringSync();

      // Spot check boundary constants shared verbatim between Dart & Kotlin
      expect(dartSrc, contains('3610, 3965, 4318'));
      expect(ktSrc, contains('3610, 3965, 4318'));
      expect(dartSrc, contains('38693, 39047'));
      expect(ktSrc, contains('38693, 39047'));
      expect(dartSrc, contains('2741, 1706'));
      expect(ktSrc, contains('2741, 1706'));
      expect(dartSrc, contains('-61, 9, 38, 199, 426'));
      expect(ktSrc, contains('-61, 9, 38, 199, 426'));
      expect(dartSrc, contains("'Far', 'Ord', 'Kho', 'Tir', 'Mor', 'Sha'"));
      expect(ktSrc, contains('"Far", "Ord", "Kho", "Tir", "Mor", "Sha"'));
    });
  });
}
