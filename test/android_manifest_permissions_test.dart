import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P1 — AndroidManifest permissions hygiene', () {
    late String manifestXml;
    late List<String> declaredPermissions;

    setUpAll(() {
      final file = File('android/app/src/main/AndroidManifest.xml');
      expect(file.existsSync(), isTrue,
          reason: 'android/app/src/main/AndroidManifest.xml must exist');
      manifestXml = file.readAsStringSync();

      // Strip XML comments before extracting <uses-permission> tags.
      final withoutComments =
          manifestXml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
      final permRegex = RegExp(
        r'<uses-permission\b[^>]*\bandroid:name\s*=\s*"([^"]+)"',
      );
      declaredPermissions = permRegex
          .allMatches(withoutComments)
          .map((m) => m.group(1)!)
          .toList();
    });

    test('unused high-risk permissions are removed from source AndroidManifest.xml', () {
      const forbiddenPermissions = <String>[
        'android.permission.USE_EXACT_ALARM',
        'android.permission.SCHEDULE_EXACT_ALARM',
        'android.permission.CAMERA',
        'android.permission.USE_FULL_SCREEN_INTENT',
      ];

      for (final perm in forbiddenPermissions) {
        expect(
          declaredPermissions,
          isNot(contains(perm)),
          reason: '$perm is unused in app code and must not be declared',
        );
        expect(
          manifestXml,
          isNot(contains(perm)),
          reason: '$perm must not appear anywhere in AndroidManifest.xml',
        );
      }
    });

    test('camera.flash uses-feature is retained with required="false" for setTorchMode SOS', () {
      expect(
        manifestXml,
        contains(
          '<uses-feature android:name="android.hardware.camera.flash" android:required="false" />',
        ),
      );
    });

    test('essential notification, background service, boot, and wake-lock permissions remain intact', () {
      const requiredPermissions = <String>[
        'android.permission.INTERNET',
        'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.WAKE_LOCK',
        'android.permission.VIBRATE',
        'android.permission.RECEIVE_BOOT_COMPLETED',
        'android.permission.FOREGROUND_SERVICE',
        'android.permission.FOREGROUND_SERVICE_DATA_SYNC',
        'android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
      ];

      for (final perm in requiredPermissions) {
        expect(
          declaredPermissions,
          contains(perm),
          reason: 'Essential permission $perm must remain in AndroidManifest.xml',
        );
      }
    });

    test('if debug merged manifest exists on disk, removed permissions and USE_FULL_SCREEN_INTENT are absent', () {
      const candidatePaths = <String>[
        'build/app/intermediates/merged_manifests/debug/AndroidManifest.xml',
        'build/app/intermediates/merged_manifests/debug/processDebugManifest/AndroidManifest.xml',
        'build/app/intermediates/merged_manifest/debug/processDebugMainManifest/AndroidManifest.xml',
        'build/app/intermediates/packaged_manifests/debug/processDebugManifestForPackage/AndroidManifest.xml',
      ];
      final existingFiles = candidatePaths
          .map(File.new)
          .where((f) => f.existsSync())
          .toList();
      if (existingFiles.isEmpty) {
        // Merged manifest is only present after Gradle processDebugManifest / assembleDebug.
        return;
      }

      final permRegex = RegExp(
        r'<uses-permission\b[^>]*\bandroid:name\s*=\s*"([^"]+)"',
      );
      for (final mergedFile in existingFiles) {
        final mergedXml = mergedFile
            .readAsStringSync()
            .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
        final mergedPermissions =
            permRegex.allMatches(mergedXml).map((m) => m.group(1)!).toList();

        for (final forbidden in const [
          'android.permission.USE_EXACT_ALARM',
          'android.permission.SCHEDULE_EXACT_ALARM',
          'android.permission.CAMERA',
          'android.permission.USE_FULL_SCREEN_INTENT',
        ]) {
          expect(
            mergedPermissions,
            isNot(contains(forbidden)),
            reason:
                'Merged debug manifest (${mergedFile.path}) must not contain $forbidden (check plugin injections)',
          );
        }
      }
    });
  });
}
