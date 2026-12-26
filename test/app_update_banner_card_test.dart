import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:anipricealert/core/services/app_update_service.dart';
import 'package:anipricealert/features/settings/models/app_settings.dart';
import 'package:anipricealert/features/settings/services/settings_service.dart';
import 'package:anipricealert/features/subscription/models/subscription_tier.dart';
import 'package:anipricealert/features/watchlist/widgets/announcement_banner_card.dart';
import 'package:anipricealert/features/watchlist/widgets/app_update_banner_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('update_banner_test_');
    AppUpdateService.instance.resetForTesting();
  });

  tearDown(() {
    AppUpdateService.instance.resetForTesting();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('dismissedUpdateBuild persistence', () {
    test('persists monotonically and clamps negative values', () async {
      expect(AppSettings.fromJson({'dismissedUpdateBuild': -5}).dismissedUpdateBuild, 0);
      expect(AppSettings.fromJson({'dismissedUpdateBuild': 36}).dismissedUpdateBuild, 36);

      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      await settingsService.dismissUpdateBanner(36);
      await settingsService.dismissUpdateBanner(35);
      expect(settingsService.settings.dismissedUpdateBuild, 36);

      final reloaded = SettingsService(tempDir.path);
      await reloaded.load();
      expect(reloaded.settings.dismissedUpdateBuild, 36);
    });
  });

  group('AppUpdateBannerCard widget', () {
    testWidgets(
      'shows once per build, prioritizes over announcement, opens update sheet, and re-shows on newer build',
      (tester) async {
        final settingsService = SettingsService(tempDir.path);
        await settingsService.load();
        await settingsService.update(settingsService.settings.copyWith(language: 'fa'));

        AppUpdateService.instance.state.value = const AppUpdateState(
          channel: StoreChannel.cafeBazaar,
          installedVersion: '3.7.0',
          installedBuild: 35,
          latestVersion: '3.7.1',
          latestBuild: 36,
          minRequiredBuild: 0,
          releaseNotesFa: 'تست اعلام نسخه جدید',
          announcement: AppAnnouncement(
            id: 'promo_1',
            severity: 'info',
            titles: {'fa': 'اعلان تخفیف'},
          ),
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsService>.value(
            value: settingsService,
            child: const MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    AppUpdateBannerCard(),
                    AnnouncementBannerCard(),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Update banner visible; announcement waits behind it so banners do not stack.
        expect(find.byKey(const Key('app_update_banner_card')), findsOneWidget);
        expect(find.byKey(const Key('announcement_banner_card')), findsNothing);
        expect(find.text('تست اعلام نسخه جدید'), findsOneWidget);

        // Action button opens AppUpdateBottomSheet directly.
        await tester.tap(find.byKey(const Key('app_update_banner_action_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('app_update_bottom_sheet')), findsOneWidget);

        // Close bottom sheet.
        await tester.tap(find.byKey(const Key('app_update_sheet_close_icon')));
        await tester.pumpAndSettle();

        // Dismiss banner -> persists build 36 and reveals announcement banner.
        await tester.tap(find.byKey(const Key('app_update_banner_dismiss_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('app_update_banner_card')), findsNothing);
        expect(settingsService.settings.dismissedUpdateBuild, 36);
        expect(find.byKey(const Key('announcement_banner_card')), findsOneWidget);

        // A newer build (37) re-shows the update banner automatically.
        AppUpdateService.instance.state.value =
            AppUpdateService.instance.state.value.copyWith(
          latestVersion: '3.7.2',
          latestBuild: 37,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('app_update_banner_card')), findsOneWidget);
        expect(find.byKey(const Key('announcement_banner_card')), findsNothing);
      },
    );

    testWidgets('hides dismiss button on force update', (tester) async {
      final settingsService = SettingsService(tempDir.path);
      await settingsService.load();
      await settingsService.update(
        settingsService.settings.copyWith(language: 'en', dismissedUpdateBuild: 99),
      );

      AppUpdateService.instance.state.value = const AppUpdateState(
        channel: StoreChannel.googlePlay,
        installedVersion: '3.7.0',
        installedBuild: 35,
        latestVersion: '3.8.0',
        latestBuild: 36,
        minRequiredBuild: 36,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsService>.value(
          value: settingsService,
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [AppUpdateBannerCard()],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('app_update_banner_card')), findsOneWidget);
      expect(find.byKey(const Key('app_update_banner_dismiss_btn')), findsNothing);
    });
  });
}
