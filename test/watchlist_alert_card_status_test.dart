import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/alert_engine/scheduler/scheduler_service.dart';
import 'package:bitcoin_checker/features/exchanges/registry/exchange_registry.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/notifications/models/alert_dispatch_result.dart';
import 'package:bitcoin_checker/features/notifications/services/notification_service_interface.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/pages/watchlist_page.dart';

/// Tests for `AlertStatusDot` and `formatAlertLastCheckedLine` wired into the
/// actual main-screen card (`WatchlistPage._buildAlertCard`).
class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'en'})
      : _fakeSettings = AppSettings(
          language: language,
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

  _InMemoryAlertRuleRepository(List<AlertRule> rules)
      : _seededRules = List<AlertRule>.from(rules),
        super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_seededRules);

  @override
  Stream<List<AlertRule>> watchAllRules() =>
      Stream<List<AlertRule>>.value(List.unmodifiable(_seededRules));

  @override
  int consumeRemovedCoinExNoticeCount() => 0;
}

final DateTime _fixedNow = DateTime(2026, 11, 29, 12, 0, 0);

Widget _wrapWatchlistPage(
  List<AlertRule> rules, {
  String language = 'en',
  Brightness brightness = Brightness.light,
  DateTime Function()? clock,
}) {
  ServerAlertService.registerLoadFailedProvider(() => true);
  final repo = _InMemoryAlertRuleRepository(rules);
  final registry = ExchangeRegistry();
  final settingsService = _FakeSettingsService(language: language);
  final scheduler = SchedulerService(
    alertRuleRepository: repo,
    exchangeRegistry: registry,
    notificationService: _NoopNotificationService(),
    settingsService: settingsService,
  );
  final isRtl = language == 'fa' || language == 'ar' || language == 'ckb';

  return MultiProvider(
    key: UniqueKey(),
    providers: [
      Provider<JsonAlertRuleRepository>.value(value: repo),
      Provider<ExchangeRegistry>.value(value: registry),
      Provider<SchedulerService>.value(value: scheduler),
      ChangeNotifierProvider<SettingsService>.value(value: settingsService),
    ],
    child: MaterialApp(
      theme: brightness == Brightness.dark
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true),
      home: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: WatchlistPage(clock: clock ?? () => _fixedNow),
      ),
    ),
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(440, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder _cardDismissibleFinder(AlertRule rule) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.byWidgetPredicate(
        (w) => w is Dismissible && w.key == Key(rule.uuid),
      ),
    );

AlertRule _baseCryptoRule({
  bool isActive = true,
  bool? serverNeedsAttention,
  String? serverNeedsAttentionReason,
  DateTime? serverLastCheckedAt,
  bool? serverMarketOpen,
  DateTime? lastCheckedAt,
}) {
  return AlertRule(
    uuid: 'wc-status-crypto',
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
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
    lastCheckedAt: lastCheckedAt,
    serverNeedsAttention: serverNeedsAttention,
    serverNeedsAttentionReason: serverNeedsAttentionReason,
    serverLastCheckedAt: serverLastCheckedAt,
    serverMarketOpen: serverMarketOpen,
  );
}

AlertRule _baseBourseRule({
  bool isActive = true,
  bool? serverNeedsAttention,
  String? serverNeedsAttentionReason,
  DateTime? serverLastCheckedAt,
  bool? serverMarketOpen,
  DateTime? lastCheckedAt,
}) {
  return AlertRule(
    uuid: 'wc-status-bourse',
    baseCurrency: 'فولاد',
    counterCurrency: 'IRR',
    marketSymbol: '46348559193224090',
    exchangeId: bourseExchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 6000.0,
    basePrice: 5000.0,
    lastCheckedPrice: 5400.0,
    previousPrice: 5000.0,
    isActive: isActive,
    createdAt: DateTime(2026, 11, 29, 10, 0),
    lastCheckedAt: lastCheckedAt,
    serverNeedsAttention: serverNeedsAttention,
    serverNeedsAttentionReason: serverNeedsAttentionReason,
    serverLastCheckedAt: serverLastCheckedAt,
    serverMarketOpen: serverMarketOpen,
  );
}

void main() {
  group('WatchlistPage._buildAlertCard status dot & last-checked line tests',
      () {
    testWidgets(
        'renders unknown (grey when serverMarketOpen is null), live (green), closed, stale, paused (grey), and attention (red) status dots, and tapping attention dot shows reason SnackBar',
        (tester) async {
      _setPhoneViewport(tester);

      // 0. Unknown dot when serverMarketOpen == null (never green on null — Phase 31c)
      final unknownRule = _baseCryptoRule(serverMarketOpen: null);
      await tester.pumpWidget(
        _wrapWatchlistPage([unknownRule], language: 'en'),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_unknown')), findsOneWidget);
      expect(find.byKey(const Key('alert_status_dot_live')), findsNothing);

      // 1. Live dot when serverMarketOpen == true
      final liveRule = _baseCryptoRule(serverMarketOpen: true);
      await tester.pumpWidget(_wrapWatchlistPage([liveRule], language: 'en'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_live')), findsOneWidget);

      // 2. Closed dot when serverMarketOpen == false
      final closedRule = _baseCryptoRule(serverMarketOpen: false);
      await tester.pumpWidget(_wrapWatchlistPage([closedRule], language: 'en'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_closed')), findsOneWidget);

      // 3. Stale dot when serverMarketOpen == true and serverLastCheckedAt > 10m ago
      final staleRule = _baseCryptoRule(
        serverMarketOpen: true,
        serverLastCheckedAt:
            _fixedNow.subtract(const Duration(minutes: 10, seconds: 1)),
      );
      await tester.pumpWidget(_wrapWatchlistPage([staleRule], language: 'en'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_stale')), findsOneWidget);

      // 4. Paused dot
      final pausedRule = _baseCryptoRule(isActive: false);
      await tester.pumpWidget(_wrapWatchlistPage([pausedRule], language: 'en'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_paused')), findsOneWidget);

      // 5. Attention dot + tap shows SnackBar reason
      final attentionRule = _baseCryptoRule(
        serverNeedsAttention: true,
        serverNeedsAttentionReason: 'unknown_symbol',
      );
      await tester.pumpWidget(
        _wrapWatchlistPage([attentionRule], language: 'fa'),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('alert_status_dot_attention')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('alert_status_dot')));
      await tester.pump();
      expect(
        find.text('این نماد در بازار یافت نشد یا منقضی شده است.'),
        findsOneWidget,
      );
    });

    testWidgets(
        'shows last-checked label inline next to Check Now (replacing countdown timer) while keeping compact 115px card height',
        (tester) async {
      _setPhoneViewport(tester);

      // Without last-checked timestamp: card stays 115px and hides the label
      final noCheckRule = _baseCryptoRule();
      await tester.pumpWidget(
        _wrapWatchlistPage([noCheckRule], language: 'en'),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('watchlist_card_last_checked')), findsNothing);
      expect(find.byIcon(Icons.hourglass_bottom_rounded), findsNothing);
      final baseHeight =
          tester.getSize(_cardDismissibleFinder(noCheckRule)).height;
      expect(baseHeight, 115.0);

      // With serverLastCheckedAt (5 minutes ago): shows inline beside Check Now, no hourglass, height unchanged at 115px
      final checkedRule = _baseCryptoRule(
        serverLastCheckedAt: _fixedNow.subtract(const Duration(minutes: 5)),
      );
      await tester.pumpWidget(
        _wrapWatchlistPage([checkedRule], language: 'en'),
      );
      expect(tester.takeException(), isNull);

      final lineFinder = find.byKey(const Key('watchlist_card_last_checked'));
      final checkNowFinder = find.text('Check Now');
      expect(lineFinder, findsOneWidget);
      expect(tester.widget<Text>(lineFinder).data, 'Checked 5 min ago');
      expect(find.byIcon(Icons.hourglass_bottom_rounded), findsNothing);

      final lineRect = tester.getRect(lineFinder);
      final checkNowRect = tester.getRect(checkNowFinder);
      expect((lineRect.center.dy - checkNowRect.center.dy).abs(), lessThanOrEqualTo(2.0));
      expect(lineRect.right, lessThanOrEqualTo(checkNowRect.left));

      final cardHeight =
          tester.getSize(_cardDismissibleFinder(checkedRule)).height;
      expect(cardHeight, 115.0);
    });

    testWidgets(
        'Bourse (tsetmc) card uses serverLastCheckedAt exclusively and ignores local lastCheckedAt when server timestamp is null',
        (tester) async {
      _setPhoneViewport(tester);

      // Bourse with local lastCheckedAt only -> label hidden, height exactly 115px
      final localOnlyBourse = _baseBourseRule(
        lastCheckedAt: _fixedNow.subtract(const Duration(minutes: 2)),
        serverLastCheckedAt: null,
      );
      await tester.pumpWidget(
        _wrapWatchlistPage([localOnlyBourse], language: 'fa'),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('watchlist_card_last_checked')), findsNothing);
      expect(
        tester.getSize(_cardDismissibleFinder(localOnlyBourse)).height,
        115.0,
      );

      // Bourse with serverLastCheckedAt (3 minutes ago) -> shows Persian server label inline next to Check Now
      final serverCheckedBourse = _baseBourseRule(
        lastCheckedAt: _fixedNow.subtract(const Duration(minutes: 45)),
        serverLastCheckedAt: _fixedNow.subtract(const Duration(minutes: 3)),
      );
      await tester.pumpWidget(
        _wrapWatchlistPage([serverCheckedBourse], language: 'fa'),
      );
      expect(tester.takeException(), isNull);

      final lineFinder = find.byKey(const Key('watchlist_card_last_checked'));
      expect(lineFinder, findsOneWidget);
      expect(
        tester.widget<Text>(lineFinder).data,
        'آخرین بررسی ۳ دقیقه پیش',
      );
      expect(
        tester.getSize(_cardDismissibleFinder(serverCheckedBourse)).height,
        115.0,
      );
    });

    testWidgets(
        'renders cleanly without overflow across light/dark themes and RTL/LTR locales with status dot and last-checked line',
        (tester) async {
      _setPhoneViewport(tester);

      final cryptoWithServer = _baseCryptoRule(
        serverNeedsAttention: true,
        serverNeedsAttentionReason: 'fetch_failed_3x',
        serverLastCheckedAt: _fixedNow.subtract(const Duration(minutes: 12)),
      );
      final bourseWithServer = _baseBourseRule(
        serverMarketOpen: true,
        serverLastCheckedAt: _fixedNow.subtract(const Duration(minutes: 4)),
      );

      for (final brightness in [Brightness.light, Brightness.dark]) {
        for (final lang in ['en', 'fa']) {
          await tester.pumpWidget(
            _wrapWatchlistPage(
              [cryptoWithServer, bourseWithServer],
              language: lang,
              brightness: brightness,
            ),
          );
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('watchlist_card_last_checked')),
            findsNWidgets(2),
          );
          expect(
            find.byKey(const Key('alert_status_dot_attention')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('alert_status_dot_live')),
            findsOneWidget,
          );
        }
      }
    });
  });
}
