<#
.SYNOPSIS
  Atomic REL15d internal identifier rename script (DRY-RUN by default).

.DESCRIPTION
  Performs the high-risk internal rename defined in docs/REBRAND_ANI_PRICEALERT.md (REL15d)
  ONLY after REL15a/b/c PR-gated patches are merged (or together on a dedicated feature branch):
    1. package:bitcoin_checker/ -> package:anipricealert/ across lib/, test/, plugins/
    2. com.example.bitcoin_checker -> com.faridamp.anipricealert across android/, lib/, test/, plugins/
    3. Moves android/app/src/main/kotlin/com/example/bitcoin_checker/ -> com/faridamp/anipricealert/
    4. Renames Alarmer*.kt -> AniPriceAlert*.kt and res/*/alarmer_*.xml -> anipricealert_*.xml
    5. Updates Alarmer* class/reference names across Kotlin, Dart, XML, and tests
    6. Prints exact follow-up checks (PR-gated patches + flutter analyze/test + check_brand.ps1 -Fail)

  NOTE: Does NOT modify PR-gated files directly (build.gradle, AndroidManifest.xml, pubspec.yaml,
  server.py, app/security.py, app/notifier/telegram.py, app/config.py). Apply those patches
  from docs/patches/ in the same feature branch/PR!

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\apply_rel15d_internal_rename.ps1
  powershell -ExecutionPolicy Bypass -File .\scripts\apply_rel15d_internal_rename.ps1 -Apply
#>
param(
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Write-Host "=== REL15d Atomic Internal Rename ==="
Write-Host ("Mode : " + ($(if ($Apply) { 'APPLY (modifying files!)' } else { 'DRY-RUN (no files modified)' })))
Write-Host ""

$targetRoots = @('lib', 'test', 'android/app/src/main', 'plugins/alarmer_native')
$extensions = @('.dart', '.kt', '.java', '.xml')

$replacements = @(
    @{ Old = 'package:bitcoin_checker/'; New = 'package:anipricealert/' },
    @{ Old = 'com.example.bitcoin_checker'; New = 'com.faridamp.anipricealert' },
    @{ Old = 'com.example.alarmer_native'; New = 'com.faridamp.anipricealert_native' },
    @{ Old = 'alarmer_channel_sound_vibrate_v5'; New = 'anipricealert_channel_sound_vibrate_v5' },
    @{ Old = 'alarmer_foreground_service'; New = 'anipricealert_foreground_service' },
    @{ Old = 'AlarmerAlertPlayer'; New = 'AniPriceAlertAlertPlayer' },
    @{ Old = 'AlarmerAppWidgetProvider'; New = 'AniPriceAlertAppWidgetProvider' },
    @{ Old = 'AlarmerBentoWidgetProvider'; New = 'AniPriceAlertBentoWidgetProvider' },
    @{ Old = 'AlarmerBourseWidgetProvider'; New = 'AniPriceAlertBourseWidgetProvider' },
    @{ Old = 'AlarmerCalendarHelper'; New = 'AniPriceAlertCalendarHelper' },
    @{ Old = 'AlarmerCryptoWidgetProvider'; New = 'AniPriceAlertCryptoWidgetProvider' },
    @{ Old = 'AlarmerDateTickerWidgetProvider'; New = 'AniPriceAlertDateTickerWidgetProvider' },
    @{ Old = 'AlarmerGoldFxWidgetProvider'; New = 'AniPriceAlertGoldFxWidgetProvider' },
    @{ Old = 'AlarmerNativePlugin'; New = 'AniPriceAlertNativePlugin' },
    @{ Old = 'AlarmerStocksWidgetProvider'; New = 'AniPriceAlertStocksWidgetProvider' },
    @{ Old = 'AlarmerTtsEngine'; New = 'AniPriceAlertTtsEngine' },
    @{ Old = 'AlarmerWidgetService'; New = 'AniPriceAlertWidgetService' },
    @{ Old = '@xml/alarmer_'; New = '@xml/anipricealert_' },
    @{ Old = '@layout/alarmer_'; New = '@layout/anipricealert_' },
    @{ Old = 'R.layout.alarmer_'; New = 'R.layout.anipricealert_' },
    @{ Old = 'res/layout/alarmer_'; New = 'res/layout/anipricealert_' },
    @{ Old = 'res/xml/alarmer_'; New = 'res/xml/anipricealert_' },
    @{ Old = 'kotlin/com/example/bitcoin_checker/'; New = 'kotlin/com/faridamp/anipricealert/' },
    @{ Old = 'kotlin/com/example/alarmer_native/'; New = 'kotlin/com/faridamp/anipricealert_native/' },
    @{ Old = 'plugins/alarmer_native/'; New = 'plugins/anipricealert_native/' },
    @{ Old = 'bitcoin_checker:'; New = 'anipricealert:' },
    @{ Old = 'alarmer_native'; New = 'anipricealert_native' },
    @{ Old = 'AlarmerNative'; New = 'AniPriceAlertNative' }
)

$modifiedCount = 0
foreach ($root in $targetRoots) {
    if (-not (Test-Path $root)) { continue }
    $files = Get-ChildItem -Path $root -Recurse -File | Where-Object {
        $extensions -contains $_.Extension.ToLowerInvariant() -and
        $_.Name -ne 'AndroidManifest.xml'
    }
    foreach ($f in $files) {
        $text = [System.IO.File]::ReadAllText($f.FullName, $utf8NoBom)
        $updated = $text
        foreach ($r in $replacements) {
            $updated = $updated.Replace($r.Old, $r.New)
        }
        if ($updated -ne $text) {
            $modifiedCount++
            if ($Apply) {
                [System.IO.File]::WriteAllText($f.FullName, $updated, $utf8NoBom)
            } else {
                Write-Host ("[WOULD UPDATE] " + $f.FullName)
            }
        }
    }
}

Write-Host ""
Write-Host ("Text files matched : " + $modifiedCount)

# Kotlin directory move + Alarmer* file renames
$oldKtDir = 'android/app/src/main/kotlin/com/example/bitcoin_checker'
$newKtDir = 'android/app/src/main/kotlin/com/faridamp/anipricealert'
if (Test-Path $oldKtDir) {
    if ($Apply) {
        New-Item -ItemType Directory -Force -Path $newKtDir | Out-Null
        Get-ChildItem -Path $oldKtDir -File | ForEach-Object {
            $newName = $_.Name -replace '^Alarmer', 'AniPriceAlert'
            Move-Item -Force -Path $_.FullName -Destination (Join-Path $newKtDir $newName)
        }
        Remove-Item -Recurse -Force 'android/app/src/main/kotlin/com/example'
        Write-Host "[MOVED] Kotlin package directory -> $newKtDir"
    } else {
        Write-Host ("[WOULD MOVE] " + $oldKtDir + " -> " + $newKtDir + " (and rename Alarmer*.kt -> AniPriceAlert*.kt)")
    }
}

# Android XML resource renames
foreach ($resSub in @('android/app/src/main/res/layout', 'android/app/src/main/res/xml')) {
    if (-not (Test-Path $resSub)) { continue }
    Get-ChildItem -Path $resSub -File -Filter 'alarmer_*' | ForEach-Object {
        $newName = $_.Name -replace '^alarmer_', 'anipricealert_'
        if ($Apply) {
            Rename-Item -Force -Path $_.FullName -NewName $newName
        } else {
            Write-Host ("[WOULD RENAME] " + $_.FullName + " -> " + $newName)
        }
    }
}

# Plugin Kotlin package move (plugins/alarmer_native)
$oldPluginKt = 'plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native'
$newPluginKt = 'plugins/alarmer_native/android/src/main/kotlin/com/faridamp/anipricealert_native'
if (Test-Path $oldPluginKt) {
    if ($Apply) {
        New-Item -ItemType Directory -Force -Path $newPluginKt | Out-Null
        Get-ChildItem -Path $oldPluginKt -File | ForEach-Object {
            $newName = $_.Name -replace '^Alarmer', 'AniPriceAlert'
            Move-Item -Force -Path $_.FullName -Destination (Join-Path $newPluginKt $newName)
        }
        Remove-Item -Recurse -Force 'plugins/alarmer_native/android/src/main/kotlin/com/example'
        Write-Host "[MOVED] Plugin Kotlin package directory -> $newPluginKt"
    } else {
        Write-Host ("[WOULD MOVE] " + $oldPluginKt + " -> " + $newPluginKt)
    }
}

Write-Host ""
Write-Host "Next steps on the REL15d feature branch AFTER running with -Apply:"
Write-Host "  1. git apply docs/patches/REL15d_pubspec.diff"
Write-Host "  2. git apply docs/patches/REL15d_build_gradle.diff"
Write-Host "  3. git apply docs/patches/REL15d_android_manifest.diff"
Write-Host "  4. git apply docs/patches/REL15d_server.diff"
Write-Host "  5. git apply docs/patches/REL15d_security.diff"
Write-Host "  6. Update plugins/alarmer_native/pubspec.yaml package/pluginClass (or rename plugin folder -> anipricealert_native) and pubspec.yaml dependency if renamed"
Write-Host "  7. flutter clean; flutter pub get; flutter analyze; flutter test"
Write-Host "  8. powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1 -Detail"
Write-Host "  9. After 0 hits (excluding allowed exceptions), apply docs/patches/REL15d_check_ps1_brand_hook.diff"
