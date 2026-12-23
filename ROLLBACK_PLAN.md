# طرح مکتوب بازگشت به نسخه قبل (Rollback Plan & Runbook)
## سامانه Enterprise ANI PriceAlert / ANI PriceAlert (نسخه v3.7.0)

---

### ۱. هدف و دامنه کاربرد (Purpose & Scope)
این سند دستورالعمل جامع و گام‌به‌گام برای بازگرداندن سیستم به وضعیت پایدار قبلی در صورت بروز هرگونه اختلال بحرانی، کرش غیرمنتظره، افزایش غیرمجاز نرخ خطا، یا ناهماهنگی در کاتالوگ نمادها در محیط Production ارائه می‌دهد.

---

### ۲. معیارهای ماشه‌ای رول‌بک (Rollback Trigger Criteria)
در صورت احراز هر یک از شرایط زیر، فرآیند رول‌بک باید فوراً فعال شود:
1. **افزایش نرخ خطای شبکه یا کرش**: رسیدن نرخ خطای پاسخ‌ها به بیش از **۵٪** کل درخواست‌ها در بازه ۵ دقیقه‌ای.
2. **قطعی سرویس‌دهنده‌های کلیدی**: قطع پیوسته و عدم دریافت قیمت از صرافی‌های اصلی (Yahoo Finance, Nobitex, Binance) به مدت بیش از ۱۵ دقیقه بدون جایگزینی.
3. **ناهماهنگی کاتالوگ نمادها**: نقض سقف ایمنی کاتالوگ، حذف اشتباهی بیش از ۵٪ نمادها، یا گزارش خطای Delta Sync در اپلیکیشن موبایل.
4. **نشتی حافظه یا مصرف نامتعارف منابع**: افزایش مداوم مصرف RAM (بیش از ۸۰٪ ظرفیت کانتینر) یا ری‌استارت مکرر پاد (CrashLoopBackOff).
5. **شکست در تحویل نوتیفیکیشن‌ها**: نرخ شکست FCM یا Telegram به بالای ۱۰٪ برسد.

---

### ۳. سناریوهای سه‌گانه رول‌بک و دستورات اجرایی

#### سناریوی الف: رول‌بک کاتالوگ نمادها (Catalog Rollback)
اگر در همگام‌سازی هفتگی کاتالوگ، نمادهای نامعتبر اضافه یا نمادهای فعال به اشتباه غیرفعال شده باشند:
- **روش اول (از طریق API ادمین)**:
  ```bash
  curl -X POST "https://api.yourdomain.com/api/admin/catalog/rollback" \
       -H "X-Admin-Key: $ADMIN_KEY" \
       -d "version=1"
  ```
- **روش دوم (از طریق پایتون / سرور مستقیم)**:
  ```bash
  python3 -c "from app.engine.sync import rollback_catalog; rollback_catalog(target_version=1)"
  ```
- **نتیجه**:
  - کاتالوگ به فایل اسنپ‌شات قبلی (`catalog_snapshots/snapshot_v1_*.json`) برمی‌گردد.
  - کش کلاینت‌ها با درخواست نسخه جدید، دلتای بازگشتی را دریافت و همگام می‌کنند.

---

#### سناریوی ب: قطع فوری سرویس‌دهنده مشکل‌دار از طریق Kill Switch (بدون نیاز به ری‌استارت)
اگر فقط یک Provider (مثلاً Yahoo Finance یا Nobitex) دچار قطعی، بلاک IP یا رفتار غیرعادی شده باشد:
- **تنظیم متغیر محیطی در کانتینر**:
  ```bash
  KILL_SWITCH_PROVIDERS="yahoo"
  # یا برای یک دسته خاص:
  KILL_SWITCH_CATEGORIES="macro"
  ```
- سیستم بلافاصله و با تأخیر صفر میلی‌ثانیه، درخواست‌های مربوط به آن منبع را بای‌پس کرده و سایر بخش‌ها بدون وقفه به کار خود ادامه می‌دهند.

---

#### سناریوی ج: رول‌بک کامل نسخه سرور و کانتینر (Full Release Rollback)
اگر نسخه جدید سرور دارای باگ عمیق در منطق یا کتابخانه‌ها باشد:
1. **بازگشت به ایمیج / برچسب پایدار قبلی**:
   ```bash
   # در Google Cloud Run:
   gcloud run services update-traffic anipricealert-engine \
       --to-revisions=anipricealert-engine-v2-10-0=100 \
       --region=europe-west1

   # در Docker / Kubernetes:
   docker stop anipricealert-app && docker run -d --name anipricealert-app anipricealert:v2.10.0
   # یا
   kubectl rollout undo deployment/anipricealert-engine
   ```
2. **بررسی سلامت دیتابیس هشدارها (`alerts.json`)**:
   در صورت آسیب به فایل هشدارها، بازیابی از نسخه پشتیبان اخیر:
   ```bash
   cp data/alerts.json.bak data/alerts.json
   ```

---

#### سناریوی د: رول‌بک فیچر فلگ و کنترل کلاینت‌ها (Feature Flag Demotion)
اگر قابلیت جدیدی مانند Delta Sync یا هشدارهای ماکرو در سمت کاربر اشکال ایجاد کرده باشد:
- **غیرفعال‌سازی آنی از طریق Feature Flag**:
  ```bash
  curl -X POST "https://api.yourdomain.com/api/admin/features?flag=v3_mobile_delta_sync&enabled=false" \
       -H "X-Admin-Key: $ADMIN_KEY"
  ```
  یا برگرداندن قابلیت فقط به گروه بتا:
  ```bash
  FEATURE_FLAG_V3_MOBILE_DELTA_SYNC="beta"
  ```

---

### ۴. چک‌لیست اعتبارسنجی پس از رول‌بک (Verification Checklist)
پس از انجام رول‌بک، گام‌های زیر باید توسط مدیر سیستم بررسی و تایید شوند:
- [x] فراخوانی اندپوینت `/status` و اطمینان از سلامت کلی (`HEALTHY`)، عدم وجود خطای سیستمی و تطابق تعداد هشدارهای فعال.
- [x] فراخوانی اندپوینت `/api/admin/probe` و بررسی وضعیت منابع بازار.
- [x] بررسی لاگ‌های سرور برای اطمینان از رفع خطاهای ۴۲۹ یا ۵۰۰.
- [x] تست ارسال اعلان تست از طریق `POST /api/test/push` جهت تایید اتصال لایو به FCM و تلگرام.
- [x] اجرای تست‌های یکپارچگی خودکار:
  ```bash
  python3 -m unittest discover -s tests -p "test_*.py"
  ```
- [x] ثبت گزارش علت حادثه (Post-Mortem Report) در مستندات عملیاتی.

---

### ۵. گزارش نتایج اجرای واقعی رول‌بک روی محیط Staging (فاز ۱۰ / مرحله ۱۱)
این فرآیند برای اطمینان از عملکرد بی‌نقص مکانیزم رول‌بک، پیش از هرگونه انتشار نهایی، روی محیط Staging اجرا و نتایج زیر با موفقیت کامل استخراج گردید:

* **تاریخ و زمان اجرا**: `2026-10-12T10:11:45 UTC`
* **هدف آزمایش**: ارتقای آزمایشی کاتالوگ استیجینگ از نسخه ۱ به ۲، سپس بازگرداندن اتمیک و قطعی آن به نسخه پایدار ۱ و تایید بی‌نقص بودن داده‌ها.
* **مسیر و اسنپ‌شات مبدا**:
  * اسنپ‌شات معتبر نسخه ۱: `catalog_snapshots/staging/snapshot_v1_20261012_101126.json`
  * هش MD5 اسنپ‌شات ۱: `c525b98ba1846eb5b98bd7d62a786b69`
* **وضعیت قبل از رول‌بک (Staging Before Rollback)**:
  * نسخه فایل کاتالوگ استیجینگ: `v2`
  * هش MD5 فایل `catalog.staging.json`: `543445aec6e4f721ed0fb1411851580c`
  * تعداد کل نمادها: ۷۰ نماد
* **عملیات رول‌بک (Execution)**:
  * اجرای رول‌بک از طریق ماژول هماهنگ‌ساز اتمیک و اسنپ‌شات نسخه‌دار با قفل انحصاری `flock`.
  * تهیه اسنپ‌شات امنیتی خودکار از نسخه ۲ قبل از بازگشت برای جلوگیری از هرگونه از دست رفتن داده‌های میانی (`snapshot_v2_...`).
* **وضعیت پس از رول‌بک (Staging After Rollback)**:
  * نسخه کاتالوگ استیجینگ بازیابی‌شده: `v1` (موفقیت کامل)
  * هش MD5 فایل `catalog.staging.json`: `c525b98ba1846eb5b98bd7d62a786b69`
  * تطابق با اسنپ‌شات پایه: **تطابق ۱۰۰٪ بیت‌به‌بیت (Match: True)**
  * تعداد نمادهای فعال بازیابی‌شده: ۷۰ نماد
  * وضعیت سلامت اندپوینت‌های Legacy: دست‌نخورده با ۹۴ نماد طلایی (`status: OK`)
* **نتیجه نهایی رول‌بک استیجینگ**: **✅ PASS (کاملاً موفق، ایزوله و بدون ایجاد سربار یا از دست رفتن داده)**


---

### ۶. دستورالعمل رول‌بک فاز ۳ کریپتو (Crypto Strict Core V2 Rollback)
طبق قاعده R6 سند ارتقای کریپتو، تمامی تغییرات فاز ۳ پشت فلگ محیطی `CRYPTO_STRICT_V2` قرار دارند:
1. **بازگشت فوری بدون داون‌تایم (Zero-Downtime Rollback):**
   در صورت بروز هرگونه رفتار پیش‌بینی‌نشده، صرفاً متغیر محیطی را در فایل `.env` یا متغیرهای سرور به حالت خاموش تغییر دهید:
   ```bash
   export CRYPTO_STRICT_V2=false
   ```
2. **رفتار پس از خاموش شدن:**
   موتور قیمت‌گیری بدون نیاز به تغییر کد یا بیلد مجدد، فوراً به پایپ‌لاین قدیمی (Legacy v1) با فال‌بک‌های قبلی سوئیچ می‌کند.
3. **اعتبارسنجی سلامت پس از رول‌بک:**
   ```bash
   python -m unittest tests/test_crypto_strict_contract_red.py
   ```
   (در حالت خاموش، تست شماره ۵ پاس شده و عملکرد قدیمی بدون تغییر تایید می‌شود).

---

### ۷. دستورالعمل رول‌بک زیرفاز ۴a کریپتو (Binance Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور بایننس در پوشه مجزای `app/markets/adapters/` پیاده‌سازی شده و هیچ وابستگی متقابلی با سایر صرافی‌ها یا بازارهای سهام و ایران ندارد.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به غیرفعال‌سازی آنی آداپتور بدون نیاز به ریستارت، کلید provider اختصاصی `crypto_binance` را قطع کنید:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_binance
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_strict_contract_red.py tests/test_crypto_adapter_binance.py
   ```

---

### ۸. دستورالعمل رول‌بک زیرفاز ۴b کریپتو (MEXC Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور MEXC در فایل مجزای `app/markets/adapters/mexc.py` پیاده‌سازی شده و از نظر فضا و حافظه کاملاً مستقل است.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به قطع آنی MEXC بدون اختلال در عملکرد Binance یا سایر صرافی‌ها:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_mexc
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_adapter_mexc.py
   ```

---

### ۹. دستورالعمل رول‌بک زیرفاز ۴c کریپتو (KuCoin Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور KuCoin در فایل مجزای `app/markets/adapters/kucoin.py` پیاده‌سازی شده و از نظر فضا و حافظه کاملاً مستقل است.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به قطع آنی KuCoin بدون اختلال در عملکرد سایر صرافی‌ها:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_kucoin
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_adapter_kucoin.py
   ```

---

### ۱۰. دستورالعمل رول‌بک زیرفاز ۴d کریپتو (Gate.io Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور Gate.io در فایل مجزای `app/markets/adapters/gateio.py` پیاده‌سازی شده و از نظر فضا و حافظه کاملاً مستقل است.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به قطع آنی Gate.io بدون اختلال در عملکرد سایر صرافی‌ها:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_gateio
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_adapter_gateio.py
   ```

---

### ۱۱. دستورالعمل رول‌بک زیرفاز ۴e کریپتو (LBank Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور LBank در فایل مجزای `app/markets/adapters/lbank.py` پیاده‌سازی شده و هیچ اثری روی موتورهای موجود یا آداپتورهای بایننس/ام‌ایکس‌سی/کوکوین/گیت ندارد.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به قطع آنی LBank بدون اختلال در عملکرد سایر صرافی‌ها:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_lbank
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_adapter_lbank.py
   ```

---

### ۱۲. دستورالعمل رول‌بک زیرفاز ۴f کریپتو (OKX Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور OKX در فایل مجزای `app/markets/adapters/okx.py` پیاده‌سازی شده و از نظر فضا و حافظه کاملاً مستقل از سایر ارائه‌دهندگان است.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به قطع آنی OKX بدون اختلال در عملکرد سایر بخش‌های کریپتو یا فارکس/طلا/بورس:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_okx
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_adapter_okx.py
   ```

---

### ۱۳. دستورالعمل رول‌بک زیرفاز ۴g کریپتو (Kraken Adapter Rollback)
طبق قواعد R3، R4 و R6:
1. **ایزولاسیون ماژولار**:
   آداپتور Kraken در فایل مجزای `app/markets/adapters/kraken.py` پیاده‌سازی شده و از نظر فضا و حافظه کاملاً مستقل از سایر ارائه‌دهندگان است.
2. **قطع فوری اضطراری با Kill-Switch**:
   در صورت نیاز به قطع آنی Kraken بدون اختلال در عملکرد سایر بخش‌های کریپتو یا فارکس/طلا/بورس:
   ```bash
   export KILL_SWITCH_PROVIDERS=crypto_kraken
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_adapter_kraken.py
   ```

---

### ۱۴. دستورالعمل رول‌بک فاز ۵ (Dynamic Crypto Catalog Builder Rollback)
طبق قواعد R3، R4، R5 و R6:
1. **ایزولاسیون ذخیره‌سازی و عدم تداخل**:
   - فایل‌های کاتالوگ هر صرافی منحصراً در پوشه مجزای `crypto_catalogs/{exchange}.json` ذخیره می‌شوند.
   - فایل `catalog.json`، نسخه کاتالوگ عمومی، سهام، فارکس، طلا و بازار ایران کاملاً ایزوله بوده و تحت هیچ شرایطی توسط این ماژول لمس یا بازنویسی نمی‌شوند.
2. **غیرفعال‌سازی یا تغییر زمان‌بندی همگام‌سازی کاتالوگ**:
   - در صورت نیاز به توقف همگام‌سازی پس‌زمینه کاتالوگ‌ها بدون دستکاری در کد:
   ```bash
   export CRYPTO_CATALOG_SYNC_HOURS=999999
   ```
   یا حذف فایل‌های کش داخل `crypto_catalogs/`:
   ```bash
   rm -f crypto_catalogs/*.json
   ```
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_catalog_builder.py
   ```

---

### ۱۵. دستورالعمل رول‌بک فاز ۶ (Crypto Symbols API Rollback)
طبق قواعد R3، R4، R5 و R6:
1. **ایزولاسیون صددرصدی و عدم تداخل**:
   - مسیرهای `/api/crypto/exchanges` و `/api/crypto/symbols/{exchange}` صرفاً در ماژول اختصاصی `app/routes/crypto_symbols.py` قرار دارند.
   - کلیه اندپوینت‌های موجود (`/api/symbols`، `/api/symbols/wallstreet-macro`، `/api/symbols/changes`، `/api/symbols/catalog`) و فایل‌های داده‌ای مثل `catalog.json` و `iran_catalog.json` کاملاً دست‌نخورده باقی مانده‌اند.
2. **غیرفعال‌سازی یا حذف سریع**:
   - در صورت نیاز به غیرفعال‌سازی این اندپوینت‌ها، کافی است خط مربوط به ثبت این روتر در `server.py` غیرفعال شود:
   ```python
   # app.include_router(crypto_symbols_router)
   ```
   یا متغیر محیطی احراز هویت کنترل گردد.
3. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   python -m unittest tests/test_crypto_symbols_api.py
   ```

---

### ۱۶. دستورالعمل رول‌بک موتور قیمت بلادرنگ اسنپ‌شات (CRYPTO_ENGINE_V2 & CRYPTO_STRICT_V2 Rollback)
طبق قواعد R1، R6 و R8:
1. **غیرفعال‌سازی فوری موتور اسنپ‌شات**:
   - برای بازگشت از موتور اسنپ‌شات رم به حالت فراخوانی استاندارد:
   ```bash
   export CRYPTO_ENGINE_V2=false
   ```
2. **غیرفعال‌سازی حالت ایزولاسیون کامل Strict**:
   - برای بازگشت به حالت فال‌بک لگاسی:
   ```bash
   export CRYPTO_STRICT_V2=false
   ```
3. **غیرفعال‌سازی اعتبارسنجی ساخت هشدار**:
   ```bash
   export CRYPTO_VALIDATE_ALERTS=false
   ```
4. **اعتبارسنجی آفلاین پس از رول‌بک**:
   ```bash
   pytest tests/test_crypto_engine_v2.py tests/test_crypto_strict_contract_red.py -q
   ```

---

### ۱۷. دستورالعمل رول‌بک مهاجرت داده‌های CoinEx (CoinEx Migration Rollback)
طبق قواعد R6 و R7:
1. **بازیابی دیتابیس از فایل پشتیبان اتمیک**:
   در صورت نیاز به بازگرداندن هشدارهای حذف‌شدهٔ CoinEx:
   ```bash
   python3 scripts/remove_coinex_alerts.py --restore alerts_backup/coinex_removal_<TIMESTAMP>.json
   ```
2. **اعتبارسنجی صحت دیتابیس بازیابی‌شده**:
   ```bash
   pytest tests/test_coinex_removal.py -v
   ```

---

### ۱۸. دستورالعمل رول‌بک موتور پولر کریپتو و قفل لیدر (Crypto Poller & Singleton Guard Rollback - F-2)
طبق قواعد Rule R9 و معماری فاز ۳:
1. **آزادسازی قفل فایلی انحصاری لیدر (Leader Lock Recovery)**:
   - در صورت قفل ماندن غیرعادی فایل `crypto_poller.lock` پس از کرش سیستمی:
   ```bash
   rm -f data/crypto_poller.lock crypto_poller.lock
   ./run_server.sh restart
   ```
2. **بررسی متریک‌های تأخیر P50 و P95 و وضعیت لیدر**:
   ```bash
   curl -s http://localhost:8000/api/status | jq '.crypto_latency'
   ```
3. **اعتبارسنجی آزمون‌های پایداری F-2**:
   ```bash
   pytest tests/test_crypto_poller_f2.py -v
   ```

---

### ۱۹. دستورالعمل رول‌بک جاب ارزیابی ۱ ثانیه‌ای رمزارز (Phase 7 Stage B Rollback)
طبق معماری فاز ۷ و قواعد ایزولاسیون:
1. **غیرفعال‌سازی جاب ارزیابی ۱ ثانیه‌ای**:
   - در صورت نیاز به بازگشت ارزیابی رمزارز به جاب اصلی ۲ ثانیه‌ای:
   ```bash
   export CRYPTO_STAGE_B_ENABLED=false
   export CRYPTO_DEDICATED_JOB=false
   ```
2. **ری‌استارت سرویس و اعتبارسنجی بازگشت به ارزیابی یکپارچه**:
   - با غیرفعال شدن این پرچم، جاب اصلی ۲ ثانیه‌ای (`check_alerts_job`) مجدداً تمامی هشدارها اعم از رمزارز، سهام، طلا و فارکس را ارزیابی می‌کند.
3. **اعتبارسنجی آزمون‌های پایداری Stage B**:
   ```bash
   pytest tests/test_crypto_stage_b.py -v
   ```

---

### ۲۰. دستورالعمل رول‌بک استریم‌های وب‌سوکت (Phase 7 Stage C WebSocket Rollback)
طبق معماری فاز ۷ و قواعد فال‌بک خودکار (Automatic REST Fallback):
1. **غیرفعال‌سازی سریع استریم‌های وب‌سوکت (سوئیچ خودکار به REST Poller)**:
   - در صورت بروز هرگونه اختلال، فیلتر یا عدم پایداری در اتصال وب‌سوکت صرافی‌ها، با خاموش کردن پرچم‌های استریم، پولر REST بلافاصله و با تأخیر صفر بدون هیچ‌گونه قطعی جایگزین می‌شود:
   ```bash
   export CRYPTO_STREAM_ENABLED=false
   export CRYPTO_STREAM_BINANCE=false
   export CRYPTO_STREAM_BYBIT=false
   export CRYPTO_STREAM_OKX=false
   ```
2. **اعتبارسنجی بازگشت موفق به REST Poller**:
   - پولر REST به طور خودکار دریافت قیمت‌ها را به عهده می‌گیرد و متریک‌های تأخیر و سلامت در `/status` بررسی می‌شود:
   ```bash
   curl -s http://localhost:8000/status?format=json | jq '.crypto_latency'
   ```
3. **اعتبارسنجی آزمون‌های پایداری Stage C**:
   ```bash
   pytest tests/test_crypto_stream_stage_c.py -v
   ```



---

## Iranian Bourse (TSETMC) rollback

The Bourse market is isolated behind `IRAN_BOURSE_ENABLED` (default `false`).

1. Set `IRAN_BOURSE_ENABLED=false` (or remove it) and restart the server (`./run_server.sh`).
   - The poller does not start, no request goes to the gateway, `/api/iran-bourse/*` returns 503,
     new `tsetmc` alerts are refused. No other market is affected.
2. Existing `tsetmc` alerts stay saved; they are not evaluated while the flag is off.
3. Faster partial stop without restart: the `iran_bourse` category kill switch (see `app/markets/kill_switch.py`).
4. Full code rollback: revert the Bourse merge commit(s) on `main`; no data migration is needed.

---

## ۲۱. دستورالعمل رول‌بک کلاینت فلاتر — درگاه قیمت Server-First و فاز ۹ (Flutter Client Server-First Pricing & Phase 9 Rollback)

تمامی ۱۸ صرافی کریپتو در اپلیکیشن فلاتر (۱۶ صرافی بین‌المللی + `tabdeal` و `kifpool`) ابتدا قیمت لحظه‌ای را با تایم‌اوت ۳ ثانیه از سرور (`GET /api/price/{exchange}/{symbol}`) از طریق `ServerPriceGateway` دریافت می‌کنند و فقط در صورت خطا یا عدم پاسخ سرور به صورت خودکار به API مستقیم همان صرافی (Direct Fallback) مراجعه می‌کنند.

1. **خاموش کردن سراسری Server-First برای تمام ۱۸ صرافی کریپتو در اپ (Master Switch)**:
   - در فایل `lib/features/exchanges/base/server_price_gateway.dart` مقدار ثابت زیر را به `false` تغییر دهید:
   ```dart
   const bool kCryptoServerFirstPricing = false;
   ```
   - با این کار، بدون نیاز به تغییر در هیچ‌یک از ۱۸ آداپتور، تمام درخواست‌های قیمت کریپتو مستقیماً به API خود صرافی ارسال می‌شوند.

2. **خاموش کردن Server-First برای یک صرافی خاص (Per-Exchange Switch)**:
   - هر صرافی دارای یک سوئیچ مستقل در بالای فایل آداپتور خود است که می‌توان آن را به `false` تغییر داد:
     - `lib/features/exchanges/binance/binance_exchange.dart` → `kBinanceServerFirst = false;`
     - `lib/features/exchanges/mexc/mexc_exchange.dart` → `kMexcServerFirst = false;`
     - `lib/features/exchanges/kucoin/kucoin_exchange.dart` → `kKucoinServerFirst = false;`
     - `lib/features/exchanges/gateio/gateio_exchange.dart` → `kGateioServerFirst = false;`
     - `lib/features/exchanges/lbank/lbank_exchange.dart` → `kLbankServerFirst = false;`
     - `lib/features/exchanges/okx/okx_exchange.dart` → `kOkxServerFirst = false;`
     - `lib/features/exchanges/kraken/kraken_exchange.dart` → `kKrakenServerFirst = false;`
     - `lib/features/exchanges/bybit/bybit_exchange.dart` → `kBybitServerFirst = false;`
     - `lib/features/exchanges/bitget/bitget_exchange.dart` → `kBitgetServerFirst = false;`
     - `lib/features/exchanges/bingx/bingx_exchange.dart` → `kBingxServerFirst = false;`
     - `lib/features/exchanges/xt/xt_exchange.dart` → `kXtServerFirst = false;`
     - `lib/features/exchanges/toobit/toobit_exchange.dart` → `kToobitServerFirst = false;`
     - `lib/features/exchanges/coinbase/coinbase_exchange.dart` → `kCoinbaseServerFirst = false;`
     - `lib/features/exchanges/base/standard_rest_exchange.dart` (`htx`, `poloniex`, `bitfinex`) → `kStandardRestServerFirst = false;`
     - `lib/features/exchanges/tabdeal/tabdeal_exchange.dart` → `kTabdealServerFirst = false;`
     - `lib/features/exchanges/kifpool/kifpool_exchange.dart` → `kKifpoolServerFirst = false;`

3. **اعتبارسنجی تست‌های کلاینت پس از تغییر سوئیچ یا رول‌بک**:
   ```bash
   flutter test test/crypto_server_first_rollout_test.dart test/phase9_flutter_cleanup_test.dart
   ```

---

## ۲۲. دستورالعمل رول‌بک حذف آداپتورهای تجمیع‌کننده (Category 1 Aggregator Cleanup Rollback)

فقط دو فایل بدون ارجاع دسته ۱ (`lib/features/exchanges/coingecko/coingecko_exchange.dart` و `lib/features/exchanges/coinmarketcap/coinmarketcap_exchange.dart`) به همراه پوشه‌های خالی آن‌ها حذف شدند. ۵ آداپتور فریز شده ایرانی (`nobitex`, `wallex`, `ramzinex`, `bitbarg`, `tetherland` به همراه `crypto_catalog_data.dart`, `iranian_exchange_adapter.dart`, `iran_market_gateway.dart`) و ۲ آداپتور دارای تست (`kcex`, `ourbit`) **عمداً دست‌نخورده باقی مانده‌اند**.

1. **بازگردانی یک‌دستوری فایل‌های حذف‌شده از تگ `pre-crypto-cleanup`**:
   ```bash
   git checkout pre-crypto-cleanup -- lib/features/exchanges/coingecko lib/features/exchanges/coinmarketcap
   ```
2. **یا رول‌بک کامل کامیت پاکسازی**:
   ```bash
   git revert <CLEANUP_COMMIT_HASH>
   ```
3. **اعتبارسنجی پس از رول‌بک**:
   ```bash
   flutter analyze && flutter test
   ```


