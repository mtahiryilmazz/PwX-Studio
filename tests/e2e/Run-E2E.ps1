#Requires -Version 5.1
<#
.SYNOPSIS
    Opaque-box 4-tier E2E test runner for PwX-Studio and pwxe.
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\e2e\Run-E2E.ps1 -DryRun
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\e2e\Run-E2E.ps1 -Tier 1 -Filter "E1-*"
#>
[CmdletBinding()]
param(
    [ValidateSet('All', '1', '2', '3', '4')]
    [string]$Tier = 'All',

    [string]$Filter = '',

    [switch]$DryRun,

    [switch]$IncludeLiveExeTests,

    [string]$ReportPath = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$commonModule = Join-Path $PSScriptRoot 'E2E-Common.psm1'
if (-not (Test-Path -LiteralPath $commonModule -PathType Leaf)) {
    Write-Error "E2E-Common.psm1 not found at $commonModule"
    exit 1
}
Import-Module $commonModule -Force

$tierFiles = [ordered]@{
    '1' = @{ Path = (Join-Path $PSScriptRoot 'Test-Tier1-FeatureCoverage.ps1'); Fn = 'Get-E2ETier1Tests'; MinCount = 26 }
    '2' = @{ Path = (Join-Path $PSScriptRoot 'Test-Tier2-BoundaryCorner.ps1'); Fn = 'Get-E2ETier2Tests'; MinCount = 27 }
    '3' = @{ Path = (Join-Path $PSScriptRoot 'Test-Tier3-CrossFeature.ps1'); Fn = 'Get-E2ETier3Tests'; MinCount = 8 }
    '4' = @{ Path = (Join-Path $PSScriptRoot 'Test-Tier4-RealWorldScenarios.ps1'); Fn = 'Get-E2ETier4Tests'; MinCount = 6 }
}

$ctx = Resolve-PwXStudioArtifacts

if ($DryRun) {
    Write-Host '=== PwX-Studio E2E Dry-Run Validation ===' -ForegroundColor Cyan

    # 1. AST Parse check across all tests/e2e/*.ps1 and *.psm1
    $e2eFiles = @(Get-ChildItem -LiteralPath $PSScriptRoot -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1' } | Sort-Object FullName)
    $parseFailures = New-Object System.Collections.Generic.List[string]
    $bomFailures = New-Object System.Collections.Generic.List[string]
    $nulFailures = New-Object System.Collections.Generic.List[string]
    $r4Failures = New-Object System.Collections.Generic.List[string]
    $forbidden = Get-R4ForbiddenPatterns

    foreach ($f in $e2eFiles) {
        $tokens = $null
        $errs = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
        if ($errs -and $errs.Count -gt 0) {
            foreach ($e in $errs) {
                $parseFailures.Add("$($f.Name):L$($e.Extent.StartLineNumber): $($e.Message)")
            }
        }
        if (-not (Test-Utf8Bom -FilePath $f.FullName)) {
            $bomFailures.Add($f.Name)
        }
        $rawBytes = [System.IO.File]::ReadAllBytes($f.FullName)
        if ($rawBytes -contains [byte]0) {
            $nulFailures.Add($f.Name)
        }
        $txt = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
        $urls = Get-RepoGitHubUrls -Text $txt
        foreach ($bad in $urls.Disallowed) {
            $r4Failures.Add("$($f.Name): Disallowed URL $bad")
        }
        foreach ($tok in $forbidden) {
            if (Test-R4PatternHit -Text $txt -Token $tok) {
                $r4Failures.Add("$($f.Name): Forbidden pattern matched (len=$($tok.Length))")
            }
        }
    }

    Assert-Equal $parseFailures.Count 0 ("AST parse errors in tests/e2e/:`n" + ($parseFailures -join "`n"))
    Write-Host ("[OK] AST parse clean across {0} files" -f $e2eFiles.Count) -ForegroundColor Green

    Assert-Equal $bomFailures.Count 0 ("Files missing UTF-8 BOM in tests/e2e/:`n" + ($bomFailures -join "`n"))
    Write-Host ("[OK] UTF-8 BOM verified across {0} files" -f $e2eFiles.Count) -ForegroundColor Green

    Assert-Equal $nulFailures.Count 0 ("Files containing NUL bytes in tests/e2e/:`n" + ($nulFailures -join "`n"))
    Write-Host ("[OK] Zero NUL bytes verified across {0} files" -f $e2eFiles.Count) -ForegroundColor Green

    Assert-Equal $r4Failures.Count 0 ("R4 hygiene violations in tests/e2e/:`n" + ($r4Failures -join "`n"))
    Write-Host "[OK] Zero forbidden external references in tests/e2e/" -ForegroundColor Green

    # 2. Artifact resolution check
    Assert-True ($ctx.StudioPs1 -and (Test-Path -LiteralPath $ctx.StudioPs1)) 'Could not resolve PwX-Studio-v*.ps1'
    Assert-True (Test-Path -LiteralPath $ctx.PwxeManifest) 'Could not resolve pwxe/pwxe.psd1'
    Assert-True (Test-Path -LiteralPath $ctx.PwxeBuildScript) 'Could not resolve pwxe/scripts/PwX-Build.ps1'
    Assert-True (Test-Path -LiteralPath $ctx.IcoDir) 'Could not resolve ico/'
    Write-Host ("[OK] Artifacts resolved: Studio={0} (v{1}), pwxe={2}" -f (Split-Path -Leaf $ctx.StudioPs1), $ctx.StudioVersion, $ctx.PwxeManifest) -ForegroundColor Green

    # 3. Harness helper self-checks
    $tmpWs = New-E2EWorkspace -Prefix 'pwx_dry_'
    Assert-True (Test-Path -LiteralPath $tmpWs) 'New-E2EWorkspace failed'
    Remove-E2EWorkspace -Path $tmpWs
    Assert-True (-not (Test-Path -LiteralPath $tmpWs)) 'Remove-E2EWorkspace failed'
    Assert-True ($forbidden.Count -ge 8) 'Get-R4ForbiddenPatterns self-check failed'
    $trCulture = [System.Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    foreach ($tok in $forbidden) {
        Assert-True (Test-R4PatternHit -Text $tok.ToLowerInvariant() -Token $tok) "Test-R4PatternHit missed invariant lower (len=$($tok.Length))"
        Assert-True (Test-R4PatternHit -Text $tok.ToUpperInvariant() -Token $tok) "Test-R4PatternHit missed invariant upper (len=$($tok.Length))"
        Assert-True (Test-R4PatternHit -Text $tok.ToUpper($trCulture) -Token $tok) "Test-R4PatternHit missed tr-TR upper (len=$($tok.Length))"
        Assert-True (-not (Test-R4PatternHit -Text 'StringComparison.OrdinalIgnoreCase' -Token $tok)) "Test-R4PatternHit false positive (len=$($tok.Length))"
    }
    Write-Host '[OK] Harness workspace/BOM/R4 self-checks passed' -ForegroundColor Green
}

$selectedTierKeys = if ($Tier -eq 'All') { @('1', '2', '3', '4') } else { @($Tier) }
$allTests = New-Object System.Collections.Generic.List[object]
$seenIds = @{}

foreach ($k in $selectedTierKeys) {
    $entry = $tierFiles[$k]
    if (-not (Test-Path -LiteralPath $entry.Path -PathType Leaf)) {
        throw "Tier $k script not found: $($entry.Path)"
    }
    . $entry.Path
    $tierTests = @(& $entry.Fn)
    if ($DryRun -and $tierTests.Count -lt $entry.MinCount) {
        throw "Tier $k has $($tierTests.Count) tests, expected >= $($entry.MinCount)"
    }
    foreach ($t in $tierTests) {
        if ($seenIds.ContainsKey($t.Id)) {
            throw "Duplicate test ID detected: $($t.Id)"
        }
        $seenIds[$t.Id] = $true
        $allTests.Add($t)
    }
}

$wcOpts = [System.Management.Automation.WildcardOptions]::IgnoreCase -bor [System.Management.Automation.WildcardOptions]::CultureInvariant
$rxOpts = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
$wc = if ($Filter) { [System.Management.Automation.WildcardPattern]::new("*$Filter*", $wcOpts) } else { $null }
$filteredTests = @(foreach ($t in $allTests) {
    if (-not $Filter) {
        $t
    } else {
        $matched = $wc.IsMatch($t.Id) -or $wc.IsMatch($t.Area) -or $wc.IsMatch($t.Name)
        if (-not $matched) {
            try { $matched = [regex]::IsMatch($t.Id, $Filter, $rxOpts) -or [regex]::IsMatch($t.Name, $Filter, $rxOpts) } catch {}
        }
        if ($matched) { $t }
    }
})

if ($DryRun) {
    Write-Host ''
    Write-Host ("Discovered {0} test(s) (Tier={1}, Filter='{2}'):" -f $filteredTests.Count, $Tier, $Filter) -ForegroundColor Cyan
    foreach ($t in $filteredTests) {
        $liveFlag = if ($t.RequiresLiveExe) { ' [LiveExe]' } else { '' }
        Write-Host ("  [{0}] {1} ({2}){3} - {4}" -f $t.Tier, $t.Id, $t.Area, $liveFlag, $t.Name)
    }
    if ($ReportPath) {
        $repDir = Split-Path -Parent $ReportPath
        if ($repDir -and -not (Test-Path -LiteralPath $repDir)) { [void][System.IO.Directory]::CreateDirectory($repDir) }
        [PSCustomObject]@{
            Mode       = 'DryRun'
            Timestamp  = (Get-Date).ToString('o')
            StudioPs1  = $ctx.StudioPs1
            StudioExe  = $ctx.StudioExe
            TestCount  = $filteredTests.Count
            Tests      = @($filteredTests | Select-Object Id, Tier, Area, Name, RequiresLiveExe)
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
    }
    Write-Host ''
    Write-Host 'DRY-RUN PASSED.' -ForegroundColor Green
    exit 0
}

Write-Host ("=== PwX-Studio E2E Run (Tier={0}, Filter='{1}', Tests={2}, LiveExe={3}) ===" -f $Tier, $Filter, $filteredTests.Count, $IncludeLiveExeTests.IsPresent) -ForegroundColor Cyan
Write-Host ("Studio PS1: {0}" -f $ctx.StudioPs1)
Write-Host ("Studio EXE: {0}" -f $(if ($ctx.StudioExe) { $ctx.StudioExe } else { '<none>' }))
Write-Host ("pwxe      : {0}" -f $ctx.PwxeManifest)
Write-Host ''

$results = New-Object System.Collections.Generic.List[object]
$totalSw = [System.Diagnostics.Stopwatch]::StartNew()

foreach ($t in $filteredTests) {
    if ($t.RequiresLiveExe -and -not $IncludeLiveExeTests) {
        Write-Host ("[SKIP] {0} ({1}) - {2} (requires -IncludeLiveExeTests)" -f $t.Id, $t.Area, $t.Name) -ForegroundColor Yellow
        $results.Add([PSCustomObject]@{
            Id = $t.Id; Tier = $t.Tier; Area = $t.Area; Name = $t.Name
            Status = 'SKIP'; DurationMs = 0; Error = 'Requires -IncludeLiveExeTests'
        })
        continue
    }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        & $t.Run $ctx
        $sw.Stop()
        Write-Host ("[PASS] {0} ({1} ms) - {2}" -f $t.Id, $sw.ElapsedMilliseconds, $t.Name) -ForegroundColor Green
        $results.Add([PSCustomObject]@{
            Id = $t.Id; Tier = $t.Tier; Area = $t.Area; Name = $t.Name
            Status = 'PASS'; DurationMs = $sw.ElapsedMilliseconds; Error = $null
        })
    } catch {
        $sw.Stop()
        $errMsg = $_.Exception.Message
        Write-Host ("[FAIL] {0} ({1} ms) - {2} :: {3}" -f $t.Id, $sw.ElapsedMilliseconds, $t.Name, $errMsg) -ForegroundColor Red
        $results.Add([PSCustomObject]@{
            Id = $t.Id; Tier = $t.Tier; Area = $t.Area; Name = $t.Name
            Status = 'FAIL'; DurationMs = $sw.ElapsedMilliseconds; Error = $errMsg
        })
    }
}

$totalSw.Stop()
$passed = @($results | Where-Object { $_.Status -eq 'PASS' }).Count
$failed = @($results | Where-Object { $_.Status -eq 'FAIL' }).Count
$skipped = @($results | Where-Object { $_.Status -eq 'SKIP' }).Count

Write-Host ''
Write-Host ("=== Summary: Total={0}, Passed={1}, Failed={2}, Skipped={3}, Duration={4:N1}s ===" -f $results.Count, $passed, $failed, $skipped, $totalSw.Elapsed.TotalSeconds) -ForegroundColor Cyan

if ($ReportPath) {
    $repDir = Split-Path -Parent $ReportPath
    if ($repDir -and -not (Test-Path -LiteralPath $repDir)) { [void][System.IO.Directory]::CreateDirectory($repDir) }
    [PSCustomObject]@{
        Mode       = 'Live'
        Timestamp  = (Get-Date).ToString('o')
        Tier       = $Tier
        Filter     = $Filter
        StudioPs1  = $ctx.StudioPs1
        StudioExe  = $ctx.StudioExe
        Summary    = [PSCustomObject]@{
            Total      = $results.Count
            Passed     = $passed
            Failed     = $failed
            Skipped    = $skipped
            DurationMs = $totalSw.ElapsedMilliseconds
        }
        Results    = $results
    } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
}

if ($failed -gt 0) {
    exit 1
}
exit 0
