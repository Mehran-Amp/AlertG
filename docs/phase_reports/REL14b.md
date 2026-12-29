# گزارش فاز REL14b — حذف آدرس‌های HTTP از `candidateUrls`

- **تاریخ:** 2026-12-28
- **محدوده:** فقط حذف دو آدرس cleartext HTTP از لیست `candidateUrls` در `lib/features/widgets/server_status_button.dart`.
- **وضعیت:** انجام شد؛ در این کانتینر `.git`، `flutter`، `dart` و `pwsh` در دسترس نیستند، بنابراین `git pull` و `.\check.ps1 -SkipPull` باید روی سیستم مالک اجرا شوند.

## فایل‌های تغییرکرده و جدید

1. `lib/features/widgets/server_status_button.dart`
   - از لیست `candidateUrls` (خطوط ۵۳ تا ۵۸) دو آدرس `'http://5.9.73.43:8000'` و `'http://aisocialfeed.com:8000'` حذف شدند.
   - فقط `ServerAlertService.baseUrl` و `'https://aisocialfeed.com'` باقی ماندند.
2. `docs/phase_reports/REL14b.md` (همین گزارش)

## بررسی تست‌ها و ارجاعات

- جست‌وجوی `5.9.73.43`، `aisocialfeed.com:8000` و `candidateUrls` در `lib/` و `test/` هیچ ارجاعی در تست‌ها پیدا نکرد؛ بنابراین هیچ فایل تستی تغییر نکرد.
- هیچ فایل دیگری تغییر یا حذف نشد.

## اقدام لازم توسط مالک

لطفاً روی سیستم ویندوز دستور زیر را اجرا کنید:

```powershell
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```
