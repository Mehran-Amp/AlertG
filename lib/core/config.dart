/// App-wide feature flags.
///
/// AUTH-OFF-1: Google Sign-In is hidden until the server verifies
/// Google ID tokens (currently the server only trusts the user_id/email
/// in the request body, with no token verification). Until then, users
/// stay as guests and the cloud account feature is hidden.
class AppConfig {
  /// When false, the Google Sign-In button is hidden from Settings and
  /// Watchlist pages, and `GoogleAuthService.promptGoogleSignIn` returns
  /// false without showing any dialog.
  ///
  /// Set to true only after:
  ///   1. The server verifies Google ID tokens (server-side auth).
  ///   2. A real build on a physical device has been tested.
  static const bool kCloudAccountEnabled = false;

  /// Phase D1 (42): Store About section links & contact email.
  /// Empty by default (hides the corresponding row in Settings → About);
  /// populated by the owner or via `--dart-define` before store submission.
  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: '',
  );
  static const String termsUrl = String.fromEnvironment(
    'TERMS_URL',
    defaultValue: '',
  );
  static const String deleteAccountUrl = String.fromEnvironment(
    'DELETE_ACCOUNT_URL',
    defaultValue: '',
  );
  static const String supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: 'mehran.aminpoor@gmail.com',
  );

  /// Phase AC5c: OAuth Web Server Client ID for Google Sign-In.
  /// Remains empty by default (hides the Google Sign-In button without crashing)
  /// until supplied via `--dart-define=GOOGLE_SERVER_CLIENT_ID=...`.
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  /// App version + build number matching `pubspec.yaml` (`version: 3.7.0+35`).
  static const String appVersionBuild = '3.7.0+35';
  static const String appVersionName = '3.7.0';
  static const int appBuildNumber = 35;

  /// Canonical Android applicationId from `android/app/build.gradle`.
  static const String androidPackageId = String.fromEnvironment(
    'APP_PACKAGE_ID',
    defaultValue: 'com.faridamp.anipricealert',
  );

  /// Canonical Telegram bot identity (single source of truth, REL15b).
  static const String telegramBotDomain = 'ANIPriceAlert_bot';
  static const String telegramBotUsername = '@$telegramBotDomain';
  static const String telegramBotUrl = 'https://t.me/$telegramBotDomain';

  /// Builds the canonical `https://t.me/ANIPriceAlert_bot` URL (with optional `?start=`).
  static String buildTelegramBotUrl({String? startParam}) {
    final cleanStart = startParam?.trim();
    if (cleanStart != null && cleanStart.isNotEmpty) {
      return '$telegramBotUrl?start=${Uri.encodeQueryComponent(cleanStart)}';
    }
    return telegramBotUrl;
  }

  /// Optional universal download/landing URL used when sharing the app.
  /// If empty, falls back to the active store's web URL (Bazaar, Myket, Google Play, or App Store).
  static const String appShareUrl = String.fromEnvironment(
    'APP_SHARE_URL',
    defaultValue: '',
  );
}

