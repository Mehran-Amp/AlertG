import 'package:flutter_test/flutter_test.dart';

import 'package:bitcoin_checker/core/services/native_widget_sync_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/exchanges/stocks/iran_domestic_exchange.dart';

AlertRule _buildGoldRule(String symbol) {
  return AlertRule(
    uuid: 'test-$symbol',
    baseCurrency: symbol,
    counterCurrency: 'تومان',
    marketSymbol: symbol,
    exchangeId: 'iran_market',
    checkIntervalSeconds: 60,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 30000000,
    basePrice: 25000000,
    lastCheckedPrice: 26000000,
    createdAt: DateTime.utc(2026, 12, 2),
  );
}

Map<String, dynamic> _findAsset(String symbol) {
  return IranDomesticExchange.predefinedAssets.firstWhere(
    (a) => a['symbol'] == symbol,
  );
}

void main() {
  group('Phase 37c — Calculated Gold display labels (GERAM24 & GOLD_USED)', () {
    test('GERAM24 and GOLD_USED include calculated / محاسبه‌ای labels in IranDomesticExchange', () {
      final geram24 = _findAsset('GERAM24');
      expect(geram24['name'], 'Gold 24K (1 Gram, calculated)');
      expect(geram24['nameFa'], 'طلای ۲۴ عیار (هر گرم، محاسبه‌ای)');
      expect((geram24['name'] as String).contains('calculated'), isTrue);
      expect((geram24['nameFa'] as String).contains('محاسبه‌ای'), isTrue);
      expect(geram24['cat'], 'Gold');
      expect(geram24['unit'], 'تومان');

      final goldUsed = _findAsset('GOLD_USED');
      expect(goldUsed['name'], 'Second-hand Gold (calculated, No Making Charge)');
      expect(goldUsed['nameFa'], 'طلای دست دوم (محاسبه‌ای، بدون اجرت)');
      expect((goldUsed['name'] as String).contains('calculated'), isTrue);
      expect((goldUsed['nameFa'] as String).contains('محاسبه‌ای'), isTrue);
      expect(goldUsed['cat'], 'Gold');
      expect(goldUsed['unit'], 'تومان');
    });

    test('GERAM18, MESGHAL, and GOLD_MELTED remain unchanged in IranDomesticExchange', () {
      final geram18 = _findAsset('GERAM18');
      expect(geram18['name'], 'Gold 18K (1 Gram)');
      expect(geram18['nameFa'], 'طلای ۱۸ عیار (هر گرم)');

      final mesghal = _findAsset('MESGHAL');
      expect(mesghal['name'], 'Mithqal Gold (Tehran Benchmark)');
      expect(mesghal['nameFa'], 'مثقال طلا (مظنه بازار تهران)');

      final goldMelted = _findAsset('GOLD_MELTED');
      expect(goldMelted['name'], 'Melted Gold Cash');
      expect(goldMelted['nameFa'], 'آبشده نقدی بنکداری');
    });

    test('NativeWidgetSyncService resolves concise (محاسبه‌ای) titles for GERAM24 and GOLD_USED while leaving GERAM18, MESGHAL, GOLD_MELTED unchanged', () {
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(_buildGoldRule('GERAM24')),
        'طلای ۲۴ عیار (محاسبه‌ای)',
      );
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(_buildGoldRule('GOLD_USED')),
        'طلای دست دوم (محاسبه‌ای)',
      );
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(_buildGoldRule('GERAM18')),
        'طلای ۱۸ عیار',
      );
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(_buildGoldRule('MESGHAL')),
        'مثقال طلا',
      );
      expect(
        NativeWidgetSyncService.resolveReadableSymbolTitle(_buildGoldRule('GOLD_MELTED')),
        'آبشده نقدی',
      );
    });
  });
}
