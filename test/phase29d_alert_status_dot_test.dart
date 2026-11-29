import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/theme/tokens.dart';
import 'package:bitcoin_checker/features/alert_engine/models/alert_rule.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_row.dart';
import 'package:bitcoin_checker/features/alert_engine/widgets/alert_status_dot.dart';
import 'package:bitcoin_checker/features/iran_bourse/alerts/bourse_alert_draft.dart'
    show bourseExchangeId;
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

class _FakeSettingsService extends SettingsService {
  AppSettings _fakeSettings;

  _FakeSettingsService({String language = 'en'})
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

AlertRule _makeRule({
  String uuid = 'dot-rule-1',
  String exchangeId = bourseExchangeId,
  String baseCurrency = 'فولاد',
  String counterCurrency = 'IRR',
  String marketSymbol = '46348559193224090',
  bool isActive = true,
  bool? serverNeedsAttention,
  String? serverNeedsAttentionReason,
  DateTime? serverLastCheckedAt,
  bool? serverMarketOpen,
}) {
  return AlertRule(
    uuid: uuid,
    baseCurrency: baseCurrency,
    counterCurrency: counterCurrency,
    marketSymbol: marketSymbol,
    exchangeId: exchangeId,
    checkIntervalSeconds: 180,
    conditionType: AlertConditionType.priceThreshold,
    direction: AlertDirection.above,
    triggerMode: TriggerMode.oneShot,
    targetPrice: 6000.0,
    basePrice: 5000.0,
    lastCheckedPrice: 5400.0,
    previousPrice: 5000.0,
    isActive: isActive,
    serverNeedsAttention: serverNeedsAttention,
    serverNeedsAttentionReason: serverNeedsAttentionReason,
    serverLastCheckedAt: serverLastCheckedAt,
    serverMarketOpen: serverMarketOpen,
    createdAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
  );
}

Widget _wrapDot(
  AlertRule rule, {
  String language = 'en',
  DateTime? now,
  bool? marketOpen,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: AlertStatusDot(
          rule: rule,
          lang: language,
          now: now,
          marketOpen: marketOpen,
        ),
      ),
    ),
  );
}

Widget _wrapAlertRow(
  AlertRule rule, {
  String language = 'fa',
  VoidCallback? onEdit,
}) {
  return ChangeNotifierProvider<SettingsService>.value(
    value: _FakeSettingsService(language: language),
    child: MaterialApp(
      home: Directionality(
        textDirection: language == 'fa' ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: AlertRow(
            rule: rule,
            onToggle: (_) {},
            onSwipeDelete: () {},
            onRearm: () {},
            onDuplicate: () {},
            onEdit: onEdit ?? () {},
            onExport: () {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  final now = DateTime.utc(2026, 11, 29, 12, 0, 0);

  group('Phase 29d / 31c — table-driven unit tests for statusFor', () {
    final cases = <({
      String name,
      bool isActive,
      bool? needsAttention,
      DateTime? lastCheckedAt,
      bool? serverMarketOpen,
      bool? marketOpen,
      AlertCardStatus expected,
    })>[
      (
        name: 'attention takes priority when active & marketOpen == true',
        isActive: true,
        needsAttention: true,
        lastCheckedAt: now.subtract(const Duration(minutes: 1)),
        serverMarketOpen: true,
        marketOpen: true,
        expected: AlertCardStatus.attention,
      ),
      (
        name: 'attention takes priority even when paused & market closed',
        isActive: false,
        needsAttention: true,
        lastCheckedAt: now.subtract(const Duration(hours: 2)),
        serverMarketOpen: false,
        marketOpen: false,
        expected: AlertCardStatus.attention,
      ),
      (
        name: 'paused when !isActive (marketOpen null)',
        isActive: false,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(minutes: 1)),
        serverMarketOpen: null,
        marketOpen: null,
        expected: AlertCardStatus.paused,
      ),
      (
        name: 'paused takes priority over closed',
        isActive: false,
        needsAttention: null,
        lastCheckedAt: now.subtract(const Duration(minutes: 30)),
        serverMarketOpen: false,
        marketOpen: false,
        expected: AlertCardStatus.paused,
      ),
      (
        name: 'closed when active and explicit marketOpen == false',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(hours: 3)),
        serverMarketOpen: null,
        marketOpen: false,
        expected: AlertCardStatus.closed,
      ),
      (
        name: 'closed when active and rule.serverMarketOpen == false (Phase 31c)',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(hours: 3)),
        serverMarketOpen: false,
        marketOpen: null,
        expected: AlertCardStatus.closed,
      ),
      (
        name: 'stale when active, marketOpen == true, age 10m01s (> 10 min)',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(minutes: 10, seconds: 1)),
        serverMarketOpen: null,
        marketOpen: true,
        expected: AlertCardStatus.stale,
      ),
      (
        name: 'stale when active, rule.serverMarketOpen == true, age 10m01s (Phase 31c)',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(minutes: 10, seconds: 1)),
        serverMarketOpen: true,
        marketOpen: null,
        expected: AlertCardStatus.stale,
      ),
      (
        name: 'boundary: exactly 10m00s with serverMarketOpen == true is NOT stale (live)',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(minutes: 10)),
        serverMarketOpen: true,
        marketOpen: null,
        expected: AlertCardStatus.live,
      ),
      (
        name: 'boundary: 0 = never checked (serverLastCheckedAt == null) with serverMarketOpen == true is live',
        isActive: true,
        needsAttention: null,
        lastCheckedAt: null,
        serverMarketOpen: true,
        marketOpen: null,
        expected: AlertCardStatus.live,
      ),
      (
        name: 'boundary: future serverLastCheckedAt (clock skew) with serverMarketOpen == true is live',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.add(const Duration(minutes: 2)),
        serverMarketOpen: true,
        marketOpen: null,
        expected: AlertCardStatus.live,
      ),
      (
        name: 'live when active, rule.serverMarketOpen == true, checked 2 min ago',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(minutes: 2)),
        serverMarketOpen: true,
        marketOpen: null,
        expected: AlertCardStatus.live,
      ),
      (
        name: 'unknown when active & serverMarketOpen == null & marketOpen == null (never green on null — Phase 31c)',
        isActive: true,
        needsAttention: false,
        lastCheckedAt: now.subtract(const Duration(hours: 2)),
        serverMarketOpen: null,
        marketOpen: null,
        expected: AlertCardStatus.unknown,
      ),
    ];

    for (final tc in cases) {
      test(tc.name, () {
        final rule = _makeRule(
          isActive: tc.isActive,
          serverNeedsAttention: tc.needsAttention,
          serverLastCheckedAt: tc.lastCheckedAt,
          serverMarketOpen: tc.serverMarketOpen,
        );
        expect(
          statusFor(rule, now, marketOpen: tc.marketOpen),
          tc.expected,
        );
      });
    }
  });

  group('Phase 29d / 31c — AlertStatusDot widget tests', () {
    testWidgets('renders each state with the expected key, localized label, and token color',
        (tester) async {
      // 1. attention (red = AppTokens.negative)
      await tester.pumpWidget(
        _wrapDot(
          _makeRule(
            serverNeedsAttention: true,
            serverNeedsAttentionReason: 'unknown_symbol',
          ),
          language: 'en',
          now: now,
        ),
      );
      final attnDot = tester.widget<Container>(
        find.byKey(const Key('alert_status_dot_attention')),
      );
      expect((attnDot.decoration as BoxDecoration).color, AppTokens.negative);

      // 2. paused (grey)
      await tester.pumpWidget(
        _wrapDot(_makeRule(isActive: false), language: 'en', now: now),
      );
      expect(
        find.byKey(const Key('alert_status_dot_paused')),
        findsOneWidget,
      );

      // 3. stale (amber = AppTokens.warning)
      await tester.pumpWidget(
        _wrapDot(
          _makeRule(
            serverMarketOpen: true,
            serverLastCheckedAt:
                now.subtract(const Duration(minutes: 15)),
          ),
          language: 'en',
          now: now,
        ),
      );
      final staleDot = tester.widget<Container>(
        find.byKey(const Key('alert_status_dot_stale')),
      );
      expect((staleDot.decoration as BoxDecoration).color, AppTokens.warning);

      // 4. closed (grey-blue)
      await tester.pumpWidget(
        _wrapDot(
          _makeRule(serverMarketOpen: false),
          language: 'en',
          now: now,
        ),
      );
      expect(
        find.byKey(const Key('alert_status_dot_closed')),
        findsOneWidget,
      );

      // 5. live (green = AppTokens.positive) when serverMarketOpen == true
      await tester.pumpWidget(
        _wrapDot(_makeRule(serverMarketOpen: true), language: 'en', now: now),
      );
      final liveDot = tester.widget<Container>(
        find.byKey(const Key('alert_status_dot_live')),
      );
      expect((liveDot.decoration as BoxDecoration).color, AppTokens.positive);

      // 6. unknown (neutral grey, never green) when serverMarketOpen == null
      await tester.pumpWidget(
        _wrapDot(_makeRule(serverMarketOpen: null), language: 'en', now: now),
      );
      final unknownDot = tester.widget<Container>(
        find.byKey(const Key('alert_status_dot_unknown')),
      );
      expect(
        (unknownDot.decoration as BoxDecoration).color,
        isNot(AppTokens.positive),
      );
      expect(
        AlertStatusDot.labelFor(AlertCardStatus.unknown, 'fa'),
        'وضعیت بازار نامشخص',
      );
      expect(
        AlertStatusDot.labelFor(AlertCardStatus.unknown, 'en'),
        'Market status unknown',
      );
    });

    testWidgets(
        'tapping attention dot inside AlertRow shows reason SnackBar without triggering onEdit',
        (tester) async {
      tester.view.physicalSize = const Size(430, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool editTapped = false;
      final rule = _makeRule(
        baseCurrency: 'اخزا2104',
        serverNeedsAttention: true,
        serverNeedsAttentionReason: 'unknown_symbol',
      );

      await tester.pumpWidget(
        _wrapAlertRow(
          rule,
          language: 'fa',
          onEdit: () => editTapped = true,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_attention')), findsOneWidget);

      await tester.tap(find.byKey(const Key('alert_status_dot')));
      await tester.pump();

      expect(editTapped, isFalse);
      expect(
        find.text(
          AppStrings.get('alert_status_attention_unknown_symbol', 'fa'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'AlertRow shows paused dot for inactive rule, unknown dot when serverMarketOpen is null, and live dot when serverMarketOpen is true',
        (tester) async {
      tester.view.physicalSize = const Size(430, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrapAlertRow(_makeRule(isActive: false), language: 'en'),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_paused')), findsOneWidget);
      expect(find.byKey(const Key('alert_status_dot_attention')), findsNothing);

      await tester.pumpWidget(
        _wrapAlertRow(
          _makeRule(isActive: true, serverMarketOpen: null),
          language: 'en',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_unknown')), findsOneWidget);

      await tester.pumpWidget(
        _wrapAlertRow(
          _makeRule(isActive: true, serverMarketOpen: true),
          language: 'en',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_status_dot_live')), findsOneWidget);
      expect(find.byKey(const Key('alert_status_dot_attention')), findsNothing);
    });
  });
}
