import 'package:flutter/material.dart';
import '../../../core/config.dart';
import '../../subscription/models/subscription_tier.dart';
import '../utils/quiet_hours.dart';

enum AppThemePalette {
  darkGreen,
  lightGreen,
  darkOrange,
  lightOrange,
  darkPurpleBlue,
  lightPurpleBlue,
  darkGold,
  lightGold,
  darkSapphire,
  lightSapphire,
}

class CustomAlarmSound {
  final String id;
  final String name;
  final String path;
  final int sizeBytes;

  const CustomAlarmSound({
    required this.id,
    required this.name,
    required this.path,
    this.sizeBytes = 0,
  });

  CustomAlarmSound copyWith({
    String? id,
    String? name,
    String? path,
    int? sizeBytes,
  }) {
    return CustomAlarmSound(
      id: id ?? this.id,
      name: name ?? this.name,
      path: path ?? this.path,
      sizeBytes: sizeBytes ?? this.sizeBytes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'sizeBytes': sizeBytes,
      };

  factory CustomAlarmSound.fromJson(Map<String, dynamic> json) {
    final path = (json['path'] as String?)?.trim() ?? '';
    final id = (json['id'] as String?)?.trim() ?? 'custom:$path';
    final name = (json['name'] as String?)?.trim() ?? 'Custom Alarm';
    final sizeBytes = (json['sizeBytes'] as num?)?.toInt() ?? 0;
    return CustomAlarmSound(
      id: id,
      name: name.isEmpty ? 'Custom Alarm' : name,
      path: path,
      sizeBytes: sizeBytes < 0 ? 0 : sizeBytes,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomAlarmSound &&
          id == other.id &&
          name == other.name &&
          path == other.path &&
          sizeBytes == other.sizeBytes;

  @override
  int get hashCode => Object.hash(id, name, path, sizeBytes);
}

class AppSettings {
  final AppThemePalette themePalette;
  final String language;
  final String ttsVoiceLanguage;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final bool ttsEnabled;
  final String soundName;
  final String? soundDisplayName;
  final String soundUpName;
  final String? soundUpDisplayName;
  final String soundDownName;
  final String? soundDownDisplayName;
  final List<CustomAlarmSound> customSounds;
  final double alarmVolume;
  final int alarmDurationSec;
  final bool hasCompletedLanguageSetup;
  final String? userEmail;
  final String? userDisplayName;
  final String? userPhotoUrl;
  final bool isPremium;
  final SubscriptionTier subscriptionTier;
  final DateTime? subscriptionExpiresAtUtc;
  final StoreChannel subscriptionStoreChannel;
  final String accountType; // 'guest' | 'google'
  final String? telegramChatId;
  final bool telegramAlertsEnabled;
  final bool showMarketEventsBanner;
  final bool eventsNotificationEnabled;
  final bool eventsTelegramEnabled;
  final bool eventsCryptoEnabled;
  final bool eventsMacroEnabled;
  final bool eventsEnergyEnabled;
  final bool eventsStocksEnabled;
  final bool eventsIranEnabled;
  /// Calendar shown in the permanent notification title:
  /// 'auto' (follows app language until the user chooses) | 'jalali' | 'gregorian' | 'hijri'.
  final String notificationCalendar;
  /// Day adjustment (-1, 0, +1) for the Hijri date (moon-sighting differences).
  final int hijriOffsetDays;
  /// Whether the Date & Ticker home widget displays the other two calendars
  /// in smaller, lighter typography below the primary selected calendar.
  final bool showSecondaryCalendarsInWidget;
  final bool showDateTimeInWidget;
  /// Opt-in flag to show Iran Markets (Iran Bourse + Gold/Coins/FX) when app language is not Persian ('fa').
  /// For Persian ('fa'), Iran Markets are always enabled via [showIranMarkets].
  final bool iranMarketsEnabledForNonPersian;
  /// Whether displayed prices and percentages should use Persian digits (۰–۹) when language is Persian ('fa').
  /// Never affects ticker symbols, exchange names, or numeric text inputs.
  final bool persianPriceDigits;
  /// Local-only UTC timestamp until which all incoming alerts are muted
  /// (notifications appear silently without sound, vibration, TTS voice, or flash).
  /// Null or past timestamps mean Silent Mode is inactive. Zero server load.
  final DateTime? silentModeUntilUtc;

  /// Scheduled local-only quiet hours (Phase 40 / B1).
  /// Evaluated against device local wall clock; zero server involvement.
  final bool quietHoursEnabled;
  final int quietStartMinutes;
  final int quietEndMinutes;
  final int quietDaysMask;

  /// First-alert guest sign-in prompt dismissal tracking (AC6a).
  final DateTime? signInPromptDismissedAtUtc;
  final int signInPromptDismissCount;
  final int signInPromptDismissedAtAlertCount;

  /// IDs of server-driven announcements explicitly dismissed by the user.
  /// Capped to the most recent 50 IDs in `settings.json`.
  final List<String> dismissedAnnouncementIds;

  /// Highest app update build number whose dismissible Watchlist banner was
  /// explicitly closed by the user. A newer server build re-shows the banner.
  final int dismissedUpdateBuild;

  const AppSettings({
    this.themePalette = AppThemePalette.lightPurpleBlue,
    this.language = 'en',
    this.ttsVoiceLanguage = 'app_default',
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.ttsEnabled = true,
    this.soundName = 'alarm_siren',
    this.soundDisplayName,
    this.soundUpName = 'bullish_rise',
    this.soundUpDisplayName,
    this.soundDownName = 'alarm_siren',
    this.soundDownDisplayName,
    this.customSounds = const [],
    this.alarmVolume = 1.0,
    this.alarmDurationSec = 5,
    this.hasCompletedLanguageSetup = false,
    this.userEmail,
    this.userDisplayName,
    this.userPhotoUrl,
    this.isPremium = false,
    this.subscriptionTier = SubscriptionTier.free,
    this.subscriptionExpiresAtUtc,
    this.subscriptionStoreChannel = StoreChannel.direct,
    this.accountType = 'guest',
    this.telegramChatId,
    this.telegramAlertsEnabled = false,
    this.showMarketEventsBanner = true,
    this.eventsNotificationEnabled = true,
    this.eventsTelegramEnabled = false,
    this.eventsCryptoEnabled = true,
    this.eventsMacroEnabled = true,
    this.eventsEnergyEnabled = true,
    this.eventsStocksEnabled = true,
    this.eventsIranEnabled = true,
    this.notificationCalendar = 'auto',
    this.hijriOffsetDays = 0,
    this.showSecondaryCalendarsInWidget = true,
    this.showDateTimeInWidget = true,
    this.iranMarketsEnabledForNonPersian = false,
    this.persianPriceDigits = true,
    this.silentModeUntilUtc,
    this.quietHoursEnabled = false,
    this.quietStartMinutes = kDefaultQuietStartMinutes,
    this.quietEndMinutes = kDefaultQuietEndMinutes,
    this.quietDaysMask = kQuietDaysAllMask,
    this.signInPromptDismissedAtUtc,
    this.signInPromptDismissCount = 0,
    this.signInPromptDismissedAtAlertCount = 0,
    this.dismissedAnnouncementIds = const [],
    this.dismissedUpdateBuild = 0,
  });

  /// Helper whether user is logged in with Google
  bool get isSignedInWithGoogle => accountType == 'google' && userEmail != null && userEmail!.isNotEmpty;

  /// Helper whether Telegram bot integration is active
  bool get isTelegramConnected {
    final raw = telegramChatId?.trim();
    if (raw == null || raw.isEmpty) return false;
    final lower = raw.toLowerCase();
    return lower != AppConfig.telegramBotUsername.toLowerCase() &&
        lower != AppConfig.telegramBotDomain.toLowerCase();
  }

  /// Iran Markets (Iran Bourse + Iran Gold/Coins/FX) are always visible in Persian ('fa')
  /// and opt-in via Settings for all other languages.
  bool get showIranMarkets => language == 'fa' || iranMarketsEnabledForNonPersian;

  /// Iran economic & political events are strictly gated behind [showIranMarkets]
  /// and the user's radar category toggle [eventsIranEnabled].
  bool get showIranEvents => showIranMarkets && eventsIranEnabled;

  /// Whether displayed prices and percentages should render with Persian digits (۰–۹).
  /// Active only when app language is Persian ('fa') and [persianPriceDigits] is enabled.
  bool get usePersianPriceDigits => language == 'fa' && persianPriceDigits;

  /// Whether local Silent Mode is active at [utcNow].
  bool isSilentModeActiveAt(DateTime utcNow) {
    final until = silentModeUntilUtc;
    if (until == null) return false;
    return utcNow.toUtc().isBefore(until.toUtc());
  }

  /// Whether local Silent Mode is currently active.
  bool get isSilentModeActive => isSilentModeActiveAt(DateTime.now().toUtc());

  /// Remaining silent mode duration at [utcNow], or null when inactive/expired.
  Duration? silentModeRemainingAt(DateTime utcNow) {
    final until = silentModeUntilUtc;
    if (until == null) return null;
    final diff = until.toUtc().difference(utcNow.toUtc());
    return diff > Duration.zero ? diff : null;
  }

  /// Cross-isolate check on raw decoded `settings.json` map (used by NotificationService).
  static bool isSilentUntilMapActive(
    Map<String, dynamic> masterJson, {
    DateTime? nowUtc,
  }) {
    final raw = masterJson['silentModeUntilUtc'];
    if (raw is! String || raw.trim().isEmpty) return false;
    final parsed = DateTime.tryParse(raw.trim())?.toUtc();
    if (parsed == null) return false;
    final ref = (nowUtc ?? DateTime.now()).toUtc();
    return ref.isBefore(parsed);
  }

  /// Resolves effective TTS voice language code ('fa', 'en', 'ar', etc.)
  String get effectiveTtsLanguage =>
      ttsVoiceLanguage == 'app_default' ? language : ttsVoiceLanguage;

  /// Resolves the global alarm sound ID for the given price trend direction.
  /// Neutral / non-directional alerts (`isUpward == null`) default to the positive trend sound.
  String resolveTrendSound({bool? isUpward}) {
    final candidate = (isUpward ?? true) ? soundUpName : soundDownName;
    final clean = candidate.trim();
    if (clean.isNotEmpty) return clean;
    return (isUpward ?? true) ? 'bullish_rise' : 'alarm_siren';
  }

  /// Resolves the saved display name (if any) for the given trend sound.
  String? resolveTrendSoundDisplayName({bool? isUpward}) =>
      (isUpward ?? true) ? soundUpDisplayName : soundDownDisplayName;

  /// Store-agnostic snapshot of the persisted subscription state.
  SubscriptionSnapshot get subscriptionSnapshot {
    final raw = (subscriptionTier == SubscriptionTier.free && isPremium)
        ? SubscriptionTier.premium
        : subscriptionTier;
    return SubscriptionSnapshot(
      rawTier: raw,
      expiresAtUtc: subscriptionExpiresAtUtc,
      storeChannel: subscriptionStoreChannel,
    );
  }

  /// Active tier taking optional UTC expiry into account.
  SubscriptionTier get effectiveSubscriptionTier =>
      subscriptionSnapshot.effectiveTierAt(DateTime.now().toUtc());

  /// Entitlement matrix for the user's current effective tier.
  PlanEntitlements get planEntitlements =>
      PlanEntitlements.forTier(effectiveSubscriptionTier);

  static const Object _sentinel = Object();

  AppSettings copyWith({
    AppThemePalette? themePalette,
    String? language,
    String? ttsVoiceLanguage,
    bool? soundEnabled,
    bool? vibrationEnabled,
    bool? ttsEnabled,
    String? soundName,
    Object? soundDisplayName = _sentinel,
    String? soundUpName,
    Object? soundUpDisplayName = _sentinel,
    String? soundDownName,
    Object? soundDownDisplayName = _sentinel,
    List<CustomAlarmSound>? customSounds,
    double? alarmVolume,
    int? alarmDurationSec,
    bool? hasCompletedLanguageSetup,
    Object? userEmail = _sentinel,
    Object? userDisplayName = _sentinel,
    Object? userPhotoUrl = _sentinel,
    bool? isPremium,
    SubscriptionTier? subscriptionTier,
    Object? subscriptionExpiresAtUtc = _sentinel,
    StoreChannel? subscriptionStoreChannel,
    String? accountType,
    Object? telegramChatId = _sentinel,
    bool? telegramAlertsEnabled,
    bool? showMarketEventsBanner,
    bool? eventsNotificationEnabled,
    bool? eventsTelegramEnabled,
    bool? eventsCryptoEnabled,
    bool? eventsMacroEnabled,
    bool? eventsEnergyEnabled,
    bool? eventsStocksEnabled,
    bool? eventsIranEnabled,
    String? notificationCalendar,
    int? hijriOffsetDays,
    bool? showSecondaryCalendarsInWidget,
    bool? showDateTimeInWidget,
    bool? iranMarketsEnabledForNonPersian,
    bool? persianPriceDigits,
    Object? silentModeUntilUtc = _sentinel,
    bool? quietHoursEnabled,
    int? quietStartMinutes,
    int? quietEndMinutes,
    int? quietDaysMask,
    Object? signInPromptDismissedAtUtc = _sentinel,
    int? signInPromptDismissCount,
    int? signInPromptDismissedAtAlertCount,
    List<String>? dismissedAnnouncementIds,
    int? dismissedUpdateBuild,
  }) {
    return AppSettings(
      themePalette: themePalette ?? this.themePalette,
      language: language ?? this.language,
      ttsVoiceLanguage: ttsVoiceLanguage ?? this.ttsVoiceLanguage,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      ttsEnabled: ttsEnabled ?? this.ttsEnabled,
      soundName: soundName ?? this.soundName,
      soundDisplayName: identical(soundDisplayName, _sentinel)
          ? this.soundDisplayName
          : (soundDisplayName as String?),
      soundUpName: soundUpName ?? this.soundUpName,
      soundUpDisplayName: identical(soundUpDisplayName, _sentinel)
          ? this.soundUpDisplayName
          : (soundUpDisplayName as String?),
      soundDownName: soundDownName ?? this.soundDownName,
      soundDownDisplayName: identical(soundDownDisplayName, _sentinel)
          ? this.soundDownDisplayName
          : (soundDownDisplayName as String?),
      customSounds: customSounds ?? this.customSounds,
      alarmVolume: alarmVolume ?? this.alarmVolume,
      alarmDurationSec: alarmDurationSec ?? this.alarmDurationSec,
      hasCompletedLanguageSetup: hasCompletedLanguageSetup ?? this.hasCompletedLanguageSetup,
      userEmail: identical(userEmail, _sentinel) ? this.userEmail : (userEmail as String?),
      userDisplayName: identical(userDisplayName, _sentinel) ? this.userDisplayName : (userDisplayName as String?),
      userPhotoUrl: identical(userPhotoUrl, _sentinel) ? this.userPhotoUrl : (userPhotoUrl as String?),
      isPremium: isPremium ?? this.isPremium,
      subscriptionTier: subscriptionTier ?? this.subscriptionTier,
      subscriptionExpiresAtUtc: identical(subscriptionExpiresAtUtc, _sentinel)
          ? this.subscriptionExpiresAtUtc
          : (subscriptionExpiresAtUtc as DateTime?),
      subscriptionStoreChannel:
          subscriptionStoreChannel ?? this.subscriptionStoreChannel,
      accountType: accountType ?? this.accountType,
      telegramChatId: identical(telegramChatId, _sentinel) ? this.telegramChatId : (telegramChatId as String?),
      telegramAlertsEnabled: telegramAlertsEnabled ?? this.telegramAlertsEnabled,
      showMarketEventsBanner: showMarketEventsBanner ?? this.showMarketEventsBanner,
      eventsNotificationEnabled: eventsNotificationEnabled ?? this.eventsNotificationEnabled,
      eventsTelegramEnabled: eventsTelegramEnabled ?? this.eventsTelegramEnabled,
      eventsCryptoEnabled: eventsCryptoEnabled ?? this.eventsCryptoEnabled,
      eventsMacroEnabled: eventsMacroEnabled ?? this.eventsMacroEnabled,
      eventsEnergyEnabled: eventsEnergyEnabled ?? this.eventsEnergyEnabled,
      eventsStocksEnabled: eventsStocksEnabled ?? this.eventsStocksEnabled,
      eventsIranEnabled: eventsIranEnabled ?? this.eventsIranEnabled,
      notificationCalendar: notificationCalendar ?? this.notificationCalendar,
      hijriOffsetDays: hijriOffsetDays ?? this.hijriOffsetDays,
      showSecondaryCalendarsInWidget:
          showSecondaryCalendarsInWidget ?? this.showSecondaryCalendarsInWidget,
      showDateTimeInWidget: showDateTimeInWidget ?? this.showDateTimeInWidget,
      iranMarketsEnabledForNonPersian: iranMarketsEnabledForNonPersian ?? this.iranMarketsEnabledForNonPersian,
      persianPriceDigits: persianPriceDigits ?? this.persianPriceDigits,
      silentModeUntilUtc: identical(silentModeUntilUtc, _sentinel)
          ? this.silentModeUntilUtc
          : (silentModeUntilUtc as DateTime?),
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartMinutes: quietStartMinutes ?? this.quietStartMinutes,
      quietEndMinutes: quietEndMinutes ?? this.quietEndMinutes,
      quietDaysMask: quietDaysMask ?? this.quietDaysMask,
      signInPromptDismissedAtUtc: identical(signInPromptDismissedAtUtc, _sentinel)
          ? this.signInPromptDismissedAtUtc
          : (signInPromptDismissedAtUtc as DateTime?),
      signInPromptDismissCount:
          signInPromptDismissCount ?? this.signInPromptDismissCount,
      signInPromptDismissedAtAlertCount: signInPromptDismissedAtAlertCount ??
          this.signInPromptDismissedAtAlertCount,
      dismissedAnnouncementIds:
          dismissedAnnouncementIds ?? this.dismissedAnnouncementIds,
      dismissedUpdateBuild: dismissedUpdateBuild ?? this.dismissedUpdateBuild,
    );
  }

  Map<String, dynamic> toJson() => {
        'themePalette': themePalette.name,
        'language': language,
        'ttsVoiceLanguage': ttsVoiceLanguage,
        'soundEnabled': soundEnabled,
        'vibrationEnabled': vibrationEnabled,
        'ttsEnabled': ttsEnabled,
        'soundName': soundName,
        if (soundDisplayName != null) 'soundDisplayName': soundDisplayName,
        'soundUpName': soundUpName,
        if (soundUpDisplayName != null) 'soundUpDisplayName': soundUpDisplayName,
        'soundDownName': soundDownName,
        if (soundDownDisplayName != null) 'soundDownDisplayName': soundDownDisplayName,
        if (customSounds.isNotEmpty)
          'customSounds': customSounds.map((c) => c.toJson()).toList(),
        'alarmVolume': alarmVolume,
        'alarmDurationSec': alarmDurationSec,
        'hasCompletedLanguageSetup': hasCompletedLanguageSetup,
        'userEmail': userEmail,
        'userDisplayName': userDisplayName,
        'userPhotoUrl': userPhotoUrl,
        'isPremium': isPremium,
        'subscriptionTier': subscriptionTier.storageKey,
        'subscriptionExpiresAtUtc':
            subscriptionExpiresAtUtc?.toUtc().toIso8601String(),
        'subscriptionStoreChannel': subscriptionStoreChannel.storageKey,
        'accountType': accountType,
        'telegramChatId': telegramChatId,
        'telegramAlertsEnabled': telegramAlertsEnabled,
        'showMarketEventsBanner': showMarketEventsBanner,
        'eventsNotificationEnabled': eventsNotificationEnabled,
        'eventsTelegramEnabled': eventsTelegramEnabled,
        'eventsCryptoEnabled': eventsCryptoEnabled,
        'eventsMacroEnabled': eventsMacroEnabled,
        'eventsEnergyEnabled': eventsEnergyEnabled,
        'eventsStocksEnabled': eventsStocksEnabled,
        'eventsIranEnabled': eventsIranEnabled,
        'notificationCalendar': notificationCalendar,
        'hijriOffsetDays': hijriOffsetDays,
        'showSecondaryCalendarsInWidget': showSecondaryCalendarsInWidget,
        'showDateTimeInWidget': showDateTimeInWidget,
        'iranMarketsEnabledForNonPersian': iranMarketsEnabledForNonPersian,
        'persianPriceDigits': persianPriceDigits,
        'silentModeUntilUtc': silentModeUntilUtc?.toUtc().toIso8601String(),
        if (quietHoursEnabled) 'quietHoursEnabled': quietHoursEnabled,
        if (quietStartMinutes != kDefaultQuietStartMinutes)
          'quietStartMinutes': quietStartMinutes,
        if (quietEndMinutes != kDefaultQuietEndMinutes)
          'quietEndMinutes': quietEndMinutes,
        if (quietDaysMask != kQuietDaysAllMask) 'quietDaysMask': quietDaysMask,
        if (signInPromptDismissedAtUtc != null)
          'signInPromptDismissedAtUtc':
              signInPromptDismissedAtUtc!.toUtc().toIso8601String(),
        if (signInPromptDismissCount > 0)
          'signInPromptDismissCount': signInPromptDismissCount,
        if (signInPromptDismissedAtAlertCount > 0)
          'signInPromptDismissedAtAlertCount': signInPromptDismissedAtAlertCount,
        if (dismissedAnnouncementIds.isNotEmpty)
          'dismissedAnnouncementIds': dismissedAnnouncementIds,
        if (dismissedUpdateBuild > 0)
          'dismissedUpdateBuild': dismissedUpdateBuild,
      };

  static String _sanitizeCalendarPref(Object? v) {
    if (v == 'jalali' || v == 'gregorian' || v == 'hijri') return v as String;
    return 'auto';
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    AppThemePalette palette = AppThemePalette.lightPurpleBlue;
    final paletteName = json['themePalette'] as String?;
    if (paletteName != null) {
      for (final p in AppThemePalette.values) {
        if (p.name == paletteName) {
          palette = p;
          break;
        }
      }
    }

    final legacyIsPremium = (json['isPremium'] as bool?) ?? false;
    final parsedTier = SubscriptionTier.fromStorage(
      json['subscriptionTier'] as String?,
      legacyIsPremium: legacyIsPremium,
    );
    final rawExpires = json['subscriptionExpiresAtUtc'] as String?;
    final parsedExpiresAt = (rawExpires != null && rawExpires.trim().isNotEmpty)
        ? DateTime.tryParse(rawExpires)?.toUtc()
        : null;
    final parsedChannel = StoreChannel.fromStorage(
      json['subscriptionStoreChannel'] as String?,
    );

    return AppSettings(
      themePalette: palette,
      language: (json['language'] as String?) ?? 'en',
      ttsVoiceLanguage: (json['ttsVoiceLanguage'] as String?) ?? 'app_default',
      soundEnabled: (json['soundEnabled'] as bool?) ?? true,
      vibrationEnabled: (json['vibrationEnabled'] as bool?) ?? true,
      ttsEnabled: (json['ttsEnabled'] as bool?) ?? true,
      soundName: (json['soundName'] as String?) ?? 'alarm_siren',
      soundDisplayName: (json['soundDisplayName'] as String?)?.trim().isNotEmpty == true
          ? (json['soundDisplayName'] as String).trim()
          : null,
      soundUpName: () {
        final explicit = (json['soundUpName'] as String?)?.trim();
        if (explicit != null && explicit.isNotEmpty) return explicit;
        final legacy = (json['soundName'] as String?)?.trim();
        if (legacy != null && legacy.isNotEmpty && legacy != 'alarm_siren') {
          return legacy;
        }
        return 'bullish_rise';
      }(),
      soundUpDisplayName: () {
        final explicitId = (json['soundUpName'] as String?)?.trim();
        if (explicitId != null && explicitId.isNotEmpty) {
          final disp = (json['soundUpDisplayName'] as String?)?.trim();
          return (disp != null && disp.isNotEmpty) ? disp : null;
        }
        final legacy = (json['soundName'] as String?)?.trim();
        if (legacy != null && legacy.isNotEmpty && legacy != 'alarm_siren') {
          final disp = (json['soundDisplayName'] as String?)?.trim();
          return (disp != null && disp.isNotEmpty) ? disp : null;
        }
        return null;
      }(),
      soundDownName: () {
        final explicit = (json['soundDownName'] as String?)?.trim();
        if (explicit != null && explicit.isNotEmpty) return explicit;
        final legacy = (json['soundName'] as String?)?.trim();
        if (legacy != null && legacy.isNotEmpty) return legacy;
        return 'alarm_siren';
      }(),
      soundDownDisplayName: () {
        final explicitId = (json['soundDownName'] as String?)?.trim();
        if (explicitId != null && explicitId.isNotEmpty) {
          final disp = (json['soundDownDisplayName'] as String?)?.trim();
          return (disp != null && disp.isNotEmpty) ? disp : null;
        }
        final legacy = (json['soundName'] as String?)?.trim();
        if (legacy != null && legacy.isNotEmpty) {
          final disp = (json['soundDisplayName'] as String?)?.trim();
          return (disp != null && disp.isNotEmpty) ? disp : null;
        }
        return null;
      }(),
      customSounds: () {
        final raw = json['customSounds'];
        if (raw is! List) return const <CustomAlarmSound>[];
        return raw
            .whereType<Map>()
            .map((m) => CustomAlarmSound.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.path.isNotEmpty)
            .toList(growable: false);
      }(),
      alarmVolume: (json['alarmVolume'] as num?)?.toDouble() ?? 1.0,
      alarmDurationSec: (json['alarmDurationSec'] as int?) ?? 5,
      hasCompletedLanguageSetup: (json['hasCompletedLanguageSetup'] as bool?) ?? false,
      userEmail: json['userEmail'] as String?,
      userDisplayName: json['userDisplayName'] as String?,
      userPhotoUrl: json['userPhotoUrl'] as String?,
      isPremium: legacyIsPremium || parsedTier != SubscriptionTier.free,
      subscriptionTier: parsedTier,
      subscriptionExpiresAtUtc: parsedExpiresAt,
      subscriptionStoreChannel: parsedChannel,
      accountType: (json['accountType'] as String?) ?? 'guest',
      telegramChatId: json['telegramChatId'] as String?,
      telegramAlertsEnabled: (json['telegramAlertsEnabled'] as bool?) ?? false,
      showMarketEventsBanner: (json['showMarketEventsBanner'] as bool?) ?? true,
      eventsNotificationEnabled: (json['eventsNotificationEnabled'] as bool?) ?? true,
      eventsTelegramEnabled: (json['eventsTelegramEnabled'] as bool?) ?? false,
      eventsCryptoEnabled: (json['eventsCryptoEnabled'] as bool?) ?? true,
      eventsMacroEnabled: (json['eventsMacroEnabled'] as bool?) ?? true,
      eventsEnergyEnabled: (json['eventsEnergyEnabled'] as bool?) ?? true,
      eventsStocksEnabled: (json['eventsStocksEnabled'] as bool?) ?? true,
      eventsIranEnabled: (json['eventsIranEnabled'] as bool?) ?? true,
      notificationCalendar: _sanitizeCalendarPref(json['notificationCalendar']),
      hijriOffsetDays: ((json['hijriOffsetDays'] as num?)?.toInt() ?? 0).clamp(-1, 1).toInt(),
      showSecondaryCalendarsInWidget:
          (json['showSecondaryCalendarsInWidget'] as bool?) ?? true,
      showDateTimeInWidget: (json['showDateTimeInWidget'] as bool?) ?? true,
      iranMarketsEnabledForNonPersian: (json['iranMarketsEnabledForNonPersian'] as bool?) ?? false,
      persianPriceDigits: (json['persianPriceDigits'] as bool?) ?? true,
      silentModeUntilUtc: () {
        final raw = json['silentModeUntilUtc'] as String?;
        if (raw == null || raw.trim().isEmpty) return null;
        return DateTime.tryParse(raw.trim())?.toUtc();
      }(),
      quietHoursEnabled: (json['quietHoursEnabled'] as bool?) ?? false,
      quietStartMinutes: (json['quietStartMinutes'] as num?)?.toInt() ??
          kDefaultQuietStartMinutes,
      quietEndMinutes: (json['quietEndMinutes'] as num?)?.toInt() ??
          kDefaultQuietEndMinutes,
      quietDaysMask: (json['quietDaysMask'] as num?)?.toInt() ??
          kQuietDaysAllMask,
      signInPromptDismissedAtUtc: () {
        final raw = json['signInPromptDismissedAtUtc'] as String?;
        if (raw == null || raw.trim().isEmpty) return null;
        return DateTime.tryParse(raw.trim())?.toUtc();
      }(),
      signInPromptDismissCount:
          ((json['signInPromptDismissCount'] as num?)?.toInt() ?? 0)
              .clamp(0, 1000)
              .toInt(),
      signInPromptDismissedAtAlertCount:
          ((json['signInPromptDismissedAtAlertCount'] as num?)?.toInt() ?? 0)
              .clamp(0, 100000)
              .toInt(),
      dismissedAnnouncementIds: () {
        final raw = json['dismissedAnnouncementIds'];
        if (raw is! List) return const <String>[];
        final seen = <String>{};
        final cleaned = <String>[];
        for (final item in raw) {
          if (item is! String) continue;
          final id = item.trim();
          if (id.isEmpty || id.length > 64 || !seen.add(id)) continue;
          cleaned.add(id);
        }
        const maxIds = 50;
        if (cleaned.length > maxIds) {
          return List<String>.unmodifiable(
            cleaned.sublist(cleaned.length - maxIds),
          );
        }
        return List<String>.unmodifiable(cleaned);
      }(),
      dismissedUpdateBuild: ((json['dismissedUpdateBuild'] as num?)?.toInt() ?? 0)
          .clamp(0, 1000000000)
          .toInt(),
    );
  }

  ThemeData buildThemeData() {
    switch (themePalette) {
      case AppThemePalette.darkGreen:
        return _buildTheme(
          isDark: true,
          scaffoldBg: const Color(0xFF090D16),
          surface: const Color(0xFF111827),
          surfaceElevated: const Color(0xFF1F2937),
          primary: const Color(0xFF10B981),
          secondary: const Color(0xFF06B6D4),
          border: const Color(0xFF374151),
          textPrimary: const Color(0xFFF9FAFB),
          textSecondary: const Color(0xFF9CA3AF),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.lightGreen:
        return _buildTheme(
          isDark: false,
          scaffoldBg: const Color(0xFFF3F4F6),
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFE5E7EB),
          primary: const Color(0xFF059669),
          secondary: const Color(0xFF0891B2),
          border: const Color(0xFFD1D5DB),
          textPrimary: const Color(0xFF111827),
          textSecondary: const Color(0xFF4B5563),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.darkOrange:
        return _buildTheme(
          isDark: true,
          scaffoldBg: const Color(0xFF0C0A09),
          surface: const Color(0xFF1C1917),
          surfaceElevated: const Color(0xFF292524),
          primary: const Color(0xFFF97316),
          secondary: const Color(0xFFFBBF24),
          border: const Color(0xFF44403C),
          textPrimary: const Color(0xFFFAFAF9),
          textSecondary: const Color(0xFFA8A29E),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.lightOrange:
        return _buildTheme(
          isDark: false,
          scaffoldBg: const Color(0xFFFAF8F5),
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFF4EFEA),
          primary: const Color(0xFFEA580C),
          secondary: const Color(0xFFD97706),
          border: const Color(0xFFE7E5E4),
          textPrimary: const Color(0xFF1C1917),
          textSecondary: const Color(0xFF78716C),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.darkPurpleBlue:
        return _buildTheme(
          isDark: true,
          scaffoldBg: const Color(0xFF0B0D1B),
          surface: const Color(0xFF13172E),
          surfaceElevated: const Color(0xFF1E2345),
          primary: const Color(0xFF8B5CF6), // Violet Purple
          secondary: const Color(0xFF3B82F6), // Royal Blue
          border: const Color(0xFF2E365E),
          textPrimary: const Color(0xFFF8FAFC),
          textSecondary: const Color(0xFF94A3B8),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.lightPurpleBlue:
        return _buildTheme(
          isDark: false,
          scaffoldBg: const Color(0xFFF5F6FF),
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFEBEFFF),
          primary: const Color(0xFF7C3AED), // Deep Purple
          secondary: const Color(0xFF2563EB), // Sapphire Blue
          border: const Color(0xFFD6DBF5),
          textPrimary: const Color(0xFF0F172A),
          textSecondary: const Color(0xFF475569),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.darkGold:
        return _buildTheme(
          isDark: true,
          scaffoldBg: const Color(0xFF09090B), // Deep Obsidian Black
          surface: const Color(0xFF141416),
          surfaceElevated: const Color(0xFF1E1E22),
          primary: const Color(0xFFF59E0B), // Titanium Warm Gold
          secondary: const Color(0xFFFBBF24), // Champagne Gold
          border: const Color(0x4DF59E0B), // Golden crystalline border
          textPrimary: const Color(0xFFF9FAFB),
          textSecondary: const Color(0xFFD4D4D8),
          onPrimaryText: Colors.black,
        );
      case AppThemePalette.lightGold:
        return _buildTheme(
          isDark: false,
          scaffoldBg: const Color(0xFFFAF9F5), // Warm Titanium Alabaster
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFF4F3EE),
          primary: const Color(0xFFD97706), // Titanium Amber Gold
          secondary: const Color(0xFFB45309), // Warm Metallic Gold
          border: const Color(0xFFFDE68A), // Light Golden Crystalline Border
          textPrimary: const Color(0xFF18181B),
          textSecondary: const Color(0xFF71717A),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.darkSapphire:
        return _buildTheme(
          isDark: true,
          scaffoldBg: const Color(0xFF030712), // Deep Midnight Navy
          surface: const Color(0xFF0B132B),
          surfaceElevated: const Color(0xFF172554),
          primary: const Color(0xFF38BDF8), // Platinum Cyan & Sapphire
          secondary: const Color(0xFF0284C7),
          border: const Color(0x4D38BDF8),
          textPrimary: const Color(0xFFF9FAFB),
          textSecondary: const Color(0xFF94A3B8),
          onPrimaryText: Colors.white,
        );
      case AppThemePalette.lightSapphire:
        return _buildTheme(
          isDark: false,
          scaffoldBg: const Color(0xFFF0F7FF), // Ice Pearl Blue
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFE0F2FE),
          primary: const Color(0xFF0284C7), // Royal Sapphire Blue
          secondary: const Color(0xFF0369A1), // Deep Royal Cyan
          border: const Color(0xFFBAE6FD), // Light Sapphire Pearl Border
          textPrimary: const Color(0xFF0F172A),
          textSecondary: const Color(0xFF475569),
          onPrimaryText: Colors.white,
        );
    }
  }

  static ThemeData _buildTheme({
    required bool isDark,
    required Color scaffoldBg,
    required Color surface,
    required Color surfaceElevated,
    required Color primary,
    required Color secondary,
    required Color border,
    required Color textPrimary,
    required Color textSecondary,
    required Color onPrimaryText,
  }) {
    final textTheme = TextTheme(
      displayLarge: TextStyle(color: textPrimary, fontSize: 32, fontWeight: FontWeight.bold),
      displayMedium: TextStyle(color: textPrimary, fontSize: 24, fontWeight: FontWeight.bold),
      displaySmall: TextStyle(color: textPrimary, fontSize: 20, fontWeight: FontWeight.bold),
      headlineMedium: TextStyle(color: textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
      headlineSmall: TextStyle(color: textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
      titleLarge: TextStyle(color: textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(color: textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(color: textSecondary, fontSize: 12, fontWeight: FontWeight.w500),
      bodyLarge: TextStyle(color: textPrimary, fontSize: 14, fontWeight: FontWeight.normal),
      bodyMedium: TextStyle(color: textPrimary, fontSize: 13, fontWeight: FontWeight.normal),
      bodySmall: TextStyle(color: textSecondary, fontSize: 11, fontWeight: FontWeight.normal),
      labelLarge: TextStyle(color: onPrimaryText, fontSize: 13, fontWeight: FontWeight.bold),
      labelMedium: TextStyle(color: textSecondary, fontSize: 11, fontWeight: FontWeight.w500),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: scaffoldBg,
      canvasColor: scaffoldBg,
      cardColor: surface,
      dividerColor: border,
      textTheme: textTheme,
      colorScheme: ColorScheme(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: primary,
        onPrimary: onPrimaryText,
        secondary: secondary,
        onSecondary: Colors.white,
        error: const Color(0xFFEF4444),
        onError: Colors.white,
        surface: surface,
        onSurface: textPrimary,
        surfaceContainerHighest: surfaceElevated,
        outline: border,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
        iconTheme: IconThemeData(color: textPrimary),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border, width: 1),
        ),
          clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        titleTextStyle: TextStyle(color: textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
        contentTextStyle: TextStyle(color: textSecondary, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimaryText,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceElevated,
        labelStyle: TextStyle(color: textSecondary, fontSize: 12),
        hintStyle: TextStyle(color: textSecondary.withValues(alpha: 0.6), fontSize: 12),
        prefixIconColor: textSecondary,
        suffixIconColor: textSecondary,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: TextStyle(color: textPrimary, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: border),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primary;
          return border;
        }),
      ),
    );
  }
}
