import '../../settings/models/app_settings.dart';

/// Subscription tiers for ANI PriceAlert.
enum SubscriptionTier {
  free,
  plus,
  premium;

  String get storageKey => name;

  int get rank {
    switch (this) {
      case SubscriptionTier.free:
        return 0;
      case SubscriptionTier.plus:
        return 1;
      case SubscriptionTier.premium:
        return 2;
    }
  }

  bool isAtLeast(SubscriptionTier required) => rank >= required.rank;

  /// Parses persisted string (`free`, `plus`, `premium`) with backward compatibility
  /// for legacy `isPremium: true` settings.
  static SubscriptionTier fromStorage(String? raw, {bool legacyIsPremium = false}) {
    final normalized = raw?.trim().toLowerCase();
    switch (normalized) {
      case 'plus':
        return SubscriptionTier.plus;
      case 'premium':
      case 'vip':
        return SubscriptionTier.premium;
      case 'free':
        return SubscriptionTier.free;
      default:
        return legacyIsPremium ? SubscriptionTier.premium : SubscriptionTier.free;
    }
  }
}

/// Distribution store channels supported by ANI PriceAlert across Iran and global markets.
///
/// Select at build time via `--dart-define=STORE_CHANNEL=<channel>`:
/// `cafebazaar`, `myket`, `googleplay`, `appstore`, or `direct`.
enum StoreChannel {
  cafeBazaar,
  myket,
  googlePlay,
  appStore,
  direct;

  String get storageKey {
    switch (this) {
      case StoreChannel.cafeBazaar:
        return 'cafebazaar';
      case StoreChannel.myket:
        return 'myket';
      case StoreChannel.googlePlay:
        return 'googleplay';
      case StoreChannel.appStore:
        return 'appstore';
      case StoreChannel.direct:
        return 'direct';
    }
  }

  bool get isIranDomesticStore =>
      this == StoreChannel.cafeBazaar || this == StoreChannel.myket;

  bool get isGlobalStore =>
      this == StoreChannel.googlePlay || this == StoreChannel.appStore;

  static StoreChannel fromStorage(String? raw) {
    final normalized = raw?.trim().toLowerCase().replaceAll('_', '').replaceAll('-', '');
    switch (normalized) {
      case 'cafebazaar':
      case 'bazaar':
        return StoreChannel.cafeBazaar;
      case 'myket':
        return StoreChannel.myket;
      case 'googleplay':
      case 'play':
        return StoreChannel.googlePlay;
      case 'appstore':
      case 'ios':
        return StoreChannel.appStore;
      default:
        return StoreChannel.direct;
    }
  }

  /// Active build channel from `--dart-define=STORE_CHANNEL=...`.
  static StoreChannel get currentBuildChannel =>
      fromStorage(const String.fromEnvironment('STORE_CHANNEL', defaultValue: 'direct'));
}

/// Immutable entitlement matrix for one [SubscriptionTier].
///
/// Single source of truth for both UI gating and downgrade auto-pause policy:
/// - Free:    5 active alerts, all markets, price/percent/absolute/OCO, One-Shot only,
///            min 5m crypto / 15m non-crypto, standard sound+vibrate, up to 2 Telegram alerts,
///            events view+share (0 reminders), widget locked, 2 base themes.
/// - Plus:    25 active alerts, all markets, price/percent/absolute/OCO, unlimited recurring,
///            min 30s crypto / 3m non-crypto, custom & dual ringtones, unlimited Telegram alerts,
///            events + up to 3 reminders, live widget, all 10 themes.
/// - Premium: 50 active alerts, all markets, + Dual-Active channel / Bourse buy-sell queue /
///            volume / macro indicators, unlimited recurring + Dual-Active, min 2s crypto /
///            3m non-crypto, + TTS voice & SOS flash, Telegram + auto FCM fallback,
///            unlimited event reminders, live widget, all 10 themes.
class PlanEntitlements {
  final SubscriptionTier tier;
  final int maxActiveAlerts;
  final bool allMarketsAccess;

  // Alert condition types
  final bool allowPriceThreshold;
  final bool allowPercentChange;
  final bool allowAbsoluteChange;
  final bool allowTwoWayOco;
  final bool allowDualActiveChannel;
  final bool allowBourseQueueAlerts;
  final bool allowVolumeAlerts;
  final bool allowMacroAlerts;

  // Trigger mode
  final bool allowRecurring;

  // Minimum evaluation intervals (seconds)
  final int minCryptoIntervalSeconds;
  final int minNonCryptoIntervalSeconds;

  // Phone delivery perks
  final bool allowCustomRingtone;
  final bool allowDualRingtone;
  final bool allowTtsVoice;
  final bool allowSosFlash;

  // Telegram delivery (`maxTelegramAlerts == null` = unlimited)
  final bool allowTelegramAlerts;
  final int? maxTelegramAlerts;
  final bool allowTelegramFcmFallback;

  // Economic calendar & reminders (`null` = unlimited)
  final bool allowEventCardShare;
  final int? maxEventReminders;

  // Home screen widget & themes
  final bool allowHomeWidget;
  final Set<AppThemePalette> allowedThemePalettes;

  const PlanEntitlements({
    required this.tier,
    required this.maxActiveAlerts,
    required this.allMarketsAccess,
    required this.allowPriceThreshold,
    required this.allowPercentChange,
    required this.allowAbsoluteChange,
    required this.allowTwoWayOco,
    required this.allowDualActiveChannel,
    required this.allowBourseQueueAlerts,
    required this.allowVolumeAlerts,
    required this.allowMacroAlerts,
    required this.allowRecurring,
    required this.minCryptoIntervalSeconds,
    required this.minNonCryptoIntervalSeconds,
    required this.allowCustomRingtone,
    required this.allowDualRingtone,
    required this.allowTtsVoice,
    required this.allowSosFlash,
    required this.allowTelegramAlerts,
    this.maxTelegramAlerts,
    required this.allowTelegramFcmFallback,
    required this.allowEventCardShare,
    required this.maxEventReminders,
    required this.allowHomeWidget,
    required this.allowedThemePalettes,
  });

  /// Two base themes (1 Light + 1 Dark) included in the Free tier.
  static const Set<AppThemePalette> freeBaseThemes = {
    AppThemePalette.lightPurpleBlue,
    AppThemePalette.darkPurpleBlue,
  };

  static final Set<AppThemePalette> _allThemes = Set<AppThemePalette>.unmodifiable(
    AppThemePalette.values.toSet(),
  );

  static const PlanEntitlements free = PlanEntitlements(
    tier: SubscriptionTier.free,
    maxActiveAlerts: 5,
    allMarketsAccess: true,
    allowPriceThreshold: true,
    allowPercentChange: true,
    allowAbsoluteChange: true,
    allowTwoWayOco: true,
    allowDualActiveChannel: false,
    allowBourseQueueAlerts: false,
    allowVolumeAlerts: false,
    allowMacroAlerts: false,
    allowRecurring: false,
    minCryptoIntervalSeconds: 300, // 5 minutes
    minNonCryptoIntervalSeconds: 900, // 15 minutes
    allowCustomRingtone: false,
    allowDualRingtone: false,
    allowTtsVoice: false,
    allowSosFlash: false,
    allowTelegramAlerts: true,
    maxTelegramAlerts: 2,
    allowTelegramFcmFallback: false,
    allowEventCardShare: true,
    maxEventReminders: 0,
    allowHomeWidget: false,
    allowedThemePalettes: freeBaseThemes,
  );

  static final PlanEntitlements plus = PlanEntitlements(
    tier: SubscriptionTier.plus,
    maxActiveAlerts: 25,
    allMarketsAccess: true,
    allowPriceThreshold: true,
    allowPercentChange: true,
    allowAbsoluteChange: true,
    allowTwoWayOco: true,
    allowDualActiveChannel: false,
    allowBourseQueueAlerts: false,
    allowVolumeAlerts: false,
    allowMacroAlerts: false,
    allowRecurring: true,
    minCryptoIntervalSeconds: 30, // 30 seconds
    minNonCryptoIntervalSeconds: 180, // 3 minutes
    allowCustomRingtone: true,
    allowDualRingtone: true,
    allowTtsVoice: false,
    allowSosFlash: false,
    allowTelegramAlerts: true,
    maxTelegramAlerts: null,
    allowTelegramFcmFallback: false,
    allowEventCardShare: true,
    maxEventReminders: 3,
    allowHomeWidget: true,
    allowedThemePalettes: _allThemes,
  );

  static final PlanEntitlements premium = PlanEntitlements(
    tier: SubscriptionTier.premium,
    maxActiveAlerts: 50,
    allMarketsAccess: true,
    allowPriceThreshold: true,
    allowPercentChange: true,
    allowAbsoluteChange: true,
    allowTwoWayOco: true,
    allowDualActiveChannel: true,
    allowBourseQueueAlerts: true,
    allowVolumeAlerts: true,
    allowMacroAlerts: true,
    allowRecurring: true,
    minCryptoIntervalSeconds: 2, // Instant / 2s WebSocket
    minNonCryptoIntervalSeconds: 180, // 3 minutes
    allowCustomRingtone: true,
    allowDualRingtone: true,
    allowTtsVoice: true,
    allowSosFlash: true,
    allowTelegramAlerts: true,
    maxTelegramAlerts: null,
    allowTelegramFcmFallback: true,
    allowEventCardShare: true,
    maxEventReminders: null, // Unlimited
    allowHomeWidget: true,
    allowedThemePalettes: _allThemes,
  );

  static Map<SubscriptionTier, PlanEntitlements> _remoteOverrides = const {};

  /// Whether validated remote plan overrides from `GET /api/billing/plans` are active.
  static bool get hasRemoteOverrides => _remoteOverrides.isNotEmpty;

  /// Applies validated server-side plan overrides returned by `GET /api/billing/plans`.
  static void applyRemoteOverrides(Map<SubscriptionTier, PlanEntitlements> overrides) {
    _remoteOverrides = Map<SubscriptionTier, PlanEntitlements>.unmodifiable(overrides);
  }

  /// Clears active remote overrides, falling back to compiled built-in defaults.
  static void clearRemoteOverrides() {
    _remoteOverrides = const {};
  }

  /// Built-in compiled default for [tier], ignoring any remote overrides.
  static PlanEntitlements defaultForTier(SubscriptionTier tier) {
    switch (tier) {
      case SubscriptionTier.free:
        return free;
      case SubscriptionTier.plus:
        return plus;
      case SubscriptionTier.premium:
        return premium;
    }
  }

  /// Effective entitlements for [tier] (server override when active, else built-in default).
  static PlanEntitlements forTier(SubscriptionTier tier) {
    return _remoteOverrides[tier] ?? defaultForTier(tier);
  }

  static int _parseClampedInt(dynamic raw, int fallback, int min, int max) {
    if (raw is int && raw >= min && raw <= max) return raw;
    return fallback;
  }

  static bool _parseBool(dynamic raw, bool fallback) {
    return raw is bool ? raw : fallback;
  }

  /// Parses a server plan JSON object safely, falling back field-by-field to [fallback]
  /// (or the compiled default for [tier]) on missing or out-of-range fields.
  factory PlanEntitlements.fromJson(
    SubscriptionTier tier,
    Map<String, dynamic> json, {
    PlanEntitlements? fallback,
  }) {
    final base = fallback ?? defaultForTier(tier);
    final allThemes = json['all_themes_access'];
    final Set<AppThemePalette> themes;
    if (allThemes is bool) {
      themes = allThemes ? _allThemes : freeBaseThemes;
    } else {
      themes = base.allowedThemePalettes;
    }

    int? reminders = base.maxEventReminders;
    if (json.containsKey('max_event_reminders')) {
      final rawReminders = json['max_event_reminders'];
      if (rawReminders == null) {
        reminders = null;
      } else if (rawReminders is int && rawReminders >= 0 && rawReminders <= 1000) {
        reminders = rawReminders;
      }
    }

    int? tgLimit = base.maxTelegramAlerts;
    if (json.containsKey('max_telegram_alerts')) {
      final rawTgLimit = json['max_telegram_alerts'];
      if (rawTgLimit == null) {
        tgLimit = null;
      } else if (rawTgLimit is int && rawTgLimit >= 0 && rawTgLimit <= 500) {
        tgLimit = rawTgLimit;
      }
    }

    return PlanEntitlements(
      tier: tier,
      maxActiveAlerts: _parseClampedInt(json['max_active_alerts'], base.maxActiveAlerts, 1, 500),
      allMarketsAccess: _parseBool(json['all_markets_access'], base.allMarketsAccess),
      allowPriceThreshold: _parseBool(json['allow_price_threshold'], base.allowPriceThreshold),
      allowPercentChange: _parseBool(json['allow_percent_change'], base.allowPercentChange),
      allowAbsoluteChange: _parseBool(json['allow_absolute_change'], base.allowAbsoluteChange),
      allowTwoWayOco: _parseBool(json['allow_two_way_oco'], base.allowTwoWayOco),
      allowDualActiveChannel: _parseBool(json['allow_dual_active_channel'], base.allowDualActiveChannel),
      allowBourseQueueAlerts: _parseBool(json['allow_bourse_queue_alerts'], base.allowBourseQueueAlerts),
      allowVolumeAlerts: _parseBool(json['allow_volume_alerts'], base.allowVolumeAlerts),
      allowMacroAlerts: _parseBool(json['allow_macro_alerts'], base.allowMacroAlerts),
      allowRecurring: _parseBool(json['allow_recurring'], base.allowRecurring),
      minCryptoIntervalSeconds: _parseClampedInt(
        json['min_crypto_interval_seconds'],
        base.minCryptoIntervalSeconds,
        1,
        86400,
      ),
      minNonCryptoIntervalSeconds: _parseClampedInt(
        json['min_non_crypto_interval_seconds'],
        base.minNonCryptoIntervalSeconds,
        60,
        86400,
      ),
      allowCustomRingtone: _parseBool(json['allow_custom_ringtone'], base.allowCustomRingtone),
      allowDualRingtone: _parseBool(json['allow_dual_ringtone'], base.allowDualRingtone),
      allowTtsVoice: _parseBool(json['allow_tts_voice'], base.allowTtsVoice),
      allowSosFlash: _parseBool(json['allow_sos_flash'], base.allowSosFlash),
      allowTelegramAlerts: _parseBool(json['allow_telegram_alerts'], base.allowTelegramAlerts),
      maxTelegramAlerts: tgLimit,
      allowTelegramFcmFallback: _parseBool(
        json['allow_telegram_fcm_fallback'],
        base.allowTelegramFcmFallback,
      ),
      allowEventCardShare: _parseBool(json['allow_event_card_share'], base.allowEventCardShare),
      maxEventReminders: reminders,
      allowHomeWidget: _parseBool(json['allow_home_widget'], base.allowHomeWidget),
      allowedThemePalettes: themes,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'max_active_alerts': maxActiveAlerts,
        'all_markets_access': allMarketsAccess,
        'allow_price_threshold': allowPriceThreshold,
        'allow_percent_change': allowPercentChange,
        'allow_absolute_change': allowAbsoluteChange,
        'allow_two_way_oco': allowTwoWayOco,
        'allow_dual_active_channel': allowDualActiveChannel,
        'allow_bourse_queue_alerts': allowBourseQueueAlerts,
        'allow_volume_alerts': allowVolumeAlerts,
        'allow_macro_alerts': allowMacroAlerts,
        'allow_recurring': allowRecurring,
        'min_crypto_interval_seconds': minCryptoIntervalSeconds,
        'min_non_crypto_interval_seconds': minNonCryptoIntervalSeconds,
        'allow_custom_ringtone': allowCustomRingtone,
        'allow_dual_ringtone': allowDualRingtone,
        'allow_tts_voice': allowTtsVoice,
        'allow_sos_flash': allowSosFlash,
        'allow_telegram_alerts': allowTelegramAlerts,
        'max_telegram_alerts': maxTelegramAlerts,
        'allow_telegram_fcm_fallback': allowTelegramFcmFallback,
        'allow_event_card_share': allowEventCardShare,
        'max_event_reminders': maxEventReminders,
        'allow_home_widget': allowHomeWidget,
        'all_themes_access': allowedThemePalettes.length == _allThemes.length,
      };

  bool allowsTheme(AppThemePalette palette) => allowedThemePalettes.contains(palette);

  bool get hasUnlimitedEventReminders => maxEventReminders == null;

  bool get hasUnlimitedTelegramAlerts => allowTelegramAlerts && maxTelegramAlerts == null;
}

/// Point-in-time subscription state snapshot (store-agnostic).
class SubscriptionSnapshot {
  final SubscriptionTier rawTier;
  final DateTime? expiresAtUtc;
  final StoreChannel storeChannel;

  const SubscriptionSnapshot({
    required this.rawTier,
    this.expiresAtUtc,
    this.storeChannel = StoreChannel.direct,
  });

  bool isExpiredAt(DateTime nowUtc) {
    if (rawTier == SubscriptionTier.free) return false;
    if (expiresAtUtc == null) return false;
    return nowUtc.toUtc().isAfter(expiresAtUtc!.toUtc());
  }

  SubscriptionTier effectiveTierAt(DateTime nowUtc) =>
      isExpiredAt(nowUtc) ? SubscriptionTier.free : rawTier;

  PlanEntitlements entitlementsAt(DateTime nowUtc) =>
      PlanEntitlements.forTier(effectiveTierAt(nowUtc));
}
