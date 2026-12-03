#Requires -Version 5.1
<#
.SYNOPSIS
    Tier 2 E2E Boundary, Corner, and Negative/Rejection Tests (E1-E5).
#>

Set-StrictMode -Version 2.0

function Invoke-PwxeBuildCapture {
    param(
        [Parameter(Mandatory)][string]$ScriptBody,
        [hashtable]$EnvVars = @{},
        [int]$TimeoutMs = 120000
    )
    $wrapped = @"
`$ErrorActionPreference = 'Stop'
`$resLinePrefix = '__PWX_JSON__'
$ScriptBody | ForEach-Object {
    if (`$_ -and `$_.PSObject.Properties['Success']) {
        Write-Output (`$resLinePrefix + (`$_ | ConvertTo-Json -Depth 6 -Compress))
    }
}
"@
    $sub = Invoke-PS51Script -ScriptText $wrapped -EnvVars $EnvVars -TimeoutMs $TimeoutMs
    $parsed = $null
    foreach ($line in ($sub.StdOut -split "`r?`n")) {
        if ($line.StartsWith('__PWX_JSON__')) {
            $parsed = $line.Substring(12) | ConvertFrom-Json
        }
    }
    return [PSCustomObject]@{
        ExitCode = $sub.ExitCode
        StdOut   = $sub.StdOut
        StdErr   = $sub.StdErr
        Result   = $parsed
    }
}

function Assert-PwxeDiagnosticError {
    param(
        [Parameter(Mandatory)]$Capture,
        [Parameter(Mandatory)][string]$CodePattern,
        [string]$OutputExeToCheck
    )
    Assert-True ($Capture.ExitCode -ne 0 -or ($Capture.Result -and -not $Capture.Result.Success)) `
        "Expected build failure, but ExitCode=$($Capture.ExitCode) Success=$($Capture.Result.Success)"

    if ($OutputExeToCheck) {
        Assert-True (-not (Test-Path -LiteralPath $OutputExeToCheck)) "Output EXE must not be created on pre-build failure: $OutputExeToCheck"
    }

    $matched = $false
    if ($Capture.Result -and $Capture.Result.Diagnostics) {
        foreach ($d in @($Capture.Result.Diagnostics)) {
            if ($d.Severity -eq 'Error' -and $d.Code -match $CodePattern) {
                $matched = $true
                break
            }
        }
    }
    if (-not $matched -and ($Capture.StdOut -match $CodePattern -or $Capture.StdErr -match $CodePattern)) {
        $matched = $true
    }
    Assert-True $matched "Expected diagnostic matching '$CodePattern'. StdOut=$($Capture.StdOut) StdErr=$($Capture.StdErr)"
}

function Get-E2ETier2Tests {
    [CmdletBinding()]
    param()

    return @(
        # =====================================================================
        # E1: pwxe Engine Boundary & Negative Cases (>=7)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E1-T2-01'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'BindToMachine without EncryptPayload rejected pre-build (PWX1010-PWX1013)'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_01_'
                try {
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NO'" -Encoding UTF8
                    $cap = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -BindToMachine -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap -CodePattern '^PWX101[0-3]$' -OutputExeToCheck $out
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T2-02'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'InProcess / HostMode InProcess with Target PS7 rejected pre-build (PWX1010-PWX1013)'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_02_'
                try {
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NO'" -Encoding UTF8
                    $cap1 = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS7 -InProcess -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap1 -CodePattern '^PWX101[0-3]$' -OutputExeToCheck $out

                    $cap2 = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS7 -HostMode InProcess -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap2 -CodePattern '^PWX101[0-3]$' -OutputExeToCheck $out
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T2-03'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'SingleFile and FrameworkDependent with Target PS51 rejected pre-build (PWX1010-PWX1013)'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_03_'
                try {
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NO'" -Encoding UTF8
                    $cap1 = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -SingleFile -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap1 -CodePattern '^PWX101[0-3]$' -OutputExeToCheck $out

                    $cap2 = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -Runtime FrameworkDependent -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap2 -CodePattern '^PWX101[0-3]$' -OutputExeToCheck $out
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T2-04'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'Target PS7 with FrameworkDependent and EnableTrim rejected pre-build with PWX3007'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_04_'
                try {
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NO'" -Encoding UTF8
                    $cap = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS7 -Runtime FrameworkDependent -EnableTrim -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap -CodePattern '^PWX3007$' -OutputExeToCheck $out
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T2-05'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'PWX_GUI InProcess Read-Host and PromptForChoice fail with NotSupportedException without hanging'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_05_'
                try {
                    $src1 = Join-Path $ws 'gui_readhost.ps1'
                    $out1 = Join-Path $ws 'gui_readhost.exe'
                    $log1 = Join-Path $ws 'err1.log'
                    Set-Content -LiteralPath $src1 -Value "`$null = Read-Host 'Name?'" -Encoding UTF8

                    $src2 = Join-Path $ws 'gui_choice.ps1'
                    $out2 = Join-Path $ws 'gui_choice.exe'
                    $log2 = Join-Path $ws 'err2.log'
                    $choiceBody = @'
$c1 = New-Object System.Management.Automation.Host.ChoiceDescription '&Yes', 'Yes'
$c2 = New-Object System.Management.Automation.Host.ChoiceDescription '&No', 'No'
$null = $Host.UI.PromptForChoice('Title', 'Msg', [System.Management.Automation.Host.ChoiceDescription[]]@($c1, $c2), 0)
'@
                    Set-Content -LiteralPath $src2 -Value $choiceBody -Encoding UTF8

                    $b1 = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src1.Replace("'","''"))' -Output '$($out1.Replace("'","''"))' -Target PS51 -Mode Gui -HostMode InProcess -TestHooks -Force
"@
                    Assert-True ($b1.ExitCode -eq 0 -and $b1.Result.Success) "Build 1 failed: $($b1.StdErr)"
                    $g1 = Invoke-E2EGuiExe -ExePath $out1 -ErrorLogPath $log1 -TimeoutMs 20000
                    Assert-True (-not $g1.TimedOut) 'Read-Host in PWX_GUI InProcess hung instead of failing'
                    Assert-Equal $g1.ExitCode 1 'Expected exit code 1 for Read-Host in PWX_GUI'
                    Assert-Match $g1.ErrorLogContent 'NotSupportedException|GUI' "Expected NotSupportedException in PWX_ERROR_LOG, got: $($g1.ErrorLogContent)"

                    $b2 = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src2.Replace("'","''"))' -Output '$($out2.Replace("'","''"))' -Target PS51 -Mode Gui -HostMode InProcess -TestHooks -Force
"@
                    Assert-True ($b2.ExitCode -eq 0 -and $b2.Result.Success) "Build 2 failed: $($b2.StdErr)"
                    $g2 = Invoke-E2EGuiExe -ExePath $out2 -ErrorLogPath $log2 -TimeoutMs 20000
                    Assert-True (-not $g2.TimedOut) 'PromptForChoice in PWX_GUI InProcess hung instead of failing'
                    Assert-Equal $g2.ExitCode 1 'Expected exit code 1 for PromptForChoice in PWX_GUI'
                    Assert-Match $g2.ErrorLogContent 'NotSupportedException|GUI' "Expected NotSupportedException in PWX_ERROR_LOG, got: $($g2.ErrorLogContent)"
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T2-06'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'Invalid inputs PWX1003 syntax error, PWX1001 missing source, PWX1009 bad ICO, PWX1006 existing EXE without Force'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_06_'
                try {
                    # 1. PWX1003 syntax error without executing side effect
                    $badSyntax = Join-Path $ws 'bad_syntax.ps1'
                    $sideEffect = Join-Path $ws 'executed.flag'
                    $out1 = Join-Path $ws 'bad_syntax.exe'
                    Set-Content -LiteralPath $badSyntax -Value "[IO.File]::WriteAllText('$($sideEffect.Replace("'","''"))','PWNED')`nfunction broken {" -Encoding UTF8
                    $capSyntax = Invoke-PwxeBuildCapture -ScriptBody @"
& '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($badSyntax.Replace("'","''"))' -Output '$($out1.Replace("'","''"))' -Target PS51 -Force
"@
                    Assert-PwxeDiagnosticError -Capture $capSyntax -CodePattern '^PWX1003$' -OutputExeToCheck $out1
                    Assert-True (-not (Test-Path -LiteralPath $sideEffect)) 'Syntax-invalid source must never execute during compilation'

                    # 2. PWX1001 missing source
                    $missing = Join-Path $ws 'does_not_exist.ps1'
                    $capMiss = Invoke-PwxeBuildCapture -ScriptBody @"
& '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($missing.Replace("'","''"))' -Output '$($out1.Replace("'","''"))' -Target PS51 -Force
"@
                    Assert-PwxeDiagnosticError -Capture $capMiss -CodePattern '^PWX1001$'

                    # 3. PWX1009 invalid .ico header
                    $goodSrc = Join-Path $ws 'good.ps1'
                    $badIco = Join-Path $ws 'bad.ico'
                    Set-Content -LiteralPath $goodSrc -Value "Write-Output 'OK'" -Encoding UTF8
                    Set-Content -LiteralPath $badIco -Value 'NOT_AN_ICO' -Encoding ASCII
                    $capIco = Invoke-PwxeBuildCapture -ScriptBody @"
& '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($goodSrc.Replace("'","''"))' -Output '$($out1.Replace("'","''"))' -Target PS51 -Icon '$($badIco.Replace("'","''"))' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $capIco -CodePattern '^PWX1009$' -OutputExeToCheck $out1

                    # 4. PWX1006 existing output without -Force
                    $existing = Join-Path $ws 'existing.exe'
                    Set-Content -LiteralPath $existing -Value 'KEEP_ME' -Encoding ASCII
                    $capExist = Invoke-PwxeBuildCapture -ScriptBody @"
& '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($goodSrc.Replace("'","''"))' -Output '$($existing.Replace("'","''"))' -Target PS51
"@
                    Assert-PwxeDiagnosticError -Capture $capExist -CodePattern '^PWX1006$'
                    Assert-Equal ((Get-Content -LiteralPath $existing -Raw).Trim()) 'KEEP_ME' 'Existing EXE overwritten without -Force'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T2-07'; Tier = 2; Area = 'E1'; RequiresLiveExe = $false
            Name = 'InProcess NoOutput true suppresses Write-Output and Write-Host stdout'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_t2_07_'
                try {
                    $src = Join-Path $ws 'quiet.ps1'
                    $out = Join-Path $ws 'quiet.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'SHOULD_NOT_APPEAR'`nWrite-Host 'HOST_HIDDEN'`nexit 5" -Encoding UTF8
                    $cap = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -HostMode InProcess -NoOutput `$true -Force
"@
                    Assert-True ($cap.ExitCode -eq 0 -and $cap.Result.Success) "Build failed: $($cap.StdErr)"
                    $stdout = (& $out | Out-String).Trim()
                    Assert-Equal $LASTEXITCODE 5 'Expected exit code 5'
                    Assert-Equal $stdout '' "Expected suppressed stdout with -NoOutput `$true, got: $stdout"
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        # =====================================================================
        # E2: Code Signing Security & Validation Boundary/Negative (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E2-T2-01'; Tier = 2; Area = 'E2'; RequiresLiveExe = $false
            Name = 'Expired certificate rejected pre-sign with PWX5001'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_t2_01_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind Expired
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'EXP'" -Encoding UTF8
                    $cap = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateThumbprint '$($cert.Thumbprint)' -TimestampServer '' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap -CodePattern '^PWX5001$'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T2-02'; Tier = 2; Area = 'E2'; RequiresLiveExe = $false
            Name = 'Certificate without Code Signing EKU (SSL Server cert) rejected pre-sign with PWX5001'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_t2_02_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind NonCodeSigning
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'EKU'" -Encoding UTF8
                    $cap = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateThumbprint '$($cert.Thumbprint)' -TimestampServer '' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap -CodePattern '^PWX5001$'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T2-03'; Tier = 2; Area = 'E2'; RequiresLiveExe = $false
            Name = 'Public-only CER without private key rejected pre-sign with PWX5001'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_t2_03_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $cer = Export-E2ETestCer -Certificate $cert -FilePath (Join-Path $ws 'pub.cer')
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NOPK'" -Encoding UTF8
                    $cap = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateFile '$($cer.Replace("'","''"))' -TimestampServer '' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $cap -CodePattern '^PWX5001$'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T2-04'; Tier = 2; Area = 'E2'; RequiresLiveExe = $false
            Name = 'Wrong PFX password, missing PFX file, and unknown thumbprint rejected with PWX5001'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_t2_04_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $secPass = ConvertTo-SecureString -String 'RightPass!123' -AsPlainText -Force
                    $pfx = Export-E2ETestPfx -Certificate $cert -FilePath (Join-Path $ws 'good.pfx') -Password $secPass
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'SIGN'" -Encoding UTF8

                    $capWrong = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$bad = ConvertTo-SecureString -String 'WrongPass!999' -AsPlainText -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateFile '$($pfx.Replace("'","''"))' -CertificatePassword `$bad -TimestampServer '' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $capWrong -CodePattern '^PWX5001$'

                    $capMissFile = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateFile '$((Join-Path $ws 'missing.pfx').Replace("'","''"))' -TimestampServer '' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $capMissFile -CodePattern '^PWX5001$'

                    $capBadTp = Invoke-PwxeBuildCapture -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateThumbprint '0000000000000000000000000000000000000000' -TimestampServer '' -Force
"@
                    Assert-PwxeDiagnosticError -Capture $capBadTp -CodePattern '^PWX5001$'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T2-05'; Tier = 2; Area = 'E2'; RequiresLiveExe = $false
            Name = 'PFX signing via PATH-shimmed signtool wrapper never exposes /p or plaintext password on CLI'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_t2_05_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $secretPass = 'UltraSecretE2EPass!98765'
                    $secPass = ConvertTo-SecureString -String $secretPass -AsPlainText -Force
                    $pfx = Export-E2ETestPfx -Certificate $cert -FilePath (Join-Path $ws 'shim.pfx') -Password $secPass

                    $shimDir = Join-Path $ws 'shim'
                    [void][System.IO.Directory]::CreateDirectory($shimDir)
                    $shimCs = Join-Path $shimDir 'signtool.cs'
                    $shimExe = Join-Path $shimDir 'signtool.exe'
                    $captureLog = Join-Path $ws 'signtool_cli_capture.log'

                    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
                    if (-not (Test-Path -LiteralPath $csc)) {
                        $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
                    }
                    Assert-True (Test-Path -LiteralPath $csc) 'csc.exe not found to compile signtool shim'

                    $csBody = @'
using System;
using System.Diagnostics;
using System.IO;
class SigntoolShim {
    static int Main(string[] args) {
        string logPath = Environment.GetEnvironmentVariable("PWX_SIGNTOOL_CAPTURE");
        if (!string.IsNullOrEmpty(logPath)) {
            File.AppendAllText(logPath, Environment.CommandLine + Environment.NewLine + "ARGS:" + string.Join(" | ", args) + Environment.NewLine);
        }
        string realTool = Environment.GetEnvironmentVariable("PWX_REAL_SIGNTOOL");
        if (!string.IsNullOrEmpty(realTool) && File.Exists(realTool)) {
            var psi = new ProcessStartInfo(realTool, string.Join(" ", Array.ConvertAll(args, a => a.Contains(" ") ? "\"" + a + "\"" : a)));
            psi.UseShellExecute = false;
            var p = Process.Start(psi);
            p.WaitForExit();
            return p.ExitCode;
        }
        return 1;
    }
}
'@
                    Set-Content -LiteralPath $shimCs -Value $csBody -Encoding UTF8
                    & $csc /nologo /out:$shimExe $shimCs | Out-Null
                    Assert-True ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $shimExe)) 'Failed to compile signtool shim'

                    $realSigntool = ''
                    $kitsBin = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
                    if (Test-Path -LiteralPath $kitsBin) {
                        $cand = Get-ChildItem -LiteralPath $kitsBin -Filter 'signtool.exe' -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match 'x64' } | Select-Object -First 1
                        if ($cand) { $realSigntool = $cand.FullName }
                    }

                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NO_SECRET_CLI'" -Encoding UTF8

                    $envMap = @{
                        PATH                 = "$shimDir;$env:PATH"
                        PWX_SIGNTOOL_CAPTURE = $captureLog
                        PWX_REAL_SIGNTOOL    = $realSigntool
                    }
                    $cap = Invoke-PwxeBuildCapture -EnvVars $envMap -ScriptBody @"
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$sp = ConvertTo-SecureString -String '$secretPass' -AsPlainText -Force
Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateFile '$($pfx.Replace("'","''"))' -CertificatePassword `$sp -TimestampServer '' -Force
"@
                    Assert-True ($cap.ExitCode -eq 0 -and $cap.Result.Success) "Build/sign failed: $($cap.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-True ($null -ne $sig.SignerCertificate) 'EXE was not signed'
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'Signer thumbprint mismatch'

                    if ($realSigntool) {
                        Assert-True (Test-Path -LiteralPath $captureLog) "signtool.exe shim capture log missing (signtool.exe was bypassed): $captureLog"
                    }
                    if (Test-Path -LiteralPath $captureLog) {
                        $cliText = Get-Content -LiteralPath $captureLog -Raw
                        Assert-True (-not $cliText.Contains($secretPass)) 'CRITICAL: Plaintext PFX password exposed on signtool.exe command line!'
                        Assert-NotMatch $cliText '(^|\s)/p(\s|$)' 'CRITICAL: /p password switch passed to signtool.exe!'
                    }
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        # =====================================================================
        # E3: PwX Studio P0 Fixes Boundary & Negative (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E3-T2-01'; Tier = 2; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Test-ImageFile rejects corrupt/0-byte/SVG-as-PNG and Save-NormalizedPng resizes non-square input'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_t2_01_'
                try {
                    $emptyFile = Join-Path $ws 'empty.png'
                    $corruptFile = Join-Path $ws 'corrupt.png'
                    $svgAsPng = Join-Path $ws 'svg_disguised.png'
                    $nonSquare = Join-Path $ws 'nonsq.png'
                    $normOut = Join-Path $ws 'norm_sq.png'

                    [System.IO.File]::WriteAllBytes($emptyFile, [byte[]]@())
                    [System.IO.File]::WriteAllBytes($corruptFile, [byte[]]@(1,2,3,4,5,6))
                    Set-Content -LiteralPath $svgAsPng -Value '<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10"/></svg>' -Encoding UTF8

                    Add-Type -AssemblyName System.Drawing
                    $bmp = New-Object System.Drawing.Bitmap 120, 48
                    $bmp.Save($nonSquare, [System.Drawing.Imaging.ImageFormat]::Png)
                    $bmp.Dispose()

                    $testScript = @"
foreach (`$fn in @('Test-ImageFile', 'Save-NormalizedPng')) {
    if (-not (Get-Command `$fn -ErrorAction SilentlyContinue)) {
        throw "Missing Studio icon helper: `$fn"
    }
}
if (Test-ImageFile '$($emptyFile.Replace("'","''"))') { throw 'Test-ImageFile accepted 0-byte file' }
if (Test-ImageFile '$($corruptFile.Replace("'","''"))') { throw 'Test-ImageFile accepted corrupt bytes' }
if (Test-ImageFile '$($svgAsPng.Replace("'","''"))') { throw 'Test-ImageFile accepted SVG text masquerading as PNG' }
if (-not (Test-ImageFile '$($nonSquare.Replace("'","''"))')) { throw 'Test-ImageFile rejected valid non-square PNG' }
Save-NormalizedPng '$($nonSquare.Replace("'","''"))' '$($normOut.Replace("'","''"))'
if (-not (Test-Path -LiteralPath '$($normOut.Replace("'","''"))') -or ((Get-Item -LiteralPath '$($normOut.Replace("'","''"))').Length -le 0)) {
    throw 'Save-NormalizedPng failed to create normalized PNG'
}
"@
                    $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
                    $pngBytes = [System.IO.File]::ReadAllBytes($normOut)
                    Assert-True ($pngBytes.Length -gt 8 -and $pngBytes[0] -eq 0x89 -and $pngBytes[1] -eq 0x50 -and $pngBytes[2] -eq 0x4E -and $pngBytes[3] -eq 0x47) 'Normalized file lacks PNG magic header'
                    $checkBmp = New-Object System.Drawing.Bitmap $normOut
                    try {
                        Assert-True ($checkBmp.Width -ge 64 -and $checkBmp.Height -ge 64) "Normalized dimensions unexpectedly small: $($checkBmp.Width)x$($checkBmp.Height)"
                        Assert-Equal $checkBmp.Width $checkBmp.Height "Normalized PNG must be square, got $($checkBmp.Width)x$($checkBmp.Height)"
                    } finally {
                        $checkBmp.Dispose()
                    }
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T2-02'; Tier = 2; Area = 'E3'; RequiresLiveExe = $false
            Name = 'AST icon injection opt-in OFF preserves source verbatim, and opt-in ON handles using assembly + Window::new'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_t2_02_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    # Part 1: Opt-in OFF with bare param() and #Requires must NOT break or inject window icon
                    $srcOff = Join-Path $ws 'opt_off.ps1'
                    $outOff = Join-Path $ws 'opt_off.exe'
                    $probeOff = Join-Path $ws 'off_probe.txt'
                    $bodyOff = @"
#Requires -Version 5.1
param([string]`$Tag = 'NO_INJECT')
Add-Type -AssemblyName System.Windows.Forms
`$f = New-Object System.Windows.Forms.Form
`$f.ShowInTaskbar = `$false
`$f.Opacity = 0
`$f.Add_Shown({
    `$hasSetFn = (`$null -ne (Get-Command Set-PwXAppIcon -ErrorAction SilentlyContinue))
    [System.IO.File]::WriteAllText('$($probeOff.Replace("'","''"))', "`$Tag|INJECTED=`$hasSetFn")
    `$f.Close()
})
[void]`$f.ShowDialog()
"@
                    [System.IO.File]::WriteAllText($srcOff, $bodyOff, (New-Object System.Text.UTF8Encoding($true)))

                    $testOff = @"
if (`$chkInjectWindowIcon.IsChecked) { throw 'ChkInjectWindowIcon must default to unchecked' }
`$txtPs1.Text = '$($srcOff.Replace("'","''"))'
`$txtOut.Text = '$($outOff.Replace("'","''"))'
`$txtLogo.Text = '$($ctx.StudioIco.Replace("'","''"))'
`$rbTargetPS51.IsChecked = `$true
`$rbGui.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
"@
                    $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testOff -TimeoutSec 45 -DismissMessageBox
                    $gOff = Invoke-E2EGuiExe -ExePath $outOff -TimeoutMs 25000
                    Assert-Equal $gOff.ExitCode 0 'Opt-off GUI EXE failed'
                    Assert-Equal ((Get-Content -LiteralPath $probeOff -Raw).Trim()) 'NO_INJECT|INJECTED=False' 'Window icon injected despite ChkInjectWindowIcon being unchecked'

                    # Part 2: Opt-in ON with using assembly + param() + [System.Windows.Window]::new()
                    $srcOn = Join-Path $ws 'opt_on.ps1'
                    $outOn = Join-Path $ws 'opt_on.exe'
                    $probeOn = Join-Path $ws 'on_probe.txt'
                    $bodyOn = @"
#Requires -Version 5.1
using assembly PresentationFramework
using namespace System.Windows
param([string]`$Tag = 'WPF_AST')
`$w = [System.Windows.Window]::new()
`$w.Width = 100
`$w.Height = 100
`$w.ShowInTaskbar = `$false
`$w.WindowStyle = 'None'
`$w.AllowsTransparency = `$true
`$w.Opacity = 0
`$w.Add_ContentRendered({
    `$hasIcon = (`$null -ne `$w.Icon)
    [System.IO.File]::WriteAllText('$($probeOn.Replace("'","''"))', "`$Tag|HAS_ICON=`$hasIcon")
    `$w.Close()
})
[void]`$w.ShowDialog()
"@
                    [System.IO.File]::WriteAllText($srcOn, $bodyOn, (New-Object System.Text.UTF8Encoding($true)))
                    $testOn = @"
`$txtPs1.Text = '$($srcOn.Replace("'","''"))'
`$txtOut.Text = '$($outOn.Replace("'","''"))'
`$txtLogo.Text = '$($ctx.StudioIco.Replace("'","''"))'
`$rbTargetPS51.IsChecked = `$true
`$rbGui.IsChecked = `$true
`$chkInjectWindowIcon.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
"@
                    $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testOn -TimeoutSec 45 -DismissMessageBox
                    $gOn = Invoke-E2EGuiExe -ExePath $outOn -TimeoutMs 25000
                    Assert-Equal $gOn.ExitCode 0 'Opt-on WPF GUI EXE failed'
                    Assert-Equal ((Get-Content -LiteralPath $probeOn -Raw).Trim()) 'WPF_AST|HAS_ICON=True' 'WPF Window::new() did not receive injected icon'
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T2-03'; Tier = 2; Area = 'E3'; RequiresLiveExe = $false
            Name = 'PS7 non-SingleFile puts EXE in nested subfolder (not parent OutExe) and handles invalid source'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_t2_03_'
                try {
                    $src = Join-Path $ws 'nested_app.ps1'
                    $parentExe = Join-Path $ws 'nested_app.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'NESTED_ONLY'" -Encoding UTF8

                    $sub = Invoke-PS51Script -TimeoutMs 240000 -ScriptText @"
`$ErrorActionPreference = 'Stop'
`$r = & '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($src.Replace("'","''"))' -Output '$($parentExe.Replace("'","''"))' -Target PS7 -RuntimeMode FrameworkDependent -Force
Write-Output ('__PWX_JSON__' + (`$r | ConvertTo-Json -Depth 4 -Compress))
"@
                    Assert-Equal $sub.ExitCode 0 "Build failed: $($sub.StdErr)"
                    $r = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut
                    Assert-True ($r.Success) 'Build failed'
                    Assert-True (-not (Test-Path -LiteralPath $parentExe)) "Parent EXE path should not exist in non-SingleFile mode: $parentExe"
                    $expectedNested = Join-Path (Join-Path $ws 'nested_app') 'nested_app.exe'
                    Assert-Equal ([System.IO.Path]::GetFullPath($r.OutputPath)) ([System.IO.Path]::GetFullPath($expectedNested)) 'OutputPath must point to nested EXE'
                    Assert-True (Test-Path -LiteralPath $expectedNested) 'Nested EXE missing'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T2-04'; Tier = 2; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Rapid TR <-> EN toggling across Thumbprint/File cert modes and zero mojibake in Studio UI'
            Run = {
                param($ctx)
                $testScript = @'
$mojibakePattern = 'Ã¼|Ã§|ÄŸ|ÅŸ|Ã¶|Ä±|Ãœ|Ã‡|Äž|Åž|Ã–|Ä°'
$snapshots = @()
foreach ($i in 1..4) {
    $lang = if ($i % 2 -eq 1) { 'EN' } else { 'TR' }
    Set-AppLanguage $lang
    $cmbCertSource.SelectedIndex = if ($i -le 2) { 0 } else { 1 }
    Update-SignUI
    $texts = @(
        [string]$btnLangToggle.Content,
        [string]$lblSubtitle.Text,
        [string]$lblCertValue.Text,
        [string]$btnBrowseCert.Content,
        [string]$chkInProcess.Content,
        [string]$chkInjectWindowIcon.Content,
        [string]$btnBuild.Content,
        [string]$txtStatus.Text
    )
    foreach ($t in $texts) {
        if ($t -match $mojibakePattern) {
            throw "Mojibake detected in UI text ($lang): $t"
        }
    }
    $snapshots += "$lang|$($cmbCertSource.SelectedItem.Tag)|$($lblCertValue.Text)|$($btnBrowseCert.Content)"
}
# Verify EN Thumbprint vs TR Thumbprint and EN File vs TR File are all distinct
if ($snapshots[0] -eq $snapshots[1]) { throw 'EN Thumbprint vs TR Thumbprint did not change' }
if ($snapshots[2] -eq $snapshots[3]) { throw 'EN File vs TR File did not change' }
$script:__e2eOut.Data.Snapshots = $snapshots
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T2-05'; Tier = 2; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Stale custom_engine_path.txt and missing external engine return null under ExternalOnly without AppData fallback'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_t2_05_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    $emptyRoot = Join-Path $ws 'isolated_root'
                    [void][System.IO.Directory]::CreateDirectory($emptyRoot)
                    $testScript = @"
# Populate AppData embedded cache first
`$emb = Deploy-EmbeddedPwXEngine -Force
if (-not `$emb) { throw 'Deploy-EmbeddedPwXEngine failed' }
# Write a stale custom_engine_path.txt pointing to non-existent file
`$cfgDir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PwX-Studio'
[System.IO.File]::WriteAllText((Join-Path `$cfgDir 'custom_engine_path.txt'), '$((Join-Path $ws 'nonexistent\PwX-Build.ps1').Replace("'","''"))', [System.Text.Encoding]::UTF8)

`$ext = Get-PwXEnginePath -ExternalOnly
if (`$ext -and (`$ext -like '*\AppData\Local\PwX-Studio\engine\*')) {
    throw "ExternalOnly leaked embedded AppData engine: `$ext"
}
`$script:__e2eOut.Data.ExternalOnlyResult = `$ext
"@
                    # Note: if pwxe is also installed globally in PSModulePath, ExternalOnly may find module;
                    # verify strictly that it NEVER falls back to AppData\Local\PwX-Studio\engine\
                    $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -ScriptRootOverride $emptyRoot
                    if ($res.Data.ExternalOnlyResult) {
                        Assert-True ($res.Data.ExternalOnlyResult -notlike '*\PwX-Studio\engine\*') 'ExternalOnly must not return cached embedded engine'
                    }
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        # =====================================================================
        # E4: Frameless Curved Window & 12-Theme Palette Boundary/Corner (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E4-T2-01'; Tier = 2; Area = 'E4'; RequiresLiveExe = $false
            Name = 'TitleBar double-click maximizes/restores while child button click inside TitleBar is isolated'
            Run = {
                param($ctx)
                $testScript = @'
$tb = $window.FindName('TitleBar')
$btnPal = $window.FindName('BtnPalette')
if (-not $tb -or -not $btnPal) { throw 'TitleBar or BtnPalette missing' }
$dev = [System.Windows.Input.Mouse]::PrimaryDevice
$clickSetter = [System.Windows.Input.MouseButtonEventArgs].GetProperty('ClickCount').GetSetMethod($true)

# 1. Verify MouseLeftButtonDown (even ClickCount=2) on child button inside TitleBar does not maximize/restore
$childArgs = New-Object System.Windows.Input.MouseButtonEventArgs($dev, [Environment]::TickCount, [System.Windows.Input.MouseButton]::Left)
$childArgs.RoutedEvent = [System.Windows.UIElement]::MouseLeftButtonDownEvent
$clickSetter.Invoke($childArgs, @([int]2))
$beforeState = $window.WindowState
$btnPal.RaiseEvent($childArgs)
if ($childArgs.OriginalSource -ne $btnPal) { throw 'Expected OriginalSource to be BtnPalette' }
if ($window.WindowState -ne $beforeState) { throw 'MouseLeftButtonDown on BtnPalette inside TitleBar unexpectedly changed WindowState' }

# 2. Verify TitleBar double-click maximizes and second double-click restores Normal
$dblMax = New-Object System.Windows.Input.MouseButtonEventArgs($dev, [Environment]::TickCount, [System.Windows.Input.MouseButton]::Left)
$dblMax.RoutedEvent = [System.Windows.UIElement]::MouseLeftButtonDownEvent
$clickSetter.Invoke($dblMax, @([int]2))
$tb.RaiseEvent($dblMax)
$window.UpdateLayout()
if ($window.WindowState -ne [System.Windows.WindowState]::Maximized) {
    throw "TitleBar double-click did not maximize window (state=$($window.WindowState))"
}

$dblRestore = New-Object System.Windows.Input.MouseButtonEventArgs($dev, [Environment]::TickCount, [System.Windows.Input.MouseButton]::Left)
$dblRestore.RoutedEvent = [System.Windows.UIElement]::MouseLeftButtonDownEvent
$clickSetter.Invoke($dblRestore, @([int]2))
$tb.RaiseEvent($dblRestore)
$window.UpdateLayout()
if ($window.WindowState -ne [System.Windows.WindowState]::Normal) {
    throw "Second TitleBar double-click did not restore Normal state (state=$($window.WindowState))"
}
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T2-02'; Tier = 2; Area = 'E4'; RequiresLiveExe = $false
            Name = 'StateChanged clears OuterWindowBorder Margin and CornerRadius on Maximize and restores on Normal'
            Run = {
                param($ctx)
                $testScript = @'
$outer = $window.FindName('OuterWindowBorder')
$tb = $window.FindName('TitleBar')
$origMargin = $outer.Margin
$origCorner = $outer.CornerRadius
if ($origMargin.Left -le 0 -or $origCorner.TopLeft -le 0) {
    throw "Expected positive Normal Margin/CornerRadius, got Margin=$origMargin Corner=$origCorner"
}
$window.WindowState = [System.Windows.WindowState]::Maximized
$window.UpdateLayout()
if ($outer.Margin.Left -ne 0 -or $outer.CornerRadius.TopLeft -ne 0) {
    throw "Maximized StateChanged must zero OuterWindowBorder Margin & CornerRadius, got Margin=$($outer.Margin) Corner=$($outer.CornerRadius)"
}
if ($tb.CornerRadius.TopLeft -ne 0) {
    throw "Maximized StateChanged must zero TitleBar CornerRadius, got $($tb.CornerRadius)"
}
$window.WindowState = [System.Windows.WindowState]::Normal
$window.UpdateLayout()
if ($outer.Margin.Left -le 0 -or $outer.CornerRadius.TopLeft -le 0) {
    throw "Normal StateChanged did not restore Margin/CornerRadius"
}
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T2-03'; Tier = 2; Area = 'E4'; RequiresLiveExe = $false
            Name = 'PalettePopup closes cleanly on Escape key and on Window Closing'
            Run = {
                param($ctx)
                $testScript = @'
$btnPal = $window.FindName('BtnPalette')
$popup = $window.FindName('PalettePopup')
$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (-not $popup.IsOpen) { throw 'PalettePopup did not open' }

$kbd = [System.Windows.Input.Keyboard]::PrimaryDevice
$src = [System.Windows.PresentationSource]::FromVisual($window)
$esc = New-Object System.Windows.Input.KeyEventArgs($kbd, $src, [Environment]::TickCount, [System.Windows.Input.Key]::Escape)
$esc.RoutedEvent = [System.Windows.UIElement]::PreviewKeyDownEvent
$window.RaiseEvent($esc)
if ($popup.IsOpen -and -not $esc.Handled) {
    $escKeyDown = New-Object System.Windows.Input.KeyEventArgs($kbd, $src, [Environment]::TickCount, [System.Windows.Input.Key]::Escape)
    $escKeyDown.RoutedEvent = [System.Windows.UIElement]::KeyDownEvent
    $window.RaiseEvent($escKeyDown)
}
if ($popup.IsOpen) { throw 'PalettePopup did not close on Escape key' }

# Re-open before harness closes window -> Closing handler should also close popup cleanly
$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (-not $popup.IsOpen) { throw 'PalettePopup did not reopen' }
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T2-04'; Tier = 2; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Themes (Neon, GunBatimi) apply distinct WPF Brush resources and Open-FluentIconDialog opens safely'
            Run = {
                param($ctx)
                $watcher = @'
foreach ($ow in @($window.OwnedWindows)) {
    if ($ow.IsVisible) {
        $script:__e2eOut.Data.DialogSeen = $true
        $script:__e2eOut.Data.DialogTitle = [string]$ow.Title
        $ow.Close()
    }
}
'@
                $testScript = @'
Set-AppTheme 'Light'
$lightBg = "$($window.Resources['BgBrush'])"
Set-AppTheme 'Neon'
if ($window.Resources['BgBrush'] -isnot [System.Windows.Media.Brush]) {
    throw "Expected Brush for Neon BgBrush, got $($window.Resources['BgBrush'].GetType().FullName)"
}
if ("$($window.Resources['BgBrush'])" -eq $lightBg) {
    throw "Expected Neon BgBrush to differ from Light BgBrush ($lightBg)"
}
Set-AppTheme 'GunBatimi'
if ($window.Resources['BgBrush'] -isnot [System.Windows.Media.Brush]) {
    throw "Expected Brush for GunBatimi BgBrush, got $($window.Resources['BgBrush'].GetType().FullName)"
}
if ("$($window.Resources['BgBrush'])" -eq $lightBg) {
    throw "Expected GunBatimi BgBrush to differ from Light BgBrush ($lightBg)"
}
$btnWeb = $window.FindName('BtnWebSearch')
if (-not $btnWeb) { throw 'BtnWebSearch missing' }
$btnWeb.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (-not $script:__e2eOut.Data.DialogSeen) {
    throw 'Open-FluentIconDialog did not appear as an owned dialog'
}
'@
                $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -OwnedWindowWatcherScript $watcher
                Assert-True ([bool]$res.Data.DialogSeen) 'Icon dialog did not open cleanly'
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T2-05'; Tier = 2; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Studio XAML removes legacy ThemeToggle text/controls and defaults TimestampServer to HTTPS'
            Run = {
                param($ctx)
                $raw = [System.IO.File]::ReadAllText($ctx.StudioPs1, [System.Text.Encoding]::UTF8)
                Assert-NotMatch $raw 'Açık/Koyu Tema' 'Legacy toggle text still present in Studio'
                Assert-True (-not [regex]::IsMatch($raw, 'ThemeToggleSwitch|BtnThemeToggle', ([System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant))) 'Legacy toggle control name still present in Studio'
                $testScript = @'
if ($txtTimestampServer.Text -notmatch '^https://') {
    throw "Studio TxtTimestampServer must default to HTTPS, got '$($txtTimestampServer.Text)'"
}
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        # =====================================================================
        # E5: R4, Embedded ZIP, EXE & Docs Boundary/Negative (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E5-T2-01'; Tier = 2; Area = 'E5'; RequiresLiveExe = $false
            Name = 'Embedded pwxe ZIP has zero Zip-Slip entries and excludes dev/publish artifacts'
            Run = {
                param($ctx)
                $studioTxt = [System.IO.File]::ReadAllText($ctx.StudioPs1, [System.Text.Encoding]::UTF8)
                $m = [regex]::Match($studioTxt, "\`$script:EmbeddedPwXEngineZipBase64\s*=\s*'([A-Za-z0-9+/=]+)'")
                Assert-True ($m.Success) 'EmbeddedPwXEngineZipBase64 missing'

                Initialize-E2ECompression
                $zipBytes = [Convert]::FromBase64String($m.Groups[1].Value)
                $ms = New-Object System.IO.MemoryStream (,$zipBytes)
                $zip = New-Object System.IO.Compression.ZipArchive($ms, [System.IO.Compression.ZipArchiveMode]::Read)
                $badEntries = New-Object System.Collections.Generic.List[string]
                $rxOpts = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
                try {
                    Assert-True ($zip.Entries.Count -gt 5) 'Embedded ZIP suspiciously small'
                    foreach ($e in $zip.Entries) {
                        $n = $e.FullName
                        if ($n.Contains('..') -or [System.IO.Path]::IsPathRooted($n)) {
                            $badEntries.Add("ZipSlip: $n")
                        }
                        if ([regex]::IsMatch($n, '(^|[\\/])(tests|bin|obj)([\\/]|$)', $rxOpts) -or [regex]::IsMatch($n, 'Publish-Package\.ps1|Unlist-OldPackages\.ps1', $rxOpts)) {
                            $badEntries.Add("DevArtifact: $n")
                        }
                    }
                } finally {
                    $zip.Dispose()
                    $ms.Dispose()
                }
                Assert-Equal $badEntries.Count 0 ("Invalid embedded ZIP entries:`n" + ($badEntries -join "`n"))
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T2-02'; Tier = 2; Area = 'E5'; RequiresLiveExe = $false
            Name = 'Embedded pwxe ZIP hash matches EmbeddedPwXEngineHash and matches live PwX-Build.ps1'
            Run = {
                param($ctx)
                $studioTxt = [System.IO.File]::ReadAllText($ctx.StudioPs1, [System.Text.Encoding]::UTF8)
                $mZip = [regex]::Match($studioTxt, "\`$script:EmbeddedPwXEngineZipBase64\s*=\s*'([A-Za-z0-9+/=]+)'")
                $mHash = [regex]::Match($studioTxt, "\`$script:EmbeddedPwXEngineHash\s*=\s*'([A-Fa-f0-9]{64})'")
                Assert-True ($mZip.Success -and $mHash.Success) 'Embedded ZIP or hash variable missing'

                $zipBytes = [Convert]::FromBase64String($mZip.Groups[1].Value)
                $sha = [System.Security.Cryptography.SHA256]::Create()
                try {
                    $actualZipHash = ([BitConverter]::ToString($sha.ComputeHash($zipBytes)) -replace '-', '').ToUpperInvariant()
                } finally {
                    $sha.Dispose()
                }
                Assert-Equal $actualZipHash ($mHash.Groups[1].Value.ToUpperInvariant()) 'EmbeddedPwXEngineHash does not match decoded ZIP SHA-256'

                Initialize-E2ECompression
                $ms = New-Object System.IO.MemoryStream (,$zipBytes)
                $zip = New-Object System.IO.Compression.ZipArchive($ms, [System.IO.Compression.ZipArchiveMode]::Read)
                try {
                    $entry = $zip.Entries | Where-Object { $_.FullName -replace '\\', '/' -eq 'scripts/PwX-Build.ps1' } | Select-Object -First 1
                    Assert-True ($null -ne $entry) 'scripts/PwX-Build.ps1 missing inside embedded ZIP'
                    $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
                    $embBuild = $sr.ReadToEnd()
                    $sr.Dispose()
                    $liveBuild = [System.IO.File]::ReadAllText($ctx.PwxeBuildScript, [System.Text.Encoding]::UTF8)
                    $embNorm = $embBuild.TrimStart([char]0xFEFF)
                    $liveNorm = $liveBuild.TrimStart([char]0xFEFF)
                    Assert-True ($embNorm -eq $liveNorm) "Embedded PwX-Build.ps1 is stale vs live pwxe/scripts/PwX-Build.ps1 (embLen=$($embNorm.Length), liveLen=$($liveNorm.Length))"
                } finally {
                    $zip.Dispose()
                    $ms.Dispose()
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T2-03'; Tier = 2; Area = 'E5'; RequiresLiveExe = $false
            Name = 'Studio EXE binary PE header, VersionInfo parity, and zero forbidden PE strings'
            Run = {
                param($ctx)
                Assert-True ($ctx.StudioExe -and (Test-Path -LiteralPath $ctx.StudioExe)) 'Active Studio EXE missing'
                $bytes = [System.IO.File]::ReadAllBytes($ctx.StudioExe)
                Assert-True ($bytes.Length -gt 1024 -and $bytes[0] -eq 0x4D -and $bytes[1] -eq 0x5A) 'Invalid MZ PE header'
                $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($ctx.StudioExe)
                $expected = "$($ctx.StudioVersion).0"
                Assert-Equal $vi.FileVersion $expected 'EXE FileVersion mismatch'
                Assert-Equal $vi.ProductVersion $expected 'EXE ProductVersion mismatch'

                $utf8 = [System.Text.Encoding]::UTF8.GetString($bytes)
                $uni = [System.Text.Encoding]::Unicode.GetString($bytes)
                foreach ($tok in (Get-R4ForbiddenPatterns)) {
                    if ($tok.Length -ge 5) {
                        Assert-True ((-not (Test-R4PatternHit -Text $utf8 -Token $tok)) -and (-not (Test-R4PatternHit -Text $uni -Token $tok))) "Forbidden token found in EXE binary strings (len=$($tok.Length))"
                    }
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T2-04'; Tier = 2; Area = 'E5'; RequiresLiveExe = $false
            Name = 'No stale superseded v2.0.0 Studio files left in repo root alongside v2.1.0'
            Run = {
                param($ctx)
                $v210 = Join-Path $ctx.RepoRoot 'PwX-Studio-v2.1.0.ps1'
                Assert-True (Test-Path -LiteralPath $v210) 'Target PwX-Studio-v2.1.0.ps1 is not present yet'
                $stalePs1 = Join-Path $ctx.RepoRoot 'PwX-Studio-v2.0.0.ps1'
                $staleExe = Join-Path $ctx.RepoRoot 'PwX-Studio-v2.0.0.exe'
                Assert-True (-not (Test-Path -LiteralPath $stalePs1)) 'Stale PwX-Studio-v2.0.0.ps1 must be removed'
                Assert-True (-not (Test-Path -LiteralPath $staleExe)) 'Stale PwX-Studio-v2.0.0.exe must be removed'
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T2-05'; Tier = 2; Area = 'E5'; RequiresLiveExe = $false
            Name = 'ROADMAP.md, PROJECT_CHRONICLE, SECURITY.md, and bug_report.md clean and version-aligned'
            Run = {
                param($ctx)
                $forbidden = Get-R4ForbiddenPatterns
                $targets = @(
                    (Join-Path $ctx.DocsDir 'ROADMAP.md'),
                    $ctx.ChronicleDoc,
                    (Join-Path $ctx.DocsDir 'SECURITY.md'),
                    (Join-Path $ctx.RepoRoot '.github\ISSUE_TEMPLATE\bug_report.md')
                )
                foreach ($t in $targets) {
                    Assert-True (Test-Path -LiteralPath $t) "Expected doc missing: $t"
                    $txt = [System.IO.File]::ReadAllText($t, [System.Text.Encoding]::UTF8)
                    $urls = Get-RepoGitHubUrls -Text $txt
                    Assert-Equal $urls.Disallowed.Count 0 "Disallowed GitHub URL in $t"
                    foreach ($tok in $forbidden) {
                        Assert-True (-not (Test-R4PatternHit -Text $txt -Token $tok)) "Forbidden R4 token found in $t (len=$($tok.Length))"
                    }
                }
                $secTxt = [System.IO.File]::ReadAllText((Join-Path $ctx.DocsDir 'SECURITY.md'), [System.Text.Encoding]::UTF8)
                Assert-Match $secTxt ([regex]::Escape($ctx.StudioVersion)) 'SECURITY.md does not list active version'
                $bugTxt = [System.IO.File]::ReadAllText((Join-Path $ctx.RepoRoot '.github\ISSUE_TEMPLATE\bug_report.md'), [System.Text.Encoding]::UTF8)
                Assert-Match $bugTxt ([regex]::Escape($ctx.StudioVersion)) 'bug_report.md does not reference active version'
            }
        }
    )
}
