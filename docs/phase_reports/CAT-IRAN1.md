# گزارش فاز CAT-IRAN1 — همگام‌سازی خودکار کاتالوگ صرافی‌های ایرانی (`tabdeal` و `kifpool`)

> **تاریخ:** ۲۰۲۶-۱۲-۲۴  
> **دامنه:** فقط سرور (هیچ فایل PR-gated مثل `app/models.py` یا `server.py` تغییر نکرد)  
> **علت مشکل:** `crypto_catalog_sync_job` از طریق `sync_all_crypto_catalogs()` فقط `get_supported_crypto_exchanges()` را می‌خواند که عمداً `category == 'iran_crypto'` را کنار می‌گذارد (۱۶ صرافی جهانی). در مقابل، `get_crypto_catalogs_status()` هر ۱۸ صرافی فعال (۱۶ جهانی + ۲ ایرانی `tabdeal` و `kifpool`) را بررسی می‌کند؛ بنابراین `tabdeal.json` و `kifpool.json` از `2026-11-08` کهنه مانده و `/health` با `stale_count=2` در حالت `degraded` می‌ماند.

---

## ۱. تغییرات انجام‌شده

### الف) `app/markets/crypto_catalog.py`
1. افزودن تابع `get_syncable_crypto_exchanges() -> List[str]`:
   - خروجی = صرافی‌های فعال جهانی (`get_supported_crypto_exchanges()`) + صرافی‌های فعال `category == 'iran_crypto'` (`tabdeal`، `kifpool`) از `app.markets.crypto_registry._CRYPTO_EXCHANGES` (مجموعاً ۱۸ صرافی فعال).
2. تغییر `sync_all_crypto_catalogs()` به استفاده از `get_syncable_crypto_exchanges()` به‌جای `get_supported_crypto_exchanges()`.
   - جداسازی خطا (failure isolation) حفظ شد (`try/except` مجزا برای هر صرافی).
   - فیلد `total_exchanges` در گزارش خروجی به‌صورت پویا برابر `len(syncable)` است (در وضعیت فعلی ۱۸).
3. **بدون تغییر نگه داشته شد:** `get_supported_crypto_exchanges()` و `SUPPORTED_CRYPTO_EXCHANGES` همچنان ۱۶ صرافی جهانی را برمی‌گردانند.
4. هیچ تغییری در `app/models.py`، `server.py` یا `check_and_alert_stale_catalogs()` نیاز نشد.

### ب) `tests/test_crypto_catalog_builder.py`
1. به‌روزرسانی `test_08_failure_isolation_between_exchanges` به استفاده‌ی پویا از `get_syncable_crypto_exchanges()` (بدون hardcode کردن عدد ۱۶/۱۸).
2. افزودن ۳ تست جدید (با mock شبکه):
   - `test_13_sync_all_calls_all_syncable_exchanges`: همه‌ی صرافی‌های فعال جهانی + ایرانی (۱۸ تا) در `sync_all_crypto_catalogs` فراخوانی و همگام می‌شوند (از جمله `tabdeal` و `kifpool`).
   - `test_14_sync_all_tabdeal_failure_isolated`: خطای `RuntimeError` در `tabdeal` مانع موفقیت `kifpool` و بقیه‌ی ۱۶ صرافی جهانی نمی‌شود (`error_code == "INTERNAL_ERROR"` و `success_count == len(syncable) - 1`).
   - `test_15_supported_crypto_exchanges_excludes_iran_crypto`: `get_supported_crypto_exchanges()` و `SUPPORTED_CRYPTO_EXCHANGES` همچنان دقیقاً ۱۶ صرافی جهانی را برمی‌گردانند و `tabdeal` و `kifpool` را شامل نمی‌شوند.

---

## ۲. نتایج تأیید در محیط کانتینر (با mock شبکه)

- `python3 -m py_compile app/markets/crypto_catalog.py tests/test_crypto_catalog_builder.py`: **OK**
- `python3 -m unittest tests/test_crypto_catalog_builder.py -v`: **Ran 15 tests in 0.273s — OK**
- `python3 -m unittest tests/test_catalog_health_route.py -v`: **Ran 4 tests in 0.067s — OK**
- `python3 -m unittest tests/test_catalog_staleness_alert.py -v`: **Ran 2 tests in 0.020s — OK**
- `python3 -m unittest tests/test_crypto_symbols_api.py -v`: **Ran 11 tests in 0.025s — OK**

> **محدودیت محیط کانتینر:** `pytest` و `fastapi` در این کانتینر نصب نیستند؛ بنابراین اجرای کامل `pytest` سرور (شامل `tests/test_server_startup_catalog_sync.py`) و `scripts/check_server.sh` باید روی `server360` انجام شود.

---

## ۳. دستورات اجرا و معیار قبول روی `server360` (کار مالک)

```bash
cd ~/AlertG1/AlertG
git pull
pytest -q
bash scripts/check_server.sh
./run_server.sh restart
```

**معیار قبول (۲ ساعت پس از restart، بعد از اجرای دوره‌ای `crypto_catalog_sync_job`):**
- فایل‌های `tabdeal.json` و `kifpool.json` هر دو تازه‌سازی شوند.
- در `/health`: `stale_count=0` و `status=ok`.

---

## ۴. نتایج واقعی تأییدشده روی `server360` (کامیت `d069576`)

```text
pytest -q:
1159 passed, 1 skipped, 8 warnings, 48 subtests passed in 75.76s (0:01:15)

scripts/check_server.sh:
commit : d069576 (0 new commit(s) pulled)
[OK]   test           : 1159 passed, 1 skipped, 8 warnings, 48 subtests passed in 75.51s (0:01:15)
[OK]   secrets        : no secret/key/user-data files tracked
[OK]   single_process : 1 active uvicorn process (PID 2173021)
time   : 1m 18s
RESULT : GREEN

./run_server.sh restart:
[OK] ANI PriceAlert Server & All Sub-services started successfully!
  PID : 2314262
```

- **وضعیت نهایی:** **قبول‌شده (ACCEPTED) روی `server360` ✅**

---

## ۵. تأیید نهایی `/health` و تازه‌سازی کاتالوگ‌های ایرانی روی `server360` (۲۰۲۶-۱۲-۲۴)

- `status`: **`"healthy"`**
- `total_exchanges` (global compat): **`16`**
- `total_active_exchanges`: **`18`** (`total_global_exchanges: 16`, `total_iran_exchanges: 2`)
- `healthy_count`: **`18`** | `stale_count`: **`0`** | `oldest_catalog_age_minutes`: **`26.1`**
- `tabdeal`: `file_exists: true`, `total_pairs: 1021`, `updated_at: "2026-12-24T10:42:12Z"`, `is_stale: false`, `error: null` (`463K Dec 24 11:42 /home/aisocial/b/crypto_catalogs/tabdeal.json`)
- `kifpool`: `file_exists: true`, `total_pairs: 2382`, `updated_at: "2026-12-24T10:42:12Z"`, `is_stale: false`, `error: null` (`1.1M Dec 24 11:42 /home/aisocial/b/crypto_catalogs/kifpool.json`)
