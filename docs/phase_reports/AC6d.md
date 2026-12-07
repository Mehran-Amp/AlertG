# گزارش فاز AC6d — پیام‌ها و ادعای آلارم مهمان هنگام ورود

- **وضعیت:** `DONE` (تأییدشده روی ویندوز PC مالک: `all GREEN` — `+769 passed, 0 skipped, 0 failed` و `0` خطای آنالایزر)
- **کامیت(ها):** بر پایه‌ی `14e6536` + رفع هشدار `@visibleForTesting` و هماهنگی گارد ۴۰۹ (تأییدشده سبز روی PC مالک).
- **فایل‌های تغییریافته (بدون هیچ فایل PR-gated):**
  - `lib/core/services/server_alert_service.dart`
  - `lib/core/services/auth_service.dart`
  - `lib/app/navigation/app_shell.dart`
  - `lib/core/localization/locales/{ar,ckb,de,en,es,fa,fr,ru,tr,zh}.dart`
  - `test/auth_login_claim_test.dart` (جدید)
  - `docs/phase_reports/AC6d.md` (جدید)
  - `docs/phase_reports/INDEX.md`

---

## ۱. رفتار پیاده‌سازی‌شده

1. **ادعای خودکار آلارم‌های مهمان و بازخوانی ابری پس از `setSession`:**
   - در `AuthService.signInWithGoogle` و `AuthService.signInWithTelegram` بلافاصله پس از `setSession` (فقط در ورود جدید، نه هنگام لینک‌کردن روش دوم روی نشست فعال)، تابع `ServerAlertService.claimAndRestoreOnLogin` فراخوانی می‌شود:
     1. `POST /api/alerts/claim` با `fcm_token` و هدر `Authorization: Bearer <session_token>` (`claimGuestAlerts`).
     2. `GET /api/alerts/<acct_id>?fcm_token=<token>` (`restoreUserAlertsFromCloud`) و بارگذاری مجدد `JsonAlertRuleRepository` (`await repo.load(syncToServer: false)`).
     3. اگر `claimed_count > 0` باشد، مقدار `ServerAlertService.claimedAlertsNoticeCount.value = claimedCount` تنظیم می‌شود.
2. **پیام‌های SnackBar در `AppShell` (۱۰ زبان):**
   - `AppShell` به `ServerAlertService.claimedAlertsNoticeCount` و `ServerAlertService.sessionExpiredNoticePending` گوش می‌دهد و پیام بومی‌سازی‌شده‌ی «N آلارم به حساب شما اضافه شد» (`auth_alerts_claimed_notice`) و پیام انقضای نشست (`auth_session_expired_notice`) را به‌صورت یک‌بارمصرف نمایش می‌دهد.
3. **رعایت R2 هنگام بازخوانی ابری در ورود:**
   - اگر `sync_pending.flag` فعال باشد، قوانین محلی جدیدتر در `restoreUserAlertsFromCloud` بازنویسی نمی‌شوند و هم‌زمان قوانین غیرمتعارض حساب ابری با قوانین محلی بر اساس UUID ادغام می‌گردند (بدون حذف یا تکرار).
4. **ورود روی گوشی جدید و بازگشت گوشی قبلی به مهمان (طبق X1):**
   - هنگام دریافت `409 {"status":"transferred"}` روی گوشی قبلی (در `_doHandleDeviceTransferred`)، علاوه بر پاک‌سازی قوانین محلی و چرخش توکن FCM طبق X1، نشست `AuthService` نیز با `await _activeAuthService.clear()` پاک می‌شود تا گوشی قبلی به حالت مهمان برگردد و در صورت ورود مجدد کاربر روی آن گوشی، آلارم‌های حساب بازگردانی شوند.

---

## ۲. تست‌های اجراشده

- **محیط کانتینر (بررسی برابری ۱۰ زبان با اسکریپت پایتون):**
  ```text
  lib/core/localization/locales/ar.dart 629
  lib/core/localization/locales/ckb.dart 629
  lib/core/localization/locales/de.dart 629
  lib/core/localization/locales/en.dart 629
  lib/core/localization/locales/es.dart 629
  lib/core/localization/locales/fa.dart 629
  lib/core/localization/locales/fr.dart 629
  lib/core/localization/locales/ru.dart 629
  lib/core/localization/locales/tr.dart 629
  lib/core/localization/locales/zh.dart 629
  ALL 10 LOCALES PARITY OK
  ```
- **روی ویندوز PC مالک (اجراشده و تأییدشده توسط مالک):**
  ```text
  flutter test --no-pub test/auth_login_claim_test.dart test/localization_parity_test.dart
  00:02 +11: All tests passed!

  flutter test --no-pub test/auth_login_claim_test.dart test/server_alert_auth_header_test.dart
  powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
  all GREEN (+769 passed, 0 skipped, 0 failed; analyze: 0 issues)
  ```

---

## ۳. تصمیم‌های فنی و ریسک‌ها

- در تست‌های واحدی که `AuthService` را با `httpClient` تزریق‌شده و بدون تنظیم `ServerAlertService.httpClientForTesting` اجرا می‌کنند (`auth_google_flow_test.dart` و `auth_telegram_flow_test.dart`)، فراخوانی شبکه‌ای پس از ورود انجام نمی‌شود تا هیچ تماس شبکه‌ای واقعی ناخواسته‌ای در تست‌های ایزوله رخ ندهد.
- هیچ فایل PR-gated و هیچ منطق بازاری تغییر نکرده است.

---

## ۴. نیاز به تست دستی مالک

- پس از سبز شدن `check.ps1` روی PC، نوبت به **`CHECKPOINT-P`** (تست دو گوشی واقعی توسط مالک) می‌رسد.
