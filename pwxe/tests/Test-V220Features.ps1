#Requires -Version 5.1
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$modPath  = Join-Path $repoRoot 'pwxe\pwxe.psd1'
$studioPs1 = Join-Path $repoRoot 'PwX-Studio-v2.2.0.ps1'
$outDir   = Join-Path $repoRoot 'pwxe\artifacts\test-results\v220'
if (Test-Path -LiteralPath $outDir) { Remove-Item -LiteralPath $outDir -Recurse -Force }
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

Import-Module $modPath -Force

$results = New-Object System.Collections.Generic.List[object]
function Add-TestResult([string]$Id, [string]$Name, [bool]$Pass, [string]$Detail = '') {
    $results.Add([pscustomobject]@{ Test = $Id; Name = $Name; Result = $(if ($Pass) { 'PASS' } else { 'FAIL' }); Detail = $Detail })
}

# T-V220-01: Multi-Asset Bundling ($env:PWX_ASSET_DIR)
$assetFile = Join-Path $outDir 'hello-asset.txt'
Set-Content -LiteralPath $assetFile -Value 'PWX_ASSET_OK_220' -Encoding UTF8
$assetPs1 = Join-Path $outDir 'test_asset.ps1'
Set-Content -LiteralPath $assetPs1 -Value '$p = Join-Path $env:PWX_ASSET_DIR "hello-asset.txt"; Write-Output (Get-Content -LiteralPath $p -Raw).Trim()' -Encoding UTF8
$assetExe = Join-Path $outDir 'test_asset.exe'
$r1 = Invoke-Pwxe -Source $assetPs1 -Output $assetExe -Target PS51 -Assets @($assetFile) -Force
$out1 = if ($r1.Success) { (& $assetExe | Out-String).Trim() } else { '' }
Add-TestResult 'T-V220-01' 'Multi-Asset bundling exposes $env:PWX_ASSET_DIR at runtime' ($r1.Success -and $out1 -eq 'PWX_ASSET_OK_220') "Output=$out1"

# T-V220-02: WorkingDirectoryPolicy (ExeDirectory)
$wdPs1 = Join-Path $outDir 'test_wd.ps1'
Set-Content -LiteralPath $wdPs1 -Value 'Write-Output ([System.IO.Directory]::GetCurrentDirectory())' -Encoding UTF8
$wdExe = Join-Path $outDir 'test_wd.exe'
$r2 = Invoke-Pwxe -Source $wdPs1 -Output $wdExe -Target PS51 -WorkingDirectoryPolicy ExeDirectory -Force
Push-Location $env:TEMP
try {
    $out2 = if ($r2.Success) { (& $wdExe | Out-String).Trim().TrimEnd('\') } else { '' }
} finally { Pop-Location }
$expectedDir = (Split-Path -Parent $wdExe).TrimEnd('\')
Add-TestResult 'T-V220-02' 'WorkingDirectoryPolicy ExeDirectory sets runtime CWD' ($r2.Success -and $out2 -ieq $expectedDir) "CWD=$out2"

# T-V220-03: Timeout termination (exit 124)
$toPs1 = Join-Path $outDir 'test_timeout.ps1'
Set-Content -LiteralPath $toPs1 -Value 'Start-Sleep -Seconds 15; Write-Output "SHOULD_NOT_REACH"' -Encoding UTF8
$toExe = Join-Path $outDir 'test_timeout.exe'
$r3 = Invoke-Pwxe -Source $toPs1 -Output $toExe -Target PS51 -Timeout 2 -Force
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& $toExe | Out-Null
$toExit = $LASTEXITCODE
$sw.Stop()
Add-TestResult 'T-V220-03' 'Timeout terminates execution with exit code 124' ($r3.Success -and $toExit -eq 124 -and $sw.Elapsed.TotalSeconds -lt 10) "Exit=$toExit Elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s"

# T-V220-04: New-SelfSignedCodeCert + signing
$certInfo = New-SelfSignedCodeCert -Subject 'PwX Test v2.2.0 Sign' -ValidYears 1
try {
    $signExe = Join-Path $outDir 'test_signed_220.exe'
    $r4 = Invoke-Pwxe -Source $wdPs1 -Output $signExe -Target PS51 -CertificateThumbprint $certInfo.Thumbprint -Force
    $sig = if ($r4.Success) { Get-AuthenticodeSignature -FilePath $signExe } else { $null }
    Add-TestResult 'T-V220-04' 'New-SelfSignedCodeCert generates valid cert and signs EXE' ($r4.Success -and $r4.Signed -and $null -ne $sig.SignerCertificate) "Thumb=$($certInfo.Thumbprint.Substring(0,8))"
} finally {
    if ($certInfo -and $certInfo.Thumbprint) {
        Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($certInfo.Thumbprint)" -Force -ErrorAction SilentlyContinue
    }
}

# T-V220-05: Headless Studio CLI (.pwxproj)
$projExe = Join-Path $outDir 'headless_out.exe'
$projPath = Join-Path $outDir 'sample.pwxproj'
$projObj = [ordered]@{
    Source                 = $assetPs1
    Output                 = $projExe
    Target                 = 'PS51'
    Mode                   = 'Console'
    WorkingDirectoryPolicy = 'ExeDirectory'
    Assets                 = @($assetFile)
}
$projObj | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $projPath -Encoding UTF8
pwsh -NoProfile -File $studioPs1 -Project $projPath -Headless | Out-Null
$headlessExit = $LASTEXITCODE
$headlessOut = if ($headlessExit -eq 0 -and (Test-Path -LiteralPath $projExe)) { (& $projExe | Out-String).Trim() } else { '' }
Add-TestResult 'T-V220-05' 'Headless Studio CLI builds EXE from .pwxproj JSON' ($headlessExit -eq 0 -and $headlessOut -eq 'PWX_ASSET_OK_220') "Exit=$headlessExit Out=$headlessOut"

$results | Format-Table -AutoSize
$failed = @($results | Where-Object { $_.Result -ne 'PASS' })
if ($failed.Count -gt 0) {
    Write-Error "$($failed.Count) v2.2.0 test(s) FAILED."
    exit 1
}
Write-Host "All $($results.Count) v2.2.0 feature tests PASSED successfully."
