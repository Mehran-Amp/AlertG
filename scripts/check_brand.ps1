<#
  scripts/check_brand.ps1 - Read-only legacy brand scanner (REL15a).
  Compatible with Windows PowerShell 5.1+ and PowerShell 7+.

  Scans the repository for forbidden legacy brand strings listed in
  docs/REBRAND_ANI_PRICEALERT.md, skipping allowed exceptions:
    - docs/phase_reports/*
    - docs/REBRAND_ANI_PRICEALERT.md
    - scripts/check_brand.ps1 (self)
    - .git/, build/, .dart_tool/, node_modules/, dist/, .aistudio/, __pycache__/
    - Secret/local files: .env, .env.*, google-services.json, key.properties, *.jks, *.keystore, *.pem, *.key
    - Binary files (images, audio, fonts, archives, sqlite, etc.)
    - Host domain aisocialfeed.com (excluded if matched on a line)

  Does NOT modify any files and is NOT wired into check.ps1 until REL15d.

  Usage:
    powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
    powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1 -Fail
    powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1 -Term pricealarm -Detail
#>
param(
    [switch]$Fail,
    [switch]$Detail,
    [string]$Term = ''
)

$ErrorActionPreference = 'Continue'

$terms = @(
    'BitcoinChecker',
    'Bitcoin Checker',
    'bitcoin_checker',
    'AlertG',
    'alertg',
    '24Alarm',
    'SignalAlert',
    'signalalert',
    'Alert1',
    'Alarmer',
    'pricealarm',
    'Profi_car_bot',
    'aegkalair',
    'aegkalair_bot'
)

if ($Term) {
    $terms = @($Term)
}

$skipDirRegex = '(^|/)\.git(/|$)|(^|/)build(/|$)|(^|/)\.dart_tool(/|$)|(^|/)node_modules(/|$)|(^|/)dist(/|$)|(^|/)\.aistudio(/|$)|(^|/)__pycache__(/|$)|(^|/)\.pytest_cache(/|$)|(^|/)docs/phase_reports(/|$)'
$skipFileRegex = '(^|/)docs/REBRAND_ANI_PRICEALERT\.md$|(^|/)scripts/check_brand\.ps1$|(^|/)snapshots/|(^|/)tests/test_iran_bourse_messages\.py$|(^|/)(\.env(\..+)?|google-services\.json|serviceAccountKey\.json|key\.properties)$|\.(jks|keystore|pem|key|png|jpg|jpeg|gif|webp|ico|bmp|svg|ttf|otf|woff|woff2|mp3|wav|ogg|m4a|zip|tar|gz|jar|apk|aab|so|dll|exe|pdf|db|sqlite|pyc|lock)$'

$root = (Get-Location).Path
$allFiles = @()
if (Test-Path -LiteralPath '.git') {
    $listed = @(git ls-files 2>$null)
    if ($LASTEXITCODE -eq 0 -and $listed.Count -gt 0) {
        $allFiles = $listed
    }
}
if ($allFiles.Count -eq 0) {
    $allFiles = @(Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
        $_.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/'
    })
}

# Filter allowed paths (never read secrets or binaries)
$scanFiles = @($allFiles | ForEach-Object { $_ -replace '\\', '/' } | Where-Object {
    ($_ -notmatch $skipDirRegex) -and
    ($_ -notmatch $skipFileRegex -or $_ -match '(^|/)\.env\.example$')
} | Sort-Object -Unique)

# Case-sensitive counters per term (PowerShell @{} is case-insensitive, which merges AlertG/alertg & SignalAlert/signalalert)
$fileSets   = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
$lineCounts = New-Object 'System.Collections.Generic.Dictionary[string, int]' ([System.StringComparer]::Ordinal)
$detailHits = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
foreach ($t in $terms) {
    $fileSets[$t] = New-Object 'System.Collections.Generic.HashSet[string]'
    $lineCounts[$t] = 0
    $detailHits[$t] = New-Object 'System.Collections.Generic.List[string]'
}

foreach ($rel in $scanFiles) {
    $full = Join-Path $root ($rel -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $full)) { continue }
    try {
        $lines = [System.IO.File]::ReadAllLines($full, [System.Text.Encoding]::UTF8)
    } catch {
        continue
    }
    for ($idx = 0; $idx -lt $lines.Count; $idx++) {
        $line = $lines[$idx]
        # Ignore host domain aisocialfeed.com and substring collision in AniPriceAlertGoldFx*
        $sanitized = $line.Replace('aisocialfeed.com', '').Replace('AniPriceAlertGoldFx', '')
        foreach ($t in $terms) {
            if ($sanitized.IndexOf($t, [System.StringComparison]::Ordinal) -ge 0) {
                [void]$fileSets[$t].Add($rel)
                $lineCounts[$t] = $lineCounts[$t] + 1
                if ($Detail -and $detailHits[$t].Count -lt 100) {
                    $detailHits[$t].Add(("{0}:{1}: {2}" -f $rel, ($idx + 1), $line.Trim()))
                }
            }
        }
    }
}

Write-Host '=== Brand Scanner (read-only, REL15) ==='
Write-Host ("Scanned files : {0}" -f $scanFiles.Count)
Write-Host ''
Write-Host ("{0,-18} | {1,6} | {2,6}" -f 'String', 'Files', 'Lines')
Write-Host ("{0}-+-{1}-+-{2}" -f ('-' * 18), ('-' * 6), ('-' * 6))

$totalHits = 0
foreach ($t in $terms) {
    $fc = $fileSets[$t].Count
    $lc = $lineCounts[$t]
    $totalHits += $lc
    Write-Host ("{0,-18} | {1,6} | {2,6}" -f $t, $fc, $lc)
}

Write-Host ("{0}-+-{1}-+-{2}" -f ('-' * 18), ('-' * 6), ('-' * 6))
Write-Host ("{0,-18} | {1,6} | {2,6}" -f 'TOTAL', '-', $totalHits)

if ($Detail) {
    foreach ($t in $terms) {
        if ($detailHits[$t].Count -gt 0) {
            Write-Host ''
            Write-Host ("--- Matches for '{0}' (up to 100) ---" -f $t)
            foreach ($h in $detailHits[$t]) { Write-Host "  $h" }
        }
    }
}

if ($Fail -and $totalHits -gt 0) {
    Write-Host ''
    Write-Host ("[FAIL] Forbidden legacy brand strings found: {0} line hit(s)." -f $totalHits)
    exit 1
}
exit 0
