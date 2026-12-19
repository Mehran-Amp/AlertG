# گزارش فاز LEGAL1 — تکمیل متن‌های حقوقی (`privacy_policy.html` و `terms.html`)

- **وضعیت فاز:** `DONE (ویرایش و اعتبارسنجی HTML در کانتینر انجام شد؛ بدون PR — کامیت و پوش نهایی پس از `flutter test` روی سیستم مالک)`
- **فایل‌های تغییریافته / ایجادشده:**
  1. `docs/privacy_policy.html`
  2. `docs/terms.html`
  3. `docs/phase_reports/LEGAL1.md`
  4. `docs/phase_reports/INDEX.md`

---

## ۱. تغییرات اعمال‌شده در فایل‌های HTML

1. **کامنت HTML بالای هر دو فایل:**
   - در ابتدای `docs/privacy_policy.html` و `docs/terms.html` (بلافاصله پس از `<!DOCTYPE html>`) کامنتی با فهرست رشته‌های جایگزین‌شونده با نام/تماس نهایی اضافه شد:
     `AlertG`، `AlertG Team`، `@Profi_car_bot`، `mehran.aminpoor@gmail.com`.
2. **`docs/privacy_policy.html` (هر دو بخش `#fa` و `#en`، بعد از بند ۴):**
   - بند **۵. لاگ‌های سرور و نگهداری** / **5. Server Logs & Retention**
   - بند **۶. کودکان** / **6. Children**
   - بند **۷. تغییر این سیاست** / **7. Changes to This Policy**
3. **`docs/terms.html` (هر دو بخش `#fa` و `#en`، بعد از بند ۵):**
   - بند **۶. تغییر شرایط** / **6. Changes to These Terms**
4. هیچ بند حقوقی اضافه‌تری (محدودیت مسئولیت، قانون حاکم، قیمت) اضافه نشد و بقیه‌ی متن‌ها بدون تغییر باقی ماندند.

---

## ۲. بررسی `app/storage_transfer.py` و رفتار `DELETE /api/account`

بر اساس خواندن مستقیم کد در `app/storage_transfer.py`، `app/routes/auth.py`، `app/accounts.py`، `app/routes/alerts.py` و `app/routes/device_erase.py` *(فقط گزارش — هیچ متنی بر اساس این بررسی تغییر داده نشد)*:

1. **`transferred_tokens` دقیقاً چه چیزی ذخیره می‌کند؟**
   - مسیر فایل: `<DATA_DIR>/transferred_tokens.json` (`app/storage_transfer.py:33-38`).
   - ساختار ذخیره‌سازی (`app/storage_transfer.py:1-6, 49-61, 130-137`):
     ```json
     {
       "<sha256(old_token)>": {
         "new_hash": "<sha256(new_token)>",
         "ts": 1796731119
       }
     }
     ```
   - یعنی **فقط** هش یک‌طرفه‌ی ۶۴کاراکتری SHA-256 از توکن FCM قدیم (به‌عنوان کلید) و هش SHA-256 توکن جدید به همراه برچسب زمانی Unix (`ts`) نگهداری می‌شود. توکن خام FCM، شناسه‌ی حساب (`acct_id`)، ایمیل، شناسه‌ی تلگرام یا نام کاربری در این فایل **هرگز** ذخیره نمی‌شود.
2. **بعد از `DELETE /api/account` چه اتفاقی می‌افتد و آیا چیزی مرتبط با حساب می‌ماند؟**
   - مسیر `DELETE /api/account` (`app/routes/auth.py:336-398`) هشدارهای کاربر (`ALERTS_DB`)، پروفایل (`USER_PROFILES_DB`)، صف خروجی (`outbox.OUTBOX`)، ژورنال تحویل (`journal.JOURNAL`)، سلامت دستگاه (`DEVICE_HEALTH`)، و در `app/accounts.py:576-610` تمام `identities` و `sessions` (شامل `fcm_hash`) را حذف و رکورد `accounts[acct_id]` را به `deleted=True` علامت‌گذاری می‌کند.
   - این مسیر متد `erase_transfer_records_for_token(...)` را صدا **نمی‌زند** (تنها مسیر `POST /api/device/erase` در `app/routes/device_erase.py:134` آن را صدا می‌زند).
   - بنابراین اگر حسابی قبلاً هنگام ورود در گوشی جدید یک انتقال تک‌دستگاهی (`rebind_account_alerts` در `app/routes/alerts.py:858`) انجام داده باشد، جفت هش `{sha256(old_token): {new_hash, ts}}` در `transferred_tokens.json` باقی می‌ماند؛ با این حال **هیچ داده‌ای از آن مرتبط با حساب (`acct_id`، ایمیل یا شناسه‌ی تلگرام) نیست و پس از پاک‌شدن `sessions.fcm_hash` و `DEVICE_HEALTH` از روی `transferred_tokens.json` به‌هیچ‌وجه قابل انتساب به حساب حذف‌شده نیست** (مگر اینکه کسی از قبل توکن خام FCM دستگاه قدیمی را در اختیار داشته باشد و SHA-256 آن را محاسبه کند).

---

## ۳. نتیجه‌ی بررسی صحت HTML در کانتینر

```text
HTML OK: docs/privacy_policy.html (len=14299, balanced=True, no_script=True)
HTML OK: docs/terms.html (len=7925, balanced=True, no_script=True)
```
*(تگ‌های باز/بسته متوازن، وجود هر دو بخش `dir="rtl"` و `dir="ltr"`، بدون `<script>` و بدون استایل‌شیت خارجی؛ تست‌های Flutter در کانتینر اجرا نشدند چون `flutter` و `.git` در کانتینر نیستند.)*

---

## ۴. کامیت پیشنهادی روی سیستم مالک (بدون PR)

```powershell
git pull origin main
flutter analyze --no-pub lib test
flutter test --no-pub
git add docs/privacy_policy.html docs/terms.html docs/phase_reports/LEGAL1.md docs/phase_reports/INDEX.md
git commit -m "docs(legal): complete privacy policy and terms sections and placeholder audit notes"
```
