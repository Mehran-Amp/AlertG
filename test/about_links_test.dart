import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/config.dart';
import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/server_alert_service.dart';
import 'package:bitcoin_checker/features/alert_engine/repositories/json_alert_rule_repository.dart';
import 'package:bitcoin_checker/features/notifications/repositories/notification_repository.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const audioChannel = MethodChannel('xyz.luan/audioplayers');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const permissionChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
  const lifecycleChannel = MethodChannel('com.example.bitcoin_checker/app_lifecycle');

  late Directory tempDir;
  final List<String> launchedUrls = <String>[];

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('anipricealert_ac7b_test_');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(audioChannel, (_) async => null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, (_) async => null);
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      return null;
    });
    messenger.setMockMethodCallHandler(widgetChannel, (call) async => null);
    messenger.setMockMethodCallHandler(lifecycleChannel, (call) async {
      if (call.method == 'openExternalUrl') {
        final url = (call.arguments as Map?)?['url'] as String?;
        if (url != null) launchedUrls.add(url);
        return true;
      }
      return null;
    });
  });

  tearDownAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    messenger.setMockMethodCallHandler(widgetChannel, null);
    messenger.setMockMethodCallHandler(lifecycleChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() {
    launchedUrls.clear();
    ServerAlertService.httpClientForTesting = MockClient(
      (_) async => http.Response(jsonEncode({'status': 'ok'}), 200),
    );
  });

  tearDown(() {
    ServerAlertService.httpClientForTesting = null;
  });

  group('Phase AC7a & AC7b — Legal Docs, Config & About Links', () {
    test('AppConfig has empty web URLs until supplied and owner supportEmail configured', () {
      expect(AppConfig.privacyPolicyUrl, isEmpty);
      expect(AppConfig.termsUrl, isEmpty);
      expect(AppConfig.deleteAccountUrl, isEmpty);
      expect(AppConfig.supportEmail, equals('mehran.aminpoor@gmail.com'));
    });

    test('Self-contained bilingual HTML docs exist without external script includes', () {
      for (final rel in const <String>[
        'docs/privacy_policy.html',
        'docs/terms.html',
        'docs/delete_account.html',
      ]) {
        final file = File(rel);
        expect(file.existsSync(), isTrue, reason: '$rel must exist');
        final html = file.readAsStringSync();
        expect(html.contains('dir="rtl"'), isTrue, reason: '$rel missing Persian RTL section');
        expect(html.contains('dir="ltr"'), isTrue, reason: '$rel missing English LTR section');
        expect(html.contains('mehran.aminpoor@gmail.com'), isTrue,
            reason: '$rel missing owner support email');
        expect(
          RegExp(r'<script\b', caseSensitive: false).hasMatch(html),
          isFalse,
          reason: '$rel must not embed scripts',
        );
        expect(
          RegExp(r'<link\b[^>]*rel=["\x27]stylesheet', caseSensitive: false).hasMatch(html),
          isFalse,
          reason: '$rel must not load external stylesheets',
        );
      }
    });

    test('about_delete_account_title exists across all 10 locales', () {
      const locales = ['fa', 'en', 'ar', 'ckb', 'de', 'es', 'fr', 'ru', 'tr', 'zh'];
      for (final lang in locales) {
        final val = AppStrings.get('about_delete_account_title', lang);
        expect(
          val.trim().isNotEmpty && val != 'about_delete_account_title',
          isTrue,
          reason: 'Missing about_delete_account_title in $lang',
        );
      }
    });

    testWidgets(
      'Default About section shows support email & version, hides empty legal/delete rows, and reveals deleteAccountUrl when configured',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final subDir = tempDir.createTempSync('case_');
        final settingsService = SettingsService(subDir.path);
        await settingsService.load();
        await settingsService.update(
          settingsService.settings.copyWith(
            language: 'en',
            hasCompletedLanguageSetup: true,
          ),
        );
        final ruleRepo = JsonAlertRuleRepository(subDir.path);
        await ruleRepo.load(syncToServer: false);
        final notifRepo = NotificationRepository(subDir.path);
        await notifRepo.load();

        Widget wrap(Widget page) {
          return MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsService>.value(value: settingsService),
              Provider<JsonAlertRuleRepository>.value(value: ruleRepo),
              Provider<NotificationRepository>.value(value: notifRepo),
            ],
            child: MaterialApp(home: page),
          );
        }

        // 1. Default AppConfig: URLs hidden, supportEmail & appVersion visible
        await tester.pumpWidget(wrap(const SettingsPage()));
        await tester.pumpAndSettle();

        final supportFinder = find.byKey(const Key('settings_about_support_email'));
        await tester.scrollUntilVisible(
          supportFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('settings_about_privacy_policy')), findsNothing);
        expect(find.byKey(const Key('settings_about_terms')), findsNothing);
        expect(find.byKey(const Key('settings_about_delete_account')), findsNothing);
        expect(supportFinder, findsOneWidget);
        expect(find.text('mehran.aminpoor@gmail.com'), findsOneWidget);

        await tester.tap(supportFinder);
        await tester.pumpAndSettle();
        expect(launchedUrls, equals(['mailto:mehran.aminpoor@gmail.com']));

        // 2. With all 4 overrides supplied (e.g. aegkala.com URLs)
        launchedUrls.clear();
        await tester.pumpWidget(
          wrap(
            const SettingsPage(
              privacyPolicyUrlOverride: 'https://aegkala.com/anipricealert/privacy',
              termsUrlOverride: 'https://aegkala.com/anipricealert/terms',
              deleteAccountUrlOverride: 'https://aegkala.com/anipricealert/delete-account',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final deleteFinder = find.byKey(const Key('settings_about_delete_account'));
        await tester.scrollUntilVisible(
          deleteFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('settings_about_privacy_policy')), findsOneWidget);
        expect(find.byKey(const Key('settings_about_terms')), findsOneWidget);
        expect(deleteFinder, findsOneWidget);

        await tester.tap(deleteFinder);
        await tester.pumpAndSettle();
        expect(
          launchedUrls,
          equals(['https://aegkala.com/anipricealert/delete-account']),
        );
      },
    );
  });
}
