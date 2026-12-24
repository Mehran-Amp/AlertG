<#
  scripts/check_identity.ps1 - Read-only identity consistency checker (REL12).
  Compatible with Windows PowerShell 5.1+ and PowerShell 7+.

  Compares live values from:
    - android/app/build.gradle
    - android/app/src/main/AndroidManifest.xml
    - android/app/src/main/res/values/strings.xml
    - pubspec.yaml
    - lib/core/config.dart
    - android/app/google-services.json (optional local file; NEVER prints api_key or raw JSON)
  against the "مقدار فعلی" column in docs/APP_IDENTITY.md.

  Strictly read-only: modifies no files and never prints secrets/API keys.

  Usage:
    powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
    powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1 -Strict
    powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1 -Quiet
#>
param(
    [switch]$Strict,
    [switch]$Quiet,
    [string]$DocPath = 'docs/APP_IDENTITY.md'
)

$ErrorActionPreference = 'Continue'

function Read-Utf8Text([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $path).Path, [System.Text.Encoding]::UTF8)
}

function Parse-IdentityDoc([string]$text) {
    $map = @{}
    if (-not $text) { return $map }
    # Matches Markdown table rows: | `key` | label | source | `current` | final |
    $lines = $text -split "`r?`n"
    foreach ($line in $lines) {
        if ($line -match '^\s*\|\s*`([a-z0-9_]+)`\s*\|[^|]*\|[^|]*\|\s*`?([^`|]+?)`?\s*\|') {
            $k = $Matches[1].Trim()
            $v = $Matches[2].Trim()
            $map[$k] = $v
        }
    }
    return $map
}

function Get-RegexGroup([string]$text, [string]$pattern, [int]$group = 1) {
    if (-not $text) { return $null }
    $m = [regex]::Match($text, $pattern)
    if ($m.Success) { return $m.Groups[$group].Value.Trim() }
    return $null
}

$docText = Read-Utf8Text $DocPath
if (-not $docText) {
    if ($Quiet) {
        Write-Output "identity-doc : MISSING ($DocPath)"
    } else {
        Write-Host "[FAIL] Identity document not found: $DocPath"
    }
    if ($Strict) { exit 1 } else { exit 0 }
}

$expected = Parse-IdentityDoc $docText
if ($expected.Count -eq 0) {
    if ($Quiet) {
        Write-Output "identity-doc : UNPARSEABLE ($DocPath)"
    } else {
        Write-Host "[FAIL] Could not parse identity rows from $DocPath"
    }
    if ($Strict) { exit 1 } else { exit 0 }
}

# Read repo source files (read-only)
$gradleText   = Read-Utf8Text 'android/app/build.gradle'
$manifestText = Read-Utf8Text 'android/app/src/main/AndroidManifest.xml'
$stringsText  = Read-Utf8Text 'android/app/src/main/res/values/strings.xml'
$pubspecText  = Read-Utf8Text 'pubspec.yaml'
$configText   = Read-Utf8Text 'lib/core/config.dart'

$actual = @{}
$actual['application_id']        = Get-RegexGroup $gradleText   '(?m)^\s*applicationId\s*=?\s*["'']([^"'']+)["'']'
$actual['namespace']             = Get-RegexGroup $gradleText   '(?m)^\s*namespace\s*=?\s*["'']([^"'']+)["'']'
$releaseSigningRaw = Get-RegexGroup $gradleText '(?s)release\s*\{[^}]*?\bsigningConfig\b\s*=?\s*([A-Za-z0-9_.]+)'
$usesKeyProps = [bool]($gradleText -and ($gradleText -match 'key\.properties') -and ($gradleText -match 'signingConfigs\.release'))
$keyPropsPath = 'android/key.properties'
$keyPropsPresent = Test-Path -LiteralPath $keyPropsPath
if ($usesKeyProps) {
    $releaseSigningMode = 'key.properties'
    $actual['release_signing'] = 'key.properties'
} elseif ($releaseSigningRaw -eq 'signingConfigs.debug') {
    $releaseSigningMode = 'debug'
    $actual['release_signing'] = 'signingConfigs.debug'
} elseif ($releaseSigningRaw) {
    $releaseSigningMode = $releaseSigningRaw
    $actual['release_signing'] = $releaseSigningRaw
} else {
    $releaseSigningMode = 'unknown'
    $actual['release_signing'] = $null
}
$actual['manifest_package']      = Get-RegexGroup $manifestText 'package\s*=\s*"([^"]+)"'
$actual['android_label']         = Get-RegexGroup $manifestText 'android:label\s*=\s*"([^"]+)"'
$actual['strings_app_name']      = Get-RegexGroup $stringsText  '<string\s+name="app_name">\s*([^<]+?)\s*</string>'
$actual['pubspec_name']          = Get-RegexGroup $pubspecText  '(?m)^name:\s*(\S+)'
$actual['version']               = Get-RegexGroup $pubspecText  '(?m)^version:\s*(\S+)'
if ($actual['version'] -and $actual['version'] -match '^([^+]+)\+(.+)$') {
    $actual['version_name'] = $Matches[1]
    $actual['version_code'] = $Matches[2]
} else {
    $actual['version_name'] = $actual['version']
    $actual['version_code'] = $null
}
$actual['app_config_package_id'] = Get-RegexGroup $configText   "(?s)androidPackageId\s*=.*?defaultValue:\s*'([^']*)'"
$actual['app_config_version']    = Get-RegexGroup $configText   "appVersionBuild\s*=\s*'([^']*)'"
$actual['support_email']         = Get-RegexGroup $configText   "(?s)supportEmail\s*=.*?defaultValue:\s*'([^']*)'"

$privacyDefault = Get-RegexGroup $configText "(?s)privacyPolicyUrl\s*=.*?defaultValue:\s*'([^']*)'"
$termsDefault   = Get-RegexGroup $configText "(?s)termsUrl\s*=.*?defaultValue:\s*'([^']*)'"
$deleteDefault  = Get-RegexGroup $configText "(?s)deleteAccountUrl\s*=.*?defaultValue:\s*'([^']*)'"
$actual['privacy_policy_url'] = $(if ([string]::IsNullOrWhiteSpace($privacyDefault)) { 'UNSET' } else { $privacyDefault })
$actual['terms_url']          = $(if ([string]::IsNullOrWhiteSpace($termsDefault))   { 'UNSET' } else { $termsDefault })
$actual['delete_account_url'] = $(if ([string]::IsNullOrWhiteSpace($deleteDefault))  { 'UNSET' } else { $deleteDefault })

# Read optional local android/app/google-services.json safely (NEVER print api_key or raw JSON)
$gsPath = 'android/app/google-services.json'
$gsPresent = Test-Path -LiteralPath $gsPath
$gsProjectId = 'MISSING_LOCAL'
$gsPackages = @()
if ($gsPresent) {
    try {
        $gsObj = (Read-Utf8Text $gsPath) | ConvertFrom-Json
        if ($gsObj -and $gsObj.project_info -and $gsObj.project_info.project_id) {
            $gsProjectId = [string]$gsObj.project_info.project_id
        } else {
            $gsProjectId = 'UNREADABLE'
        }
        if ($gsObj -and $gsObj.client) {
            foreach ($c in @($gsObj.client)) {
                $pkg = $c.client_info.android_client_info.package_name
                if ($pkg) { $gsPackages += [string]$pkg }
            }
        }
    } catch {
        $gsProjectId = 'PARSE_ERROR'
    }
}
$actual['firebase_project_id'] = $gsProjectId
if (-not $gsPresent) {
    $actual['firebase_package_name'] = 'MISSING_LOCAL'
} elseif ($gsPackages.Count -eq 0) {
    $actual['firebase_package_name'] = 'NONE_FOUND'
} elseif ($actual['application_id'] -and ($gsPackages -contains $actual['application_id'])) {
    $actual['firebase_package_name'] = $actual['application_id']
} else {
    $actual['firebase_package_name'] = ($gsPackages -join ', ')
}

# Build comparison results
$keysToCheck = @(
    'application_id',
    'namespace',
    'manifest_package',
    'android_label',
    'strings_app_name',
    'pubspec_name',
    'version',
    'version_name',
    'version_code',
    'app_config_package_id',
    'app_config_version',
    'firebase_project_id',
    'firebase_package_name',
    'support_email',
    'privacy_policy_url',
    'terms_url',
    'delete_account_url',
    'release_signing'
)

$diffs = 0
$warns = 0
$missing = 0
$rows = @()

foreach ($k in $keysToCheck) {
    $docVal = $(if ($expected.ContainsKey($k)) { $expected[$k] } else { $null })
    $liveVal = $(if ($actual.ContainsKey($k)) { $actual[$k] } else { $null })

    $status = 'OK'
    if ($k -in @('firebase_project_id', 'firebase_package_name') -and -not $gsPresent) {
        $status = 'MISSING_LOCAL'
    } elseif ($k -in @('privacy_policy_url', 'terms_url', 'delete_account_url') -and $liveVal -eq 'UNSET' -and $docVal -eq 'UNSET') {
        $status = 'UNSET'
    } elseif ($k -eq 'manifest_package' -and $docVal -eq 'REMOVED_AGP8' -and -not $liveVal) {
        $status = 'OK'
    } elseif (-not $docVal -or -not $liveVal) {
        $status = 'MISSING'
        $missing++
    } elseif ($k -eq 'firebase_project_id' -and $gsPresent -and $docVal -ne 'MISSING_LOCAL' -and $docVal -eq $liveVal) {
        $status = 'OK_LOCAL'
    } elseif ($docVal -ne $liveVal) {
        # If local google-services.json exists while doc intentionally says MISSING_LOCAL, flag as INFO/DIFF only if package mismatches applicationId.
        if ($k -eq 'firebase_project_id' -and $docVal -eq 'MISSING_LOCAL' -and $gsPresent) {
            $status = 'LOCAL_PRESENT'
        } elseif ($k -eq 'firebase_package_name' -and $docVal -eq 'MISSING_LOCAL' -and $gsPresent) {
            if ($liveVal -eq $actual['application_id']) { $status = 'OK_LOCAL' }
            else { $status = 'DIFF'; $diffs++ }
        } else {
            $status = 'DIFF'
            $diffs++
        }
    }

    $rows += [PSCustomObject]@{
        Key      = $k
        Status   = $status
        Expected = $(if ($docVal) { $docVal } else { '<empty>' })
        Actual   = $(if ($liveVal) { $liveVal } else { '<empty>' })
    }
}

# Release-readiness warnings (informational unless -Strict)
$warnings = @()
if ($actual['namespace'] -and $actual['namespace'] -like 'com.example*') {
    $warnings += "namespace still uses legacy prefix: $($actual['namespace'])"
}
if ($actual['manifest_package'] -and $actual['manifest_package'] -like 'com.example*') {
    $warnings += "AndroidManifest package still uses legacy prefix: $($actual['manifest_package'])"
}
if ($actual['application_id'] -and $actual['namespace'] -and $actual['application_id'] -ne $actual['namespace']) {
    $warnings += "applicationId ($($actual['application_id'])) != namespace ($($actual['namespace']))"
}
if ($releaseSigningMode -eq 'debug') {
    $warnings += "release build still uses signingConfigs.debug (pending REL13 PR merge)"
} elseif ($releaseSigningMode -eq 'key.properties' -and -not $keyPropsPresent) {
    $warnings += "release build uses key.properties, but android/key.properties is not present locally (release builds will fail as intended)"
}
if ($actual['version'] -and $actual['app_config_version'] -and $actual['version'] -ne $actual['app_config_version']) {
    $warnings += "pubspec version ($($actual['version'])) != AppConfig.appVersionBuild ($($actual['app_config_version']))"
}
if ($actual['application_id'] -and $actual['app_config_package_id'] -and $actual['application_id'] -ne $actual['app_config_package_id']) {
    $warnings += "applicationId ($($actual['application_id'])) != AppConfig.androidPackageId ($($actual['app_config_package_id']))"
}
if ($gsPresent -and $actual['application_id'] -and -not ($gsPackages -contains $actual['application_id'])) {
    $warnings += "google-services.json does not contain a client for applicationId '$($actual['application_id'])' (found: $($gsPackages -join ', '))"
}
$warns = $warnings.Count

# Check git tracking for signing secret files (names only; NEVER read or print contents)
$trackedSigningSecrets = @()
$gitCheckStatus = 'SKIP'
$trackedFiles = @(git ls-files 2>$null)
if ($LASTEXITCODE -eq 0 -and $trackedFiles.Count -gt 0) {
    $gitCheckStatus = 'OK'
    $trackedSigningSecrets = @($trackedFiles | Where-Object {
        ($_ -match '(^|/)key\.properties$') -or ($_ -match '\.(jks|keystore)$')
    })
    if ($trackedSigningSecrets.Count -gt 0) {
        $gitCheckStatus = 'FAIL'
    }
}

if ($Quiet) {
    $gsNote = $(if ($gsPresent) { "google-services.json present ($gsProjectId)" } else { 'google-services.json absent' })
    $signNote = $(if ($releaseSigningMode -eq 'key.properties') {
        "signing=key.properties ($(if ($keyPropsPresent) { 'present' } else { 'absent' }))"
    } else {
        "signing=$releaseSigningMode"
    })
    $state = $(if ($gitCheckStatus -eq 'FAIL') { 'FAIL' } elseif ($diffs -eq 0 -and $missing -eq 0) { 'OK' } else { 'DIFF' })
    $secretNote = $(if ($gitCheckStatus -eq 'FAIL') { "; TRACKED_SIGNING_SECRET=$($trackedSigningSecrets.Count)" } else { '' })
    Write-Output "identity-doc : $state ($diffs diff, $missing missing, $warns warn; $signNote; $gsNote$secretNote)"
} else {
    Write-Host '=== App Identity Check (read-only) ==='
    Write-Host "Doc: $DocPath"
    foreach ($r in $rows) {
        $tag = ('[{0,-13}]' -f $r.Status)
        if ($r.Status -eq 'DIFF') {
            Write-Host "$tag $($r.Key) : doc='$($r.Expected)' != live='$($r.Actual)'"
        } else {
            Write-Host "$tag $($r.Key) : $($r.Actual)"
        }
    }
    $kpStatus = $(if ($keyPropsPresent) { 'present locally (gitignored)' } else { 'not present locally (gitignored)' })
    Write-Host ''
    Write-Host "release_signing_mode : $releaseSigningMode (android/key.properties: $kpStatus)"
    if ($gitCheckStatus -eq 'FAIL') {
        Write-Host "[FAIL] Tracked signing secret file(s) found in git (names only):"
        foreach ($f in $trackedSigningSecrets) { Write-Host "  [FAIL] $f" }
    } elseif ($gitCheckStatus -eq 'OK') {
        Write-Host '[OK]   git signing secrets : no key.properties / *.jks / *.keystore tracked'
    } else {
        Write-Host '[SKIP] git signing secrets : git ls-files unavailable'
    }
    if ($warnings.Count -gt 0) {
        Write-Host ''
        Write-Host '--- Release Identity Warnings ---'
        foreach ($w in $warnings) { Write-Host "  [WARN] $w" }
    }
    Write-Host ''
    $gsNote = $(if ($gsPresent) { "present (project_id=$gsProjectId)" } else { 'not present locally (gitignored)' })
    Write-Host "google-services.json : $gsNote"
    Write-Host "Summary: $diffs diff, $missing missing, $warns warning(s)."
}

if ($gitCheckStatus -eq 'FAIL') { exit 1 }
if ($Strict -and ($diffs -gt 0 -or $missing -gt 0)) { exit 1 }
exit 0
