import 'locales/ar.dart';
import 'locales/ckb.dart';
import 'locales/de.dart';
import 'locales/en.dart';
import 'locales/es.dart';
import 'locales/fa.dart';
import 'locales/fr.dart';
import 'locales/ru.dart';
import 'locales/tr.dart';
import 'locales/zh.dart';

/// Modular 10-language localization facade with exact RTL/LTR detection,
/// canonical English fallback, and `{param}` placeholder interpolation.
class AppStrings {
  AppStrings._();

  static const List<String> supportedLanguages = [
    'fa',
    'en',
    'ckb',
    'ar',
    'tr',
    'de',
    'es',
    'fr',
    'ru',
    'zh',
  ];

  static bool isRtl(String lang) {
    return lang == 'fa' || lang == 'ar' || lang == 'ckb';
  }

  static String getArrow(String lang) {
    return isRtl(lang) ? '←' : '→';
  }

  static const Map<String, Map<String, String>> _translations = {
    'fa': stringsFa,
    'en': stringsEn,
    'ckb': stringsCkb,
    'ar': stringsAr,
    'tr': stringsTr,
    'de': stringsDe,
    'es': stringsEs,
    'fr': stringsFr,
    'ru': stringsRu,
    'zh': stringsZh,
  };

  /// Exposed read-only map of all locale dictionaries for automated parity verification.
  static Map<String, Map<String, String>> get allLocales => _translations;

  /// Returns localized string by [key] for selected [lang]. Fallbacks cleanly to English.
  static String get(String key, [String lang = 'fa']) {
    final map = _translations[lang] ?? stringsEn;
    return map[key] ?? stringsEn[key] ?? key;
  }

  /// Returns localized string with `{name}` placeholder interpolation.
  static String tr(String key, String lang, [Map<String, String>? params]) {
    var value = get(key, lang);
    if (params == null || params.isEmpty) return value;
    for (final entry in params.entries) {
      value = value.replaceAll('{${entry.key}}', entry.value);
    }
    return value;
  }
}
