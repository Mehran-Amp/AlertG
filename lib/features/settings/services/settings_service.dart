import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../../core/services/native_widget_sync_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../notifications/background/background_service_manager.dart';
import '../models/app_settings.dart';
import '../../subscription/models/subscription_tier.dart';

/// Local-First Persistent Settings Service.
/// Stores user preferences in `<storageDirectoryPath>/settings.json`.
class SettingsService extends ChangeNotifier {
  final String _storageDirectoryPath;
  AppSettings _settings = const AppSettings();

  SettingsService(this._storageDirectoryPath);

  AppSettings get settings => _settings;

  File get _file => File('$_storageDirectoryPath/settings.json');

  Future<void> load() async {
    try {
      final file = _file;
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final decoded = jsonDecode(content) as Map<String, dynamic>;
          _settings = AppSettings.fromJson(decoded);
          notifyListeners();
          NativeWidgetSyncService.syncThemeAndPlan(
            palette: _settings.themePalette,
            tier: _settings.effectiveSubscriptionTier,
          );
          return;
        }
      }
    } catch (e) {
      debugPrint('Failed to load settings.json: $e');
    }
    _settings = const AppSettings();
    notifyListeners();
    NativeWidgetSyncService.setCachedDarkTheme(
      NativeWidgetSyncService.isDarkPalette(_settings.themePalette),
    );
    NativeWidgetSyncService.setCachedWidgetLocked(
      NativeWidgetSyncService.isWidgetLockedForTier(
        _settings.effectiveSubscriptionTier,
      ),
    );
  }

  Future<void> update(AppSettings newSettings) async {
    final themeChanged = _settings.themePalette != newSettings.themePalette;
    final tierChanged = _settings.effectiveSubscriptionTier !=
        newSettings.effectiveSubscriptionTier;
    _settings = newSettings;
    notifyListeners();
    if (themeChanged || tierChanged) {
      final isDark =
          NativeWidgetSyncService.isDarkPalette(_settings.themePalette);
      final isLocked = NativeWidgetSyncService.isWidgetLockedForTier(
        _settings.effectiveSubscriptionTier,
      );
      if (themeChanged && tierChanged) {
        NativeWidgetSyncService.syncThemeAndPlan(
          palette: _settings.themePalette,
          tier: _settings.effectiveSubscriptionTier,
        );
      } else if (themeChanged) {
        NativeWidgetSyncService.syncTheme(_settings.themePalette);
      } else {
        NativeWidgetSyncService.syncPlan(_settings.effectiveSubscriptionTier);
      }
      BackgroundServiceManager.updateWidgetTheme(
        isDark: isDark,
        widgetLocked: isLocked,
      );
    }
    try {
      final file = _file;
      await file.writeAsString(jsonEncode(_settings.toJson()));
    } catch (e) {
      debugPrint('Failed to save settings.json: $e');
    }
  }

  Future<void> updateSettings(AppSettings newSettings) => update(newSettings);

  Future<void> setPalette(AppThemePalette palette) async {
    await update(_settings.copyWith(themePalette: palette));
  }

  Future<void> setLanguage(String langCode) async {
    await update(_settings.copyWith(language: langCode));
    final email = _settings.userEmail;
    final targetUid = (email != null && email.trim().isNotEmpty) ? email.trim() : 'user_default';
    ServerAlertService.saveUserTelegramStatus(
      userId: targetUid,
      chatId: _settings.telegramChatId,
      isConnected: _settings.telegramAlertsEnabled && (_settings.telegramChatId?.isNotEmpty ?? false),
      language: langCode,
    );
  }

  /// Calendar of the permanent notification title: 'auto' | 'jalali' | 'gregorian' | 'hijri'.
  Future<void> setNotificationCalendar(String pref) async {
    await update(_settings.copyWith(notificationCalendar: pref));
  }

  /// Hijri day adjustment, clamped to -1..+1.
  Future<void> setHijriOffsetDays(int days) async {
    await update(_settings.copyWith(hijriOffsetDays: days.clamp(-1, 1).toInt()));
  }

  /// Toggles visibility of Iran Markets (Tehran Bourse + Gold/Coins/FX + Iran Events) for non-Persian languages.
  Future<void> setIranMarketsEnabledForNonPersian(bool enabled) async {
    await update(_settings.copyWith(iranMarketsEnabledForNonPersian: enabled));
    syncMarketEventsPreferencesToServer();
  }

  /// Syncs current market event radar & Iran markets visibility flags to the backend profile.
  void syncMarketEventsPreferencesToServer() {
    final email = _settings.userEmail;
    final targetUid = (email != null && email.trim().isNotEmpty) ? email.trim() : 'user_default';
    ServerAlertService.saveUserTelegramStatus(
      userId: targetUid,
      chatId: _settings.telegramChatId,
      isConnected: _settings.telegramAlertsEnabled && (_settings.telegramChatId?.isNotEmpty ?? false),
      language: _settings.language,
      eventsNotificationEnabled: _settings.eventsNotificationEnabled,
      eventsTelegramEnabled: _settings.eventsTelegramEnabled,
      eventsCryptoEnabled: _settings.eventsCryptoEnabled,
      eventsMacroEnabled: _settings.eventsMacroEnabled,
      eventsEnergyEnabled: _settings.eventsEnergyEnabled,
      eventsStocksEnabled: _settings.eventsStocksEnabled,
      eventsIranEnabled: _settings.eventsIranEnabled,
      iranMarketsEnabled: _settings.showIranMarkets,
    );
  }

  Future<void> toggleSound(bool val) async {
    await update(_settings.copyWith(soundEnabled: val));
  }

  Future<void> toggleVibration(bool val) async {
    await update(_settings.copyWith(vibrationEnabled: val));
  }

  Future<void> toggleTts(bool val) async {
    await update(_settings.copyWith(ttsEnabled: val));
  }

  Future<void> setSoundName(String soundId) async {
    await update(_settings.copyWith(soundName: soundId));
  }

  Future<void> setAlarmVolume(double volume) async {
    await update(_settings.copyWith(alarmVolume: volume));
  }

  Future<void> setTtsVoiceLanguage(String voiceLang) async {
    await update(_settings.copyWith(ttsVoiceLanguage: voiceLang));
  }

  Future<void> completeLanguageSetup() async {
    await update(_settings.copyWith(hasCompletedLanguageSetup: true));
  }

  Future<void> setTelegramChatId(String? chatId) async {
    final cleanId = (chatId != null && chatId.trim().isNotEmpty) ? chatId.trim() : null;
    await update(_settings.copyWith(
      telegramChatId: cleanId,
      telegramAlertsEnabled: cleanId != null,
    ));

    // Automatically sync Telegram connection state to cloud
    final email = _settings.userEmail;
    final targetUid = (email != null && email.trim().isNotEmpty) ? email.trim() : 'user_default';
    ServerAlertService.saveUserTelegramStatus(
      userId: targetUid,
      chatId: cleanId,
      isConnected: cleanId != null,
    );
    if (targetUid != 'user_default') {
      ServerAlertService.saveUserTelegramStatus(
        userId: 'user_default',
        chatId: cleanId,
        isConnected: cleanId != null,
      );
    }
  }

  Future<void> toggleTelegramAlerts(bool enabled) async {
    await update(_settings.copyWith(telegramAlertsEnabled: enabled));
    final cleanId = _settings.telegramChatId;
    final email = _settings.userEmail;
    final targetUid = (email != null && email.trim().isNotEmpty) ? email.trim() : 'user_default';
    if (cleanId != null && cleanId.trim().isNotEmpty) {
      ServerAlertService.saveUserTelegramStatus(
        userId: targetUid,
        chatId: cleanId,
        isConnected: enabled,
      );
      if (targetUid != 'user_default') {
        ServerAlertService.saveUserTelegramStatus(
          userId: 'user_default',
          chatId: cleanId,
          isConnected: enabled,
        );
      }
    }
  }

  Future<void> setPremium(bool isPremium) async {
    await update(_settings.copyWith(
      isPremium: isPremium,
      subscriptionTier: isPremium ? SubscriptionTier.premium : SubscriptionTier.free,
      subscriptionExpiresAtUtc: isPremium ? _settings.subscriptionExpiresAtUtc : null,
    ));
  }

  /// Persists the user's subscription tier, expiry timestamp, and store channel.
  Future<void> setSubscriptionTier(
    SubscriptionTier tier, {
    DateTime? expiresAtUtc,
    StoreChannel? storeChannel,
  }) async {
    await update(_settings.copyWith(
      subscriptionTier: tier,
      isPremium: tier != SubscriptionTier.free,
      subscriptionExpiresAtUtc:
          tier == SubscriptionTier.free ? null : expiresAtUtc?.toUtc(),
      subscriptionStoreChannel: storeChannel ?? _settings.subscriptionStoreChannel,
    ));
  }

  Future<void> signInWithGoogle({
    required String email,
    required String displayName,
    String? photoUrl,
  }) async {
    await update(_settings.copyWith(
      accountType: 'google',
      userEmail: email,
      userDisplayName: displayName,
      userPhotoUrl: photoUrl,
      isPremium: true, // Google sign-in unlocks Premium perks!
    ));
  }

  Future<void> signOut() async {
    await update(_settings.copyWith(
      accountType: 'guest',
      userEmail: null,
      userDisplayName: null,
      userPhotoUrl: null,
      isPremium: false,
      subscriptionTier: SubscriptionTier.free,
      subscriptionExpiresAtUtc: null,
      telegramChatId: null,
      telegramAlertsEnabled: false,
    ));
  }
}
