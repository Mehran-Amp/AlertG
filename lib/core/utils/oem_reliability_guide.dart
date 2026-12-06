import 'app_lifecycle_helper.dart';

/// Normalized Android OEM family used for tailored 24/7 keep-alive instructions
/// and exact deep-link routing in Reliability Settings and First-Launch Onboarding.
enum OemFamily {
  samsung,
  xiaomi,
  huawei,
  oppo,
  oneplus,
  vivo,
  asus,
  meizu,
  lenovo,
  nokia,
  stock,
}

/// Detected Android device metadata and brand-tailored keep-alive guidance.
class OemDeviceGuide {
  final String manufacturer;
  final String brand;
  final String model;
  final int sdkInt;
  final OemFamily family;
  final bool hasExactAutostart;

  const OemDeviceGuide({
    required this.manufacturer,
    required this.brand,
    required this.model,
    required this.sdkInt,
    required this.family,
    required this.hasExactAutostart,
  });

  static const OemDeviceGuide generic = OemDeviceGuide(
    manufacturer: '',
    brand: '',
    model: '',
    sdkInt: 0,
    family: OemFamily.stock,
    hasExactAutostart: false,
  );

  static Future<OemDeviceGuide> detect() async {
    final map = await AppLifecycleHelper.getDeviceOemInfo();
    if (map == null) return generic;
    return OemDeviceGuide.fromMap(map);
  }

  factory OemDeviceGuide.fromMap(Map<String, dynamic> map) {
    final manufacturer = (map['manufacturer'] as String? ?? '').trim();
    final brand = (map['brand'] as String? ?? '').trim();
    final model = (map['model'] as String? ?? '').trim();
    final sdkInt = (map['sdkInt'] is num) ? (map['sdkInt'] as num).toInt() : 0;
    final hasExact = map['hasExactAutostart'] == true;
    final familyRaw = (map['oemFamily'] as String? ?? '').trim().toLowerCase();

    final family = _parseFamily(familyRaw, '$manufacturer $brand');
    return OemDeviceGuide(
      manufacturer: manufacturer,
      brand: brand,
      model: model,
      sdkInt: sdkInt,
      family: family,
      hasExactAutostart: hasExact,
    );
  }

  static OemFamily _parseFamily(String familyRaw, String fallbackRaw) {
    final probe = familyRaw.isNotEmpty ? familyRaw : fallbackRaw.toLowerCase();
    if (probe.contains('samsung')) return OemFamily.samsung;
    if (probe.contains('xiaomi') || probe.contains('redmi') || probe.contains('poco')) {
      return OemFamily.xiaomi;
    }
    if (probe.contains('huawei') || probe.contains('honor')) return OemFamily.huawei;
    if (probe.contains('oppo') || probe.contains('realme')) return OemFamily.oppo;
    if (probe.contains('oneplus')) return OemFamily.oneplus;
    if (probe.contains('vivo') || probe.contains('iqoo')) return OemFamily.vivo;
    if (probe.contains('asus')) return OemFamily.asus;
    if (probe.contains('meizu')) return OemFamily.meizu;
    if (probe.contains('lenovo')) return OemFamily.lenovo;
    if (probe.contains('nokia') || probe.contains('hmd')) return OemFamily.nokia;
    return OemFamily.stock;
  }

  /// Whether this brand enforces aggressive background app killing that needs
  /// an explicit OEM Autostart / Never-Sleeping step in addition to Android Doze.
  bool get needsOemBackgroundStep => family != OemFamily.stock || hasExactAutostart;

  /// Whether locking the app in Recent Apps is helpful on this OEM.
  bool get benefitsFromRecentLock =>
      family == OemFamily.xiaomi ||
      family == OemFamily.huawei ||
      family == OemFamily.oppo ||
      family == OemFamily.vivo ||
      family == OemFamily.oneplus;

  /// Clean human-readable device name (e.g., "Samsung SM-S928B" or "Xiaomi Redmi Note 13").
  String deviceLabel({required bool isFa}) {
    final brandName = brandDisplayName(isFa: isFa);
    if (model.isEmpty) return brandName;
    if (model.toLowerCase().startsWith(manufacturer.toLowerCase()) && manufacturer.isNotEmpty) {
      return model;
    }
    return '$brandName · $model';
  }

  String brandDisplayName({required bool isFa}) {
    switch (family) {
      case OemFamily.samsung:
        return isFa ? 'سامسونگ (One UI)' : 'Samsung (One UI)';
      case OemFamily.xiaomi:
        return isFa ? 'شیائومی / پوکو (MIUI / HyperOS)' : 'Xiaomi / POCO (MIUI / HyperOS)';
      case OemFamily.huawei:
        return isFa ? 'هواوی / آنر (EMUI / MagicOS)' : 'Huawei / Honor (EMUI / MagicOS)';
      case OemFamily.oppo:
        return isFa ? 'اوپو / ریلمی (ColorOS)' : 'Oppo / Realme (ColorOS)';
      case OemFamily.oneplus:
        return isFa ? 'وان‌پلاس (OxygenOS)' : 'OnePlus (OxygenOS)';
      case OemFamily.vivo:
        return isFa ? 'ویوو (FuntouchOS)' : 'Vivo / iQOO (FuntouchOS)';
      case OemFamily.asus:
        return isFa ? 'ایسوس (ZenUI)' : 'ASUS (ZenUI)';
      case OemFamily.meizu:
        return isFa ? 'میزو (Flyme)' : 'Meizu (Flyme)';
      case OemFamily.lenovo:
        return isFa ? 'لنوو' : 'Lenovo';
      case OemFamily.nokia:
        return isFa ? 'نوکیا' : 'Nokia';
      case OemFamily.stock:
        if (manufacturer.isNotEmpty) return manufacturer;
        return isFa ? 'اندروید استاندارد' : 'Standard Android';
    }
  }

  /// Short title for the OEM Autostart / Background step.
  String autostartTitle({required bool isFa}) {
    switch (family) {
      case OemFamily.samsung:
        return isFa
            ? 'شروع خودکار و برنامه‌های همیشه بیدار سامسونگ'
            : 'Samsung Auto-Run & Never Sleeping Apps';
      case OemFamily.xiaomi:
        return isFa
            ? 'شروع خودکار (Autostart) شیائومی'
            : 'Xiaomi Autostart Permission';
      case OemFamily.huawei:
        return isFa
            ? 'مدیریت راه‌اندازی (App Launch) هواوی'
            : 'Huawei / Honor App Launch';
      case OemFamily.oppo:
      case OemFamily.oneplus:
        return isFa
            ? 'اجازه اجرای پس‌زمینه و شروع خودکار'
            : 'Background Activity & Auto-Launch';
      case OemFamily.vivo:
        return isFa
            ? 'مجوز شروع خودکار پس‌زمینه ویوو'
            : 'Vivo Background Autostart';
      default:
        return isFa
            ? 'فعال‌سازی شروع خودکار (Autostart)'
            : 'Enable Background Autostart';
    }
  }

  /// Exact 1-2 line instruction telling the user what to tap on the opened screen.
  String autostartInstruction({required bool isFa}) {
    switch (family) {
      case OemFamily.samsung:
        return isFa
            ? 'در صفحه بازشده، وارد «محدودیت‌های مصرف پس‌زمینه ← برنامه‌هایی که هرگز به خواب نمی‌روند» (یا لیست شروع خودکار) شوید و SignalAlert را اضافه کنید.'
            : 'In the opened Samsung screen, open "Never sleeping apps" (or Auto-run list) and add SignalAlert so One UI never puts it to sleep.';
      case OemFamily.xiaomi:
        return isFa
            ? 'در لیست شروع خودکار (Autostart) که باز می‌شود، کلید SignalAlert را روشن کنید.'
            : 'In the opened Autostart list, toggle ON SignalAlert so MIUI/HyperOS keeps alerts alive.';
      case OemFamily.huawei:
        return isFa
            ? 'در صفحه راه‌اندازی برنامه (App Launch)، مدیریت خودکار SignalAlert را خاموش و ۳ گزینه اجرا در پس‌زمینه را روشن کنید.'
            : 'In App Launch, disable "Manage automatically" for SignalAlert and enable all 3 background toggles.';
      case OemFamily.oppo:
      case OemFamily.oneplus:
        return isFa
            ? 'در صفحه بازشده، گزینه شروع خودکار (Auto-launch) و فعالیت پس‌زمینه را برای SignalAlert فعال کنید.'
            : 'Enable Auto-launch and Allow background activity for SignalAlert in the opened settings screen.';
      case OemFamily.vivo:
        return isFa
            ? 'در مدیر شروع پس‌زمینه، کلید SignalAlert را روشن کنید.'
            : 'Enable SignalAlert inside Background Autostart Manager.';
      default:
        return isFa
            ? 'در تنظیمات برنامه، مطمئن شوید اجرای پس‌زمینه برای SignalAlert محدود نشده است.'
            : 'Ensure background execution is allowed for SignalAlert in app settings.';
    }
  }

  /// Button label for launching the exact OEM screen.
  String autostartButtonLabel({required bool isFa}) {
    switch (family) {
      case OemFamily.samsung:
        return isFa ? 'باز کردن تنظیمات پس‌زمینه سامسونگ' : 'Open Samsung Background Limits';
      case OemFamily.xiaomi:
        return isFa ? 'باز کردن لیست Autostart شیائومی' : 'Open Xiaomi Autostart List';
      case OemFamily.huawei:
        return isFa ? 'باز کردن App Launch هواوی' : 'Open Huawei App Launch';
      default:
        return isFa ? 'باز کردن تنظیمات شروع خودکار' : 'Open Autostart Settings';
    }
  }

  /// Short concise battery instruction per brand.
  String batteryInstruction({required bool isFa}) {
    switch (family) {
      case OemFamily.samsung:
        return isFa
            ? 'با یک کلیک، مصرف باتری را روی «بدون محدودیت (Unrestricted)» قرار دهید تا در حالت قفل صفحه قطع نشود.'
            : 'Tap once to grant unrestricted battery so Samsung Doze never pauses live alerts.';
      case OemFamily.xiaomi:
        return isFa
            ? 'معافیت باتری را تایید کنید (در MIUI گزینه «بدون محدودیت / No restrictions» را انتخاب نمایید).'
            : 'Grant battery exemption (in MIUI select "No restrictions" for SignalAlert).';
      default:
        return isFa
            ? 'با یک کلیک معافیت از بهینه‌سازی باتری را فعال کنید تا پایش پس‌زمینه هرگز متوقف نشود.'
            : 'Tap once to exempt SignalAlert from battery optimization so alerts arrive with zero delay.';
    }
  }
}
