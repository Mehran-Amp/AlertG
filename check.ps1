<#
  check.ps1 - one-command health check for the ANI PriceAlert Flutter app (Windows PowerShell 5+ / PowerShell 7).

  Run from the Flutter project root (the folder that contains pubspec.yaml):
      powershell -ExecutionPolicy Bypass -File .\check.ps1
  Options:
      -SkipPull      do not run git checkout/pull; test the tree exactly as it is
      -AnalyzeOnly   run analyze + static checks, skip the tests
      -Only <step>   run exactly one step: analyze | test | identity | secrets
      -List          print the step names and exit
      -Detail        list every analyzer issue (default: first 15 errors/warnings + counts)

  Quiet mode: the long flutter output is NOT printed. It is saved to %TEMP% and
  only the problems (analyzer issues, failed tests) are shown at the end.

  Steps (in order):
      0. git checkout main  +  git pull --ff-only origin main      (unless -SkipPull)
      1. analyze  : flutter analyze --no-pub lib test
      2. test     : flutter test --no-pub
      3. identity : android applicationId must be set and must NOT start with "com.example" (REL3)
      4. secrets  : no secret/key files may be tracked by git (google-services.json, serviceAccountKey.json,
                    .env, key.properties, *.jks, *.keystore)
      then a short GREEN / RED summary; exit code 0 = green, 1 = red, 2 = could not run.
  The summary is also saved to %TEMP%\anipricealert_last_check_pc.txt.
  It never deletes, resets, stashes or edits your files, and never prints file contents.
  The server counterpart is scripts/check_server.sh (same step names, same RESULT line).
#>
param(
    [switch]$SkipPull,
    [switch]$AnalyzeOnly,
    [switch]$Detail,
    [switch]$List,
    [ValidateSet('analyze', 'test', 'identity', 'secrets')]
    [string]$Only = ''
)

$ErrorActionPreference = 'Continue'
$timer = [System.Diagnostics.Stopwatch]::StartNew()
$logAnalyze = Join-Path $env:TEMP 'anipricealert_check_analyze.log'
$logTest    = Join-Path $env:TEMP 'anipricealert_check_test.log'
$logSummary = Join-Path $env:TEMP 'anipricealert_last_check_pc.txt'
$allGreen   = $true
$summary    = @()
$problems   = @()

if ($List) {
    Write-Host 'steps: analyze, test, identity, secrets'
    exit 0
}

if (-not (Test-Path 'pubspec.yaml')) {
    Write-Host '[FAIL] pubspec.yaml not found. Run this from the Flutter project root.'
    exit 2
}

function ShouldRun([string]$name) {
    if ($Only) { return ($Only -eq $name) }
    if ($AnalyzeOnly -and $name -eq 'test') { return $false }
    return $true
}

# ---------------- 0) git ----------------
$commitInfo = ''
if (-not $SkipPull) {
    # Untracked files (like this script itself) are ignored; git stops by itself if one would be overwritten.
    $dirty = @(git status --porcelain --untracked-files=no | Where-Object { $_ -notmatch 'test/goldens/' })
    if ($dirty.Count -gt 0) {
        Write-Host '[STOP] Local changes to tracked files found outside test/goldens (not touched):'
        $dirty | ForEach-Object { Write-Host "       $_" }
        Write-Host '       Commit or stash them yourself, or run with -SkipPull.'
        exit 2
    }

    $before = (git rev-parse --short HEAD 2>$null)
    git checkout main 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host '[FAIL] git checkout main failed.'
        exit 2
    }
    git pull --ff-only origin main 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host '[FAIL] git pull --ff-only failed (local main has diverged?). Nothing was changed.'
        exit 2
    }
    $after = (git rev-parse --short HEAD 2>$null)
    $count = 0
    if ($before -and $after -and ($before -ne $after)) {
        $count = [int](git rev-list --count "$before..$after" 2>$null)
    }
    $commitInfo = "$after ($count new commit(s) pulled)"
} else {
    $commitInfo = (git rev-parse --short HEAD 2>$null) + ' (pull skipped)'
}

# ---------------- 1) analyze (quiet) ----------------
if (ShouldRun 'analyze') {
    Write-Host 'Running flutter analyze ...'
    flutter analyze --no-pub lib test 2>&1 | Out-File -FilePath $logAnalyze -Encoding utf8
    $analyzeExit = $LASTEXITCODE
    $analyzeText = ''
    if (Test-Path $logAnalyze) { $analyzeText = Get-Content $logAnalyze -Raw }
    $issueLines = @()
    if ($analyzeText) {
        $issueLines = @(($analyzeText -split "`r?`n") | Where-Object { $_ -match '^\s*(error|warning|info)\s' })
    }
    $nErr  = @($issueLines | Where-Object { $_ -match '^\s*error\s' }).Count
    $nWarn = @($issueLines | Where-Object { $_ -match '^\s*warning\s' }).Count
    $nInfo = @($issueLines | Where-Object { $_ -match '^\s*info\s' }).Count

    if ($analyzeExit -eq 0 -and $analyzeText -match 'No issues found') {
        $summary += '[OK]   analyze : No issues found'
    } else {
        $allGreen = $false
        $summary += "[FAIL] analyze : $nErr error(s), $nWarn warning(s), $nInfo info(s)  (exit $analyzeExit)"
        $shown = @($issueLines | Where-Object { $_ -match '^\s*(error|warning)\s' })
        if ($Detail) { $shown = $issueLines }
        elseif ($shown.Count -eq 0) { $shown = @($issueLines | Select-Object -First 15) }
        else { $shown = @($shown | Select-Object -First 15) }
        if ($shown.Count -gt 0) {
            $problems += ''
            $problems += '--- analyzer issues ---'
            foreach ($l in $shown) { $problems += ('  ' + $l.Trim()) }
            if (-not $Detail -and $issueLines.Count -gt $shown.Count) {
                $problems += ("  ... {0} more (run with -Detail, or open {1})" -f ($issueLines.Count - $shown.Count), $logAnalyze)
            }
        } elseif ($analyzeText) {
            $last = (($analyzeText -split "`r?`n") | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 3) -join ' | '
            $problems += ''
            $problems += "--- analyzer output (last lines) --- $last"
        }
    }
} else {
    $summary += '[SKIP] analyze : not selected'
}

# ---------------- 2) tests (quiet) ----------------
if (-not (ShouldRun 'test')) {
    if ($AnalyzeOnly) { $summary += '[SKIP] test    : skipped (-AnalyzeOnly)' }
    else { $summary += '[SKIP] test    : not selected' }
} else {
    Write-Host 'Running flutter test ... (this can take a minute or two)'
    flutter test --no-pub 2>&1 | Out-File -FilePath $logTest -Encoding utf8
    $testExit = $LASTEXITCODE
    $testText = ''
    if (Test-Path $logTest) { $testText = (Get-Content $logTest -Raw) -replace "`r", "`n" }
    $rx = '\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?:\s+(All tests passed!|Some tests failed)'
    $found = [regex]::Matches($testText, $rx)
    if ($found.Count -gt 0) {
        $m = $found[$found.Count - 1]
        $passed  = $m.Groups[1].Value
        $skipped = '0'; if ($m.Groups[2].Success) { $skipped = $m.Groups[2].Value }
        $failed  = '0'; if ($m.Groups[3].Success) { $failed  = $m.Groups[3].Value }
        if ($testExit -eq 0 -and $m.Groups[4].Value -eq 'All tests passed!') {
            $summary += "[OK]   test    : +$passed passed, $skipped skipped, $failed failed"
        } else {
            $allGreen = $false
            $summary += "[FAIL] test    : +$passed passed, $skipped skipped, $failed failed  (exit $testExit)"
            $names = @(
                [regex]::Matches($testText, '(?m)^.*\[E\].*$') |
                    ForEach-Object { ($_.Value -replace '^\s*\d\d:\d\d\s+\+\d+(\s+~\d+)?(\s+-\d+)?:\s*', '').Trim() } |
                    Select-Object -Unique | Select-Object -First 15
            )
            if ($names.Count -gt 0) {
                $problems += ''
                $problems += '--- failed tests ---'
                foreach ($n in $names) { $problems += ('  ' + $n) }
            }
        }
    } else {
        $allGreen = $false
        $summary += "[FAIL] test    : could not read the test summary (exit $testExit)"
        $problems += ''
        $problems += "--- see $logTest ---"
    }
}

# ---------------- 3) identity: applicationId (REL3) ----------------
if (ShouldRun 'identity') {
    $gradleFile = 'android/app/build.gradle'
    $appId = $null
    if (Test-Path $gradleFile) {
        $idMatch = [regex]::Match((Get-Content $gradleFile -Raw), '(?m)^\s*applicationId\s*=?\s*["'']([^"'']+)["'']')
        if ($idMatch.Success) { $appId = $idMatch.Groups[1].Value }
    }
    if (-not $appId) {
        $allGreen = $false
        $summary += "[FAIL] identity : applicationId not found in $gradleFile"
    } elseif ($appId -like 'com.example*') {
        $allGreen = $false
        $summary += "[FAIL] identity : applicationId '$appId' starts with com.example (not allowed for release)"
    } else {
        $summary += "[OK]   identity : applicationId = $appId"
        if (Test-Path 'scripts/check_identity.ps1') { $summary += "         $((& '.\scripts\check_identity.ps1' -Quiet) -join ' ')" }
    }
} else {
    $summary += '[SKIP] identity : not selected'
}

# ---------------- 4) secrets must not be tracked by git ----------------
if (ShouldRun 'secrets') {
    $tracked = @(git ls-files 2>$null)
    if ($LASTEXITCODE -ne 0 -or $tracked.Count -eq 0) {
        $summary += '[SKIP] secrets  : git ls-files unavailable'
    } else {
        $bad = @($tracked | Where-Object {
            ($_ -match '(^|/)(google-services\.json|serviceAccountKey\.json|key\.properties|\.env)$') -or
            ($_ -match '\.(jks|keystore)$')
        })
        if ($bad.Count -gt 0) {
            $allGreen = $false
            $summary += "[FAIL] secrets  : $($bad.Count) secret/key file(s) tracked by git"
            $problems += ''
            $problems += '--- tracked secret/key files (names only) ---'
            foreach ($b in $bad) { $problems += ('  ' + $b) }
        } else {
            $summary += '[OK]   secrets  : no secret/key files tracked'
        }
    }
} else {
    $summary += '[SKIP] secrets  : not selected'
}

# ---------------- 4b) Android consistency gate (REL15d) ----------------
if (-not $Only -and (Test-Path 'scripts/check_android_consistency.ps1')) {
    & '.\scripts\check_android_consistency.ps1' -Fail | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $allGreen = $false
        $summary += '[FAIL] android  : consistency check failed (run scripts/check_android_consistency.ps1 -Fail)'
    } else {
        $summary += '[OK]   android  : consistency check passed (0 warnings, 0 issues)'
    }
}

# ---------------- 4c) Brand gate (REL15 cleanup): no legacy names may return ----------------
if (-not $Only -and (Test-Path 'scripts/check_brand.ps1')) {
    & '.\scripts\check_brand.ps1' -Fail | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $allGreen = $false
        $summary += '[FAIL] brand    : legacy brand strings found (run scripts/check_brand.ps1 -Detail)'
    } else {
        $summary += '[OK]   brand    : no legacy brand strings'
    }
}

# ---------------- 5) summary ----------------
$timer.Stop()
$secs = [int]$timer.Elapsed.TotalSeconds
$result = 'RED'
if ($allGreen) { $result = 'GREEN' }

Write-Host ''
Write-Host '================= SUMMARY ================='
Write-Host "commit : $commitInfo"
$summary | ForEach-Object { Write-Host $_ }
Write-Host ("time   : {0}m {1}s" -f [int][math]::Floor($secs / 60), ($secs % 60))
if ($problems.Count -gt 0) { $problems | ForEach-Object { Write-Host $_ } }
Write-Host ''
Write-Host "logs   : $logAnalyze"
Write-Host "         $logTest"
Write-Host "         $logSummary"
Write-Host "RESULT : $result"

# Save the short summary (no secrets, no file contents) so it can be shown later.
try {
    $out = @("commit : $commitInfo") + $summary + @("RESULT : $result")
    $out | Out-File -FilePath $logSummary -Encoding utf8
} catch { }

if ($allGreen) { exit 0 } else { exit 1 }
