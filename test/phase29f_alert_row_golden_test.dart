import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_row.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

/// Phase 29f visual & layout regression guard:
/// - Golden tests (3% tolerance, matching `iran_bourse_ui_golden_test.dart`) for
///   `AlertRow` in light and dark palettes across crypto, stock, and Bourse,
///   both with and without `serverNeedsAttention`.
/// - Explicit 320 px narrow-viewport overflow guard for a long Persian symbol
///   name + status dot + "last checked" line.
class _TolerantGoldenFileComparator extends LocalFileComparator {
  final double maxDiffRatio;

  _TolerantGoldenFileComparator(super.testFile, {required this.maxDiffRatio});

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final ComparisonResult result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    final bool passed = result.passed || result.diffPercent <= maxDiffRatio;
    if (passed) {
      result.dispose();
      return true;
    }
    final String error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({required String language})
      : _fakeSettings = AppSettings(language: language),
        super('');

  @override
  AppSettings get settings => _fakeSettings;

  @override
  Future<void> updateSettings(AppSettings newSettings) async {
    _fakeSettings = newSettings;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixedNow = DateTime.utc(2026, 11, 29, 12, 0, 0);
  late GoldenFileComparator previousComparator;

  setUpAll(() {
    final prev = goldenFileComparator;
    previousComparator = prev;
    if (prev is LocalFileComparator) {
      goldenFileComparator = _TolerantGoldenFileComparator(
        prev.basedir.resolve('phase29f_alert_row_golden_test.dart'),
        maxDiffRatio: 0.03,
      );
    }
  });

  tearDownAll(() {
    goldenFileComparator = previousComparator;
  });

  AlertRule buildCryptoRule({required bool needsAttention}) {
    return AlertRule(
      uuid: 'golden-crypto-${needsAttention ? "attn" : "ok"}',
      baseCurrency: 'BTC',
      counterCurrency: 'USDT',
      marketSymbol: 'BTCUSDT',
      exchangeId: 'binance',
      checkIntervalSeconds: 60,
      conditionType: AlertConditionType.priceThreshold,
      direction: AlertDirection.above,
      triggerMode: TriggerMode.oneShot,
      targetPrice: 100000.0,
      basePrice: 90000.0,
      lastCheckedPrice: 95000.0,
      previousPrice: 90000.0,
      serverNeedsAttention: needsAttention,
      serverNeedsAttentionReason: needsAttention ? 'unknown_symbol' : null,
      serverLastCheckedAt: fixedNow.subtract(const Duration(minutes: 3)),
      createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
    );
  }

  AlertRule buildStockRule({required bool needsAttention}) {
    return AlertRule(
      uuid: 'golden-stock-${needsAttention ? "attn" : "ok"}',
      baseCurrency: 'AAPL',
      counterCurrency: 'USD',
      marketSymbol: 'AAPL',
      exchangeId: 'global_stocks',
      checkIntervalSeconds: 180,
      conditionType: AlertConditionType.priceThreshold,
      direction: AlertDirection.above,
      triggerMode: TriggerMode.oneShot,
      targetPrice: 250.0,
      basePrice: 200.0,
      lastCheckedPrice: 225.0,
      previousPrice: 220.0,
      serverNeedsAttention: needsAttention,
      serverNeedsAttentionReason: needsAttention ? 'unknown_symbol' : null,
      serverLastCheckedAt: fixedNow.subtract(const Duration(minutes: 3)),
      createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
    );
  }

  AlertRule buildBourseRule({
    required bool needsAttention,
    String baseCurrency = 'فولاد',
    double targetPrice = 6000.0,
    double lastCheckedPrice = 5400.0,
    double basePrice = 5000.0,
    double previousPrice = 5000.0,
  }) {
    return AlertRule(
      uuid: 'golden-bourse-${needsAttention ? "attn" : "ok"}',
      baseCurrency: baseCurrency,
      counterCurrency: 'IRR',
      marketSymbol: '46348559193224090',
      exchangeId: bourseExchangeId,
      checkIntervalSeconds: 180,
      conditionType: AlertConditionType.priceThreshold,
      direction: AlertDirection.above,
      triggerMode: TriggerMode.oneShot,
      targetPrice: targetPrice,
      basePrice: basePrice,
      lastCheckedPrice: lastCheckedPrice,
      previousPrice: previousPrice,
      serverNeedsAttention: needsAttention,
      serverNeedsAttentionReason: needsAttention ? 'unknown_symbol' : null,
      serverLastCheckedAt: fixedNow.subtract(const Duration(minutes: 3)),
      createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
    );
  }

  Future<void> pumpAlertCard(
    WidgetTester tester, {
    required AlertRule rule,
    required AppThemePalette palette,
    required String language,
    Size logicalSize = const Size(430, 260),
    double dpr = 2.0,
  }) async {
    tester.view.physicalSize = Size(
      logicalSize.width * dpr,
      logicalSize.height * dpr,
    );
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final isRtl = language == 'fa';
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsService>.value(
        value: _FakeSettingsService(language: language),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppSettings(themePalette: palette).buildThemeData(),
          home: Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: Center(
                child: AlertRow(
                  rule: rule,
                  clock: () => fixedNow,
                  onToggle: (_) {},
                  onSwipeDelete: () {},
                  onRearm: () {},
                  onDuplicate: () {},
                  onEdit: () {},
                  onExport: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Phase 29f — AlertRow golden tests across markets, themes, and needs_attention', () {
    final matrix = <({
      String id,
      AlertRule Function(bool needsAttention) builder,
      String lang,
    })>[
      (id: 'crypto', builder: (a) => buildCryptoRule(needsAttention: a), lang: 'en'),
      (id: 'stock', builder: (a) => buildStockRule(needsAttention: a), lang: 'en'),
      (id: 'bourse', builder: (a) => buildBourseRule(needsAttention: a), lang: 'fa'),
    ];

    final palettes = <({String id, AppThemePalette palette})>[
      (id: 'light', palette: AppThemePalette.lightGreen),
      (id: 'dark', palette: AppThemePalette.darkGreen),
    ];

    for (final market in matrix) {
      for (final theme in palettes) {
        for (final needsAttention in [false, true]) {
          final stateTag = needsAttention ? 'attention' : 'normal';
          testWidgets(
            'AlertRow golden: ${market.id} / ${theme.id} / $stateTag',
            (WidgetTester tester) async {
              await pumpAlertCard(
                tester,
                rule: market.builder(needsAttention),
                palette: theme.palette,
                language: market.lang,
              );
              expect(tester.takeException(), isNull);
              await expectLater(
                find.byType(MaterialApp),
                matchesGoldenFile(
                  'goldens/alert_row_${market.id}_${theme.id}_$stateTag.png',
                ),
              );
            },
          );
        }
      }
    }
  });

  group('Phase 29f — 320 px narrow viewport overflow guard', () {
    testWidgets(
      'long Persian symbol name + attention dot + last checked line do not overflow at 320 px width',
      (WidgetTester tester) async {
        final longPersianRule = buildBourseRule(
          needsAttention: true,
          baseCurrency: 'صندوق سرمایه‌گذاری قابل معامله طلای لوتوس',
          targetPrice: 12000000.0,
          lastCheckedPrice: 11000000.0,
          basePrice: 10500000.0,
          previousPrice: 10500000.0,
        );

        for (final palette in [
          AppThemePalette.lightGreen,
          AppThemePalette.darkGreen,
        ]) {
          await pumpAlertCard(
            tester,
            rule: longPersianRule,
            palette: palette,
            language: 'fa',
            logicalSize: const Size(320, 480),
            dpr: 1.0,
          );
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('alert_status_dot_attention')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('alert_row_last_checked')),
            findsOneWidget,
          );
          expect(find.text('آخرین بررسی ۳ دقیقه پیش'), findsOneWidget);
        }
      },
    );
  });
}
