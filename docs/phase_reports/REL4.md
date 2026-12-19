# گزارش فاز REL4 — غیرفعال‌سازی `usesCleartextTraffic` در ریلیز و حفظ آن صرفاً در `debug`

> **به‌روزرسانی REL5 (۱۹ دسامبر ۲۰۲۶) — وضعیت واقعی روی `main`:**
> - `usesCleartextTraffic="false"` در مانیفست اصلی روی `main` است (commit `6c84418`).
> - مانیفست `android/app/src/debug/AndroidManifest.xml` در commit `02166e1` حذف شد؛ پس **بیلد debug هم فقط HTTPS است** (دیگر override ای برای HTTP وجود ندارد). اتصال به سرور محلی روی HTTP در debug کار نمی‌کند.
> - هر دو commit مستقیم روی `main` رفتند، در حالی که `AndroidManifest.xml` فایل PR-gated است. به‌صورت بازنگرانه پذیرفته شد و تکرار نشود.
> - commit `02166e1` گزارش‌های REL4 و LEGAL1 را هم حذف کرده بود؛ در REL5 از `6c84418` بازگردانده شدند.
> - **Follow-up:** دو نشانی `http://` در `lib/features/widgets/server_status_button.dart:55-56` (`http://5.9.73.43:8000` و `http://aisocialfeed.com:8000`) در release مسدود می‌شوند و باید در فازی جدا برداشته یا به HTTPS تبدیل شوند.
> - متن زیر، گزارش اصلی فاز است و برای تاریخچه دست‌نخورده مانده.


- **وضعیت فاز:** `NEEDS_USER` *(تغییرات مانیفست در کانتینر اعمال و با XML parser بررسی شد؛ بیلدهای APK، اجرای `check.ps1 -SkipPull` و ایجاد برنچ/PR `fix/rel4-cleartext` به‌دلیل نبود `.git`، `flutter` و `pwsh` در کانتینر باید روی سیستم مالک اجرا شوند)*
- **شاخه‌ی مورد نیاز (PR اجباری — عدم پوش مستقیم روی `main`):** `fix/rel4-cleartext`
- **فایل‌های تغییریافته / ایجادشده:**
  1. `android/app/src/main/AndroidManifest.xml` *(تغییر `android:usesCleartextTraffic` از `"true"` به `"false"`)*
  2. `android/app/src/debug/AndroidManifest.xml` *(فایل جدید — دارای `xmlns:tools` و `android:usesCleartextTraffic="true"` + `tools:replace="android:usesCleartextTraffic"` روی `<application>`)*
  3. `docs/phase_reports/REL4.md`
  4. `docs/phase_reports/INDEX.md`

---

## ۱. خلاصه تغییرات مانیفست

1. در `android/app/src/main/AndroidManifest.xml` (خط ۲۴) ویژگی `android:usesCleartextTraffic="true"` به `android:usesCleartextTraffic="false"` تغییر یافت تا بیلدهای `release` و `profile` اجازه‌ی ترافیک HTTP رمزنگاری‌نشده ندهند.
2. فایل `android/app/src/debug/AndroidManifest.xml` ایجاد شد تا صرفاً در بیلدهای `debug` (برای اتصال به سرور محلی روی شبکه‌ی داخلی) مقدار `android:usesCleartextTraffic="true"` با `tools:replace="android:usesCleartextTraffic"` جایگزین شود.
3. هیچ فایل کد یا تنظیم دیگری تغییر داده نشد.

---

## ۲. نتیجه‌ی `grep -rn "http://" lib`

خروجی واقعی در کانتینر:
```text
$ grep -rn "http://" lib
lib/features/widgets/server_status_button.dart:55:      'http://5.9.73.43:8000',
lib/features/widgets/server_status_button.dart:56:      'http://aisocialfeed.com:8000',
```

- **توضیح:** در `lib/features/widgets/server_status_button.dart` دو آدرس غیر-HTTPS برای تست سلامت سرور (`http://5.9.73.43:8000` و `http://aisocialfeed.com:8000`) در کنار `'https://aisocialfeed.com'` وجود دارد. طبق دستور (`هیچ فایل دیگری را تغییر نده`) این فایل تغییر داده نشد؛ با `usesCleartextTraffic="false"` در بیلد `release` این دو نشانی `http://` توسط اندروید مسدود می‌شوند و فقط مسیر `https://` کار خواهد کرد.

---

## ۳. بررسی‌های انجام‌شده در کانتینر و موارد باقی‌مانده روی PC مالک

### الف) بررسی واقعی در کانتینر (`XML`)
```text
XML OK: android/app/src/main/AndroidManifest.xml -> usesCleartextTraffic=false, tools:replace=None
XML OK: android/app/src/debug/AndroidManifest.xml -> usesCleartextTraffic=true, tools:replace=android:usesCleartextTraffic
```

### ب) دستورات اجرا نشده در کانتینر (نیازمند اجرا روی سیستم ویندوز مالک)
در کانتینر `.git`، `flutter` و `pwsh` نصب نیستند؛ بنابراین روی سیستم خود به‌ترتیب اجرا کنید:
```powershell
git pull origin main
git checkout -b fix/rel4-cleartext
flutter build apk --debug
flutter build apk --release --dart-define=API_KEY=000000
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```
و پس از تأیید سبز بودن بیلدها و `check.ps1 -SkipPull`، خروجی را ثبت و روی شاخه‌ی `fix/rel4-cleartext` کامیت/PR باز کنید (مستقیم روی `main` پوش نکنید):
```powershell
git add android/app/src/main/AndroidManifest.xml android/app/src/debug/AndroidManifest.xml docs/phase_reports/REL4.md docs/phase_reports/INDEX.md
git commit -m "fix(android): disable cleartext traffic in release and allow only in debug manifest"
git push -u origin fix/rel4-cleartext
```
