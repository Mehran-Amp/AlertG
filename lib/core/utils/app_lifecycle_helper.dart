import 'package:flutter/services.dart';
import '../config.dart';

/// Helper to invoke MainActivity's native Android actions (Share Image sheet,
/// send to background, OEM Autostart settings, App settings, Battery Optimization,
/// and Telegram bot deep-link) on the `com.example.bitcoin_checker/widget` channel,
/// with automatic fallback to `com.example.bitcoin_checker/app_lifecycle`.
class AppLifecycleHelper {
  static const MethodChannel _widgetChannel =
      MethodChannel('com.example.bitcoin_checker/widget');
  static const MethodChannel _lifecycleChannel =
      MethodChannel('com.example.bitcoin_checker/app_lifecycle');

  static Future<bool> _invokeBool(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    try {
      final result = await _widgetChannel.invokeMethod<bool>(method, arguments);
      if (result == true) return true;
    } catch (_) {}
    try {
      final fallback =
          await _lifecycleChannel.invokeMethod<bool>(method, arguments);
      return fallback == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> moveToBackground() async {
    final success = await _invokeBool('sendToBackground');
    if (!success) {
      try {
        await SystemNavigator.pop();
      } catch (_) {}
    }
  }

  /// Returns detected Android OEM/manufacturer/model metadata from MainActivity.
  static Future<Map<String, dynamic>?> getDeviceOemInfo() async {
    try {
      final raw = await _widgetChannel.invokeMethod<dynamic>('getDeviceOemInfo');
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return null;
  }

  /// Opens the OEM-specific Autostart / Background Launch permission screen directly
  /// (Samsung One UI, Xiaomi MIUI/HyperOS, Huawei/Honor, Oppo/Realme, OnePlus, Vivo, Asus, etc.)
  static Future<bool> openAutostartSettings() async {
    return _invokeBool('openAutostartSettings');
  }

  /// Opens the app's native Notification Settings screen directly.
  static Future<bool> openNotificationSettings() async {
    return _invokeBool('openNotificationSettings');
  }

  /// Opens the app's system details settings page directly
  static Future<bool> openAppSettings() async {
    return _invokeBool('openAppSettings');
  }

  /// Opens brand-specific or system battery optimization settings
  static Future<bool> openBatteryOptimizationSettings() async {
    return _invokeBool('openBatteryOptimizationSettings');
  }

  static const String telegramBotUsername = AppConfig.telegramBotUsername;
  static const String telegramBotDomain = AppConfig.telegramBotDomain;
  static const String telegramBotUrl = AppConfig.telegramBotUrl;

  /// Opens the Telegram bot directly using native deep link (`tg://resolve?domain=...&start=...`) or default browser fallback
  static Future<bool> openTelegramBot({
    String bot = telegramBotDomain,
    String? startParam,
  }) async {
    final cleanDomain = bot.trim().replaceFirst(RegExp(r'^@+'), '');
    final cleanStart = startParam?.trim();
    return _invokeBool('openTelegramBot', {
      'bot': cleanDomain.isEmpty ? telegramBotDomain : cleanDomain,
      if (cleanStart != null && cleanStart.isNotEmpty) 'start': cleanStart,
    });
  }

  /// Shares 1:1 / 9:16 alert image and caption text to the native platform share sheet
  static Future<bool> shareAlertImage(String filePath, String text) async {
    return _invokeBool('shareImage', {
      'filePath': filePath,
      'text': text,
    });
  }

  /// Opens the native platform plain-text share sheet (`ACTION_SEND` `text/plain`)
  /// for sharing the app download link & invite text with friends.
  static Future<bool> shareAppText({
    required String text,
    String? subject,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return false;
    final cleanSubject = subject?.trim();
    return _invokeBool('shareText', {
      'text': cleanText,
      if (cleanSubject != null && cleanSubject.isNotEmpty)
        'subject': cleanSubject,
    });
  }

  /// Opens an external `https://` or `mailto:` URI via the native Android `ACTION_VIEW` intent
  /// without adding any third-party URL launcher package (Phase D1).
  static Future<bool> openExternalUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return false;
    return _invokeBool('openExternalUrl', {'url': clean});
  }
}
