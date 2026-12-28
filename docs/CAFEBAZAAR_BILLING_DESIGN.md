# طراحی پرداخت درون‌برنامه‌ای کافه‌بازار (Poolakey) — ANI PriceAlert

> **به‌روزرسانی (Dec 28): مدل نهایی = پیش‌پرداخت (Consumable)، ۶ SKU (۳ ماهه/۶ ماهه/سالانه) و قوانین ارتقا/تنزل.** منبع حقیقت برای این موارد `docs/BILLING_PREPAID_PHASES.md` است. هر جای این سند که از «Subscription»، «تمدید خودکار» یا SKUهای `*_monthly` حرف می‌زند منسوخ است.

> **وضعیت:** زیرساخت غیر PR-gated (سرور، کلاینت، گارد ورود، تست‌ها) پیاده‌سازی شد — فعال‌سازی نهایی نیازمند تأیید مالک/مدیر برای ۴ فایل PR-gated و کلیدهای پیشخان است.
> **تصمیم محصول:** انتشار در کافه‌بازار بدون پرداخت درون‌برنامه‌ای فعال انجام نمی‌شود.
> **پکیج اندروید:** `com.faridamp.anipricealert`

---

## ۱. چرا «حالت پرداخت درون‌برنامه‌ای» در کافه‌بازار مهم است؟
- در کافه‌بازار، اپ به‌صورت **نصب رایگان + پرداخت درون‌برنامه‌ای (In-App Billing)** منتشر می‌شود (نه اپ پولی هنگام نصب).
- طبق قوانین کافه‌بازار، فروش امکانات دیجیتال/اشتراک داخل نسخه‌ی کافه‌بازار باید **حصراً** از طریق درگاه پرداخت درون‌برنامه‌ای کافه‌بازار (**Poolakey**) انجام شود؛ نمایش یا استفاده از درگاه ثالث (زرین‌پال/کارت‌به‌کارت/وب‌ویو) داخل APK کافه‌بازار باعث رد شدن در بررسی استور می‌شود.
- **نکته‌ی مهم در تعریف نوع محصول در پیشخان کافه‌بازار:**
  - **گزینه‌ی الف — اشتراک (`Subscription`):** اگر در پیشخان به‌عنوان اشتراک تعریف شود، تمدید و تاریخ انقضا توسط کافه‌بازار مدیریت می‌شود (`FlutterPoolakey.subscribe`).
  - **گزینه‌ی ب — محصول مصرفی زمان‌دار (`Consumable` Time-Pass):** پس از تایید خرید توسط سرور و ثبت `expires_at`، اپ باید خرید را `FlutterPoolakey.consume(purchaseToken)` کند تا کاربر بتواند دوره‌ی بعدی را مجدداً خریداری کند.
  - **هشدار:** از نوع `Non-consumable` (غیرمصرفی) برای پلن‌های ماهانه/سالانه **استفاده نکنید**، چون هر حساب کافه‌بازار فقط یک بار اجازه خرید آن را دارد.
  - مالک باید قبل از فعال‌سازی نهایی، **گزینه‌ی الف (Subscription)** یا **گزینه‌ی ب (Consumable)** را تأیید کند (سرور و کلاینت هر دو حالت را با `CAFEBAZAAR_PRODUCT_TYPE` پشتیبانی می‌کنند).

---

## ۲. وضعیت فعلی کدبیس (ممیزی‌شده)
- **تعریف پلن‌ها و ماتریس دسترسی‌ها:** `lib/features/subscription/models/subscription_tier.dart`
  - ۳ سطح: `free` (۵ آلارم فعال)، `plus` (۲۵ آلارم فعال)، `premium` (۵۰ آلارم فعال) در `PlanEntitlements`.
- **آداپتور و کاتالوگ SKU:** `lib/features/subscription/services/billing_adapter.dart`
  - ۴ SKU استاندارد:
    - `anipricealert_plus_monthly`
    - `anipricealert_plus_yearly`
    - `anipricealert_premium_monthly`
    - `anipricealert_premium_yearly`
  - کلاس `CafeBazaarBillingAdapter` با واسط تزریق‌پذیر `PoolakeyGateway`، خواندن `BAZAAR_RSA_KEY` از `--dart-define`، fail-safe وقتی کلید یا بریج بومی وصل نیست، پشتیبانی از `subscription` / `consumable`، `consume` صرفاً بعد از تایید سرور و بازیابی خریدها.
  - انتخاب آداپتور با `--dart-define=STORE_CHANNEL=cafebazaar` از طریق `StoreBillingRegistry.activeAdapter`.
- **تایید رسید سمت کلاینت:** `lib/features/subscription/services/billing_verification_client.dart`
  - ارسال `POST /api/billing/verify` و `GET /api/billing/entitlement` با هدر `Authorization: Bearer <session_token>` و `X-API-Key`.
- **سیاست دسترسی و فلگ UI:** `lib/features/subscription/services/subscription_policy.dart`
  - `kSubscriptionPaywallEnforced` از `--dart-define=ENFORCE_SUBSCRIPTION` خوانده می‌شود (پیش‌فرض `false`).
  - متد `SubscriptionPolicy.guardSubscriptionPurchase(...)` برای اجبار لاگین قبل از خرید آماده است.
- **صفحه‌ی انتخاب پلن:** `lib/features/subscription/pages/subscription_plans_page.dart`
  - هر دو شکاف بسته شده‌اند:
    1. `_handlePurchase` ابتدا `SubscriptionPolicy.guardSubscriptionPurchase(...)` را صدا می‌زند و در صورت مهمان بودن، `SignInSheet` باز می‌شود.
    2. پس از خرید، هرگز مستقیماً از خروجی کلاینت پلن را فعال نمی‌کند؛ رسید را از `POST /api/billing/verify` تایید می‌کند و تنها در صورت تایید سرور `SettingsService.setSubscriptionTier(...)` و (در حالت consumable) `consumePurchase(...)` اجرا می‌شود.
- **سمت سرور (`app/routes/billing.py` — ساخته‌شده، منتظر ثبت ۲ خطی در `server.py`):**
  - پیاده‌سازی ذخیره‌سازی اتمیک `entitlements.json` به‌ازای `acct_id` (مطابق `docs/ACCOUNTS_FULL_FOR_PROGRAMMER.md:89-91`).
  - اعتبارسنجی واقعی با Developer API v2 کافه‌بازار (`pardakht.cafebazaar.ir`) و محافظت از replay با `sha256(purchase_token)`.

---

## ۳. معماری امن پرداخت (End-to-End)

### جریان خرید
1. کاربر روی «خرید پلن» می‌زند.
2. **اجبار ورود به حساب (`guardSubscriptionPurchase`):** اگر کاربر مهمان است، ابتدا `SignInSheet` نمایش داده می‌شود تا خرید به یک `acct_id` پایدار متصل شود (و روی گوشی جدید هم قابل بازیابی باشد).
3. کلاینت `CafeBazaarBillingAdapter.purchase(product)` را با `payload` شامل شناسه‌ی غیرافشاگر (یا حساب) فراخوانی می‌کند.
4. Poolakey پنجره‌ی پرداخت کافه‌بازار را باز می‌کند و پس از پرداخت موفق، `purchaseToken` و `orderId` و `productId` برمی‌گرداند.
5. **تایید سرور (منبع حقیقت):** کلاینت `POST /api/billing/verify` (با هدر `Authorization: Bearer <session_token>`) می‌فرستد:
   ```json
   {
     "store": "cafebazaar",
     "sku_id": "anipricealert_plus_monthly",
     "purchase_token": "<token_from_poolakey>",
     "order_id": "<order_id_from_poolakey>",
     "product_type": "subscription"
   }
   ```
6. سرور با **API رسمی کافه‌بازار (`pardakht.cafebazaar.ir`)** وضعیت خرید را اعتبارسنجی می‌کند:
   - **Subscription:**
     `GET https://pardakht.cafebazaar.ir/devapi/v2/api/applications/<package_name>/subscriptions/<subscription_id>/purchases/<purchase_token>`
     فیلدهای پاسخ: `initiationTimestampMsec`, `validUntilTimestampMsec`, `autoRenewing`, `linkedSubscriptionToken`.
   - **In-App Product (Consumable):**
     `GET https://pardakht.cafebazaar.ir/devapi/v2/api/validate/<package_name>/inapp/<product_id>/purchases/<purchase_token>/`
     فیلدهای پاسخ: `consumptionState` (`0` consumed, `1` not consumed), `purchaseState` (`0` purchased, `1` canceled/refunded), `developerPayload`, `purchaseTime`.
   - **احراز هویت سرور به کافه‌بازار:**
     - **روش اصلی (رسمی برای Developer API v2):** OAuth 2.0 با `CAFEBAZAAR_CLIENT_ID`, `CAFEBAZAAR_CLIENT_SECRET`, `CAFEBAZAAR_REFRESH_TOKEN` از طریق `POST https://pardakht.cafebazaar.ir/devapi/v2/auth/token/` (توکن `access_token` در حافظه کش می‌شود).
     - **توجه مهم درباره‌ی `CAFEBAZAAR-PISHKHAN-API-SECRET`:** در مستندات کافه‌بازار، هدر `CAFEBAZAAR-PISHKHAN-API-SECRET` متعلق به API مدیریت پیشخان (`api.pishkhan.cafebazaar.ir`) است. برای اعتبارسنجی خرید/اشتراک از `OAuth 2.0` استفاده کنید؛ سرور به‌صورت اختیاری در صورت نبود OAuth فقط اگر `CAFEBAZAAR_PISHKHAN_API_SECRET` ست باشد آن را در هدر می‌فرستد. اگر هیچ‌کدام تنظیم نشده باشند، سرور fail-safe خطای `503` برمی‌گرداند.
   - **جلوگیری از replay/دوباره‌مصرف:** ذخیره‌ی `sha256(purchase_token)` به‌صورت یکتا؛ یک توکن هرگز نباید دو حساب مختلف را ارتقا دهد (`409`).
   - ثبت `entitlement` اتمیک روی دیسک به‌ازای `acct_id` با `expires_at` محاسبه‌شده توسط سرور.
   - در صورت موفقیت، اگر محصول از نوع **Consumable** باشد، پاسخ `should_consume: true` برمی‌گرداند تا کلاینت پس از ثبت قطعی در سرور، `consumePurchase` را صدا بزند.
7. کلاینت وضعیت `SubscriptionSnapshot` جدید را **از پاسخ تاییدشده‌ی سرور** دریافت و در `SettingsService` ذخیره می‌کند.

### جریان بازیابی و همگام‌سازی (`restorePurchases` + شروع اپ)
- با زدن دکمه‌ی «بازیابی خرید»:
  - کلاینت `GET /api/billing/entitlement` (با Bearer session) می‌زند تا پلن فعال سمت سرور را بگیرد.
  - در کنار آن، `CafeBazaarBillingAdapter.restorePurchases()` خریدهای ثبت‌شده ولی هنوز تایید/مصرف‌نشده در Poolakey را بررسی و به `POST /api/billing/verify` می‌فرستد (تا اگر اینترنت دقیقاً بعد از پرداخت قطع شد، خرید کاربر گم نشود).

### جریان انقضا / Downgrade
- مطابق `SubscriptionPolicy`: با گذشتن از `expires_at`، کاربر به `free` برمی‌گردد؛ **هیچ آلارمی حذف نمی‌شود** و فقط آلارم‌های مازاد/سطح بالاتر `isActive = false` می‌شوند تا با تمدید بعدی دوباره فعال شوند.

---

## ۴. پیش‌نیازهای پیشخان و تغییرات PR-gated (منتظر تأیید مالک/مدیر)

### الف) پیش‌نیازهای پیشخان کافه‌بازار (توسط مالک)
1. فعال‌سازی پرداخت درون‌برنامه‌ای برای پکیج `com.faridamp.anipricealert`.
2. ساخت ۴ SKU دقیق با قیمت نهایی تومانی:
   - `anipricealert_plus_monthly`
   - `anipricealert_plus_yearly`
   - `anipricealert_premium_monthly`
   - `anipricealert_premium_yearly`
3. تعیین نوع محصولات (**Subscription** یا **Consumable**).
4. دریافت **کلید عمومی RSA** (برای بیلد کلاینت با `--dart-define=BAZAAR_RSA_KEY=...` — هرگز داخل git ذخیره نشود).
5. ساخت کلاینت OAuth 2.0 در پنل پیشخان کافه‌بازار و دریافت `client_id` / `client_secret` / `refresh_token` (فقط در `.env` سرور `server360`).

### ب) تغییرات دقیق روی ۴ فایل PR-gated (پس از تأیید مالک)
1. **`server.py` (۲ خط — ثبت روتر ساخته‌شده):**
   ```python
   from app.routes import billing as billing_routes
   app.include_router(billing_routes.router)
   ```
2. **`pubspec.yaml` (افزودن پکیج رسمی Poolakey):**
   ```yaml
   dependencies:
     flutter_poolakey: ^2.2.0+1.0.0
   ```
3. **`android/build.gradle` (افزودن JitPack داخل `applyRepositories`):**
   ```groovy
   repos.maven { url 'https://jitpack.io' }
   ```
4. **`android/app/src/main/AndroidManifest.xml` (افزودن مجوز پرداخت بازار):**
   ```xml
   <uses-permission android:name="com.farsitel.bazaar.permission.PAY_THROUGH_BAZAAR" />
   ```
5. **اتصال بریج واقعی `FlutterPoolakey` (پس از نصب پکیج در `pubspec.yaml`):**
   - یک فایل کوچک `lib/features/subscription/services/flutter_poolakey_gateway.dart` که رابط `PoolakeyGateway` را با `FlutterPoolakey.connect` / `subscribe` / `purchase` / `consume` / `getAllSubscribedProducts` / `getAllPurchasedProducts` / `getInAppSkuDetails` / `getSubscriptionSkuDetails` / `disconnect` پیاده می‌کند.

### ج) دستور بیلد نهایی کافه‌بازار
```powershell
flutter build appbundle --release `
  --dart-define=STORE_CHANNEL=cafebazaar `
  --dart-define=ENFORCE_SUBSCRIPTION=true `
  --dart-define=BAZAAR_PRODUCT_TYPE=consumable `
  --dart-define=BAZAAR_RSA_KEY=<RSA_KEY_FROM_PANEL>
```
*(اگر `BAZAAR_RSA_KEY` خالی باشد یا بریج بومی وصل نباشد، `CafeBazaarBillingAdapter` به‌صورت fail-safe خرید را `PurchaseStatus.unavailable` برمی‌گرداند.)*

---

## ۵. چک‌لیست تست پذیرش با حساب تست کافه‌بازار (Sandbox / کارت تستی)
- [ ] مهمان روی «خرید» می‌زند ← ابتدا به `SignInSheet` هدایت می‌شود.
- [ ] کاربر لاگین‌شده قیمت واقعی ۴ SKU را از کافه‌بازار می‌بیند.
- [ ] خرید موفق → تایید در سرور (`pardakht.cafebazaar.ir`) → ارتقای فوری پلن (Plus/Premium) و ماندگاری پس از بستن/بازکردن اپ.
- [ ] خرید لغوشده توسط کاربر → بدون ارتقای پلن و پیام روشن.
- [ ] قطع اینترنت بلافاصله بعد از پرداخت → با وصل‌شدن مجدد یا «بازیابی خرید»، تایید سرور انجام و پلن فعال می‌شود.
- [ ] ورود با همان حساب روی گوشی دوم → پلن به‌صورت خودکار بازیابی می‌شود.
- [ ] تلاش با همان `purchase_token` روی یک حساب دیگر → رد توسط سرور (`409`).
- [ ] نبود/قدیمی‌بودن اپ کافه‌بازار → پیام خطای قابل‌فهم بدون کرش.
- [ ] عدم نشت `purchase_token` یا `BAZAAR_RSA_KEY` یا کلید OAuth در لاگ‌ها و git.
- [ ] `check.ps1` روی PC و `check_server.sh` روی `server360` هر دو `GREEN`.

---

## ۶. تصمیم‌های مالک (بسته‌شده، Dec 28)
1. نوع محصول: **Consumable (پیش‌پرداخت)**؛ `CAFEBAZAAR_PRODUCT_TYPE=consumable` در `.env` سرور و `BAZAAR_PRODUCT_TYPE=consumable` در بیلد.
2. طرح‌ها: ۶ SKU (`anipricealert_{plus|premium}_{quarterly|semiannual|yearly}`)؛ قیمت‌ها فقط در پیشخان کافه‌بازار.
3. نسخه‌ی اول فقط `cafebazaar`.
4. تغییرات PR-gated اعمال شده‌اند (روتر در `server.py`، `flutter_poolakey` در `pubspec.yaml`، JitPack، مجوز manifest).
5. قوانین پلن: تمدید همان tier = افزودن مدت؛ ارتقا = فوری با تأیید کاربر (روزهای باقی‌مانده می‌سوزد)؛ تنزل تا پایان پلن فعال ممنوع (409 `lower_tier_active`).
