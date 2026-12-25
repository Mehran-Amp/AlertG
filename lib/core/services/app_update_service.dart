import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config.dart';
import '../localization/app_strings.dart';
import '../utils/app_lifecycle_helper.dart';
import '../../features/subscription/models/subscription_tier.dart';
import 'server_alert_service.dart';

/// Immutable, validated server-driven in-app announcement loaded from `GET /api/app-version`.
class AppAnnouncement {
  static const int maxUrlLength = 512;
  static const int maxTitleLength = 120;
  static const int maxBodyLength = 400;
  static const int maxActionLabelLength = 48;
  static const Set<String> allowedSeverities = {
    'info',
    'warning',
    'success',
    'promo',
  };
  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9._:-]{1,64}$');
  static final RegExp _whitespacePattern = RegExp(r'\s');

  final String id;
  final String severity;
  final Map<String, String> titles;
  final Map<String, String> bodies;
  final String actionUrl;
  final Map<String, String> actionLabels;
  final DateTime? expiresAtUtc;
  final List<String> languages;

  const AppAnnouncement({
    required this.id,
    this.severity = 'info',
    this.titles = const {},
    this.bodies = const {},
    this.actionUrl = '',
    this.actionLabels = const {},
    this.expiresAtUtc,
    this.languages = const [],
  });

  /// Strictly allows only `https://`, `http://` (with non-empty host), or `tg://`
  /// deep links. Rejects control characters, whitespace, and dangerous schemes.
  static bool isValidActionUrl(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty || clean.length > maxUrlLength) return false;
    if (_whitespacePattern.hasMatch(clean)) return false;
    for (final codeUnit in clean.codeUnits) {
      if (codeUnit < 32 || codeUnit == 127) return false;
    }
    final uri = Uri.tryParse(clean);
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https' || scheme == 'http') {
      return uri.host.trim().isNotEmpty;
    }
    if (scheme == 'tg') {
      return uri.host.trim().isNotEmpty ||
          uri.path.replaceAll('/', '').trim().isNotEmpty;
    }
    return false;
  }

  bool get hasValidActionUrl => isValidActionUrl(actionUrl);

  bool isExpiredAt(DateTime nowUtc) {
    final expiry = expiresAtUtc;
    if (expiry == null) return false;
    return !nowUtc.toUtc().isBefore(expiry.toUtc());
  }

  bool matchesLanguage(String lang) {
    if (languages.isEmpty) return true;
    return languages.contains(lang.trim().toLowerCase());
  }

  String _pickLocalized(Map<String, String> map, String lang) {
    if (map.isEmpty) return '';
    final norm = lang.trim().toLowerCase();
    final exact = map[norm];
    if (exact != null && exact.trim().isNotEmpty) return exact.trim();
    final isRtl = norm == 'fa' || norm == 'ar' || norm == 'ckb';
    if (isRtl) {
      final fa = map['fa'];
      if (fa != null && fa.trim().isNotEmpty) return fa.trim();
    }
    final en = map['en'];
    if (en != null && en.trim().isNotEmpty) return en.trim();
    for (final value in map.values) {
      if (value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  String titleForLang(String lang) => _pickLocalized(titles, lang);
  String bodyForLang(String lang) => _pickLocalized(bodies, lang);
  String actionLabelForLang(String lang) => _pickLocalized(actionLabels, lang);

  bool isVisibleFor({
    required String lang,
    required Iterable<String> dismissedIds,
    DateTime? nowUtc,
  }) {
    if (id.trim().isEmpty) return false;
    if (dismissedIds.contains(id)) return false;
    if (isExpiredAt(nowUtc ?? DateTime.now().toUtc())) return false;
    if (!matchesLanguage(lang)) return false;
    if (titleForLang(lang).isEmpty && bodyForLang(lang).isEmpty) return false;
    return true;
  }

  static Map<String, String> _parseLocalizedMap(dynamic raw, int maxLen) {
    if (raw is String) {
      final clean = raw.trim();
      if (clean.isEmpty) return const {};
      final clipped = clean.length > maxLen ? clean.substring(0, maxLen) : clean;
      return {'fa': clipped, 'en': clipped};
    }
    if (raw is Map) {
      final out = <String, String>{};
      raw.forEach((k, v) {
        if (k == null || v == null) return;
        final key = k.toString().trim().toLowerCase();
        final val = v.toString().trim();
        if (key.isEmpty || val.isEmpty) return;
        out[key] = val.length > maxLen ? val.substring(0, maxLen) : val;
      });
      return Map.unmodifiable(out);
    }
    return const {};
  }

  static AppAnnouncement? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    if (raw['enabled'] == false) return null;

    final id = (raw['id']?.toString() ?? '').trim();
    if (!_idPattern.hasMatch(id)) return null;

    DateTime? expiresAt;
    final rawExpires = raw['expires_at']?.toString().trim() ?? '';
    if (rawExpires.isNotEmpty) {
      expiresAt = DateTime.tryParse(rawExpires)?.toUtc();
      if (expiresAt == null) return null;
    }

    final titles = _parseLocalizedMap(raw['title'], maxTitleLength);
    final bodies = _parseLocalizedMap(raw['body'], maxBodyLength);
    if (titles.isEmpty && bodies.isEmpty) return null;

    final rawSeverity = (raw['severity']?.toString() ?? 'info').trim().toLowerCase();
    final severity = allowedSeverities.contains(rawSeverity) ? rawSeverity : 'info';

    final rawUrl = (raw['action_url']?.toString() ?? '').trim();
    final safeUrl = isValidActionUrl(rawUrl) ? rawUrl : '';
    final labels = safeUrl.isNotEmpty
        ? _parseLocalizedMap(raw['action_label'], maxActionLabelLength)
        : const <String, String>{};

    final langs = <String>[];
    final rawLangs = raw['languages'];
    if (rawLangs is List) {
      for (final item in rawLangs.take(16)) {
        final code = (item?.toString() ?? '').trim().toLowerCase();
        if (code.isNotEmpty && !langs.contains(code)) {
          langs.add(code);
        }
      }
    }

    return AppAnnouncement(
      id: id,
      severity: severity,
      titles: titles,
      bodies: bodies,
      actionUrl: safeUrl,
      actionLabels: labels,
      expiresAtUtc: expiresAt,
      languages: List.unmodifiable(langs),
    );
  }
}

/// Immutable snapshot of the 4-store app version & update status.
class AppUpdateState {
  static const Object _announcementSentinel = Object();

  final StoreChannel channel;
  final String installedVersion;
  final int installedBuild;
  final String latestVersion;
  final int latestBuild;
  final int minRequiredBuild;
  final String deepLinkUrl;
  final String storeWebUrl;
  final String shareUrl;
  final String releaseNotesFa;
  final String releaseNotesEn;
  final AppAnnouncement? announcement;
  final bool isChecking;

  const AppUpdateState({
    required this.channel,
    this.installedVersion = AppConfig.appVersionName,
    this.installedBuild = AppConfig.appBuildNumber,
    this.latestVersion = '',
    this.latestBuild = 0,
    this.minRequiredBuild = 0,
    this.deepLinkUrl = '',
    this.storeWebUrl = '',
    this.shareUrl = '',
    this.releaseNotesFa = '',
    this.releaseNotesEn = '',
    this.announcement,
    this.isChecking = false,
  });

  /// True ONLY when the server reports a strictly newer build (`latestBuild > installedBuild`)
  /// for the active [StoreChannel].
  bool get hasUpdate => latestBuild > installedBuild && latestBuild > 0;

  /// True when the installed build is older than `minRequiredBuild` (force update).
  bool get isForceUpdate =>
      minRequiredBuild > installedBuild && minRequiredBuild > 0;

  /// Human-readable latest version string (e.g. `3.8.0+36` or `3.8.0`).
  String get formattedLatestVersion {
    final cleanVer = latestVersion.trim();
    if (cleanVer.isNotEmpty && latestBuild > 0) {
      return '$cleanVer+$latestBuild';
    }
    if (cleanVer.isNotEmpty) return cleanVer;
    if (latestBuild > 0) return '+$latestBuild';
    return AppConfig.appVersionBuild;
  }

  /// Localized release notes if provided by the server, or empty string.
  String releaseNotesForLang(String lang) {
    final isRtlLang = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    if (isRtlLang && releaseNotesFa.trim().isNotEmpty) {
      return releaseNotesFa.trim();
    }
    if (releaseNotesEn.trim().isNotEmpty) {
      return releaseNotesEn.trim();
    }
    return releaseNotesFa.trim();
  }

  AppUpdateState copyWith({
    StoreChannel? channel,
    String? installedVersion,
    int? installedBuild,
    String? latestVersion,
    int? latestBuild,
    int? minRequiredBuild,
    String? deepLinkUrl,
    String? storeWebUrl,
    String? shareUrl,
    String? releaseNotesFa,
    String? releaseNotesEn,
    Object? announcement = _announcementSentinel,
    bool? isChecking,
  }) {
    return AppUpdateState(
      channel: channel ?? this.channel,
      installedVersion: installedVersion ?? this.installedVersion,
      installedBuild: installedBuild ?? this.installedBuild,
      latestVersion: latestVersion ?? this.latestVersion,
      latestBuild: latestBuild ?? this.latestBuild,
      minRequiredBuild: minRequiredBuild ?? this.minRequiredBuild,
      deepLinkUrl: deepLinkUrl ?? this.deepLinkUrl,
      storeWebUrl: storeWebUrl ?? this.storeWebUrl,
      shareUrl: shareUrl ?? this.shareUrl,
      releaseNotesFa: releaseNotesFa ?? this.releaseNotesFa,
      releaseNotesEn: releaseNotesEn ?? this.releaseNotesEn,
      announcement: identical(announcement, _announcementSentinel)
          ? this.announcement
          : (announcement as AppAnnouncement?),
      isChecking: isChecking ?? this.isChecking,
    );
  }
}

/// Manages 4-store in-app update checks (Cafe Bazaar, Myket, Google Play, Apple App Store)
/// and store-aware app sharing links.
class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  /// Injectable HTTP client for deterministic unit/widget tests.
  @visibleForTesting
  static http.Client? httpClientForTesting;

  /// Injectable active store channel override for deterministic testing.
  @visibleForTesting
  static StoreChannel? channelOverrideForTesting;

  /// Injectable installed build number override for deterministic testing.
  @visibleForTesting
  static int? installedBuildOverrideForTesting;

  static StoreChannel get activeChannel =>
      channelOverrideForTesting ?? StoreChannel.currentBuildChannel;

  static int get activeInstalledBuild =>
      installedBuildOverrideForTesting ?? AppConfig.appBuildNumber;

  final ValueNotifier<AppUpdateState> state = ValueNotifier<AppUpdateState>(
    AppUpdateState(channel: StoreChannel.currentBuildChannel),
  );

  DateTime? _lastCheckedAt;
  bool _forceSheetShownForSession = false;

  /// Resets state for deterministic unit and widget tests.
  @visibleForTesting
  void resetForTesting() {
    _lastCheckedAt = null;
    _forceSheetShownForSession = false;
    state.value = AppUpdateState(
      channel: activeChannel,
      installedBuild: activeInstalledBuild,
    );
  }

  /// Whether the non-dismissible force-update sheet has already been triggered in this session.
  bool get forceSheetShownForSession => _forceSheetShownForSession;
  void markForceSheetShown() => _forceSheetShownForSession = true;

  /// Canonical web store URL for a given [StoreChannel] and package ID.
  static String defaultStoreWebUrl(
    StoreChannel channel, {
    String packageId = AppConfig.androidPackageId,
  }) {
    final pkg = packageId.trim().isEmpty
        ? 'com.faridamp.anipricealert'
        : packageId.trim();
    switch (channel) {
      case StoreChannel.cafeBazaar:
        return 'https://cafebazaar.ir/app/$pkg';
      case StoreChannel.myket:
        return 'https://myket.ir/app/$pkg';
      case StoreChannel.googlePlay:
        return 'https://play.google.com/store/apps/details?id=$pkg';
      case StoreChannel.appStore:
        return '';
      case StoreChannel.direct:
        return 'https://play.google.com/store/apps/details?id=$pkg';
    }
  }

  /// Canonical native deep link for opening the app page directly inside the store client.
  static String defaultStoreDeepLink(
    StoreChannel channel, {
    String packageId = AppConfig.androidPackageId,
  }) {
    final pkg = packageId.trim().isEmpty
        ? 'com.faridamp.anipricealert'
        : packageId.trim();
    switch (channel) {
      case StoreChannel.cafeBazaar:
        return 'bazaar://details?id=$pkg';
      case StoreChannel.myket:
        return 'myket://details?id=$pkg';
      case StoreChannel.googlePlay:
        return 'market://details?id=$pkg';
      case StoreChannel.appStore:
      case StoreChannel.direct:
        return '';
    }
  }

  /// Localized store name for UI badges and buttons (`کافه‌بازار`, `مایکت`, `Google Play`, `App Store`).
  static String storeDisplayName(StoreChannel channel, String lang) {
    switch (channel) {
      case StoreChannel.cafeBazaar:
        return AppStrings.get('store_name_cafebazaar', lang);
      case StoreChannel.myket:
        return AppStrings.get('store_name_myket', lang);
      case StoreChannel.googlePlay:
        return AppStrings.get('store_name_googleplay', lang);
      case StoreChannel.appStore:
        return AppStrings.get('store_name_appstore', lang);
      case StoreChannel.direct:
        return AppStrings.get('store_name_direct', lang);
    }
  }

  /// Resolves the best public URL to include when the user shares the app with friends.
  String resolveShareUrl({StoreChannel? channelOverride}) {
    final current = state.value;
    if (AppConfig.appShareUrl.trim().isNotEmpty) {
      return AppConfig.appShareUrl.trim();
    }
    if (current.shareUrl.trim().isNotEmpty) {
      return current.shareUrl.trim();
    }
    if (current.storeWebUrl.trim().isNotEmpty) {
      return current.storeWebUrl.trim();
    }
    return defaultStoreWebUrl(channelOverride ?? current.channel);
  }

  /// Builds the localized invite message and opens the native share sheet.
  Future<bool> shareApp({required String lang}) async {
    final url = resolveShareUrl();
    final text = AppStrings.tr('share_app_message', lang, {'url': url});
    final subject = AppStrings.get('share_app_title', lang);
    return AppLifecycleHelper.shareAppText(text: text, subject: subject);
  }

  /// Opens the active store's app page (tries native store deep-link first, then falls back to HTTPS web URL).
  Future<bool> openStoreForUpdate({StoreChannel? channelOverride}) async {
    final current = state.value;
    final ch = channelOverride ?? current.channel;
    final deep = current.deepLinkUrl.trim().isNotEmpty
        ? current.deepLinkUrl.trim()
        : defaultStoreDeepLink(ch);
    final web = current.storeWebUrl.trim().isNotEmpty
        ? current.storeWebUrl.trim()
        : defaultStoreWebUrl(ch);

    if (deep.isNotEmpty) {
      final openedDeep = await AppLifecycleHelper.openExternalUrl(deep);
      if (openedDeep) return true;
    }
    if (web.isNotEmpty) {
      return AppLifecycleHelper.openExternalUrl(web);
    }
    return false;
  }

  /// Queries `GET /api/app-version` on the server and updates [state].
  /// Throttled to once every 15 minutes unless [force] is true.
  Future<AppUpdateState> checkForUpdate({
    bool force = false,
    StoreChannel? channelOverride,
  }) async {
    final ch = channelOverride ?? activeChannel;
    final installedBuild = activeInstalledBuild;

    final now = DateTime.now();
    if (!force &&
        _lastCheckedAt != null &&
        now.difference(_lastCheckedAt!) < const Duration(minutes: 15)) {
      return state.value;
    }

    state.value = state.value.copyWith(
      channel: ch,
      installedBuild: installedBuild,
      isChecking: true,
    );

    final base = ServerAlertService.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/api/app-version');
    final client = httpClientForTesting ?? http.Client();
    final shouldCloseClient = httpClientForTesting == null;

    try {
      final response = await client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map) {
          _lastCheckedAt = now;
          final parsed = _parseServerPayload(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
            channel: ch,
            installedBuild: installedBuild,
          );
          state.value = parsed;
          return parsed;
        }
      }
    } catch (_) {
      // Network offline or timeout: silently keep current state without disturbing the user.
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }

    final fallback = state.value.copyWith(
      channel: ch,
      installedBuild: installedBuild,
      isChecking: false,
    );
    state.value = fallback;
    return fallback;
  }

  AppUpdateState _parseServerPayload(
    Map<String, dynamic> data, {
    required StoreChannel channel,
    required int installedBuild,
  }) {
    final pkg = (data['package_id']?.toString() ?? '').trim().isNotEmpty
        ? data['package_id'].toString().trim()
        : AppConfig.androidPackageId;
    final topShareUrl = (data['share_url']?.toString() ?? '').trim();

    String notesFa = '';
    String notesEn = '';
    final rawNotes = data['release_notes'];
    if (rawNotes is Map) {
      notesFa = (rawNotes['fa']?.toString() ?? '').trim();
      notesEn = (rawNotes['en']?.toString() ?? '').trim();
    }

    String latestVer = '';
    int latestBuild = 0;
    int minBuild = 0;
    String deepLink = defaultStoreDeepLink(channel, packageId: pkg);
    String webUrl = defaultStoreWebUrl(channel, packageId: pkg);

    final rawStores = data['stores'];
    if (rawStores is Map) {
      final storeKey = channel.storageKey;
      final storeObj = rawStores[storeKey] ?? rawStores['direct'];
      if (storeObj is Map) {
        latestVer = (storeObj['latest_version']?.toString() ?? '').trim();
        latestBuild = _toInt(storeObj['latest_build']);
        minBuild = _toInt(storeObj['min_required_build']);
        final customDeep = (storeObj['deep_link_url']?.toString() ?? '').trim();
        final customWeb = (storeObj['store_url']?.toString() ?? '').trim();
        if (customDeep.isNotEmpty) deepLink = customDeep;
        if (customWeb.isNotEmpty) webUrl = customWeb;
      }
    }

    final announcement = AppAnnouncement.tryFromJson(data['announcement']);

    return AppUpdateState(
      channel: channel,
      installedVersion: AppConfig.appVersionName,
      installedBuild: installedBuild,
      latestVersion: latestVer,
      latestBuild: latestBuild,
      minRequiredBuild: minBuild,
      deepLinkUrl: deepLink,
      storeWebUrl: webUrl,
      shareUrl: topShareUrl,
      releaseNotesFa: notesFa,
      releaseNotesEn: notesEn,
      announcement: announcement,
      isChecking: false,
    );
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? 0;
    return 0;
  }
}
