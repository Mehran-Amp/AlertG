import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anipricealert/core/services/native_widget_sync_service.dart';
import 'package:anipricealert/features/alert_engine/models/alert_rule.dart';
import 'package:anipricealert/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:anipricealert/features/settings/models/app_settings.dart';
import 'package:anipricealert/features/subscription/models/subscription_tier.dart';
import 'package:anipricealert/features/widgets/alert_home_widget.dart';

class _InMemoryRepo extends JsonAlertRuleRepository {
  final List<AlertRule> _rules;
  _InMemoryRepo(this._rules) : super(Directory.systemTemp.path);

  @override
  List<AlertRule> get allRules => List.unmodifiable(_rules);
}

AlertRule _sampleRule({bool isTriggered = false}) {
  return AlertRule(
    uuid: 'widget-theme-rule-1',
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
    isActive: !isTriggered,
    isTriggered: isTriggered,
    createdAt: DateTime.utc(2026, 12, 1, 10, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const lifecycleChannel =
      MethodChannel('com.faridamp.anipricealert/app_lifecycle');
  const widgetChannel = MethodChannel('com.faridamp.anipricealert/widget');

  final List<Map<String, dynamic>> sentPayloads = [];

  setUp(() {
    sentPayloads.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(lifecycleChannel, (call) async {
      if (call.method == 'updateWidgetList') {
        final jsonStr = (call.arguments as Map)['json'] as String;
        sentPayloads.add(jsonDecode(jsonStr) as Map<String, dynamic>);
      }
      return true;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, (_) async => true);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(lifecycleChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, null);
  });

  group('NativeWidgetSyncService — 2-Theme (Dark / Light) mapping', () {
    test('maps all 5 dark palettes to dark and all 5 light palettes to light', () {
      const darkPalettes = [
        AppThemePalette.darkGreen,
        AppThemePalette.darkOrange,
        AppThemePalette.darkPurpleBlue,
        AppThemePalette.darkGold,
        AppThemePalette.darkSapphire,
      ];
      const lightPalettes = [
        AppThemePalette.lightGreen,
        AppThemePalette.lightOrange,
        AppThemePalette.lightPurpleBlue,
        AppThemePalette.lightGold,
        AppThemePalette.lightSapphire,
      ];

      for (final p in darkPalettes) {
        expect(NativeWidgetSyncService.isDarkPalette(p), isTrue, reason: '$p should be dark');
      }
      for (final p in lightPalettes) {
        expect(NativeWidgetSyncService.isDarkPalette(p), isFalse, reason: '$p should be light');
      }
    });

    test('syncTheme sends light payload (isDark=0) and subsequent syncAlerts preserves light mode', () async {
      final rules = [_sampleRule()];

      // 1. Switch to any light theme palette
      await NativeWidgetSyncService.syncAlerts(
        rules,
        themePalette: AppThemePalette.lightSapphire,
      );
      expect(sentPayloads.length, 1);
      expect(sentPayloads.last['isDark'], isFalse);
      expect((sentPayloads.last['theme'] as Map)['isDark'], 0);
      expect((sentPayloads.last['theme'] as Map)['bg'], 0xFFF8FAFC);

      // 2. Subsequent alert sync without passing themePalette keeps Light mode
      await NativeWidgetSyncService.syncAlerts(rules);
      expect(sentPayloads.length, 2);
      expect(sentPayloads.last['isDark'], isFalse);
      expect((sentPayloads.last['theme'] as Map)['isDark'], 0);

      // 3. Switch back to any dark theme palette -> Dark mode (isDark=1)
      await NativeWidgetSyncService.syncTheme(AppThemePalette.darkGold);
      expect(sentPayloads.length, 3);
      expect(sentPayloads.last['isDark'], isTrue);
      expect(sentPayloads.last['themeExplicit'], isTrue);
      expect((sentPayloads.last['theme'] as Map)['isDark'], 1);
      expect((sentPayloads.last['theme'] as Map)['bg'], 0xFF080D1A);
    });

    test('marks background syncAlerts as themeExplicit=false and enforces authoritative flutter.widget_is_dark natively', () async {
      final List<Map<dynamic, dynamic>> rawArgs = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(lifecycleChannel, (call) async {
        if (call.method == 'updateWidgetList') {
          rawArgs.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        }
        return true;
      });

      final rules = [_sampleRule()];

      // 1. User selects a Light theme in UI -> themeExplicit MUST be true
      await NativeWidgetSyncService.syncAlerts(
        rules,
        themePalette: AppThemePalette.lightGreen,
      );
      expect(rawArgs.last['themeExplicit'], isTrue);
      expect(rawArgs.last['isDark'], isFalse);

      // 2. Background/scheduler alert refresh without themePalette -> themeExplicit MUST be false
      //    so stale background isolates can NEVER flip the native widget theme.
      await NativeWidgetSyncService.syncAlerts(rules);
      expect(rawArgs.last['themeExplicit'], isFalse);
      expect(rawArgs.last['isDark'], isFalse);

      // 3. Cross-isolate cached theme setter updates isolate memory silently
      NativeWidgetSyncService.setCachedDarkTheme(true);
      expect(NativeWidgetSyncService.currentIsDarkTheme, isTrue);
      expect(rawArgs.length, 2);

      // 4. Verify all 5 native Android files enforce authoritative flutter.widget_is_dark
      const nativePaths = [
        'plugins/alarmer_native/android/src/main/kotlin/com/faridamp/anipricealert_native/AniPriceAlertNativePlugin.kt',
        'android/app/src/main/kotlin/com/faridamp/anipricealert/MainActivity.kt',
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertAppWidgetProvider.kt',
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertWidgetService.kt',
        'android/app/src/main/kotlin/com/faridamp/anipricealert/AniPriceAlertBentoWidgetProvider.kt',
      ];
      for (final path in nativePaths) {
        final content = File(path).readAsStringSync();
        expect(
          content,
          contains('flutter.widget_is_dark'),
          reason: '$path must honor authoritative flutter.widget_is_dark key',
        );
      }
    });

    test('syncs Free-plan widget lock with planExplicit and serializes marketOpen & checkIntervalSeconds per item', () async {
      final List<Map<dynamic, dynamic>> rawArgs = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(lifecycleChannel, (call) async {
        if (call.method == 'updateWidgetList') {
          rawArgs.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        }
        return true;
      });

      expect(
        NativeWidgetSyncService.isWidgetLockedForTier(
          SubscriptionTier.free,
          enforceOverride: true,
        ),
        isTrue,
      );
      expect(
        NativeWidgetSyncService.isWidgetLockedForTier(
          SubscriptionTier.plus,
          enforceOverride: true,
        ),
        isFalse,
      );
      expect(
        NativeWidgetSyncService.isWidgetLockedForTier(
          SubscriptionTier.premium,
          enforceOverride: true,
        ),
        isFalse,
      );

      final closedBourseRule = AlertRule(
        uuid: 'closed-bourse-1',
        baseCurrency: 'فولاد',
        counterCurrency: 'IRR',
        marketSymbol: 'فولاد',
        exchangeId: 'tsetmc',
        checkIntervalSeconds: 300,
        conditionType: AlertConditionType.priceThreshold,
        direction: AlertDirection.above,
        triggerMode: TriggerMode.oneShot,
        targetPrice: 6000.0,
        basePrice: 5500.0,
        lastCheckedPrice: 5600.0,
        serverMarketOpen: false,
        isActive: true,
        isTriggered: false,
        createdAt: DateTime.utc(2026, 12, 1, 10, 0),
      );

      // 1. Explicit Free plan sync -> widgetLocked=true, planExplicit=true
      await NativeWidgetSyncService.syncAlerts(
        [closedBourseRule],
        subscriptionTier: SubscriptionTier.free,
        enforcePlanOverride: true,
      );
      expect(rawArgs.last['planExplicit'], isTrue);
      expect(rawArgs.last['widgetLocked'], isTrue);
      final parsed1 = jsonDecode(rawArgs.last['json'] as String) as Map<String, dynamic>;
      final item1 = (parsed1['items'] as List).first as Map<String, dynamic>;
      expect(item1['marketOpen'], isFalse);
      expect(item1['checkIntervalSeconds'], 300);

      // 2. Subsequent background sync without subscriptionTier -> planExplicit=false
      await NativeWidgetSyncService.syncAlerts([closedBourseRule]);
      expect(rawArgs.last['planExplicit'], isFalse);

      // 3. Upgrade to Plus -> widgetLocked=false, planExplicit=true
      await NativeWidgetSyncService.syncPlan(
        SubscriptionTier.plus,
        enforceOverride: true,
      );
      expect(rawArgs.last['planExplicit'], isTrue);
      expect(rawArgs.last['widgetLocked'], isFalse);
    });
  });

  group('AlertHomeWidgetView — Dark & Light rendering', () {
    testWidgets('renders both light and dark widget previews cleanly without overflow', (tester) async {
      final repo = _InMemoryRepo([
        _sampleRule(isTriggered: false),
        _sampleRule(isTriggered: true),
      ]);

      // Light theme
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: ThemeData.light(useMaterial3: true),
          home: Scaffold(
            body: AlertHomeWidgetView(
              repository: repo,
              lang: 'fa',
              onAddNew: () {},
              onRefresh: () {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_home_widget_light')), findsOneWidget);
      expect(find.byKey(const Key('alert_home_widget_dark')), findsNothing);

      // Dark theme
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: AlertHomeWidgetView(
              repository: repo,
              lang: 'fa',
              onAddNew: () {},
              onRefresh: () {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('alert_home_widget_dark')), findsOneWidget);
      expect(find.byKey(const Key('alert_home_widget_light')), findsNothing);
    });
  });
}
