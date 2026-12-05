# AlertG Pre-Release Master Plan — Phase Reports Index

| ID | status | commit(s) | server tests (p/s/f) | flutter (p/s/f or NOT RUN) | needs user? |
|---|---|---|---|---|---|
| A1 | DONE | `20fc523` (CP1 GREEN) | pytest (`server360`): 1041/1/0 (GREEN) | NOT RUN (no Flutter files changed) | No |
| A2 | NEEDS_USER | report only (`docs/phase_reports/A2.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `du`/`ls` on `server360` for `~/venv_verify` & `~/.trash` |
| A3 | DONE | report only (`docs/phase_reports/A3.md`) | NOT RUN (report only) | NOT RUN (report only) | No (fed directly into A4) |
| A4 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (no server files changed) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | Optional veto — default Master Plan decision applied (subscription UI hidden when `ENFORCE_SUBSCRIPTION=false`) |
| B1 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (app-only) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | No |
| B2 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (app-only; `raw_rule` round-trip verified read-only) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | No |
| B3 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (app-only) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | No |
| **CP1** | **GREEN** | `20fc523` | **1041/1/0 (GREEN)** | **analyze 0 issues; 646/0/0 (GREEN)** | Completed |
| C1 | DONE (PR) | CP2 GREEN | pytest (`server360`): 1058/1/0 (GREEN) | NOT RUN (server-only) | Completed (CP2 GREEN) |
| C2 | DONE (PR) | CP2 GREEN (touches `app/routes/alerts.py` — PR-only) | pytest (`server360`): 1058/1/0 (GREEN) | NOT RUN (server-only) | Completed (CP2 GREEN) |
| C3 | DONE | CP2 GREEN | NOT RUN (app-only) | `check.ps1`: analyze 0 issues; test 656/0/0 (GREEN) | 2-phone real-device smoke test by owner |
| **CP2** | **GREEN** | CP2 verified | **1058/1/0 (GREEN)** | **analyze 0 issues; 656/0/0 (GREEN)** | Completed |
| D1 | DONE | `55e6318` (CP3 GREEN) | NOT RUN (app-only) | `check.ps1` (`55e6318`): analyze 0 issues; test 665/0/0 (GREEN) | Supply `PRIVACY_POLICY_URL`, `TERMS_URL`, `SUPPORT_EMAIL` when ready (empty by default hides rows) |
| D2 | DONE | `55e6318` (CP3 GREEN) | pytest (`server360`): 1061/1/0 (GREEN) | `check.ps1` (`55e6318`): analyze 0 issues; test 665/0/0 (GREEN) | Completed (CP3 GREEN) |
| D3 | DONE | report only (`docs/STORE_DATA_SAFETY.md`) | NOT RUN (report only) | NOT RUN (report only) | No |
| D4 | DONE | report only (`docs/PLAY_PERMISSIONS.md`) | NOT RUN (report only) | NOT RUN (report only) | No (manifest untouched per spec) |
| **CP3** | **GREEN** | `55e6318` | **1061/1/0 (GREEN)** | **analyze 0 issues; 665/0/0 (GREEN)** | Completed |
| E1 | DONE (PR) | `7edda00` / PR-only (`app/models.py` & `app/routes/alerts.py`) | pytest (`server360`): GREEN (with `tests/test_market_next_open_utc.py`) | NOT RUN (server-only) | Reminder: keep `app/models.py` & `app/routes/alerts.py` on a separate PR |
| E2 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| E3 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| E4 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| E5 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| **CP4** | **GREEN** | `7edda00` | **GREEN (`server360`)** | **analyze 0 issues; 675/0/0 (GREEN, 36s)** | Completed |
| F1 | DONE | report only (`docs/phase_reports/F1.md`) | NOT RUN (report only) | NOT RUN (report only; inherits CP4 `7edda00`) | Optional polish Q: brand/bot handle alignment |
| F2 | DONE (SKIPPED) | skipped (`docs/phase_reports/F2.md`) | NOT RUN (not triggered) | NOT RUN (not triggered) | No |
| G1 | NEEDS_USER | runbook only (`docs/KEY_ROTATION_RUNBOOK.md`) | NOT RUN (runbook only) | NOT RUN (runbook only) | Yes — execute secret rotation + branch protection on `main` |
| G2 | DONE | report only (`docs/IB17B_DECISION.md`) | NOT RUN (report only) | NOT RUN (report only) | No (Option A server-only kept) |
| G3 | NEEDS_USER | report only (`docs/TSETMC_USAGE_NOTES.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — TSETMC licensing/permission review |
| G4 | NEEDS_USER | report only (`docs/phase_reports/G4.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `server360` log/status check for cutover date |
| G5 | DONE | checklist only (`docs/RELEASE_CHECKLIST.md`) | NOT RUN (docs only) | NOT RUN (docs only) | Pre-build items: keystore, `applicationId`, D1 URLs, rotated `API_KEY` |
| **CP5** | **GREEN** | Docs/reports only since CP4 (`7edda00`) | Owner reported `RESULT : GREEN` (no code changes since CP4) | Owner reported `RESULT : GREEN` (no code changes since CP4 `7edda00`: 675/0/0) | See `NEEDS_USER` pre-release items below |
| **FINAL** | **DONE** | `docs/phase_reports/FINAL_SUMMARY.md` | — | — | Pre-release `NEEDS_USER` checklist consolidated |
| **Group H** | **LOCKED (NOT STARTED)** | — | — | — | Locked until owner says `"start iOS"` |
| W0 | DONE، فقط docs | — (نبود `.git` در کانتینر؛ کامیت جداگانه‌ی مالک: `docs: add widget smoke test`) | NOT RUN (docs only) | NOT RUN (docs only) | Yes — اجرای کامیت مستندات و بررسی `git show --stat 85a2729` روی سیستم مالک + انجام تست دستی `docs/WIDGET_SMOKE_TEST.md` |
| R1 | DONE | `ad8af78` (`fix(R1): lock and reload disk in rearmRule and setCooldown`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`ad8af78`): analyze 0 issues; +687/0/3 (Claim 4 **PASS**) | No |
| R2 | DONE | `a62fc50` (`fix(R2): preserve local rules on restore when sync_pending.flag exists`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`a62fc50`): analyze 0 issues; +688/0/2 (Claim 5 **PASS**) | No |
| R3 | DONE | `5a835a4` (`fix(R3): sync server is_active=false and last_triggered_at in refreshServerAlertStatuses`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`5a835a4`): analyze 0 issues; +691/0/1 (Claim 2 + R3 tests **PASS**) | No |
| R4 | DONE | `375c2bc` (`fix(R4): close absolutePriceChange rule when triggerMode is oneShot`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`375c2bc`): analyze 0 issues; **+693/0/0 (RESULT : GREEN)** | No |
| M1 | DONE | `694cf2e` (فایل‌های M1 + تغییرات ویجت تاریخ/ساعت روی `main`؛ جزئیات در `M1.md`) | NOT RUN (app-only; هیچ فایل سروری تغییر نکرد) | `check.ps1` (`694cf2e`): analyze 0 issues; **+698/0/0 (RESULT : GREEN)** | تست دستی ویجت اسکرول‌دار روی گوشی (بند ۱ `M1.md`) |
| M1b | DONE | `9397e9f` (همگام‌سازی و وضعیت بورس: `validation.py` + کلاینت Flutter؛ بدون تغییر `checker.py`/`storage.py`/`alerts.py`) | `server360`: `1070/1/0` + `48 subtests` (GREEN) و `test_iran_bourse_api.py`: `29/0/0` (GREEN) | `flutter analyze`: 0 issues; `flutter test`: **+700/0/0 (GREEN)** | تست دستی بورس روی گوشی پس از ری‌استارت `server360` و نصب بیلد جدید (بند ۲ `M1.md`) |
| M2 | CODE_READY / PENDING_PC_TEST | `d67df69` روی `main` (پیام کامیت `add new market status localization keys` گمراه‌کننده است؛ کد helper و تست‌ها را هم دارد) | NOT RUN (app-only؛ هیچ فایل سروری تغییر نکرد) | `PARITY_OK languages=10 keys=581` (کانتینر)؛ `check.ps1`: **NOT RUN** (فلاتر در کانتینر نیست) | Yes — اجرای `.\check.ps1` (یا `.\scripts\check.ps1`) روی PC؛ اگر GREEN شد نیازی به کامیت کد جدید نیست |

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


