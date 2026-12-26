import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/native_widget_sync_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/utils/format_utils.dart';
import '../../market_events/services/market_events_service.dart';
import '../../notifications/background/background_service_manager.dart';
import '../models/app_settings.dart';
import '../utils/quiet_hours.dart';
import '../../subscription/models/subscription_tier.dart';
import '../../subscription/services/subscription_policy.dart';

/// Local-First Persistent Settings Service.
/// Stores user preferences in `<storageDirectoryPath>/settings.json`.
class SettingsService extends ChangeNotifier {
  final String _storageDirectoryPath;
  AppSettings _settings = const AppSettings();

  SettingsService(this._storageDirectoryPath);

  static Future<int> Function(String langCode, {bool syncToServer})? _rulesLanguageUpdater;

  /// Registers a callback (typically wired to JsonAlertRuleRepository.updateAllRulesLanguage)
  /// so changing the app language also updates all local alert rules.
  static void registerRulesLanguageUpdater(
    Future<int> Function(String langCode, {bool syncToServer}) updater,
  ) {
    _rulesLanguageUpdater = updater;
  }

  AppSettings get settings => _settings;

  File get _file => File('$_storageDirectoryPath/settings.json');

  Future<void> load() async {
    try {
      final file = _file;
      if (file.existsSync()) {
        final content = file.readAsStringSync();
        if (content.trim().isNotEmpty) {
          final decoded = jsonDecode(content) as Map<String, dynamic>;
          _settings = AppSettings.fromJson(decoded);
          FormatUtils.configurePriceDigits(
            lang: _settings.language,
            enabled: _settings.persianPriceDigits,
          );
          notifyListeners();
          NativeWidgetSyncService.setCachedEventPrefs(_settings);
          NativeWidgetSyncService.syncThemeAndPlan(
            palette: _settings.themePalette,
            tier: _settings.effectiveSubscriptionTier,
            persianDigits: _settings.usePersianPriceDigits,
            calendarPref: _settings.notificationCalendar,
            hijriOffsetDays: _settings.hijriOffsetDays,
            showSecondaryCalendars: _settings.showSecondaryCalendarsInWidget,
            showDateTime: _settings.showDateTimeInWidget,
            lang: _settings.language,
          );
          BackgroundServiceManager.updateWidgetTheme(
            isDark: NativeWidgetSyncService.isDarkPalette(_settings.themePalette),
            widgetLocked: NativeWidgetSyncService.isWidgetLockedForTier(
              _settings.effectiveSubscriptionTier,
            ),
            persianDigits: _settings.usePersianPriceDigits,
            calendarPref: _settings.notificationCalendar,
            hijriOffsetDays: _settings.hijriOffsetDays,
            showSecondaryCalendars: _settings.showSecondaryCalendarsInWidget,
            showDateTime: _settings.showDateTimeInWidget,
            lang: _settings.language,
            isSilentMode: isSilentNow(_settings, DateTime.now()),
          );
          return;
        }
      }
    } catch (e) {
      debugPrint('Failed to load settings.json: $e');
    }
    _settings = const AppSettings();
    FormatUtils.configurePriceDigits(
      lang: _settings.language,
      enabled: _settings.persianPriceDigits,
    );
    notifyListeners();
    NativeWidgetSyncService.setCachedEventPrefs(_settings);
    NativeWidgetSyncService.setCachedDarkTheme(
      NativeWidgetSyncService.isDarkPalette(_settings.themePalette),
    );
    NativeWidgetSyncService.setCachedWidgetLocked(
      NativeWidgetSyncService.isWidgetLockedForTier(
        _settings.effectiveSubscriptionTier,
      ),
    );
    NativeWidgetSyncService.setCachedPersianPriceDigits(
      _settings.usePersianPriceDigits,
    );
    NativeWidgetSyncService.setCachedCalendarPref(
      _settings.notificationCalendar,
      _settings.hijriOffsetDays,
      showSecondaryCalendars: _settings.showSecondaryCalendarsInWidget,
      showDateTime: _settings.showDateTimeInWidget,
      lang: _settings.language,
    );
  }

  Future<void> update(AppSettings newSettings) async {
    final themeChanged = _settings.themePalette != newSettings.themePalette;
    final tierChanged = _settings.effectiveSubscriptionTier !=
        newSettings.effectiveSubscriptionTier;
    final digitsChanged =
        _settings.usePersianPriceDigits != newSettings.usePersianPriceDigits;
    final calendarChanged =
        _settings.notificationCalendar != newSettings.notificationCalendar ||
            _settings.hijriOffsetDays != newSettings.hijriOffsetDays ||
            _settings.showSecondaryCalendarsInWidget !=
                newSettings.showSecondaryCalendarsInWidget ||
            _settings.showDateTimeInWidget != newSettings.showDateTimeInWidget ||
            _settings.language != newSettings.language;
    final silentChanged =
        _settings.silentModeUntilUtc != newSettings.silentModeUntilUtc ||
            _settings.quietHoursEnabled != newSettings.quietHoursEnabled ||
            _settings.quietStartMinutes != newSettings.quietStartMinutes ||
            _settings.quietEndMinutes != newSettings.quietEndMinutes ||
            _settings.quietDaysMask != newSettings.quietDaysMask;
    final eventsChanged =
        _settings.showMarketEventsBanner != newSettings.showMarketEventsBanner ||
            _settings.eventsCryptoEnabled != newSettings.eventsCryptoEnabled ||
            _settings.eventsMacroEnabled != newSettings.eventsMacroEnabled ||
            _settings.eventsEnergyEnabled != newSettings.eventsEnergyEnabled ||
            _settings.eventsStocksEnabled != newSettings.eventsStocksEnabled ||
            _settings.eventsIranEnabled != newSettings.eventsIranEnabled ||
            _settings.iranMarketsEnabledForNonPersian !=
                newSettings.iranMarketsEnabledForNonPersian;
    _settings = newSettings;
    NativeWidgetSyncService.setCachedEventPrefs(_settings);
    FormatUtils.configurePriceDigits(
      lang: _settings.language,
      enabled: _settings.persianPriceDigits,
    );
    notifyListeners();
    if (themeChanged || tierChanged || digitsChanged || calendarChanged || silentChanged) {
      final isDark =
          NativeWidgetSyncService.isDarkPalette(_settings.themePalette);
      final isLocked = NativeWidgetSyncService.isWidgetLockedForTier(
        _settings.effectiveSubscriptionTier,
      );
      final usePersianDigits = _settings.usePersianPriceDigits;
      if (themeChanged || calendarChanged) {
        NativeWidgetSyncService.syncThemeAndPlan(
          palette: _settings.themePalette,
          tier: _settings.effectiveSubscriptionTier,
          persianDigits: usePersianDigits,
          calendarPref: _settings.notificationCalendar,
          hijriOffsetDays: _settings.hijriOffsetDays,
          showSecondaryCalendars: _settings.showSecondaryCalendarsInWidget,
          showDateTime: _settings.showDateTimeInWidget,
          lang: _settings.language,
        );
      } else if (tierChanged) {
        NativeWidgetSyncService.syncPlan(_settings.effectiveSubscriptionTier);
        if (digitsChanged) {
          NativeWidgetSyncService.syncPersianDigits(usePersianDigits);
        }
      } else if (digitsChanged) {
        NativeWidgetSyncService.syncPersianDigits(usePersianDigits);
      }
      BackgroundServiceManager.updateWidgetTheme(
        isDark: isDark,
        widgetLocked: isLocked,
        persianDigits: usePersianDigits,
        calendarPref: _settings.notificationCalendar,
        hijriOffsetDays: _settings.hijriOffsetDays,
        showSecondaryCalendars: _settings.showSecondaryCalendarsInWidget,
        showDateTime: _settings.showDateTimeInWidget,
        lang: _settings.language,
        isSilentMode: isSilentNow(_settings, DateTime.now()),
      );
    } else if (eventsChanged) {
      NativeWidgetSyncService.syncUpcomingEvents(settings: _settings);
    }
    if (_storageDirectoryPath.isEmpty) return;
    try {
      _file.writeAsStringSync(jsonEncode(_settings.toJson()), flush: true);
    } catch (e) {
      debugPrint('Failed to save settings.json: $e');
    }
  }

  Future<void> updateSettings(AppSettings newSettings) => update(newSettings);

  Future<void> setPalette(AppThemePalette palette) async {
    await update(_settings.copyWith(themePalette: palette));
  }

  Future<void> setLanguage(String langCode) async {
    final cleanLang = langCode.trim().toLowerCase();
    await update(_settings.copyWith(language: cleanLang));
    MarketEventsService.instance.ensureFreshForLanguage(
      cleanLang,
      includeIran: _settings.showIranMarkets,
    );
    await syncLanguageToServer(langOverride: cleanLang);
    final updater = _rulesLanguageUpdater;
    if (updater != null) {
      await updater(cleanLang, syncToServer: true);
    }
  }

  /// Syncs the active app language to the backend Telegram/user profile
  /// (and keeps local rule languages aligned) so server notifications never
  /// revert to a previous language.
  Future<void> syncLanguageToServer({String? langOverride}) async {
    final cleanLang = (langOverride ?? _settings.language).trim().toLowerCase();
    if (cleanLang.isEmpty) return;
    final targetUid = _resolvedCloudUserId;
    final hasTelegram = _settings.telegramAlertsEnabled &&
        (_settings.telegramChatId?.isNotEmpty ?? false);
    await ServerAlertService.saveUserTelegramStatus(
      userId: targetUid,
      chatId: _settings.telegramChatId,
      isConnected: hasTelegram,
      language: cleanLang,
    );
    if (targetUid != 'user_default') {
      await ServerAlertService.saveUserTelegramStatus(
        userId: 'user_default',
        chatId: _settings.telegramChatId,
        isConnected: hasTelegram,
        language: cleanLang,
      );
    }
  }

  /// Calendar of the permanent notification title: 'auto' | 'jalali' | 'gregorian' | 'hijri'.
  Future<void> setNotificationCalendar(String pref) async {
    await update(_settings.copyWith(notificationCalendar: pref));
  }

  /// Hijri day adjustment, clamped to -1..+1.
  Future<void> setHijriOffsetDays(int days) async {
    await update(_settings.copyWith(hijriOffsetDays: days.clamp(-1, 1).toInt()));
  }

  /// Toggles displaying the other two calendars below the primary date in the Clock & Date widget.
  Future<void> setShowSecondaryCalendarsInWidget(bool enabled) async {
    await update(_settings.copyWith(showSecondaryCalendarsInWidget: enabled));
  }

  /// Toggles displaying the Clock & Date header card in the home screen widget.
  /// When disabled, the widget hides the header with reserved space so row heights stay identical.
  Future<void> setShowDateTimeInWidget(bool enabled) async {
    await update(_settings.copyWith(showDateTimeInWidget: enabled));
  }

  /// Toggles visibility of Iran Markets (Tehran Bourse + Gold/Coins/FX + Iran Events) for non-Persian languages.
  Future<void> setIranMarketsEnabledForNonPersian(bool enabled) async {
    await update(_settings.copyWith(iranMarketsEnabledForNonPersian: enabled));
    syncMarketEventsPreferencesToServer();
  }

  /// Toggles Persian digits (۰–۹) for displayed prices and percentages when app language is Persian ('fa').
  Future<void> setPersianPriceDigits(bool enabled) async {
    await update(settings.copyWith(persianPriceDigits: enabled));
  }

  /// Enables local-only Silent Mode for [hours] (clamped 1..12h). Zero server calls.
  Future<void> enableSilentMode({
    required int hours,
    DateTime? nowUtc,
  }) async {
    final clampedHours = hours.clamp(1, 12).toInt();
    final baseUtc = (nowUtc ?? DateTime.now()).toUtc();
    await update(
      settings.copyWith(
        silentModeUntilUtc: baseUtc.add(Duration(hours: clampedHours)),
      ),
    );
  }

  /// Immediately turns off local Silent Mode. Zero server calls.
  Future<void> disableSilentMode() async {
    await update(settings.copyWith(silentModeUntilUtc: null));
  }

  /// Enables or disables local scheduled Quiet Hours. Zero server calls.
  Future<void> setQuietHoursEnabled(bool enabled) async {
    await update(settings.copyWith(quietHoursEnabled: enabled));
  }

  /// Updates scheduled Quiet Hours start minute (0..1439). Zero server calls.
  Future<void> setQuietStartMinutes(int minutes) async {
    await update(
      settings.copyWith(quietStartMinutes: minutes.clamp(0, 1439).toInt()),
    );
  }

  /// Updates scheduled Quiet Hours end minute (0..1439). Zero server calls.
  Future<void> setQuietEndMinutes(int minutes) async {
    await update(
      settings.copyWith(quietEndMinutes: minutes.clamp(0, 1439).toInt()),
    );
  }

  /// Updates the 7-bit weekday mask for scheduled Quiet Hours. Zero server calls.
  Future<void> setQuietDaysMask(int mask) async {
    await update(settings.copyWith(quietDaysMask: mask & kQuietDaysAllMask));
  }

  /// Toggles a single weekday (1=Mon..7=Sun) in scheduled Quiet Hours. Zero server calls.
  Future<void> toggleQuietDay(int weekday) async {
    await update(
      settings.copyWith(
        quietDaysMask: toggleQuietDayBit(settings.quietDaysMask, weekday),
      ),
    );
  }

  String get _resolvedCloudUserId {
    if (AuthService.instance.isSignedIn) {
      final acct = AuthService.instance.acctId?.trim();
      if (acct != null && acct.isNotEmpty) return acct;
    }
    return 'user_default';
  }

  /// Syncs current market event radar & Iran markets visibility flags to the backend profile.
  void syncMarketEventsPreferencesToServer() {
    final targetUid = _resolvedCloudUserId;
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

  Future<void> setSoundName(String soundId, {String? displayName}) async {
    await update(_settings.copyWith(
      soundName: soundId,
      soundDisplayName: displayName,
      soundUpName: soundId,
      soundUpDisplayName: displayName,
      soundDownName: soundId,
      soundDownDisplayName: displayName,
    ));
  }

  Future<void> setTrendSound({
    required bool isUpward,
    required String soundId,
    String? displayName,
  }) async {
    if (isUpward) {
      await update(_settings.copyWith(
        soundUpName: soundId,
        soundUpDisplayName: displayName,
      ));
    } else {
      await update(_settings.copyWith(
        soundDownName: soundId,
        soundDownDisplayName: displayName,
        soundName: soundId,
        soundDisplayName: displayName,
      ));
    }
  }

  Future<bool> addCustomSound(
    CustomAlarmSound sound, {
    int maxCount = 5,
    bool? applyToUpward,
  }) async {
    final existing = List<CustomAlarmSound>.from(_settings.customSounds);
    final idx = existing.indexWhere((c) => c.id == sound.id || c.path == sound.path);
    if (idx >= 0) {
      existing[idx] = sound;
    } else {
      if (existing.length >= maxCount) return false;
      existing.add(sound);
    }
    if (applyToUpward == true) {
      await update(_settings.copyWith(
        customSounds: existing,
        soundUpName: sound.id,
        soundUpDisplayName: sound.name,
      ));
    } else if (applyToUpward == false) {
      await update(_settings.copyWith(
        customSounds: existing,
        soundDownName: sound.id,
        soundDownDisplayName: sound.name,
        soundName: sound.id,
        soundDisplayName: sound.name,
      ));
    } else {
      await update(_settings.copyWith(
        customSounds: existing,
        soundName: sound.id,
        soundDisplayName: sound.name,
        soundUpName: sound.id,
        soundUpDisplayName: sound.name,
        soundDownName: sound.id,
        soundDownDisplayName: sound.name,
      ));
    }
    return true;
  }

  Future<void> renameCustomSound(String soundId, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    final updated = _settings.customSounds
        .map((c) => c.id == soundId ? c.copyWith(name: clean) : c)
        .toList(growable: false);
    await update(_settings.copyWith(
      customSounds: updated,
      soundDisplayName:
          _settings.soundName == soundId ? clean : _settings.soundDisplayName,
      soundUpDisplayName:
          _settings.soundUpName == soundId ? clean : _settings.soundUpDisplayName,
      soundDownDisplayName:
          _settings.soundDownName == soundId ? clean : _settings.soundDownDisplayName,
    ));
  }

  Future<void> removeCustomSound(String soundId) async {
    final updated = _settings.customSounds
        .where((c) => c.id != soundId)
        .toList(growable: false);
    final isCurrentLegacy = _settings.soundName == soundId;
    final isCurrentUp = _settings.soundUpName == soundId;
    final isCurrentDown = _settings.soundDownName == soundId;
    await update(_settings.copyWith(
      customSounds: updated,
      soundName: isCurrentLegacy ? 'alarm_siren' : _settings.soundName,
      soundDisplayName: isCurrentLegacy ? null : _settings.soundDisplayName,
      soundUpName: isCurrentUp ? 'bullish_rise' : _settings.soundUpName,
      soundUpDisplayName: isCurrentUp ? null : _settings.soundUpDisplayName,
      soundDownName: isCurrentDown ? 'alarm_siren' : _settings.soundDownName,
      soundDownDisplayName: isCurrentDown ? null : _settings.soundDownDisplayName,
    ));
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
    final targetUid = _resolvedCloudUserId;
    ServerAlertService.saveUserTelegramStatus(
      userId: targetUid,
      chatId: cleanId,
      isConnected: cleanId != null,
      language: _settings.language,
    );
    if (targetUid != 'user_default') {
      ServerAlertService.saveUserTelegramStatus(
        userId: 'user_default',
        chatId: cleanId,
        isConnected: cleanId != null,
        language: _settings.language,
      );
    }
  }

  Future<void> toggleTelegramAlerts(bool enabled) async {
    await update(_settings.copyWith(telegramAlertsEnabled: enabled));
    final cleanId = _settings.telegramChatId;
    final targetUid = _resolvedCloudUserId;
    if (cleanId != null && cleanId.trim().isNotEmpty) {
      ServerAlertService.saveUserTelegramStatus(
        userId: targetUid,
        chatId: cleanId,
        isConnected: enabled,
        language: _settings.language,
      );
      if (targetUid != 'user_default') {
        ServerAlertService.saveUserTelegramStatus(
          userId: 'user_default',
          chatId: cleanId,
          isConnected: enabled,
          language: _settings.language,
        );
      }
    }
  }

  /// Returns true when the current plan allows Telegram bot alert delivery.
  bool isTelegramAlertsEntitled({
    AuthState? authState,
    bool? enforceOverride,
  }) {
    return SubscriptionPolicy.checkTelegram(
      tier: _settings.effectiveSubscriptionTier,
      authState: authState,
      enforceOverride: enforceOverride,
    ).allowed;
  }

  /// Syncs Telegram bot alert delivery right after Telegram sign-in / link,
  /// gating activation strictly behind the user's subscription entitlements.
  Future<void> syncTelegramAlertsFromAuth({
    String? chatId,
    required bool alertsEnabled,
    AuthState? authState,
    SubscriptionTier? tierOverride,
    bool? enforceOverride,
  }) async {
    final resolvedTier = tierOverride ?? _settings.effectiveSubscriptionTier;
    final allowed = SubscriptionPolicy.checkTelegram(
      tier: resolvedTier,
      authState: authState,
      enforceOverride: enforceOverride,
    ).allowed;

    if (!allowed) {
      if (_settings.telegramAlertsEnabled || (_settings.telegramChatId?.isNotEmpty ?? false)) {
        await update(_settings.copyWith(
          telegramChatId: null,
          telegramAlertsEnabled: false,
        ));
      }
      return;
    }

    final cleanId = chatId?.trim();
    if (cleanId != null && cleanId.isNotEmpty) {
      await update(_settings.copyWith(
        telegramChatId: cleanId,
        telegramAlertsEnabled: alertsEnabled,
      ));
    }
  }

  Future<void> setPremium(bool isPremium) async {
    final nextTier = isPremium ? SubscriptionTier.premium : SubscriptionTier.free;
    final allowsTelegram = SubscriptionPolicy.checkTelegram(tier: nextTier).allowed;
    final nextSettings = _settings.copyWith(
      isPremium: isPremium,
      subscriptionTier: nextTier,
      subscriptionExpiresAtUtc: isPremium ? _settings.subscriptionExpiresAtUtc : null,
      telegramChatId: allowsTelegram ? _settings.telegramChatId : null,
      telegramAlertsEnabled: allowsTelegram ? _settings.telegramAlertsEnabled : false,
    );
    await update(nextSettings);
    if (!allowsTelegram) {
      ServerAlertService.saveUserTelegramStatus(
        userId: _resolvedCloudUserId,
        chatId: '',
        isConnected: false,
      );
    }
  }

  /// Persists the user's subscription tier, expiry timestamp, and store channel.
  Future<void> setSubscriptionTier(
    SubscriptionTier tier, {
    DateTime? expiresAtUtc,
    StoreChannel? storeChannel,
  }) async {
    final nextSettings = _settings.copyWith(
      subscriptionTier: tier,
      isPremium: tier != SubscriptionTier.free,
      subscriptionExpiresAtUtc:
          tier == SubscriptionTier.free ? null : expiresAtUtc?.toUtc(),
      subscriptionStoreChannel: storeChannel ?? _settings.subscriptionStoreChannel,
    );
    final allowsTelegram = SubscriptionPolicy.checkTelegram(
      tier: nextSettings.effectiveSubscriptionTier,
    ).allowed;
    await update(
      allowsTelegram
          ? nextSettings
          : nextSettings.copyWith(
              telegramChatId: null,
              telegramAlertsEnabled: false,
            ),
    );
    if (!allowsTelegram) {
      ServerAlertService.saveUserTelegramStatus(
        userId: _resolvedCloudUserId,
        chatId: '',
        isConnected: false,
      );
    }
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

  /// Persists the user's "Not now" dismissal of the first-alert sign-in sheet (AC6a).
  Future<void> markSignInPromptDismissed({
    required int totalAlertCount,
    DateTime? nowUtc,
  }) async {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final current = settings;
    final prevCount = current.signInPromptDismissCount > 0
        ? current.signInPromptDismissCount
        : (current.signInPromptDismissedAtUtc != null ? 1 : 0);
    await updateSettings(
      current.copyWith(
        signInPromptDismissedAtUtc: now,
        signInPromptDismissCount: prevCount + 1,
        signInPromptDismissedAtAlertCount:
            totalAlertCount < 0 ? 0 : totalAlertCount,
      ),
    );
  }

  /// Marks a server-driven announcement ID as dismissed so the card stays hidden
  /// until the server publishes an announcement with a new ID.
  Future<void> dismissAnnouncement(String id) async {
    final clean = id.trim();
    if (clean.isEmpty || clean.length > 64) return;
    final current = settings.dismissedAnnouncementIds;
    if (current.contains(clean)) return;
    final updated = <String>[...current, clean];
    const maxIds = 50;
    final capped = updated.length > maxIds
        ? updated.sublist(updated.length - maxIds)
        : updated;
    await update(_settings.copyWith(dismissedAnnouncementIds: List.unmodifiable(capped)));
  }

  /// Marks an optional app update build number's Watchlist banner as dismissed.
  /// Keeps the highest dismissed build so a newer release re-shows the banner.
  Future<void> dismissUpdateBanner(int buildNumber) async {
    if (buildNumber <= 0 || buildNumber <= settings.dismissedUpdateBuild) return;
    await update(_settings.copyWith(dismissedUpdateBuild: buildNumber));
  }

  /// Phase D2: Wipes `settings.json` and resets all in-memory settings to factory
  /// defaults (`hasCompletedLanguageSetup: false`), returning the user to first-launch onboarding.
  Future<void> resetToFactoryDefaults() async {
    if (_storageDirectoryPath.isNotEmpty) {
      try {
        final f = _file;
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }
    await update(const AppSettings(hasCompletedLanguageSetup: false));
  }
}
