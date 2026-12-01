import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/catalog_sync_service.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/condition_evaluator.dart';
import 'package:bitcoin_checker/features/exchanges/base/currency_pair.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/settings/services/sound_manager.dart';
import 'package:bitcoin_checker/features/watchlist/pages/create_alert_flow.dart';

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'en', bool showIranMarkets = false})
      : _fakeSettings = AppSettings(
          language: language,
          iranMarketsEnabledForNonPersian: showIranMarkets,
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

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;

  _InMemoryRepo(List<AlertRule> seed)
      : _rules = List<AlertRule>.from(seed),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_rules));

  @override
  Future<void> saveRule(AlertRule rule, {bool syncToServer = true}) async {
    final idx = _rules.indexWhere((r) => r.uuid == rule.uuid);
    if (idx >= 0) {
      _rules[idx] = rule;
    } else {
      _rules.add(rule);
    }
  }

  @override
  int consumeRemovedCoinExNoticeCount() => 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDir;

  setUpAll(() {
    testDir = Directory.systemTemp.createTempSync('create_alert_redesign_');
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
  });

  tearDownAll(() {
    try {
      if (testDir.existsSync()) {
        testDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  tearDown(() {
    CatalogSyncService.instance.resetForTesting();
    ServerAlertService.resetSyncStateForTesting();
  });

  group('Dual Up/Down Ringtone & Days Interval Unit Tests', () {
    test('AlertRule.resolveSoundForDirection uses upperSound / lowerSound with fallback', () {
      const pair = CurrencyPair(
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
      );
      final rule = AlertRule.create(
        pair: pair,
        exchangeId: 'binance',
        checkIntervalSeconds: 3600,
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.bothSides,
        percent: 2.0,
        customSound: 'alarm_siren',
        upperSound: 'bullish_rise',
        lowerSound: 'alarm_siren',
        currentPrice: 60000.0,
      );

      expect(rule.resolveSoundForDirection(isUpward: true), 'bullish_rise');
      expect(rule.resolveSoundForDirection(isUpward: false), 'alarm_siren');

      // JSON round-trip preserves upperSound & lowerSound
      final decoded = AlertRule.fromJson(rule.toJson());
      expect(decoded.upperSound, 'bullish_rise');
      expect(decoded.lowerSound, 'alarm_siren');

      // Snake-case server JSON compatibility
      final fromServer = AlertRule.fromJson({
        ...rule.toJson()
          ..remove('upperSound')
          ..remove('lowerSound'),
        'upper_sound': 'crystal_bell',
        'lower_sound': 'digital_pulse',
      });
      expect(fromServer.upperSound, 'crystal_bell');
      expect(fromServer.lowerSound, 'digital_pulse');

      // Fallback to customSound when directional sounds cleared
      final fallback = rule.copyWith(clearUpperSound: true, clearLowerSound: true);
      expect(fallback.resolveSoundForDirection(isUpward: true), 'alarm_siren');
      expect(fallback.resolveSoundForDirection(isUpward: false), 'alarm_siren');
    });

    test('ConditionEvaluator sets isUpward accurately for rise vs drop triggers', () {
      const pair = CurrencyPair(
        baseCurrency: 'BTC',
        counterCurrency: 'USDT',
        marketSymbol: 'BTCUSDT',
      );
      final absRule = AlertRule.create(
        pair: pair,
        exchangeId: 'binance',
        checkIntervalSeconds: 3600,
        conditionType: AlertConditionType.absolutePriceChange,
        direction: AlertDirection.bothSides,
        deltaAbsolute: 500.0,
        currentPrice: 60000.0,
      );

      final upRes = ConditionEvaluator.evaluate(rule: absRule, currentPrice: 60500.0);
      expect(upRes.isTriggered, isTrue);
      expect(upRes.isUpward, isTrue);

      final downRes = ConditionEvaluator.evaluate(rule: absRule, currentPrice: 59500.0);
      expect(downRes.isTriggered, isTrue);
      expect(downRes.isUpward, isFalse);

      final pctRule = AlertRule.create(
        pair: pair,
        exchangeId: 'binance',
        checkIntervalSeconds: 3600,
        conditionType: AlertConditionType.percentChange,
        direction: AlertDirection.bothSides,
        percent: 2.0,
        currentPrice: 100.0,
      );
      expect(ConditionEvaluator.evaluate(rule: pctRule, currentPrice: 102.5).isUpward, isTrue);
      expect(ConditionEvaluator.evaluate(rule: pctRule, currentPrice: 97.5).isUpward, isFalse);
    });

    test('ServerAlertService.calculateIntervalInSeconds supports CheckUnit.days', () {
      expect(ServerAlertService.calculateIntervalInSeconds(1, CheckUnit.hours), 3600);
      expect(ServerAlertService.calculateIntervalInSeconds(1, CheckUnit.days), 86400);
      expect(ServerAlertService.calculateIntervalInSeconds(3, CheckUnit.days), 259200);
    });
  });

  group('CreateAlertFlow Redesign Widget Tests', () {
    Future<void> openNewMacroAlertConditionScreen(
      WidgetTester tester, {
      required _InMemoryRepo repo,
      required String lang,
      Size size = const Size(360, 780),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ServerAlertService.registerLoadFailedProvider(() => true);
      ServerAlertService.tripCircuitBreakerForTesting();
      CatalogSyncService.instance.resetForTesting(
        items: [
          CatalogItem(
            id: 'NVDA',
            symbol: 'NVDA',
            nameEn: 'NVIDIA Corporation',
            nameFa: 'سهام انویدیا',
            category: 'stock',
            marketName: 'NASDAQ',
            unit: r'$',
          ),
        ],
      );

      final registry = ExchangeRegistry();
      final settings = _FakeSettingsService(language: lang, showIranMarkets: false);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<JsonAlertRuleRepository>.value(value: repo),
            Provider<ExchangeRegistry>.value(value: registry),
            ChangeNotifierProvider<SettingsService>.value(value: settings),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const Key('open_create_flow_test_btn'),
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute<bool>(
                          builder: (_) => CreateAlertFlow(
                            registry: registry,
                            repository: repo,
                          ),
                        ),
                      );
                    },
                    child: const Text('OPEN_FLOW'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_create_flow_test_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Step 0 -> Global Markets
      final macroCard = find.byKey(const Key('market_card_macro'));
      expect(macroCard, findsOneWidget);
      await tester.ensureVisible(macroCard);
      await tester.tap(macroCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Step 1 -> Tap NVDA item (avoid matching search hintText containing 'NVDA')
      final nvdaFinder = find.text('NVDA · NASDAQ');
      expect(nvdaFinder, findsOneWidget);
      await tester.ensureVisible(nvdaFinder);
      await tester.tap(nvdaFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Allow the floating live-price-unavailable SnackBar to dismiss cleanly on 360x780
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets(
      'New alert defaults to 1 Hour inline segmented schedule, different Up/Down ringtones, compact toggle bar, sticky Save CTA, zero overflow (EN LTR 360px)',
      (tester) async {
        final repo = _InMemoryRepo([]);
        await openNewMacroAlertConditionScreen(
          tester,
          repo: repo,
          lang: 'en',
          size: const Size(360, 780),
        );
        expect(tester.takeException(), isNull);

        // 1. Schedule defaults to 1 Hour with inline Min | Hour | Day segmented control (NO DropdownButtonFormField)
        expect(find.byType(DropdownButtonFormField<CheckUnit>), findsNothing);
        expect(find.byKey(const Key('unit_segmented_control')), findsOneWidget);
        expect(find.byKey(const Key('unit_seg_minutes')), findsOneWidget);
        expect(find.byKey(const Key('unit_seg_hours')), findsOneWidget);
        expect(find.byKey(const Key('unit_seg_days')), findsOneWidget);

        final valueField = tester.widget<TextField>(find.byKey(const Key('schedule_value_field')));
        expect(valueField.controller?.text, '1');
        expect(
          find.descendant(
            of: find.byKey(const Key('schedule_summary_badge')),
            matching: find.textContaining('1 ${AppStrings.get('hours', 'en')}'),
          ),
          findsOneWidget,
        );

        // Switch unit to Day and increment to 2 Days
        await tester.tap(find.byKey(const Key('unit_seg_days')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('schedule_inc_btn')));
        await tester.pump();
        expect(valueField.controller?.text, '2');
        expect(
          find.descendant(
            of: find.byKey(const Key('schedule_summary_badge')),
            matching: find.textContaining('2 ${AppStrings.get('days', 'en')}'),
          ),
          findsOneWidget,
        );

        // 2. Condition Type mobile segmented control with all 3 modes
        expect(find.byKey(const Key('condition_segmented_control')), findsOneWidget);
        expect(find.byKey(const Key('condition_tab_percent_change')), findsOneWidget);
        expect(find.byKey(const Key('condition_tab_price_change')), findsOneWidget);
        expect(find.byKey(const Key('condition_tab_price_target')), findsOneWidget);

        // 3. Sticky Save CTA is mounted in Scaffold.bottomNavigationBar
        expect(find.byKey(const Key('sticky_save_alert_btn')), findsOneWidget);

        // 4. Compact 4-toggle bar & conditional Voice Test button
        await tester.ensureVisible(find.byKey(const Key('alert_toggles_bar')));
        await tester.pump();
        expect(find.byKey(const Key('toggle_btn_sound')), findsOneWidget);
        expect(find.byKey(const Key('toggle_btn_vibrate')), findsOneWidget);
        expect(find.byKey(const Key('toggle_btn_flash')), findsOneWidget);
        expect(find.byKey(const Key('toggle_btn_voice')), findsOneWidget);
        expect(find.byKey(const Key('tts_test_voice_btn')), findsNothing);

        await tester.tap(find.byKey(const Key('toggle_btn_voice')));
        await tester.pump();
        expect(find.byKey(const Key('tts_test_voice_btn')), findsOneWidget);

        // 5. Dual Up/Down ringtones visible in Both Ways mode with DIFFERENT default presets
        final upPreset = SoundManager.presets.firstWhere((p) => p.id == 'bullish_rise');
        final downPreset = SoundManager.presets.firstWhere((p) => p.id == 'alarm_siren');
        await tester.ensureVisible(find.byKey(const Key('ringtone_down_tile')));
        await tester.pump();
        expect(find.byKey(const Key('ringtone_up_tile')), findsOneWidget);
        expect(find.byKey(const Key('ringtone_down_tile')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('ringtone_up_tile')),
            matching: find.text(upPreset.getTitle('en')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ringtone_down_tile')),
            matching: find.text(downPreset.getTitle('en')),
          ),
          findsOneWidget,
        );

        // Switch direction to Above Only -> only Up tile visible
        final aboveLabel = AppStrings.get('above_only', 'en');
        await tester.ensureVisible(find.text(aboveLabel));
        await tester.tap(find.text(aboveLabel));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('ringtone_up_tile')));
        await tester.pump();
        expect(find.byKey(const Key('ringtone_up_tile')), findsOneWidget);
        expect(find.byKey(const Key('ringtone_down_tile')), findsNothing);

        // Switch direction to Below Only -> only Down tile visible
        final belowLabel = AppStrings.get('below_only', 'en');
        await tester.ensureVisible(find.text(belowLabel));
        await tester.tap(find.text(belowLabel));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('ringtone_down_tile')));
        await tester.pump();
        expect(find.byKey(const Key('ringtone_up_tile')), findsNothing);
        expect(find.byKey(const Key('ringtone_down_tile')), findsOneWidget);

        // Switch to Price Target (Above Only) so offline save works without live price, then tap Sticky Save
        await tester.ensureVisible(find.byKey(const Key('condition_tab_price_target')));
        await tester.tap(find.byKey(const Key('condition_tab_price_target')));
        await tester.pump();
        await tester.ensureVisible(find.text(aboveLabel));
        await tester.tap(find.text(aboveLabel));
        await tester.pump();

        final targetField = find.byKey(const Key('target_price_single_field'));
        await tester.ensureVisible(targetField);
        await tester.enterText(targetField, '150');
        await tester.pump();

        await tester.tap(find.byKey(const Key('sticky_save_alert_btn')));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(repo.allRules.length, 1);
        final saved = repo.allRules.first;
        expect(saved.checkIntervalSeconds, 2 * 86400);
        expect(saved.targetPrice, 150.0);
        expect(saved.upperSound, 'bullish_rise');
        expect(saved.lowerSound, 'alarm_siren');
        expect(saved.ttsEnabled, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CreateAlertFlow renders redesigned layout with zero overflow in Persian RTL on 360px screen',
      (tester) async {
        final repo = _InMemoryRepo([]);
        await openNewMacroAlertConditionScreen(
          tester,
          repo: repo,
          lang: 'fa',
          size: const Size(360, 780),
        );
        expect(tester.takeException(), isNull);

        expect(find.byKey(const Key('unit_segmented_control')), findsOneWidget);
        expect(find.byKey(const Key('condition_segmented_control')), findsOneWidget);
        expect(find.byKey(const Key('sticky_save_alert_btn')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('ringtone_down_tile')));
        await tester.pump();
        expect(find.byKey(const Key('ringtone_up_tile')), findsOneWidget);
        expect(find.byKey(const Key('ringtone_down_tile')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
