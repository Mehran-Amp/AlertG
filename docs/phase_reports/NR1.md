# فاز NR1 — ACK صادقانه و هم‌ترازی timeoutها (فقط کلاینت)

## محدوده و فایل‌های تغییر‌یافته
- `lib/core/services/server_alert_service.dart`
- `lib/core/services/delivery_ack_service.dart`
- `lib/core/services/fcm_notification_service.dart`
- `test/delivery_ack_service_test.dart`
- `docs/phase_reports/NR1.md`

بدون تغییر در `app/`، بدون تغییر در رفتار نمایش نوتیفیکیشن، و بدون تغییر در `docs/phase_reports/INDEX.md` (ردیف توسط مالک اضافه می‌شود).

## تغییرات انجام‌شده
1. **نتیجه‌ی واقعی `DeliveryAckService.flush()`**:
   - کلاس `DeliveryAckFlushResult` با فیلدهای `sent`، `remaining`، `timedOut` و getter `allSent` (`!timedOut && remaining == 0`) اضافه شد.
   - `flush()` به‌جای `Future<void>`، مقدار واقعی `Future<DeliveryAckFlushResult>` برمی‌گرداند و برای تماس‌های هم‌زمان از همان `Completer` (single-flight) استفاده می‌کند.
   - فایل ACK روی دیسک فقط در صورت پاسخ موفق (`200`) حذف می‌شود؛ در صورت خطای شبکه یا timeout روی دیسک باقی می‌ماند.
   - callerهای دیگر (`background_service_manager.dart`، `app_shell.dart`) مقدار برگشتی را نادیده می‌گیرند و نیازی به تغییر نداشتند.
2. **ثبت صادقانه‌ی لاگ `alert.ack`**:
   - متد `@visibleForTesting FCMNotificationService.enqueueFlushAndLogAck(deliveryId, source: source)` اضافه شد و در `handleAlertDataMap` جایگزین `.timeout(5s, onTimeout: () {})` قبلی شد.
   - فقط در صورت `result.allSent` مقدار `acked` ثبت می‌شود؛ در غیر این صورت دقیقاً یکی از `ack.timeout` یا `ack.deferred` نوشته می‌شود.
3. **هم‌ترازی timeoutها روی ثابت مشترک ۸ ثانیه**:
   - `DeliveryAckService.ackTimeout = Duration(seconds: 8)` (با `timeoutOverride` مخصوص تست و `effectiveTimeout`) تعریف شد.
   - پارامتر اختیاری `Duration? timeout` به `ServerAlertService.post(...)` اضافه شد (مقدار پیش‌فرض همچنان ۱۰ ثانیه برای سایر endpointها حفظ شده است).
   - ارسال ACK در `DeliveryAckService._post()` و انتظار روی `flush().timeout(...)` در `enqueueFlushAndLogAck()` هر دو از `DeliveryAckService.effectiveTimeout` (پیش‌فرض ۸ ثانیه) استفاده می‌کنند.
4. **مقداردهی `ServerAlertService.initialize()` در پس‌زمینه**:
   - درون `firebaseMessagingBackgroundHandler` داخل بلوک `try/catch` فراخوانی شد تا خطای آن با `ServiceLogger.logError('fcm.bg.serverInit', ...)` ثبت شود و هرگز مانع نمایش نوتیفیکیشن نگردد.
5. **حذف ثبت تکراری `FirebaseMessaging.onBackgroundMessage`**:
   - بلوک دوم ثبت `onBackgroundMessage` پس از بررسی حذف شد، چون بلوک اول داخل همان شرط `_firebaseInitialized && !_handlersRegistered` و با همان گارد `registerBackgroundHandler` قبل از بقیه‌ی تنظیمات اجرا می‌شد و بلوک دوم صرفاً تکراری بود.
   - تست `test/fcm_background_handler_test.dart` همچنان دقیقاً یک بار ثبت در حالت `registerBackgroundHandler: true` و صفر بار در حالت `false` را تأیید می‌کند.

## تست‌های واحد اضافه‌شده (`test/delivery_ack_service_test.dart`)
- حفظ کامل ۵ تست قبلی + افزودن تست‌های NR1:
  - پیش‌فرض ۸ ثانیه‌ای ثابت مشترک `DeliveryAckService.ackTimeout` و `effectiveTimeout`.
  - صحت فیلدهای `sent`، `remaining`، `timedOut`، `allSent` در حالت‌های موفق، `false` و `TimeoutException`.
  - **(الف)** `flush` موفق ← ثبت `acked` (بدون `ack.timeout`/`ack.deferred`) و حذف فایل ACK.
  - **(ب)** `TimeoutException` و همچنین `flush` کندتر از `effectiveTimeout` (`50ms`) ← ثبت `ack.timeout`، هرگز `acked`، و باقی ماندن فایل روی دیسک.
  - **(ج)** خطای شبکه (`Exception`) ← ثبت `ack.deferred`، هرگز `acked`/`ack.timeout`، و باقی ماندن فایل روی دیسک.
  - **(د)** پاسخ غیرموفق (`false`) ← ثبت `ack.deferred`، هرگز `acked`، و باقی ماندن فایل روی دیسک.
- برای جلوگیری از وابستگی به `path_provider` و نشت وضعیت استاتیک `_cachedFile`، خروجی `ServiceLogger` از طریق override موقت `debugPrint` داخل `try/finally` گرفته می‌شود (بدون تغییر `service_logger.dart`).

## وضعیت راستی‌آزمایی و محدودیت محیط
- این محیط فاقد `flutter`، `dart`، `pwsh` و `.git` است؛ بنابراین اجرای تست‌های Flutter، اسکریپت `check.ps1` و `git diff --stat` در این محیط ممکن **نبود** و ادعای سبز بودن آن نمی‌شود.
- پذیرش نهایی (روی PC مالک، بدون `git add -A` به‌دلیل تغییر نامرتبط ۴ فایل golden PNG):

```powershell
git pull origin main
flutter test --no-pub test/delivery_ack_service_test.dart test/fcm_background_handler_test.dart
.\check.ps1 -SkipPull
git add lib/core/services/server_alert_service.dart lib/core/services/delivery_ack_service.dart lib/core/services/fcm_notification_service.dart test/delivery_ack_service_test.dart docs/phase_reports/NR1.md
git commit -m "fix(NR1): report real ACK flush outcome and align background ACK timeout"
git diff --stat HEAD~1 HEAD
git push origin main
```

## خروجی واقعی PC
- **commit**: `0ebf4b2` (روی `origin/main` موجود است)
- **`flutter test --no-pub test/delivery_ack_service_test.dart test/fcm_background_handler_test.dart`**: `00:02 +14: All tests passed!`
- **`git diff --stat HEAD~1 HEAD`**:
```text
 docs/phase_reports/NR1.md                       |  56 +++++++++
 lib/core/services/delivery_ack_service.dart     |  88 +++++++++++---
 lib/core/services/fcm_notification_service.dart |  79 ++++++++----
 lib/core/services/server_alert_service.dart     |   9 +-
 reports/soak_test_48h_report.json               |  41 -------
 reports/soak_test_checkpoint.json               |  22 ----
 test/delivery_ack_service_test.dart             | 153 ++++++++++++++++++++++++
 7 files changed, 343 insertions(+), 105 deletions(-)
```
- **`powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull`**:
```text
commit : 0ebf4b2 (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +813 passed, 0 skipped, 0 failed
[OK]   identity : applicationId = com.faridamp.pricealarm
[OK]   secrets  : no secret/key files tracked
time   : 0m 44s
RESULT : GREEN
```
