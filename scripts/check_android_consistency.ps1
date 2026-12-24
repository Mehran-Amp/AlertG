<#
.SYNOPSIS
  Read-only Android / Kotlin / Plugin / Channel / Rebrand consistency verifier (REL15d).
  Compatible with Windows PowerShell 5.1+ and PowerShell 7+.

.DESCRIPTION
  Checks five invariants without modifying any files:
    (a) Every Kotlin file's `package` declaration matches its directory path under `kotlin/`.
    (b) Every app component class declared in `android/app/src/main/AndroidManifest.xml`
        (activity, activity-alias, receiver, service, provider) has a matching `.kt`/`.java` file.
    (c) App `namespace`, `applicationId`, `AndroidManifest.xml` package (if set), and
        `lib/core/config.dart` `androidPackageId` align; plugin `group`, `namespace`,
        `pubspec.yaml` `androidPackage`/`package`, and `pluginClass` align with the plugin Kotlin class.
    (d) App-owned `MethodChannel` and `EventChannel` names match between Dart and Kotlin.
    (e) Zero leftover `com.example.*` or `alarmer` references in code/config/tests
        (excluding the intentionally preserved `plugins/alarmer_native` folder/package name
        and scanner/report docs).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\check_android_consistency.ps1
  powershell -ExecutionPolicy Bypass -File .\scripts\check_android_consistency.ps1 -Fail
#>
param(
    [switch]$Fail
)

$ErrorActionPreference = 'Continue'
$root = (Get-Location).Path
$utf8 = [System.Text.Encoding]::UTF8

$issues = New-Object 'System.Collections.Generic.List[string]'
$warnings = New-Object 'System.Collections.Generic.List[string]'

function Add-Issue([string]$Section, [string]$Message) {
    $script:issues.Add(("[$Section] $Message"))
}

function Add-Warn([string]$Section, [string]$Message) {
    $script:warnings.Add(("[$Section] $Message"))
}

function Get-RelativePathNormalized([string]$FullPath) {
    return $FullPath.Substring($script:root.Length).TrimStart('\', '/') -replace '\\', '/'
}

function Read-TextSafe([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        return [System.IO.File]::ReadAllText($Path, $script:utf8)
    } catch {
        return $null
    }
}

Write-Host '=== Android & Rebrand Consistency Checker (read-only, REL15d) ==='
Write-Host "Repo root: $root"
Write-Host ''

# ---------------------------------------------------------------------------
# (a) Kotlin `package` == directory path under `kotlin/`
# ---------------------------------------------------------------------------
Write-Host '--- (a) Kotlin package vs directory path ---'
$ktFiles = @()
$appKtRoot = Join-Path $root 'android/app/src/main/kotlin'
if (Test-Path -LiteralPath $appKtRoot) {
    $ktFiles += Get-ChildItem -Path $appKtRoot -Recurse -File -Filter '*.kt'
}
$pluginDirs = @()
$pluginsRoot = Join-Path $root 'plugins'
if (Test-Path -LiteralPath $pluginsRoot) {
    $pluginDirs = @(Get-ChildItem -Path $pluginsRoot -Directory)
    foreach ($pd in $pluginDirs) {
        $pKtRoot = Join-Path $pd.FullName 'android/src/main/kotlin'
        if (Test-Path -LiteralPath $pKtRoot) {
            $ktFiles += Get-ChildItem -Path $pKtRoot -Recurse -File -Filter '*.kt'
        }
    }
}

$ktClassIndex = @{}
$pkgOk = 0
foreach ($kf in $ktFiles) {
    $rel = Get-RelativePathNormalized $kf.FullName
    $text = Read-TextSafe $kf.FullName
    if ($null -eq $text) {
        Add-Issue 'A:package' "Cannot read $rel"
        continue
    }
    $pkgMatch = [regex]::Match($text, '(?m)^\s*package\s+([A-Za-z0-9_.]+)\s*$')
    if (-not $pkgMatch.Success) {
        Add-Issue 'A:package' "Missing package declaration in $rel"
        continue
    }
    $pkg = $pkgMatch.Groups[1].Value
    $expectedSuffix = '/kotlin/' + ($pkg -replace '\.', '/') + '/'
    $normRel = $rel
    if (-not $normRel.Contains($expectedSuffix)) {
        Add-Issue 'A:package' "$rel declares package '$pkg' (expected path containing '$expectedSuffix')"
    } else {
        $dirAfterKotlin = $normRel.Substring($normRel.IndexOf('/kotlin/') + 8)
        $actualDir = [System.IO.Path]::GetDirectoryName($dirAfterKotlin) -replace '\\', '/'
        $expectedDir = $pkg -replace '\.', '/'
        if ($actualDir -ne $expectedDir) {
            Add-Issue 'A:package' "$rel declares package '$pkg' but sits in 'kotlin/$actualDir'"
        } else {
            $pkgOk++
        }
    }

    foreach ($cm in [regex]::Matches($text, '(?m)^\s*(?:open\s+|final\s+|abstract\s+|data\s+)?(?:class|object)\s+([A-Za-z_][A-Za-z0-9_]*)')) {
        $clsFq = "$pkg.$($cm.Groups[1].Value)"
        $ktClassIndex[$clsFq] = $rel
    }
}
Write-Host ("  Checked {0} Kotlin file(s), {1} matched path." -f $ktFiles.Count, $pkgOk)

# ---------------------------------------------------------------------------
# (c-pre) Read app build.gradle namespace & applicationId
# ---------------------------------------------------------------------------
$appGradlePath = Join-Path $root 'android/app/build.gradle'
$appGradleText = Read-TextSafe $appGradlePath
$appNamespace = ''
$appId = ''
if ($null -ne $appGradleText) {
    $nsM = [regex]::Match($appGradleText, '(?m)^\s*namespace\s*=?\s*[''"]([^''"]+)[''"]')
    if ($nsM.Success) { $appNamespace = $nsM.Groups[1].Value }
    $idM = [regex]::Match($appGradleText, '(?m)^\s*applicationId\s*=?\s*[''"]([^''"]+)[''"]')
    if ($idM.Success) { $appId = $idM.Groups[1].Value }
} else {
    Add-Issue 'C:app' 'Missing android/app/build.gradle'
}

# ---------------------------------------------------------------------------
# (b) AndroidManifest.xml component classes exist in Kotlin/Java sources
# ---------------------------------------------------------------------------
Write-Host '--- (b) AndroidManifest component class existence ---'
$manifestPath = Join-Path $root 'android/app/src/main/AndroidManifest.xml'
$manifestText = Read-TextSafe $manifestPath
$manifestPkg = ''
$compChecked = 0
if ($null -eq $manifestText) {
    Add-Issue 'B:manifest' 'Missing android/app/src/main/AndroidManifest.xml'
} else {
    try {
        [xml]$manifestXml = $manifestText
        $manifestPkg = $manifestXml.manifest.GetAttribute('package')
        $basePkg = if ($manifestPkg) { $manifestPkg } else { $appNamespace }
        $appNode = $manifestXml.manifest.application
        $externalPrefixes = @(
            'com.google.',
            'androidx.',
            'android.',
            'io.flutter.',
            'id.flutter.',
            'com.dexterous.',
            'com.baseflow.',
            'com.ryanheise.',
            'xyz.luan.',
            'dev.flutter.'
        )
        $componentTags = @('activity', 'activity-alias', 'receiver', 'service', 'provider')
        foreach ($tag in $componentTags) {
            $nodes = @($appNode.SelectNodes($tag))
            foreach ($node in $nodes) {
                $nameAttr = $node.GetAttribute('name', 'http://schemas.android.com/apk/res/android')
                if ([string]::IsNullOrWhiteSpace($nameAttr)) { continue }
                if ($tag -eq 'activity-alias') {
                    $targetAttr = $node.GetAttribute('targetActivity', 'http://schemas.android.com/apk/res/android')
                    if ([string]::IsNullOrWhiteSpace($targetAttr)) { continue }
                    $nameAttr = $targetAttr
                }
                if ($nameAttr.StartsWith('.')) {
                    $fqName = "$basePkg$nameAttr"
                } elseif (-not $nameAttr.Contains('.')) {
                    $fqName = "$basePkg.$nameAttr"
                } else {
                    $fqName = $nameAttr
                }
                $isExternal = $false
                foreach ($ep in $externalPrefixes) {
                    if ($fqName.StartsWith($ep)) {
                        $isExternal = $true
                        break
                    }
                }
                if ($isExternal) { continue }
                $compChecked++
                if (-not $ktClassIndex.ContainsKey($fqName)) {
                    # Also check Java source files fallback
                    $javaRel = 'android/app/src/main/java/' + ($fqName -replace '\.', '/') + '.java'
                    $ktRel = 'android/app/src/main/kotlin/' + ($fqName -replace '\.', '/') + '.kt'
                    if (-not (Test-Path -LiteralPath (Join-Path $root $javaRel)) -and -not (Test-Path -LiteralPath (Join-Path $root $ktRel))) {
                        Add-Issue 'B:manifest' "<$tag android:name='$nameAttr'> resolved to '$fqName', no matching Kotlin/Java class found"
                    }
                }
            }
        }
    } catch {
        Add-Issue 'B:manifest' ("Failed to parse AndroidManifest.xml: " + $_.Exception.Message)
    }
}
Write-Host ("  Verified {0} app-owned manifest component(s)." -f $compChecked)

# ---------------------------------------------------------------------------
# (c) App & Plugin namespace / applicationId / pubspec consistency
# ---------------------------------------------------------------------------
Write-Host '--- (c) App & plugin namespace / applicationId / pubspec consistency ---'
if ($appNamespace) { Write-Host "  App namespace      : $appNamespace" } else { Add-Issue 'C:app' 'Could not parse namespace in android/app/build.gradle' }
if ($appId)        { Write-Host "  App applicationId  : $appId" }        else { Add-Issue 'C:app' 'Could not parse applicationId in android/app/build.gradle' }

if ($manifestPkg -and $appNamespace -and $manifestPkg -ne $appNamespace) {
    Add-Issue 'C:app' "AndroidManifest package '$manifestPkg' != build.gradle namespace '$appNamespace'"
}
if ($appNamespace -and $appId -and $appNamespace -ne $appId) {
    Add-Issue 'C:app' "build.gradle namespace '$appNamespace' != applicationId '$appId'"
}

$configText = Read-TextSafe (Join-Path $root 'lib/core/config.dart')
if ($null -ne $configText) {
    $cfgPkgM = [regex]::Match($configText, "(?s)androidPackageId\s*=.*?defaultValue\s*:\s*'([^']+)'")
    if ($cfgPkgM.Success) {
        $cfgPkg = $cfgPkgM.Groups[1].Value
        Write-Host "  Dart config pkg    : $cfgPkg"
        if ($appId -and $cfgPkg -ne $appId) {
            Add-Issue 'C:app' "lib/core/config.dart androidPackageId '$cfgPkg' != build.gradle applicationId '$appId'"
        }
    }
}

$pubspecText = Read-TextSafe (Join-Path $root 'pubspec.yaml')
$appPubName = ''
if ($null -ne $pubspecText) {
    $pnM = [regex]::Match($pubspecText, '(?m)^name:\s*([A-Za-z0-9_]+)\s*$')
    if ($pnM.Success) { $appPubName = $pnM.Groups[1].Value }
    Write-Host "  App pubspec name   : $appPubName"
}

foreach ($pd in $pluginDirs) {
    $pName = $pd.Name
    $pGradleText = Read-TextSafe (Join-Path $pd.FullName 'android/build.gradle')
    $pPubText = Read-TextSafe (Join-Path $pd.FullName 'pubspec.yaml')
    if ($null -eq $pGradleText -or $null -eq $pPubText) {
        Add-Warn 'C:plugin' "Skipping plugin '$pName' (missing android/build.gradle or pubspec.yaml)"
        continue
    }
    $gM = [regex]::Match($pGradleText, '(?m)^\s*group\s*=?\s*[''"]([^''"]+)[''"]')
    $nsM = [regex]::Match($pGradleText, '(?m)^\s*namespace\s*=?\s*[''"]([^''"]+)[''"]')
    $pPkgM = [regex]::Match($pPubText, '(?m)^\s*(?:package|androidPackage):\s*([A-Za-z0-9_.]+)\s*$')
    $pClsM = [regex]::Match($pPubText, '(?m)^\s*pluginClass:\s*([A-Za-z0-9_]+)\s*$')
    $pPubNameM = [regex]::Match($pPubText, '(?m)^name:\s*([A-Za-z0-9_]+)\s*$')

    $pGroup = if ($gM.Success) { $gM.Groups[1].Value } else { '' }
    $pNs    = if ($nsM.Success) { $nsM.Groups[1].Value } else { '' }
    $pPkg   = if ($pPkgM.Success) { $pPkgM.Groups[1].Value } else { '' }
    $pCls   = if ($pClsM.Success) { $pClsM.Groups[1].Value } else { '' }
    $pPubN  = if ($pPubNameM.Success) { $pPubNameM.Groups[1].Value } else { '' }

    Write-Host "  Plugin [$pName]: pubspec=$pPubN, group=$pGroup, namespace=$pNs, android.package=$pPkg, pluginClass=$pCls"

    if (-not $pGroup -or -not $pNs -or -not $pPkg) {
        Add-Issue 'C:plugin' "Plugin '$pName' missing group/namespace/package (group='$pGroup', ns='$pNs', pkg='$pPkg')"
    } else {
        if ($pGroup -ne $pNs)  { Add-Issue 'C:plugin' "Plugin '$pName' group '$pGroup' != namespace '$pNs'" }
        if ($pNs -ne $pPkg)    { Add-Issue 'C:plugin' "Plugin '$pName' namespace '$pNs' != pubspec package '$pPkg'" }
    }
    if ($pCls -and $pPkg) {
        $pluginFq = "$pPkg.$pCls"
        if (-not $ktClassIndex.ContainsKey($pluginFq)) {
            Add-Issue 'C:plugin' "Plugin '$pName' declares pluginClass '$pluginFq' which was not found in Kotlin sources"
        }
    }
}

# ---------------------------------------------------------------------------
# (d) MethodChannel / EventChannel parity between Dart and Kotlin
# ---------------------------------------------------------------------------
Write-Host '--- (d) MethodChannel / EventChannel parity (Dart <-> Kotlin) ---'
$dartChannels = New-Object 'System.Collections.Generic.HashSet[string]'
$ktChannels   = New-Object 'System.Collections.Generic.HashSet[string]'

$dartChannelRoots = @((Join-Path $root 'lib'))
foreach ($pd in $pluginDirs) {
    $pl = Join-Path $pd.FullName 'lib'
    if (Test-Path -LiteralPath $pl) { $dartChannelRoots += $pl }
}
foreach ($dr in $dartChannelRoots) {
    if (-not (Test-Path -LiteralPath $dr)) { continue }
    Get-ChildItem -Path $dr -Recurse -File -Filter '*.dart' | ForEach-Object {
        $txt = Read-TextSafe $_.FullName
        if ($null -eq $txt) { return }
        foreach ($m in [regex]::Matches($txt, '(?:MethodChannel|EventChannel)\s*\(\s*[''"]([^''"]+)[''"]')) {
            [void]$dartChannels.Add($m.Groups[1].Value)
        }
    }
}

foreach ($kf in $ktFiles) {
    $txt = Read-TextSafe $kf.FullName
    if ($null -eq $txt) { continue }
    # Collect string constants declared in the file (e.g. private val WIDGET_CHANNEL = "...")
    $consts = @{}
    foreach ($cm in [regex]::Matches($txt, '(?m)(?:const\s+)?val\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*"([^"]+)"')) {
        $consts[$cm.Groups[1].Value] = $cm.Groups[2].Value
    }
    foreach ($m in [regex]::Matches($txt, '(?:MethodChannel|EventChannel)\s*\([^,]+,\s*"([^"]+)"')) {
        [void]$ktChannels.Add($m.Groups[1].Value)
    }
    foreach ($m in [regex]::Matches($txt, '(?:MethodChannel|EventChannel)\s*\([^,]+,\s*([A-Za-z_][A-Za-z0-9_]*)')) {
        $ident = $m.Groups[1].Value
        if ($consts.ContainsKey($ident)) {
            [void]$ktChannels.Add($consts[$ident])
        }
    }
}

$thirdPartyChPrefixes = @('flutter/', 'plugins.flutter.io/', 'xyz.luan/')
$sortedDartCh = @($dartChannels | Sort-Object)
$sortedKtCh   = @($ktChannels   | Sort-Object)
Write-Host ("  Dart channels   : " + ($sortedDartCh -join ', '))
Write-Host ("  Kotlin channels : " + ($sortedKtCh   -join ', '))

foreach ($ch in $sortedDartCh) {
    $skip = $false
    foreach ($tp in $thirdPartyChPrefixes) {
        if ($ch.StartsWith($tp)) { $skip = $true; break }
    }
    if (-not $skip -and -not $ktChannels.Contains($ch)) {
        Add-Issue 'D:channel' "Dart channel '$ch' has no matching Kotlin handler"
    }
}
foreach ($ch in $sortedKtCh) {
    if (-not $dartChannels.Contains($ch)) {
        Add-Issue 'D:channel' "Kotlin channel '$ch' is never referenced in Dart"
    }
}

# ---------------------------------------------------------------------------
# (e) Zero leftover `com.example.*` or `alarmer` references
#     (except intentional `plugins/alarmer_native` folder/package name)
# ---------------------------------------------------------------------------
Write-Host '--- (e) Leftover legacy identifier scan (com.example.* / alarmer) ---'
$exPattern = 'com\.' + 'example\.'
$alPattern = '(?i)alar' + 'mer'
$scanRoots = @('lib', 'test', 'android', 'plugins', 'pubspec.yaml', 'metadata.json')
$skipDirRx = '(^|/)(build|\.dart_tool|\.git|\.gradle|__pycache__)(/|$)'
$skipExtRx = '\.(png|jpg|jpeg|gif|webp|ico|bmp|svg|ttf|otf|woff|woff2|mp3|wav|ogg|m4a|zip|tar|gz|jar|apk|aab|so|dll|exe|pdf|db|sqlite|lock)$'
$skipSecRx = '(^|/)(google-services\.json|serviceAccountKey\.json|key\.properties|\.env(\..+)?)$'

$legacyHits = 0
foreach ($sr in $scanRoots) {
    $fullSr = Join-Path $root $sr
    if (-not (Test-Path -LiteralPath $fullSr)) { continue }
    $items = if ((Get-Item -LiteralPath $fullSr).PSIsContainer) {
        Get-ChildItem -Path $fullSr -Recurse -File -ErrorAction SilentlyContinue
    } else {
        @(Get-Item -LiteralPath $fullSr)
    }
    foreach ($item in $items) {
        $rel = Get-RelativePathNormalized $item.FullName
        if ($rel -match $skipDirRx -or $rel -match $skipExtRx -or $rel -match $skipSecRx) { continue }
        if ($rel -eq 'android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java') { continue }
        $txt = Read-TextSafe $item.FullName
        if ($null -eq $txt) { continue }
        $lines = $txt -split "`r?`n"
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $rawLine = $lines[$i]
            # Strip intentionally kept plugin folder/package name before checking `alarmer`
            $sanitized = $rawLine
            $sanitized = $sanitized -replace 'plugins/alarmer_native(?:/[A-Za-z0-9_./-]*)*', ''
            $sanitized = $sanitized -replace 'package:alarmer_native/alarmer_native\.dart', ''
            $sanitized = $sanitized -replace 'package:alarmer_native/', ''
            if ($rel -eq 'pubspec.yaml' -and $rawLine -match '^\s*alarmer_native:\s*$') {
                $sanitized = ''
            }
            if ($rel -eq 'plugins/alarmer_native/pubspec.yaml' -and $rawLine -match '^\s*name:\s*alarmer_native\s*$') {
                $sanitized = ''
            }
            if ($rel -eq 'plugins/alarmer_native/lib/alarmer_native.dart' -and $rawLine -match '^\s*(?:library|part)\s+alarmer_native') {
                $sanitized = ''
            }
            # Allow explicit legacy Android notification channel cleanup IDs (must keep old IDs to delete them on upgrade)
            if ($rel -eq 'lib/features/notifications/services/notification_service.dart' -and
                $rawLine -match "'alarmer_(?:channel_[a-z_]+_v4|critical_price_alerts)'") {
                $sanitized = ''
            }

            if ($rawLine -match $exPattern) {
                $legacyHits++
                Add-Issue 'E:legacy' "${rel}:$($i + 1): leftover com.example.* -> $($rawLine.Trim())"
            } elseif ($sanitized -match $alPattern) {
                $legacyHits++
                Add-Issue 'E:legacy' "${rel}:$($i + 1): leftover legacy name -> $($rawLine.Trim())"
            }
        }
    }
}
Write-Host ("  Legacy hits found: {0}" -f $legacyHits)

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
Write-Host ''
Write-Host '=== Summary ==='
Write-Host ("Warnings : {0}" -f $warnings.Count)
foreach ($w in $warnings) { Write-Host "  [WARN] $w" }
Write-Host ("Issues   : {0}" -f $issues.Count)
foreach ($iss in $issues) { Write-Host "  [FAIL] $iss" }

if ($issues.Count -eq 0) {
    Write-Host '[OK] Android consistency checks passed.'
    exit 0
}
if ($Fail) {
    exit 1
}
exit 0
