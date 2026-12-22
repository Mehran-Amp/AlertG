# فاز NR2 — صفحه‌ی سلامت اعلان‌ها، راهنمای OEM باتری و بازخورد heartbeat (فقط کلاینت)

## محدوده و فایل‌های تغییر‌یافته
- `lib/core/services/device_health_service.dart`
- `lib/features/settings/pages/notification_health_page.dart`
- `lib/features/settings/widgets/device_health_card.dart`
- `lib/core/localization/locales/{fa,en,ckb,ar,tr,de,es,fr,ru,zh}.dart`
- `test/device_health_service_test.dart`
- `test/notification_health_nr2_test.dart` (جدید)
- `docs/phase_reports/NR2.md` (جدید)

بدون تغییر در سمت سرور (`app/`)، بدون تغییر در فایل‌های PR-gated، و بدون دست زدن به `docs/phase_reports/INDEX.md`.

## تغییرات انجام‌شده
1. **«آخرین بیداری پس‌زمینه» در `NotificationHealthPage`**:
   - متدهای `parseLastBackgroundWakeup(logContent)` (پشتیبان از `[fcm.bg] handler entered`، `[health] heartbeat OK` و `[alert.ack] acked` در `service_log.txt`)، `parseLastHeartbeatTime(healthRecord)` و `latestWakeupTime(...)` به `DeviceHealthService` اضافه شدند.
   - مقدار جدید با برچسب بومی‌شده‌ی `nh_last_bg_wakeup` در بخش همگام‌سازی و نبض سلامت نمایش داده می‌شود.
2. **راهنمای باتری مخصوص Xiaomi/Redmi، OPPO و Samsung با لینک مستقیم**:
   - از `OemDeviceGuide.detect()` برای تشخیص سازنده‌ی گوشی و `batteryGuideKeyForOem(family)` برای انتخاب راهنمای اختصاصی (`xiaomi`, `oppo`, `samsung`, یا fallback عمومی) استفاده شده است.
   - کارت راهنما (`nh_oem_battery_guide`) **فقط وقتی `battery_unrestricted == false`** نمایش داده می‌شود و دو دکمه‌ی مستقیم دارد: `openBatteryOptimizationSettings()` و `openAutostartSettings()` (با fallback به `openAppSettings()`).
   - روی دستگاه‌های نیازمند قفل در Recents (`xiaomi`, `oppo` و...) نکته‌ی کوتاه `nh_recent_lock_tip` نیز نمایش داده می‌شود.
3. **بازخورد دکمه‌ی «Send heartbeat»**:
   - `HeartbeatSendStatus` (`idle`, `sending`, `success`, `failed`)، `HeartbeatSendResult` و `sendHeartbeatDetailed(...)` اضافه شدند (`sendHeartbeat(...)` قبلی برای سازگاری کامل حفظ شده است).
   - `formatHeartbeatFeedback(...)` متن محلی‌شده تولید می‌کند: در حال ارسال، موفق (با ساعت `HH:mm`)، یا ناموفق (با دلیل کوتاه مثل `nh_hb_err_timeout`، `nh_hb_err_network`، `nh_hb_err_server` با کد HTTP، یا `nh_hb_err_no_user`).
   - بازخورد هم زیر دکمه (پایدار، در `NotificationHealthPage` و `DeviceHealthCard`) و هم در `SnackBar` نمایش داده می‌شود.
4. **یک خط لاگ در `service_log.txt` برای موفقیت/شکست هر heartbeat**:
   - هر فراخوانی `sendHeartbeatDetailed(...)` (شامل مسیر واقعی HTTP، `postOverride`، خطای timeout، خطای شبکه و `userId` خالی) دقیقاً یک خط `[health] heartbeat OK ...` یا `[health] heartbeat FAIL ...` ثبت می‌کند (بدون `user_id` یا توکن).
5. **بومی‌سازی کامل ۱۰ زبان (پاریتی کامل `localization_parity_test`)**:
   - ۲۰ کلید `nh_*` به هر ۱۰ فایل `lib/core/localization/locales/*.dart` با تطابق دقیق کلیدها و placeholderها (`{time}`، `{reason}`، `{code}`) اضافه شدند.

## وضعیت راستی‌آزمایی و محدودیت محیط
- این محیط فاقد `flutter`، `dart`، `pwsh` و `.git` است؛ بنابراین اجرای تست‌های Flutter و `check.ps1` در این محیط ممکن **نبود**.
- بررسی پاریتی کلیدها و placeholderهای هر ۱۰ فایل locale با `python3` انجام شد: **`en keys: 667` — `PARITY OK across all 10 locales!`** (تعداد کلیدها، غیرخالی بودن و تطابق placeholderها در هر ۱۰ زبان).

### دستورهای پذیرش روی PC (پس از کپی/push فایل‌های NR2)
```powershell
flutter test --no-pub test/device_health_service_test.dart test/notification_health_nr2_test.dart test/localization_parity_test.dart test/settings_reliability_diagnostics_test.dart
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```

## خروجی واقعی PC
- **commit**: `7541f82` (اصلاح `logFile.readAsStringSync()` برای رفع `pumpAndSettle timed out` داخل `FakeAsync` در تست ویجت)
- **`powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull`**:
```text
commit : 7541f82 (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +819 passed, 0 skipped, 0 failed
[OK]   identity : applicationId = com.faridamp.pricealarm
[OK]   secrets  : no secret/key files tracked
time   : 0m 35s
RESULT : GREEN
```
