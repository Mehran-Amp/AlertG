import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bitcoin_checker/core/services/app_update_service.dart';
import 'package:bitcoin_checker/features/settings/models/app_settings.dart';
import 'package:bitcoin_checker/features/settings/services/settings_service.dart';
import 'package:bitcoin_checker/features/watchlist/widgets/announcement_banner_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('announcement_test_');
    AppUpdateService.instance.resetForTesting();
  });

  tearDown(() {
    AppUpdateService.httpClientForTesting = null;
    AppUpdateService.instance.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('AppAnnouncement validation & parsing', () {
    test('allows only https, http, and tg links', () {
      expect(AppAnnouncement.isValidActionUrl('https://aegkala.com/news'), isTrue);
      expect(AppAnnouncement.isValidActionUrl('http://example.com/path'), isTrue);
      expect(
        AppAnnouncement.isValidActionUrl('tg://resolve?domain=ANIPriceAlert_bot'),
        isTrue,
      );

      expect(AppAnnouncement.isValidActionUrl('javascript:alert(1)'), isFalse);
      expect(AppAnnouncement.isValidActionUrl('data:text/html,hi'), isFalse);
      expect(AppAnnouncement.isValidActionUrl('file:///etc/passwd'), isFalse);
      expect(AppAnnouncement.isValidActionUrl('https://'), isFalse);
      expect(AppAnnouncement.isValidActionUrl('https://example.com/a b'), isFalse);
      expect(
        AppAnnouncement.isValidActionUrl('https://example.com/${'a' * 520}'),
        isFalse,
      );
    });

    test('parses announcement from /api/app-version and clears when removed',
        () async {
      bool includeAnnouncement = true;
      AppUpdateService.httpClientForTesting = MockClient((req) async {
        final payload = <String, dynamic>{
          'status': 'ok',
          'package_id': 'com.faridamp.anipricealert',
          'stores': {
            'cafebazaar': {'latest_version': '3.7.0', 'latest_build': 35},
          },
          'announcement': includeAnnouncement
              ? {
                  'id': 'ann_2026_01',
                  'severity': 'warning',
                  'title': {'fa': 'نگهداری سرور', 'en': 'Server maintenance'},
                  'body': {'fa': 'ساعت ۲ بامداد', 'en': 'At 2 AM'},
                  'action_url': 'https://aegkala.com/status',
                  'action_label': {'fa': 'جزئیات', 'en': 'Details'},
                }
              : null,
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final first = await AppUpdateService.instance.checkForUpdate(force: true);
      expect(first.announcement, isNotNull);
      expect(first.announcement!.id, 'ann_2026_01');
      expect(first.announcement!.severity, 'warning');
      expect(first.announcement!.titleForLang('fa'), 'نگهداری سرور');
      expect(first.announcement!.actionUrl, 'https://aegkala.com/status');

      includeAnnouncement = false;
      final second = await AppUpdateService.instance.checkForUpdate(force: true);
      expect(second.announcement, isNull);
    });
  });

  group('dismissedAnnouncementIds persistence', () {
    test('deduplicates and caps dismissed IDs at 50', () async {
      final raw = List<String>.generate(60, (i) => 'id_$i')..add('id_59');
      final parsed = AppSettings.fromJson({'dismissedAnnouncementIds': raw});
      expect(parsed.dismissedAnnouncementIds.length, 50);
      expect(parsed.dismissedAnnouncementIds.first, 'id_10');
      expect(parsed.dismissedAnnouncementIds.last, 'id_59');

      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      await settingsService.dismissAnnouncement('notice_1');
      await settingsService.dismissAnnouncement('notice_1');
      expect(settingsService.settings.dismissedAnnouncementIds, ['notice_1']);

      final reloaded = SettingsService(tempDir.path);
      await reloaded.load();
      expect(reloaded.settings.dismissedAnnouncementIds, ['notice_1']);
    });
  });

  group('AnnouncementBannerCard widget', () {
    testWidgets('renders RTL card, opens link on tap, dismisses, and re-shows for new id',
        (tester) async {
      String? openedUrl;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(widgetChannel, (call) async {
        if (call.method == 'openExternalUrl') {
          final args = call.arguments as Map?;
          openedUrl = args?['url']?.toString();
          return true;
        }
        return false;
      });

      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      await settingsService.update(settingsService.settings.copyWith(language: 'fa'));

      AppUpdateService.instance.state.value = AppUpdateService.instance.state.value
          .copyWith(
        announcement: const AppAnnouncement(
          id: 'notice_v1',
          severity: 'info',
          titles: {'fa': 'نسخه جدید منتشر شد', 'en': 'New version live'},
          bodies: {'fa': 'برای مشاهده جزئیات کلیک کنید.', 'en': 'Tap for details.'},
          actionUrl: 'https://aegkala.com/release',
          actionLabels: {'fa': 'مشاهده جزئیات', 'en': 'View details'},
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settingsService,
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [AnnouncementBannerCard()],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('announcement_banner_card')), findsOneWidget);
      expect(find.text('نسخه جدید منتشر شد'), findsOneWidget);
      expect(find.text('مشاهده جزئیات'), findsOneWidget);

      await tester.tap(find.byKey(const Key('announcement_action_btn')));
      await tester.pumpAndSettle();
      expect(openedUrl, 'https://aegkala.com/release');

      await tester.tap(find.byKey(const Key('announcement_dismiss_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_banner_card')), findsNothing);
      expect(settingsService.settings.dismissedAnnouncementIds, contains('notice_v1'));

      // Changing announcement ID on server makes the new announcement visible.
      AppUpdateService.instance.state.value = AppUpdateService.instance.state.value
          .copyWith(
        announcement: const AppAnnouncement(
          id: 'notice_v2',
          severity: 'success',
          titles: {'fa': 'اطلاعیه دوم', 'en': 'Second notice'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_banner_card')), findsOneWidget);
      expect(find.text('اطلاعیه دوم'), findsOneWidget);
    });
  });
}
