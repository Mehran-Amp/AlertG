import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/condition_evaluator.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/notifications/models/notification_log.dart';
import 'package:bitcoin_checker/features/notifications/utils/history_log_presenter.dart';
import 'package:bitcoin_checker/features/notifications/utils/notification_banner_presenter.dart';

void main() {
  group('ConditionEvaluator notification redesign', () {
    test('priceThreshold produces clean title without % and puts note first before exchange', () {
      final rule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
        ),
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        targetPrice: 95000,
        customNote: 'Take profit 50%',
      );

      final res = ConditionEvaluator.evaluate(rule: rule, currentPrice: 96000);
      expect(res.isTriggered, isTrue);
      expect(res.title, contains('🟢 BTC / USDT'));
      expect(res.title, contains('96,000'));
      expect(res.title, contains('▲'));
      expect(res.title, isNot(contains('%')));
      expect(res.message, '📝 Take profit 50%\n🏛️ Binance');
    });

    test('absolutePriceChange shows signed monetary delta, omits %, and keeps note first', () {
      final rule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'BTC',
          counterCurrency: 'USDT',
          marketSymbol: 'BTCUSDT',
        ),
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.absolutePriceChange,
        direction: AlertDirection.bothSides,
        deltaAbsolute: 500,
        currentPrice: 60000,
        customNote: 'Scalp exit',
      );

      final upRes = ConditionEvaluator.evaluate(rule: rule, currentPrice: 60500);
      expect(upRes.isTriggered, isTrue);
      expect(upRes.title, contains('+\$500'));
      expect(upRes.title, isNot(contains('%')));
      expect(upRes.message, startsWith('📝 Scalp exit\n🏛️ Binance'));

      final downRes = ConditionEvaluator.evaluate(rule: rule, currentPrice: 59500);
      expect(downRes.isTriggered, isTrue);
      expect(downRes.title, contains('-\$500'));
      expect(downRes.title, isNot(contains('%')));
    });

    test('percentChange keeps real percentage move and bothSides uses side-specific upper/lower notes first', () {
      final pctRule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'ETH',
          counterCurrency: 'USDT',
          marketSymbol: 'ETHUSDT',
        ),
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.above,
        percent: 5.0,
        currentPrice: 3000,
      );
      final pctRes = ConditionEvaluator.evaluate(rule: pctRule, currentPrice: 3180);
      expect(pctRes.isTriggered, isTrue);
      expect(pctRes.title, contains('+6.00%'));

      final channelRule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'USD',
          counterCurrency: 'TMN',
          marketSymbol: 'USD_TMN',
        ),
        exchangeId: 'iran_market',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.bothSides,
        upperTargetPrice: 85000,
        lowerTargetPrice: 80000,
        upperNote: 'پله فروش',
        lowerNote: 'پله خرید',
      );
      final channelUp = ConditionEvaluator.evaluate(rule: channelRule, currentPrice: 85500);
      expect(channelUp.message, startsWith('📝 پله فروش\n🏛️ Iran Market'));

      final channelDown = ConditionEvaluator.evaluate(rule: channelRule, currentPrice: 79500);
      expect(channelDown.message, startsWith('📝 پله خرید\n🏛️ Iran Market'));
    });

    test('volumeChange uses 📊 Vol prefix and Iran domestic stocks extract short ticker', () {
      final volRule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'SOL',
          counterCurrency: 'USDT',
          marketSymbol: 'SOLUSDT',
        ),
        exchangeId: 'binance',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.volumeChange,
        direction: AlertDirection.above,
        volumePercent: 40,
        currentPrice: 180,
        currentVolume: 1000,
      );
      final volRes = ConditionEvaluator.evaluate(
        rule: volRule,
        currentPrice: 185,
        currentVolume: 1600,
      );
      expect(volRes.isTriggered, isTrue);
      expect(volRes.title, startsWith('📊 SOL / USDT Vol +60.00%'));

      final iranStockRule = AlertRule.create(
        pair: const CurrencyPair(
          baseCurrency: 'فولاد مبارکه اصفهان (فولاد)',
          counterCurrency: 'TMN',
          marketSymbol: 'IRO1FOLD',
        ),
        exchangeId: 'iran_market',
        checkIntervalSeconds: 60,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        targetPrice: 5000,
      );
      final stockRes = ConditionEvaluator.evaluate(rule: iranStockRule, currentPrice: 5100);
      expect(stockRes.isTriggered, isTrue);
      expect(stockRes.title, startsWith('🟢 فولاد '));
      expect(stockRes.title, isNot(contains('مبارکه')));
    });
  });

  group('HistoryLogPresenter & NotificationBannerPresenter condition-distinct formatting', () {
    setUp(() {
      NotificationBannerPresenter.clearGroupSummaryHistory();
    });

    test('shortenAssetName trims long Persian currency/gold/coin descriptors and extracts Bourse tickers', () {
      expect(
        HistoryLogPresenter.shortenAssetName(
          rawName: 'دلار آمریکا (اسکناس بازار آزاد)',
          fallbackSymbol: 'USD',
          marketSymbol: 'USD_TMN',
          isBourse: false,
          isIranDomestic: true,
          lang: 'fa',
        ),
        'دلار آمریکا',
      );
      expect(
        HistoryLogPresenter.shortenAssetName(
          rawName: 'طلای ۱۸ عیار (هر گرم)',
          fallbackSymbol: 'GOLD18',
          marketSymbol: 'GOLD18',
          isBourse: false,
          isIranDomestic: true,
          lang: 'fa',
        ),
        'طلای ۱۸ عیار',
      );
      expect(
        HistoryLogPresenter.shortenAssetName(
          rawName: 'سکه تمام بهار آزادی (طرح قدیم)',
          fallbackSymbol: 'COIN',
          marketSymbol: 'COIN_OLD',
          isBourse: false,
          isIranDomestic: true,
          lang: 'fa',
        ),
        'سکه بهار آزادی',
      );
      expect(
        HistoryLogPresenter.shortenAssetName(
          rawName: 'فولاد مبارکه اصفهان (فولاد)',
          fallbackSymbol: 'فولاد',
          marketSymbol: 'IRO1FOLD',
          isBourse: true,
          isIranDomestic: false,
          lang: 'fa',
        ),
        'فولاد',
      );
    });

    test('absolutePriceChange banner shows signed currency delta (NO %) and puts custom note first on line 2', () {
      final log = NotificationLog(
        uuid: 'abs_fa_1',
        ruleUuid: 'rule_abs_fa_1',
        exchangeId: 'iran_market',
        marketSymbol: 'USD_TMN',
        displayName: 'دلار آمریکا (اسکناس بازار آزاد)',
        counterCurrency: 'TMN',
        title: '🟢 دلار آمریکا +۱,۵۰۰ تومان',
        message: '🏛️ Iran Market',
        triggeredPrice: 82500,
        previousPrice: 81000,
        targetValue: 1500,
        conditionType: 'absolutePriceChange',
        isUpward: true,
        customNote: 'نقطه سر به سر',
        timestamp: DateTime.utc(2026, 12, 1, 10, 0),
      );
      NotificationBannerPresenter.registerPendingLog(
        log,
        ruleUuid: log.ruleUuid,
        rawTitle: log.title,
      );

      final banner = NotificationBannerPresenter.present(
        title: log.title,
        body: log.message,
        lang: 'fa',
        persianDigits: true,
        payload: log.ruleUuid,
      );

      expect(banner.cleanTitle, startsWith('دلار آمریکا ·'));
      expect(banner.cleanTitle, isNot(contains('اسکناس بازار آزاد')));
      expect(banner.cleanTitle, contains('+۱,۵۰۰ تومان'));
      expect(banner.cleanTitle, isNot(contains('%')));
      expect(banner.cleanTitle, isNot(contains('٪')));
      expect(banner.collapsedBody, startsWith('📝 یادداشت: نقطه سر به سر'));
      expect(banner.collapsedBody, contains('📏 پله:'));
      expect(banner.collapsedBody, contains('📊 قبلی:'));
      expect(banner.expandedBody.split('\n').first, '📝 یادداشت: نقطه سر به سر');
    });

    test('percentChange retains %, volumeChange uses 📊 حجم tag, and zero prose appears', () {
      final pctLog = NotificationLog(
        uuid: 'pct_1',
        ruleUuid: 'rule_pct_1',
        exchangeId: 'binance',
        marketSymbol: 'ETHUSDT',
        title: '🟢 ETH/USDT +4.25%',
        message: '🏛️ Binance',
        triggeredPrice: 3127.5,
        previousPrice: 3000,
        targetValue: 4.0,
        triggerPercent: 4.25,
        conditionType: 'percentChange',
        isUpward: true,
        customNote: 'بستن نصف پوزیشن',
        timestamp: DateTime.utc(2026, 12, 1, 10, 0),
      );
      NotificationBannerPresenter.registerPendingLog(
        pctLog,
        ruleUuid: pctLog.ruleUuid,
        rawTitle: pctLog.title,
      );
      final pctBanner = NotificationBannerPresenter.present(
        title: pctLog.title,
        body: pctLog.message,
        lang: 'en',
        persianDigits: false,
        payload: pctLog.ruleUuid,
      );
      expect(pctBanner.cleanTitle, contains('ETH/USDT'));
      expect(pctBanner.cleanTitle, contains('+4.25%'));
      expect(pctBanner.collapsedBody, startsWith('📝 Note: بستن نصف پوزیشن'));
      expect(pctBanner.collapsedBody, contains('🎯 Target: 4.0%'));

      final volLog = NotificationLog(
        uuid: 'vol_1',
        ruleUuid: 'rule_vol_1',
        exchangeId: 'binance',
        marketSymbol: 'SOLUSDT',
        title: '📊 SOL/USDT Vol +85%',
        message: '🏛️ Binance',
        triggeredPrice: 210,
        triggeredVolume: 185000000,
        targetValue: 50,
        conditionType: 'volumeChange',
        isUpward: true,
        timestamp: DateTime.utc(2026, 12, 1, 10, 5),
      );
      NotificationBannerPresenter.registerPendingLog(
        volLog,
        ruleUuid: volLog.ruleUuid,
        rawTitle: volLog.title,
      );
      final volBanner = NotificationBannerPresenter.present(
        title: volLog.title,
        body: volLog.message,
        lang: 'fa',
        persianDigits: false,
        payload: volLog.ruleUuid,
      );
      expect(volBanner.cleanTitle, startsWith('📊 حجم SOL/USDT'));
      expect(volBanner.collapsedBody, contains('📦 حجم:'));
    });

    test('Iran Bourse queueBuy / volumeAbove and Macro newRelease render distinct concise notifications', () {
      final qLog = NotificationLog(
        uuid: 'q_1',
        ruleUuid: 'rule_q_1',
        exchangeId: 'tsetmc',
        marketSymbol: '46348559193224090',
        displayName: 'فولاد مبارکه اصفهان',
        ticker: 'فولاد',
        counterCurrency: 'IRR',
        title: '🟢 فولاد',
        message: '🏛️ بورس ایران',
        triggeredPrice: 4210,
        triggeredVolume: 3000000,
        conditionType: 'queueBuy',
        isUpward: true,
        customNote: 'ورود روی صف',
        timestamp: DateTime.utc(2026, 12, 1, 9, 0),
      );
      NotificationBannerPresenter.registerPendingLog(
        qLog,
        ruleUuid: qLog.ruleUuid,
        rawTitle: qLog.title,
      );
      final qBanner = NotificationBannerPresenter.present(
        title: qLog.title,
        body: qLog.message,
        lang: 'fa',
        persianDigits: true,
        payload: qLog.ruleUuid,
      );
      expect(qBanner.cleanTitle, contains('🟢 صف خرید فولاد'));
      expect(qBanner.cleanTitle, isNot(contains('%')));
      expect(qBanner.collapsedBody, startsWith('📝 یادداشت: ورود روی صف'));
      expect(qBanner.collapsedBody, contains('📦 صف:'));

      final vLog = NotificationLog(
        uuid: 'bv_1',
        ruleUuid: 'rule_bv_1',
        exchangeId: 'tsetmc',
        marketSymbol: '46348559193224090',
        displayName: 'فولاد مبارکه اصفهان',
        ticker: 'فولاد',
        counterCurrency: 'IRR',
        title: '📊 فولاد',
        message: '🏛️ بورس ایران',
        triggeredPrice: 4200,
        triggeredVolume: 12500000,
        targetValue: 10000000,
        conditionType: 'volumeAbove',
        isUpward: true,
        timestamp: DateTime.utc(2026, 12, 1, 9, 5),
      );
      NotificationBannerPresenter.registerPendingLog(
        vLog,
        ruleUuid: vLog.ruleUuid,
        rawTitle: vLog.title,
      );
      final vBanner = NotificationBannerPresenter.present(
        title: vLog.title,
        body: vLog.message,
        lang: 'fa',
        persianDigits: false,
        payload: vLog.ruleUuid,
      );
      expect(vBanner.cleanTitle, startsWith('📊 فولاد ·'));
      expect(vBanner.cleanTitle, isNot(contains('%')));
      expect(vBanner.collapsedBody, contains('🎯 هدف:'));

      final mLog = NotificationLog(
        uuid: 'macro_1',
        ruleUuid: 'rule_macro_1',
        exchangeId: 'macro',
        marketSymbol: 'CPI',
        counterCurrency: '%',
        title: '📊 CPI',
        message: '📅 2026-10-01\n🏛️ FRED',
        triggeredPrice: 3.1,
        previousPrice: 2.9,
        conditionType: 'newRelease',
        isUpward: true,
        customNote: 'بررسی نرخ بهره',
        timestamp: DateTime.utc(2026, 12, 1, 13, 30),
      );
      NotificationBannerPresenter.registerPendingLog(
        mLog,
        ruleUuid: mLog.ruleUuid,
        rawTitle: mLog.title,
      );
      final mBanner = NotificationBannerPresenter.present(
        title: mLog.title,
        body: mLog.message,
        lang: 'fa',
        persianDigits: false,
        payload: mLog.ruleUuid,
      );
      expect(mBanner.cleanTitle, startsWith('📢 CPI ·'));
      expect(mBanner.collapsedBody, startsWith('📝 یادداشت: بررسی نرخ بهره'));
      expect(mBanner.collapsedBody, contains('📅 2026-10-01'));
      expect(mBanner.expandedBody, isNot(contains('مقدار جدید منتشر شد')));
    });

    test('Raw fallback shortens long Persian titles and keeps 📝 note before spec chips', () {
      final rawBanner = NotificationBannerPresenter.present(
        title: '🟢 دلار آمریکا (اسکناس بازار آزاد) 82,500 تومان ▲',
        body: '🎯 هدف: 82,000 تومان\n🏛️ بازار ایران\n📝 فروش پله ای',
        lang: 'fa',
        persianDigits: true,
      );
      expect(rawBanner.cleanTitle, isNot(contains('اسکناس بازار آزاد')));
      expect(rawBanner.cleanTitle, contains('دلار آمریکا'));
      expect(rawBanner.collapsedBody, startsWith('📝 یادداشت: فروش پله ای'));
      expect(rawBanner.expandedBody.split('\n').first, '📝 یادداشت: فروش پله ای');
    });
  });
}
