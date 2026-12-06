import 'package:flutter/material.dart';

import '../../features/settings/services/settings_service.dart';
import 'auth_service.dart';

/// Backwards-compatible wrapper preserved for existing settings call sites (AC5a).
///
/// The real Google Sign-In flow lives in [AuthService] (AC5c) and never creates
/// fake local sessions.
class GoogleAuthService {
  /// Returns whether an authenticated account session is already active.
  /// Interactive Google Sign-In is wired in AC5c/AC6b.
  static Future<bool> promptGoogleSignIn(
    BuildContext context,
    SettingsService settingsService,
    String lang,
  ) async {
    return AuthService.instance.isSignedIn;
  }
}