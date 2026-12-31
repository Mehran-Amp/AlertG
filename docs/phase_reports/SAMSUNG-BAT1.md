# SAMSUNG-BAT1 — Samsung One UI Battery & Never Sleeping Apps UX

## Summary
- Clarified Samsung One UI guidance so users know:
  - Granting **App info → Battery → Unrestricted** causes Samsung One UI to intentionally hide `ANI PriceAlert` from the **Never auto sleeping apps** picker (no extra action needed).
  - If the generic Battery screen opens, the exact path is **Background usage limits → Never auto sleeping apps**.
- Avoided pushing Samsung users straight into the Never-sleeping picker right after they already granted **Unrestricted** battery exemption.
- Delivered a PR-gated Kotlin patch so `openAutostartPermissionScreen()` falls back directly to **App info** (`ACTION_APPLICATION_DETAILS_SETTINGS`) instead of the generic `BatteryActivity` / `SmartManagerDashBoardActivity`.

## Modified Files
- `lib/core/utils/oem_reliability_guide.dart`
- `lib/features/settings/pages/subpages/reliability_settings_page.dart`
- `lib/features/settings/widgets/first_launch_onboarding_wizard.dart`
- `lib/core/localization/locales/{ar,ckb,de,en,es,fa,fr,ru,tr,zh}.dart` (`nh_battery_guide_samsung`)
- `test/settings_reliability_diagnostics_test.dart`

## Created Files
- `docs/patches/SAMSUNG-BAT1_MainActivity.diff` (PR-gated; `MainActivity.kt` was NOT modified directly)
- `docs/phase_reports/SAMSUNG-BAT1.md`

## Apply PR-gated Patch & Verify
```powershell
git apply --check docs/patches/SAMSUNG-BAT1_MainActivity.diff
git apply docs/patches/SAMSUNG-BAT1_MainActivity.diff
flutter test test/settings_reliability_diagnostics_test.dart test/device_health_service_test.dart
```
