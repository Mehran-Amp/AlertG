import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/localization/app_strings.dart';
import 'package:bitcoin_checker/core/services/app_update_service.dart';
import 'package:bitcoin_checker/features/notifications/repositories/notification_repository.dart';
import 'package:bitcoin_checker/features/settings/pages/settings_page.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/subscription/models/subscription_tier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
  const permissionChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempDir;
  final List<MethodCall> widgetCalls = <MethodCall>[];

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('anipricealert_update_share_test_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(widgetChannel, (call) async {
      widgetCalls.add(call);
      if (call.method == 'shareText') return true;
      if (call.method == 'openExternalUrl') return true;
      return true;
    });
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 1;
      return 1;
    });
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return tempDir.path;
    });
  });

  tearDownAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, null);
    messenger.setMockMethodCallHandler(permissionChannel, null);
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    widgetCalls.clear();
    AppUpdateService.channelOverrideForTesting = null;
    AppUpdateService.installedBuildOverrideForTesting = 35;
    AppUpdateService.httpClientForTesting = null;
    AppUpdateService.instance.resetForTesting();
  });

  tearDown(() {
    AppUpdateService.channelOverrideForTesting = null;
    AppUpdateService.installedBuildOverrideForTesting = null;
    AppUpdateService.httpClientForTesting = null;
    AppUpdateService.instance.resetForTesting();
  });

  Future<SettingsService> makeSettings({String lang = 'fa'}) async {
    final caseDir = tempDir.createTempSync('case_');
    final svc = SettingsService(caseDir.path);
    await svc.load();
    await svc.update(
      svc.settings.copyWith(
        language: lang,
        hasCompletedLanguageSetup: true,
      ),
    );
    return svc;
  }

  Widget wrapSettings(SettingsService settingsService, NotificationRepository notifRepo) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        Provider<NotificationRepository>.value(value: notifRepo),
      ],
      child: MaterialApp(
        theme: settingsService.settings.buildThemeData(),
        home: const SettingsPage(),
      ),
    );
  }

  group('4-Store In-App Update Check & Share App', () {
    testWidgets(
      'When app is up-to-date (latest_build <= installedBuild), update pill is completely hidden and Share App works from AppBar & About row',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        AppUpdateService.channelOverrideForTesting = StoreChannel.cafeBazaar;
        AppUpdateService.httpClientForTesting = MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'status': 'ok',
                'package_id': 'com.faridamp.anipricealert',
                'share_url': 'https://aegkala.com/anipricealert',
                'stores': {
                  'cafebazaar': {
                    'latest_version': '3.7.0',
                    'latest_build': 35,
                    'min_required_build': 0,
                    'deep_link_url':
                        'bazaar://details?id=com.faridamp.anipricealert',
                    'store_url':
                        'https://cafebazaar.ir/app/com.faridamp.anipricealert',
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });

        await tester.runAsync(
          () => AppUpdateService.instance.checkForUpdate(force: true),
        );
        expect(AppUpdateService.instance.state.value.hasUpdate, isFalse);

        final settings = await tester.runAsync(() => makeSettings(lang: 'fa'));
        final notifRepo = NotificationRepository(tempDir.path);

        await tester.pumpWidget(wrapSettings(settings!, notifRepo));
        await tester.pumpAndSettle();

        // Update pill and chip must NOT exist when up-to-date
        expect(find.byKey(const Key('app_update_header_pill')), findsNothing);
        expect(find.byKey(const Key('settings_about_update_chip')), findsNothing);

        // Tap Share button in Settings AppBar
        final appBarShareBtn = find.byKey(const Key('settings_appbar_share_btn'));
        expect(appBarShareBtn, findsOneWidget);
        await tester.tap(appBarShareBtn);
        await tester.pumpAndSettle();

        expect(widgetCalls.length, 1);
        expect(widgetCalls.first.method, 'shareText');
        final args = widgetCalls.first.arguments as Map;
        expect(args['text'].toString(), contains('https://aegkala.com/anipricealert'));
        expect(
          args['subject'],
          AppStrings.get('share_app_title', 'fa'),
        );

        // Scroll down and tap Share row in About group
        widgetCalls.clear();
        final shareRow = find.byKey(const Key('settings_action_share_app'));
        await tester.scrollUntilVisible(
          shareRow,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(shareRow);
        await tester.pumpAndSettle();

        expect(widgetCalls.length, 1);
        expect(widgetCalls.first.method, 'shareText');
      },
    );

    testWidgets(
      'When newer build is published for Cafe Bazaar, header pill & version chip appear, open luxury Update Bottom Sheet, and launch Bazaar deep link',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        AppUpdateService.channelOverrideForTesting = StoreChannel.cafeBazaar;
        AppUpdateService.httpClientForTesting = MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'status': 'ok',
                'package_id': 'com.faridamp.anipricealert',
                'release_notes': {
                  'fa': 'افزایش سرعت رادار بورس و طلا + بهبود مصرف باتری',
                  'en': 'Faster Gold & Bourse radar + battery improvements',
                },
                'stores': {
                  'cafebazaar': {
                    'latest_version': '3.8.0',
                    'latest_build': 36,
                    'min_required_build': 35,
                    'deep_link_url':
                        'bazaar://details?id=com.faridamp.anipricealert',
                    'store_url':
                        'https://cafebazaar.ir/app/com.faridamp.anipricealert',
                  },
                  'googleplay': {
                    'latest_version': '3.7.0',
                    'latest_build': 35,
                    'min_required_build': 35,
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final state = await tester.runAsync(
          () => AppUpdateService.instance.checkForUpdate(force: true),
        );
        expect(state!.hasUpdate, isTrue);
        expect(state.isForceUpdate, isFalse);

        final settings = await tester.runAsync(() => makeSettings(lang: 'fa'));
        final notifRepo = NotificationRepository(tempDir.path);

        await tester.pumpWidget(wrapSettings(settings!, notifRepo));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final headerPill = find.byKey(const Key('app_update_header_pill'));
        expect(headerPill, findsOneWidget);

        // Tap the header update pill -> opens AppUpdateBottomSheet
        await tester.tap(headerPill);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app_update_bottom_sheet')), findsOneWidget);
        expect(
          find.text('افزایش سرعت رادار بورس و طلا + بهبود مصرف باتری'),
          findsOneWidget,
        );
        expect(find.text('3.8.0+36'), findsOneWidget);
        final updateBtnText = AppStrings.tr('app_update_now_store_btn', 'fa', {
          'store': AppStrings.get('store_name_cafebazaar', 'fa'),
        });
        expect(find.text(updateBtnText), findsOneWidget);

        // Tap Update button -> launches Cafe Bazaar deep link
        final confirmBtn = find.byKey(const Key('app_update_sheet_confirm_btn'));
        await tester.ensureVisible(confirmBtn);
        await tester.pumpAndSettle();
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(
          widgetCalls.where((c) => c.method == 'openExternalUrl').map(
                (c) => (c.arguments as Map)['url'],
              ),
          contains('bazaar://details?id=com.faridamp.anipricealert'),
        );
      },
    );

    test(
      'Per-store isolation: Myket, Google Play, and App Store resolve their own store URLs and independent build numbers',
      () async {
        AppUpdateService.httpClientForTesting = MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'status': 'ok',
                'package_id': 'com.faridamp.anipricealert',
                'stores': {
                  'cafebazaar': {'latest_version': '3.8.0', 'latest_build': 36},
                  'myket': {'latest_version': '3.8.0', 'latest_build': 36},
                  'googleplay': {'latest_version': '3.7.0', 'latest_build': 35},
                  'appstore': {
                    'latest_version': '3.9.0',
                    'latest_build': 38,
                    'min_required_build': 36,
                    'store_url': 'https://apps.apple.com/app/id999888777',
                  },
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        });

        // 1. Google Play is still on build 35 -> no update shown
        final gpState = await AppUpdateService.instance.checkForUpdate(
          force: true,
          channelOverride: StoreChannel.googlePlay,
        );
        expect(gpState.hasUpdate, isFalse);

        // 2. Myket has build 36 -> soft update shown with myket:// deep link
        final myketState = await AppUpdateService.instance.checkForUpdate(
          force: true,
          channelOverride: StoreChannel.myket,
        );
        expect(myketState.hasUpdate, isTrue);
        expect(myketState.isForceUpdate, isFalse);
        expect(
          myketState.deepLinkUrl,
          'myket://details?id=com.faridamp.anipricealert',
        );

        // 3. App Store has build 38 and min_required_build 36 -> force update
        final iosState = await AppUpdateService.instance.checkForUpdate(
          force: true,
          channelOverride: StoreChannel.appStore,
        );
        expect(iosState.hasUpdate, isTrue);
        expect(iosState.isForceUpdate, isTrue);
        expect(
          iosState.storeWebUrl,
          'https://apps.apple.com/app/id999888777',
        );
      },
    );
  });
}
