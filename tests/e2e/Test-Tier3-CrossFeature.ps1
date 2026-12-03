#Requires -Version 5.1
<#
.SYNOPSIS
    Tier 3 E2E Cross-Feature Pairwise Combination Tests (T3-01..T3-08).
#>

Set-StrictMode -Version 2.0

function Get-E2ETier3Tests {
    [CmdletBinding()]
    param()

    return @(
        [PSCustomObject]@{
            Id = 'T3-01'; Tier = 3; Area = 'E1+E2'; RequiresLiveExe = $false
            Name = 'PS51 InProcess + EncryptPayload + BindToMachine + SecureString PFX signing + Icon + UAC manifest'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t3_01_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $passPlain = 'T3SecretPass!2026'
                    $secPass = ConvertTo-SecureString -String $passPlain -AsPlainText -Force
                    $pfx = Export-E2ETestPfx -Certificate $cert -FilePath (Join-Path $ws 't3.pfx') -Password $secPass

                    $src = Join-Path $ws 'combo_ps51.ps1'
                    $out = Join-Path $ws 'combo_ps51.exe'
                    $outReqAdmin = Join-Path $ws 'combo_reqadmin.exe'
                    $marker = 'T3_DPAPI_INPROC_SIGNED_7711'
                    Set-Content -LiteralPath $src -Value "param([string]`$Tag = 'X')`nWrite-Output `"${marker}:`$Tag`"; exit 7" -Encoding UTF8

                    $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$sp = ConvertTo-SecureString -String '$passPlain' -AsPlainText -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -HostMode InProcess -EncryptPayload -BindToMachine -CertificateFile '$($pfx.Replace("'","''"))' -CertificatePassword `$sp -TimestampServer '' -Icon '$($ctx.StudioIco.Replace("'","''"))' -ExecutionLevel 'highestAvailable' -Force
if (-not `$r.Success) { throw ('Build failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
`$r2 = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($outReqAdmin.Replace("'","''"))' -Target PS51 -ExecutionLevel 'requireAdministrator' -Force
if (-not `$r2.Success) { throw 'reqAdmin build failed' }
"@
                    Assert-Equal $sub.ExitCode 0 "T3-01 build failed: $($sub.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'Signer thumbprint mismatch'

                    $raw = [System.IO.File]::ReadAllBytes($out)
                    $utf8 = [System.Text.Encoding]::UTF8.GetString($raw)
                    Assert-True (-not $utf8.Contains($marker)) 'Plaintext secret marker found in encrypted PE'
                    Assert-Match $utf8 'highestAvailable' 'highestAvailable manifest missing'

                    $rawAdmin = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($outReqAdmin))
                    Assert-Match $rawAdmin 'requireAdministrator' 'requireAdministrator manifest missing'

                    $runSub = Invoke-PS51Script -ScriptText "& '$($out.Replace("'","''"))' -Tag 'RUN'; exit `$LASTEXITCODE"
                    Assert-Equal $runSub.ExitCode 7 "Expected exit code 7, got $($runSub.ExitCode)"
                    Assert-Match $runSub.StdOut "${marker}:RUN" 'Encrypted DPAPI InProcess EXE output mismatch'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T3-02'; Tier = 3; Area = 'E1'; RequiresLiveExe = $false
            Name = 'PS51 InProcess Gui + TestHooks + PWX_ERROR_LOG + Read-Host rejection + Unicode args'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t3_02_'
                try {
                    $src = Join-Path $ws 't3_gui.ps1'
                    $out = Join-Path $ws 't3_gui.exe'
                    $outTxt = Join-Path $ws 'uni_out.txt'
                    $errLog = Join-Path $ws 't3_err.log'
                    $body = @'
param([string]$Text = '', [switch]$Prompt)
if ($Prompt) { $null = Read-Host 'BlockedInGui' }
[System.IO.File]::WriteAllText($Text.Split('|')[0], $Text.Split('|')[1], [System.Text.Encoding]::UTF8)
exit 13
'@
                    [System.IO.File]::WriteAllText($src, $body, (New-Object System.Text.UTF8Encoding($true)))

                    $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -Mode Gui -HostMode InProcess -TestHooks -Force
if (-not `$r.Success) { throw 'Build failed' }
"@
                    Assert-Equal $sub.ExitCode 0 "T3-02 build failed: $($sub.StdErr)"

                    $g1 = Invoke-E2EGuiExe -ExePath $out -Arguments @('-Text', "$outTxt|ğüşıöç_T3") -TimeoutMs 20000
                    Assert-Equal $g1.ExitCode 13 'Unicode GUI exit code'
                    Assert-Equal ((Get-Content -LiteralPath $outTxt -Raw -Encoding UTF8).Trim()) 'ğüşıöç_T3' 'Unicode arg mismatch'

                    $g2 = Invoke-E2EGuiExe -ExePath $out -Arguments @('-Prompt') -ErrorLogPath $errLog -TimeoutMs 20000
                    Assert-Equal $g2.ExitCode 1 'Expected exit code 1 on Read-Host in PWX_GUI'
                    Assert-Match $g2.ErrorLogContent 'NotSupportedException|GUI' 'PWX_ERROR_LOG missing NotSupportedException'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T3-03'; Tier = 3; Area = 'E1+E2'; RequiresLiveExe = $false
            Name = 'PS7 SelfContained SingleFile + EncryptPayload + Thumbprint Signing + VersionInfo'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t3_03_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $src = Join-Path $ws 't3_ps7.ps1'
                    $out = Join-Path $ws 't3_ps7.exe'
                    $marker = 'T3_PS7_ENCRYPTED_SINGLEFILE_4490'
                    Set-Content -LiteralPath $src -Value "Write-Output '$marker'; exit 3" -Encoding UTF8

                    $sub = Invoke-PS51Script -TimeoutMs 240000 -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS7 -SingleFile -EncryptPayload -CertificateThumbprint '$($cert.Thumbprint)' -TimestampServer '' -Title 'PS7Combo' -FileVersion '2.1.0.0' -ProductVersion '2.1.0.0' -Force
if (-not `$r.Success) { throw ('Build failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
"@
                    Assert-Equal $sub.ExitCode 0 "T3-03 build failed: $($sub.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'PS7 signer thumbprint mismatch'
                    $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($out)
                    Assert-Equal $vi.FileVersion '2.1.0.0' 'PS7 FileVersion mismatch'
                    $rawAscii = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($out))
                    Assert-True (-not $rawAscii.Contains($marker)) 'Encrypted PS7 EXE leaked plaintext marker'
                    $runOut = (& $out | Out-String)
                    Assert-Equal $LASTEXITCODE 3 'PS7 encrypted EXE exit code'
                    Assert-Match $runOut $marker 'PS7 encrypted EXE output'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T3-04'; Tier = 3; Area = 'E1+E3'; RequiresLiveExe = $false
            Name = 'PS7 FrameworkDependent multi-file Gui + OutputPath verification + TestHooks exit code'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t3_04_'
                try {
                    $src = Join-Path $ws 'mf_gui.ps1'
                    $reqOut = Join-Path $ws 'mf_gui.exe'
                    Set-Content -LiteralPath $src -Value "param([int]`$Val = 0)`nexit `$Val" -Encoding UTF8

                    $sub = Invoke-PS51Script -TimeoutMs 240000 -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($reqOut.Replace("'","''"))' -Target PS7 -Mode Gui -Runtime FrameworkDependent -TestHooks -Force
Write-Output ('__PWX_JSON__' + (`$r | ConvertTo-Json -Depth 4 -Compress))
"@
                    Assert-Equal $sub.ExitCode 0 "T3-04 build failed: $($sub.StdErr)"
                    $res = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut
                    Assert-True ($res.Success) 'Build failed'
                    Assert-True (-not (Test-Path -LiteralPath $reqOut)) 'Parent EXE must not exist for non-SingleFile'
                    Assert-True (Test-Path -LiteralPath $res.OutputPath) 'Nested OutputPath missing'
                    $g = Invoke-E2EGuiExe -ExePath $res.OutputPath -Arguments @('-Val', '23') -TimeoutMs 25000
                    Assert-Equal $g.ExitCode 23 'Nested PS7 GUI EXE exit code'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T3-05'; Tier = 3; Area = 'E3+E4'; RequiresLiveExe = $false
            Name = 'Studio Neon theme + EN language + Update-SignUI File mode + HTTPS Timestamp'
            Run = {
                param($ctx)
                $testScript = @'
Set-AppTheme 'Light'
$lightBg = "$($window.Resources['BgBrush'])"
Set-AppTheme 'Neon'
Set-AppLanguage 'EN'
$cmbCertSource.SelectedIndex = 1
Update-SignUI
if ($window.Resources['BgBrush'] -isnot [System.Windows.Media.Brush]) { throw "Neon BgBrush must be a WPF Brush, got $($window.Resources['BgBrush'].GetType().FullName)" }
if ("$($window.Resources['BgBrush'])" -eq $lightBg) { throw "Neon BgBrush must differ from Light BgBrush ($lightBg)" }
if ($script:currentLanguage -ne 'EN') { throw 'Language must be EN' }
if ($lblCertValue.Text -notmatch 'PFX') { throw "Expected EN PFX label, got $($lblCertValue.Text)" }
if (-not $txtCertPassword.IsEnabled) { throw 'TxtCertPassword must be enabled in File mode' }
if ($txtTimestampServer.Text -notmatch '^https://') { throw "Timestamp server must default to HTTPS, got $($txtTimestampServer.Text)" }
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'T3-06'; Tier = 3; Area = 'E3+E4'; RequiresLiveExe = $false
            Name = 'Maximized Studio + BtnPalette theme switch (Yakut) + TR/EN toggle + WorkArea clamp'
            Run = {
                param($ctx)
                $testScript = @'
$btnMax = $window.FindName('BtnMax')
$btnPal = $window.FindName('BtnPalette')
$popup = $window.FindName('PalettePopup')
$outer = $window.FindName('OuterWindowBorder')

$btnMax.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
$window.UpdateLayout()
if ($window.WindowState -ne [System.Windows.WindowState]::Maximized) { throw 'Window did not maximize' }
if ($outer.Margin.Left -ne 0) { throw 'OuterWindowBorder Margin must be 0 when maximized' }

$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (-not $popup.IsOpen) { throw 'PalettePopup did not open while maximized' }
Set-AppTheme 'Yakut'
Set-AppLanguage 'EN'
Set-AppLanguage 'TR'
if ($script:currentLanguage -ne 'TR') { throw 'Language did not revert to TR' }

$btnMax.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
$window.UpdateLayout()
if ($window.WindowState -ne [System.Windows.WindowState]::Normal) { throw 'Window did not restore to Normal' }
if ($outer.Margin.Left -le 0) { throw 'OuterWindowBorder Margin did not restore on Normal' }
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'T3-07'; Tier = 3; Area = 'E1+E3'; RequiresLiveExe = $false
            Name = 'AST window icon injection + Save-NormalizedPng + Convert-ToIco + PS51 InProcess + EncryptPayload GUI build'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t3_07_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    $src = Join-Path $ws 't3_ast_enc.ps1'
                    $out = Join-Path $ws 't3_ast_enc.exe'
                    $normPng = Join-Path $ws 'norm.png'
                    $convIco = Join-Path $ws 'conv.ico'
                    $probe = Join-Path $ws 't3_probe.txt'
                    $marker = 'T3_AST_ENC_PROBE_912'

                    $body = @"
#Requires -Version 5.1
using namespace System.Windows.Forms
param([string]`$Id = '$marker')
Add-Type -AssemblyName System.Windows.Forms
`$f = New-Object System.Windows.Forms.Form
`$f.ShowInTaskbar = `$false
`$f.Opacity = 0
`$f.Add_Shown({
    `$hasIcon = (`$null -ne `$f.Icon)
    [System.IO.File]::WriteAllText('$($probe.Replace("'","''"))', "`$Id|ICON=`$hasIcon")
    `$f.Close()
})
[void]`$f.ShowDialog()
"@
                    [System.IO.File]::WriteAllText($src, $body, (New-Object System.Text.UTF8Encoding($true)))

                    $testScript = @"
foreach (`$fn in @('Save-NormalizedPng', 'Convert-ToIco')) {
    if (-not (Get-Command `$fn -ErrorAction SilentlyContinue)) { throw "Missing `$fn" }
}
Save-NormalizedPng '$($ctx.StudioPng.Replace("'","''"))' '$($normPng.Replace("'","''"))'
if (-not (Test-Path -LiteralPath '$($normPng.Replace("'","''"))') -or ((Get-Item -LiteralPath '$($normPng.Replace("'","''"))').Length -le 0)) {
    throw 'Save-NormalizedPng failed'
}
Convert-ToIco '$($normPng.Replace("'","''"))' '$($convIco.Replace("'","''"))'
if (-not (Test-Path -LiteralPath '$($convIco.Replace("'","''"))') -or ((Get-Item -LiteralPath '$($convIco.Replace("'","''"))').Length -le 6)) {
    throw 'Convert-ToIco failed'
}

`$txtPs1.Text = '$($src.Replace("'","''"))'
`$txtOut.Text = '$($out.Replace("'","''"))'
`$txtLogo.Text = '$($convIco.Replace("'","''"))'
`$rbTargetPS51.IsChecked = `$true
`$rbGui.IsChecked = `$true
`$chkInProcess.IsChecked = `$true
`$chkEncryptPayload.IsChecked = `$true
`$chkInjectWindowIcon.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
"@
                    $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -TimeoutSec 45 -DismissMessageBox
                    $icoBytes = [System.IO.File]::ReadAllBytes($convIco)
                    Assert-True ($icoBytes.Length -gt 6 -and $icoBytes[0] -eq 0x00 -and $icoBytes[1] -eq 0x00 -and $icoBytes[2] -eq 0x01 -and $icoBytes[3] -eq 0x00) 'Convert-ToIco output lacks ICO magic header'
                    Assert-True (Test-Path -LiteralPath $out) 'Compiled EXE missing'
                    $rawAscii = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($out))
                    Assert-True (-not $rawAscii.Contains($marker)) 'Encrypted GUI EXE leaked plaintext marker'

                    $g = Invoke-E2EGuiExe -ExePath $out -TimeoutMs 25000
                    Assert-Equal $g.ExitCode 0 'Compiled GUI EXE failed'
                    Assert-Equal ((Get-Content -LiteralPath $probe -Raw).Trim()) "${marker}|ICON=True" 'AST icon probe mismatch'
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T3-08'; Tier = 3; Area = 'E1+E3'; RequiresLiveExe = $false
            Name = 'External local pwxe (ChkEmbeddedEngine unchecked) + PS7 non-SingleFile + custom icon build'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t3_08_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    $src = Join-Path $ws 'ext_ps7.ps1'
                    $reqOut = Join-Path $ws 'ext_ps7.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'EXT_PS7_MF'" -Encoding UTF8

                    $testScript = @"
`$chkEmbeddedEngine.IsChecked = `$false
`$extEngine = Get-PwXEnginePath -ExternalOnly
if (-not `$extEngine -or `$extEngine -like '*\AppData\Local\PwX-Studio\engine\*') {
    throw "Expected local external engine path, got: `$extEngine"
}
`$txtPs1.Text = '$($src.Replace("'","''"))'
`$txtOut.Text = '$($reqOut.Replace("'","''"))'
`$txtLogo.Text = '$($ctx.StudioIco.Replace("'","''"))'
`$rbTargetPS7.IsChecked = `$true
`$chkSingleFile.IsChecked = `$false
`$chkSmallSize.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
`$script:__e2eOut.Data.LastExe = `$script:LastGeneratedExe
`$script:__e2eOut.Data.OpenEnabled = [bool]`$btnOpenFolder.IsEnabled
"@
                    $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -TimeoutSec 180 -DismissMessageBox
                    $expectedNested = Join-Path (Join-Path $ws 'ext_ps7') 'ext_ps7.exe'
                    Assert-Equal ([System.IO.Path]::GetFullPath($res.Data.LastExe)) ([System.IO.Path]::GetFullPath($expectedNested)) 'LastGeneratedExe mismatch'
                    Assert-True ($res.Data.OpenEnabled) 'BtnOpenFolder should be enabled'
                    Assert-True (Test-Path -LiteralPath $expectedNested) 'Nested EXE missing'
                    $outTxt = (& $expectedNested | Out-String)
                    Assert-Match $outTxt 'EXT_PS7_MF' 'Nested EXE output mismatch'
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }
    )
}
