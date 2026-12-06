# Phase AC6c — قانون پلن‌ها (ساختار، بدون اعمال سقف)

- **وضعیت:** PENDING_PC_VERIFY (کد و تست‌ها نوشته شد؛ منتظر اجرای `check.ps1 -SkipPull` روی PC مالک؛ هیچ فایل PR-gated تغییر نکرد)
- **کامیت(ها) / شاخه:** در حال آماده‌سازی برای کامیت روی سیستم مالک
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `lib/features/subscription/services/subscription_policy.dart` (افزودن `effectiveTier(AuthState, SubscriptionTier?)`، فیلد `requiresLogin` و `denyReason` (`PlanDenyReason.requiresLogin` قبل از `requiresUpgrade`) در `PlanGateDecision.deny`، پشتیبانی اختیاری `authState` در همه‌ی توابع بررسی پلن، و توابع `canPurchaseSubscription` / `guardSubscriptionPurchase` برای هدایت مهمان به برگه‌ی ورود پیش از خرید؛ حفظ پیش‌فرض `kSubscriptionPaywallEnforced = false` و پنهان‌ماندن UI اشتراک طبق A4)
  - `test/subscription_policy_account_test.dart` (جدید — تست ماتریس کامل `مهمان/واردشده × free/plus/premium × ۱۷ قابلیت PlanFeatureGate` با `enforceOverride: true`، اولویت `requiresLogin` بر `requiresUpgrade` برای مهمان، مجازبودن همه‌چیز در `enforceOverride: false` و حالت پیش‌فرض، و هدایت مهمان به برگه‌ی ورود در مسیر خرید اشتراک)
  - `docs/phase_reports/AC6c.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **`SubscriptionPolicy.effectiveTier(AuthState authState, SubscriptionTier? purchasedTier)`:**
  - کاربر مهمان (`!authState.isSignedIn`) همیشه سطح `SubscriptionTier.free` را می‌گیرد (حتی اگر آرگومان `purchasedTier` برابر `plus` یا `premium` باشد).
  - کاربر واردشده بدون اشتراک (`null` یا `free`) سطح `SubscriptionTier.free` را می‌گیرد.
  - کاربر واردشده با اشتراک فعال (`plus` یا `premium`) همان سطح اشتراک را می‌گیرد.
- **اولویت `requiresLogin` در `PlanGateDecision.deny`:**
  - وقتی `enforceOverride: true` باشد و کاربری در حالت مهمان قابلیتی بالاتر از Free را درخواست کند، تصمیم برگشتی `PlanGateDecision.deny` مقدار `requiresLogin: true` و `denyReason: PlanDenyReason.requiresLogin` دارد (قبل از `requiresUpgrade`).
  - وقتی کاربر واردشده باشد و قابلیتی بالاتر از سطح فعلی‌اش بخواهد، مقدار `requiresLogin: false` و `requiresUpgrade: true` (`PlanDenyReason.requiresUpgrade`) برمی‌گردد.
- **مسیر خرید اشتراک (`canPurchaseSubscription` و `guardSubscriptionPurchase`):**
  - اگر کاربر مهمان باشد، ابتدا `onRequireSignIn` (برگه‌ی ورود) فراخوانی می‌شود و تنها در صورت ورود موفق (`true`) اجازه‌ی ادامه به خرید داده می‌شود؛ اگر کاربر از قبل وارد شده باشد، بدون نمایش برگه‌ی ورود مستقیم ادامه می‌دهد.
- **حفظ رفتار نسخه‌ی اول (بدون اعمال سقف و پنهان‌ماندن UI اشتراک):**
  - ثابت `kSubscriptionPaywallEnforced` بدون تغییر روی `false` باقی مانده است و هیچ سقفی در نسخه‌ی اول روی کاربر اعمال نمی‌شود.
  - ردیف و UI اشتراک (`isSubscriptionUiEnabled() == false`) همچنان طبق A4 مخفی است.

## تست‌های اجراشده (خروجی واقعی)
- هنوز روی PC مالک اجرا نشده است (محیط کانتینر بدون Flutter/Dart SDK است). پس از اجرای دستورهای زیر روی PC مالک تکمیل می‌شود:
  - `flutter test --no-pub test/subscription_policy_account_test.dart test/subscription_tiers_test.dart`
  - `powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull`

## ریسک‌ها / موارد نیازمند اقدام مالک
- ندارد (هیچ فایل PR-gated در `AC6c` تغییر نکرده است).
