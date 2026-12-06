# AlertG Pre-Release Master Plan — Phase Reports Index

| ID | status | commit(s) | server tests (p/s/f) | flutter (p/s/f or NOT RUN) | needs user? |
|---|---|---|---|---|---|
| A1 | DONE | `e00e6c2`, `2d20829` (`app/ops/disk_quota.py` + `A1.md`؛ گروه A+B در `20fc523` نهایی شد) | pytest (`server360`): 1041/1/0 (CP1 GREEN) | NOT RUN (no Flutter files changed in A1) | No |
| A2 | NEEDS_USER | `e00e6c2` (فقط گزارش `docs/phase_reports/A2.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `du`/`ls` on `server360` for `~/venv_verify` & `~/.trash` |
| A3 | DONE | `46d754f`, `e00e6c2` (گزارش ممیزی `docs/RECENT_FEATURES_AUDIT.md` و `docs/phase_reports/A3.md`) | NOT RUN (report only) | NOT RUN (report only) | No (fed directly into A4) |
| A4 | DONE | `e00e6c2`, `20fc523` (مخفی‌سازی اشتراک پشت `ENFORCE_SUBSCRIPTION`) | NOT RUN (no server files changed) | `check.ps1` (`20fc523`, CP1 GREEN): analyze 0 issues; test 646/0/0 (GREEN) | Optional veto — default Master Plan decision applied (subscription UI hidden when `ENFORCE_SUBSCRIPTION=false`) |
| B1 | DONE | `e00e6c2`, `20fc523` (`quiet_hours.dart` + منطق ساعات سکوت در `AppSettings`/`SettingsService`) | NOT RUN (app-only) | `check.ps1` (`20fc523`, CP1 GREEN): analyze 0 issues; test 646/0/0 (GREEN) | No |
| B2 | DONE | `e00e6c2`, `20fc523` (`AlertRule.breakThroughQuiet` + گیت `NotificationService`) | NOT RUN (app-only; `raw_rule` round-trip verified read-only) | `check.ps1` (`20fc523`, CP1 GREEN): analyze 0 issues; test 646/0/0 (GREEN) | No |
| B3 | DONE | `e00e6c2`, `2d20829`, `137ce6f`, `20fc523` (UI ساعات سکوت در ۱۰ زبان + نوشتن اتمیک `settings.json`) | NOT RUN (app-only) | `check.ps1` (`20fc523`, CP1 GREEN): analyze 0 issues; test 646/0/0 (GREEN) | No |
| C1 | DONE | `0731695`, `287e398` (سمت سرور: `/api/transfer/create` و `/api/transfer/redeem`؛ نیازمند PR جداگانه در صورت ادغام روی شاخه محافظت‌شده) | pytest (`server360`): 1058/1/0 (CP2 GREEN) | NOT RUN (server-only) | Completed (CP2 GREEN) |
| C2 | DONE | `0731695`, `287e398` (سمت سرور: گارد `409 {"status":"transferred"}` روی `app/routes/alerts.py` — طبق قانون ۰.۲ نیازمند PR جداگانه) | pytest (`server360`): 1058/1/0 (CP2 GREEN) | NOT RUN (server-only) | Completed (CP2 GREEN) |
| C3 | DONE | `0731695`, `287e398`, `5a1a33d`, `cfabbbd` (صفحه انتقال دستگاه، بازیابی مهمان و پاک‌سازی 409 در ۱۰ زبان) | NOT RUN (app-only) | `check.ps1` (`cfabbbd`, CP2 GREEN): analyze 0 issues; test 656/0/0 (GREEN) | 2-phone real-device smoke test by owner |
| D1 | DONE | `46401f2`, `55e6318` (بخش «درباره» و لینک‌های `AppConfig` + پل بومی `openExternalUrl`) | NOT RUN (app-only) | `check.ps1` (`55e6318`, CP3 GREEN): analyze 0 issues; test 665/0/0 (GREEN) | Supply `PRIVACY_POLICY_URL`, `TERMS_URL`, `SUPPORT_EMAIL` when ready (empty by default hides rows) |
| D2 | DONE | `46401f2`, `a8e2ed8`, `fd0ab51`, `8ef35c1`, `55e6318`, `ee7450d` (`POST /api/device/erase` + پاک‌سازی کامل داده‌های دستگاه) | pytest (`server360`): 1061/1/0 (CP3 GREEN) | `check.ps1` (`55e6318`, CP3 GREEN): analyze 0 issues; test 665/0/0 (GREEN) | Completed (CP3 GREEN) |
| D3 | DONE | `46401f2`, `55e6318` (فقط گزارش `docs/STORE_DATA_SAFETY.md` و `docs/phase_reports/D3.md`) | NOT RUN (report only) | NOT RUN (report only) | No |
| D4 | DONE | `46401f2`, `55e6318` (فقط گزارش `docs/PLAY_PERMISSIONS.md` و `docs/phase_reports/D4.md`) | NOT RUN (report only) | NOT RUN (report only) | No (manifest untouched per spec) |
| E1 | DONE | `2313113`, `41b5fc6`, `7edda00` (`market_next_open_utc` و `server_now_utc` در سرور؛ شامل `app/models.py` و `app/routes/alerts.py` — نیازمند PR جداگانه) | pytest (`server360`): GREEN (`tests/test_market_next_open_utc.py`, CP4 GREEN) | NOT RUN (server-only) | Reminder: keep `app/models.py` & `app/routes/alerts.py` on a separate PR |
| E2 | DONE | `2313113`, `41b5fc6`, `7edda00` (مدل `AlertRule`، همگام‌سازی و `clockOffset` در حافظه) | NOT RUN (app-only) | `check.ps1` (`7edda00`, CP4 GREEN): analyze 0 issues; test 675/0/0 (GREEN, 36s) | Completed (CP4 GREEN) |
| E3 | DONE | `2313113`, `41b5fc6`, `7edda00` (`formatCountdown(Duration)` + کلیدهای ۱۰ زبان) | NOT RUN (app-only) | `check.ps1` (`7edda00`, CP4 GREEN): analyze 0 issues; test 675/0/0 (GREEN, 36s) | Completed (CP4 GREEN) |
| E4 | DONE | `2313113`, `41b5fc6`, `7edda00` (نمایش شمارش معکوس روی کارت واچ‌لیست و پیام «همین حالا بررسی کن») | NOT RUN (app-only) | `check.ps1` (`7edda00`, CP4 GREEN): analyze 0 issues; test 675/0/0 (GREEN, 36s) | Completed (CP4 GREEN) |
| E5 | DONE | `2313113`, `41b5fc6`, `7edda00` (یکسان‌سازی شمارش معکوس رویدادهای بازار در `EventScheduleFormatter`) | NOT RUN (app-only) | `check.ps1` (`7edda00`, CP4 GREEN): analyze 0 issues; test 675/0/0 (GREEN, 36s) | Completed (CP4 GREEN) |
| F1 | DONE | `2264a20` (فقط گزارش `docs/phase_reports/F1.md` بر مبنای کد CP4 `7edda00`) | NOT RUN (report only; CP5 GREEN) | NOT RUN (report only; inherits CP4 `7edda00` 675/0/0, CP5 GREEN) | Optional polish Q: brand/bot handle alignment |
| F2 | DONE | `2264a20` (فقط گزارش `docs/phase_reports/F2.md` — SKIPPED چون F1 سلامت مسیر اشتراک تصویر را تأیید کرد) | NOT RUN (not triggered) | NOT RUN (not triggered) | No |
| G1 | NEEDS_USER | `2264a20` (فقط رانبوک `docs/KEY_ROTATION_RUNBOOK.md` و `docs/phase_reports/G1.md`) | NOT RUN (runbook only) | NOT RUN (runbook only) | Yes — execute secret rotation + branch protection on `main` |
| G2 | DONE | `2264a20` (فقط گزارش تصمیم `docs/IB17B_DECISION.md` و `docs/phase_reports/G2.md`) | NOT RUN (report only) | NOT RUN (report only) | No (Option A server-only kept) |
| G3 | NEEDS_USER | `2264a20` (فقط گزارش فنی `docs/TSETMC_USAGE_NOTES.md` و `docs/phase_reports/G3.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — TSETMC licensing/permission review |
| G4 | NEEDS_USER | `2264a20` (فقط گزارش `docs/phase_reports/G4.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `server360` log/status check for cutover date |
| G5 | DONE | `2264a20` (فقط چک‌لیست `docs/RELEASE_CHECKLIST.md` و `docs/phase_reports/G5.md`؛ خلاصه‌ی نهایی در `FINAL_SUMMARY.md` با تأیید CP5 GREEN) | NOT RUN (docs only; CP5 GREEN) | NOT RUN (docs only; CP5 GREEN) | Pre-build items: keystore, `applicationId`, D1 URLs, rotated `API_KEY` |
| Group H | LOCKED | — (NOT STARTED) | NOT RUN | NOT RUN | Locked until owner says `"start iOS"` |
| W0 | DONE | `41dde23` (`docs: add widget smoke test documentation` — فقط مستندات `docs/WIDGET_SMOKE_TEST.md` و `docs/phase_reports/W0.md`) | NOT RUN (docs only) | NOT RUN (docs only) | Yes — اجرای تست دستی ۱۱بندی `docs/WIDGET_SMOKE_TEST.md` روی گوشی واقعی |
| T0 | DONE | `37f13a2`, `831de45` (`test: add diagnostic tests T0` + `docs: update T0 diagnostic test report`) | pytest (`server360`): 1068/1/0 + 48 subtests (GREEN) | `check.ps1 -SkipPull` (`37f13a2`): analyze 0 issues; +686/0/4 (4 intentional diagnostic FAILs on Claims 2–5) | No |
| R1 | DONE | `a911983`, `ad8af78` (`fix(alert_engine): lock and reload disk in repository updates` + `docs: mark R1 as done in index and status reports`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`ad8af78`): analyze 0 issues; +687/0/3 (Claim 4 **PASS**) | No |
| R2 | DONE | `a62fc50` (`fix(R2): preserve local rules when sync_pending is set`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`a62fc50`): analyze 0 issues; +688/0/2 (Claim 5 **PASS**) | No |
| R3 | DONE | `5a835a4` (`fix(R3): sync is_active and last_triggered_at`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`5a835a4`): analyze 0 issues; +691/0/1 (Claim 2 + R3 tests **PASS**) | No |
| R4 | DONE | `375c2bc`, `c969918` (`fix(R4): close absolutePriceChange rule when triggerMode is oneShot` + `docs(R4): mark R4 as done in index and report`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`375c2bc`): analyze 0 issues; **+693/0/0 (RESULT : GREEN)** | No |
| M1 | DONE | `694cf2e`, `1bbad2a`, `234ab71` (`feat: add bourse status localization and widget support` + `docs: update M1 status to DONE in reports` + `docs: record M1 side changes`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`694cf2e`): analyze 0 issues; **+698/0/0 (RESULT : GREEN)** | تست دستی ویجت اسکرول‌دار روی گوشی (بند ۱ `M1.md`) |
| M1b | DONE | `9397e9f`, `234ab71` (`refactor: improve Iran Bourse alert synchronization` + ثبت مستندات در `234ab71`؛ بدون تغییر `checker.py`/`storage.py`/`alerts.py`) | pytest (`server360`): `1070/1/0` + `48 subtests` (GREEN) و `test_iran_bourse_api.py`: `29/0/0` (GREEN) | `flutter analyze`: 0 issues; `flutter test`: **+700/0/0 (GREEN)** | تست دستی بورس روی گوشی پس از ری‌استارت `server360` و نصب بیلد جدید (بند ۲ `M1.md`) |
| M2 | DONE | `d67df69`, `2dbb536`, `4870f69` (`feat(i18n): add new market status localization keys` + `docs: update M2 status and commit tracking` + `docs: mark M2 as DONE after successful PC verification`) | NOT RUN (app-only؛ هیچ فایل سروری تغییر نکرد) | `check.ps1` (`1109977` / `4870f69`): analyze 0 issues; **+707/0/0 (RESULT : GREEN, 36s–59s)** | No |
| تغییرات خارج از فاز با مجوز مالک | DONE | `85a2729`, `db260db`, `f8a0d65`, `b75627a`, `694cf2e`, `9397e9f`, `5e03da6`, `3ffe4d4`, `1109977`, `b1f389c`, `63e64f0`, `72e05bd`, `ff4b9f9`, `b646269` — افزودن ویجت‌های دسته‌بندی بازارها (`85a2729`)، بهبود بارگذاری و بازطراحی ویجت `date-ticker` با کارت ساعت و لیست اسکرول‌دار (`db260db`, `f8a0d65`, `b75627a`, `694cf2e`)، بهبود همگام‌سازی بورس (`9397e9f`)، همگام‌سازی رویدادها و بومی‌سازی/تراز چپ‌چین و رفع چشمک‌زدن ویجت‌ها (`5e03da6`, `3ffe4d4`, `72e05bd`, `ff4b9f9`, `b646269`) و بازطراحی بنر و دسته‌بندی هوشمند نوتیفیکیشن‌ها (`1109977`, `b1f389c`, `63e64f0`). | pytest (`server360` روی `9397e9f`): `1070/1/0` + `48 subtests` (GREEN) | `check.ps1` (`63e64f0`): analyze 0 issues; **+708/0/0 (RESULT : GREEN)** (`72e05bd` قرمز بود؛ نتیجه‌ی `check.ps1` روی `ff4b9f9`/`b646269`: `unknown`) | تست دستی ویجت‌ها روی گوشی و اجرای `check.ps1` روی آخرین کامیت |
| **آخرین کامیت سبز** | **GREEN** | `63e64f0` — تاریخ UTC: `2026-12-05T22:43:35Z` (`2026-12-05T20:43:35-02:00`) *(آخرین کامیت HEAD فعلی `b646269` در `2026-12-05T23:34:00Z` است که نتیجه‌ی `check.ps1` آن هنوز `unknown` است)* | آخرین `pytest` شناخته‌شده (`9397e9f` روی `server360`): `1070 passed, 1 skipped, 0 failed` (`+ 48 subtests passed`)؛ نتیجه‌ی `pytest` روی `63e64f0`/`b646269`: `unknown` (تغییرات بعدی app-only بوده‌اند) | آخرین `check.ps1` سبز تأییدشده (`63e64f0`): `analyze : No issues found`؛ `test : +708 passed, 0 skipped, 0 failed` (`RESULT : GREEN, 39s`)؛ نتیجه‌ی `check.ps1` روی `b646269`: `unknown` | اجرای `check.ps1` روی HEAD فعلی (`b646269`) |

---

## ریسک‌ها

> **توضیح درباره کامیت `85a2729` (فقط واقعیت، بدون حدس):**
> در محیط کانتینر پوشه‌ی `.git` وجود ندارد (`git show --stat 85a2729` با خطای `fatal: not a git repository` برمی‌گردد) و در هیچ فایلی از مخزن فعلی اشاره‌ای به شناسه‌ی `85a2729` ثبت نشده است؛ بنابراین **تغییرات دقیق داخل کامیت `85a2729` قابل مشاهده نیست و اینجا حدس زده نمی‌شود**. برای دیدن واقعیتِ خود کامیت `85a2729` روی سیستم مالک این دو دستور را اجرا کنید:
> ```bash
> git show --stat 85a2729
> git show 85a2729
> ```
> موارد زیر **فقط واقعیت‌های مستقیماً مشاهده‌شده در فایل‌های فعلی مخزن** در حوزه‌ی فایل‌های ویجت، قفل refresh و `MainActivity.kt` هستند:

1. **فایل‌های ویجت و مرتبطِ موجود در مخزن فعلی (نیازمند تطبیق با `git show --stat 85a2729` روی سیستم مالک):**
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerAppWidgetProvider.kt` (۹۴۷ خط)
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerWidgetService.kt` (۲۴۱ خط)
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/MarketWidgetSupport.kt` (۸۳۳ خط) + ۴ پرووایدر تخصصی (`AlarmerCryptoWidgetProvider.kt`، `AlarmerStocksWidgetProvider.kt`، `AlarmerBourseWidgetProvider.kt`، `AlarmerGoldFxWidgetProvider.kt`)
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerBentoWidgetProvider.kt`، `AlarmerDateTickerWidgetProvider.kt` (۵۴۷ خط)، `AlarmerCalendarHelper.kt` (۳۵۱ خط)
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/MainActivity.kt` (۴۲۹ خط) و `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt` (۴۲۰ خط)
   - `android/app/src/main/AndroidManifest.xml` (۲۵۴ خط)، `android/app/src/main/res/values/strings.xml`، فایل‌های `res/layout/*.xml`، `res/drawable/*.xml`، `res/xml/*_widget_info.xml` و `lib/core/services/native_widget_sync_service.dart` (۱۳۱۱ خط).

2. **قفل Refresh و کول‌داون شبکه (`AlarmerAppWidgetProvider.kt` و `MarketWidgetSupport.kt`):**
   - در `AlarmerAppWidgetProvider.kt:124-128` و `251-322`، متد `refreshPricesInBackground` با `synchronized(refreshLock)` مقدار `flutter.widget_last_network_refresh_ms` (`MANUAL_REFRESH_COOLDOWN_MS = 60_000L`، `AUTO_REFRESH_MIN_INTERVAL_MS = 60_000L`) و `root.optLong("lastRefreshEpochMs", 0L)` را چک می‌کند و **قبل از** اجرای تردپول شبکه (`ExecutorService` با حداکثر ۶ ترد، سقف `MAX_REFRESH_SYMBOLS = 25` نماد یکتا، تایم‌اوت اتصال/خواندن `3500ms` و انتظار `6s`) زمان را ثبت می‌کند؛ بازارهای غیرکریپتوی بسته (`isNonCryptoMarket && !marketOpen`) از درخواست شبکه حذف می‌شوند.
   - **ریسک/نکته‌ی واقعی در کد فعلی:**
     - `SharedPreferences.edit().apply()` ناهمگام است؛ همچنین در خطوط `171` و `267` بازه‌ی `in 0 until minInterval` وجود دارد که در صورت تغییر ساعت سیستم به عقب (`elapsed < 0`)، کول‌داون صفر می‌شود.
     - در `AlarmerAppWidgetProvider.kt:490` مقدار `lastUpdated` با `SimpleDateFormat("HH:mm", Locale.US)` (ارقام لاتین) نوشته می‌شود و متد `toPersianDigits` روی آن اعمال نمی‌شود (در ویجت قدیمی همان رشته نمایش داده می‌شود، در حالی که `MarketWidgetSupport.kt:551` و `AlarmerDateTickerWidgetProvider.kt:401` در زمان رندر آن را فارسی می‌کنند).
     - در `MarketWidgetSupport.kt:268-276` مسیر `handleReceive` برای `spec.actionRefresh` یک `Thread` خام بدون `goAsync()` می‌سازد (در حال حاضر `BaseMarketWidgetProvider.onReceive` در خطوط `759-782` خودش با `goAsync()` رفرش را هندل می‌کند، اما این کد تکراریِ بدون `goAsync` در `handleReceive` باقی مانده است).

3. **تغییرات و ساختار فعلی `MainActivity.kt` (۴۲۹ خط):**
   - کانال `WIDGET_CHANNEL = "com.example.bitcoin_checker/widget"` جدا از کانال `app_lifecycle` پلاگین `AlarmerNativePlugin` نگه داشته شده تا هندلرهای TTS و `playAlarm` روی ایزولیت پس‌زمینه بازنویسی نشوند (`MainActivity.kt:21-26`).
   - `captureWidgetIntent` (`MainActivity.kt:43-68`) اکشن‌های `ACTION_OPEN_SUBSCRIPTION_PLANS` (`open_subscription_plans`) و `ACTION_OPEN_CREATE_ALERT` (`open_create_alert`) را هنگام `onCreate`/`onNewIntent` می‌گیرد و از طریق `consumePendingWidgetAction` یا `invokeMethod` تحویل می‌دهد. بر اساس کد فعلیِ پرووایدرهای ویجت، اینتنت `ACTION_OPEN_SUBSCRIPTION_PLANS` فقط وقتی `isWidgetLocked(context) == true` باشد روی ویجت بسته می‌شود.
   - در `MainActivity.kt:264` کلید `flutter.widget_hijri_offset` مستقیم با `prefs.getInt(...)` بدون `catch ClassCastException` خوانده می‌شود (برخلاف `AlarmerCalendarHelper.kt:122-126` و `171-175` که fallback برای `Long` دارد)؛ اگر روزی این کلید از سمت Dart با `SharedPreferences` به صورت `Long` ذخیره شود، خط `prefs.getInt` می‌تواند کرش دهد.

4. **شکاف‌های شناخته‌شده از خواندن کد برای تست‌های دستی `WIDGET_SMOKE_TEST.md` (بدون تغییر کد در W0):**
   - **تست ۴ (بازار بسته در Bourse):** `sourceLabel` در `native_widget_sync_service.dart:505` و `AlarmerAppWidgetProvider.kt:412` عبارت `" (بسته)"` را به `sourceLabel` اضافه می‌کند (قابل نمایش در لیست ویجت قدیمی `AlarmerWidgetService.kt:117`)، اما `MarketWidgetSupport.bindAlertTile` (`خطوط 617-730`) اصلاً فیلد `sourceLabel` و متن زمان بازگشایی را بایند نمی‌کند و هدر `AlarmerBourseWidgetProvider` فقط `"بورس تهران"` است.
   - **تست ۶ (تغییر زبان ویجت‌ها):** `AlarmerCalendarHelper.kt` برای تاریخ ویجت Date Ticker از `flutter.widget_lang` (`fa`/`en`) تبعیت می‌کند، اما عنوان‌ها و پیام‌های خالی در `MarketWidgetSupport.kt` و `AlarmerBourseWidgetProvider`/... به شکل `titleFa`/`emptyMsgFa` ثابت فارسی هستند، `AlarmerAppWidgetProvider.kt:208` رشته‌ی `"⟳ بروزرسانی"` را هاردکد دارد و `resolveTargetText` در Dart بر اساس `isIran` تصمیم می‌گیرد نه `lang`.
   - **تست ۱۱ (بعد از ریستارت گوشی):** هیچ‌کدام از ۷ `<receiver>` ویجت در `AndroidManifest.xml:83-200` اکشن `BOOT_COMPLETED` را ندارند؛ به‌روزرسانی بعد از ریبوت به ارسال `APPWIDGET_UPDATE` توسط لانچر اندروید متکی است.


