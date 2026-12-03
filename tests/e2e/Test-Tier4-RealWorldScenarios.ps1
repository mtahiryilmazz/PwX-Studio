#Requires -Version 5.1
<#
.SYNOPSIS
    Tier 4 E2E Real-World End-to-End Scenarios (T4-01..T4-06).
#>

Set-StrictMode -Version 2.0

function Get-E2ETier4Tests {
    [CmdletBinding()]
    param()

    return @(
        [PSCustomObject]@{
            Id = 'T4-01'; Tier = 4; Area = 'E1+E3'; RequiresLiveExe = $false
            Name = 'End-to-end live Studio BtnBuild PS51 GUI compilation with AST icon, InProcess, EncryptPayload, and EXE execution'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t4_01_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    $src = Join-Path $ws 'real_gui.ps1'
                    $out = Join-Path $ws 'real_gui.exe'
                    $probe = Join-Path $ws 'real_gui_probe.txt'
                    $body = @"
#Requires -Version 5.1
using namespace System.Windows.Forms
[CmdletBinding()]
param([string]`$Greeting = 'PWX_REAL_GUI_OK')
Add-Type -AssemblyName System.Windows.Forms
`$f = New-Object System.Windows.Forms.Form
`$f.Text = `$Greeting
`$f.ShowInTaskbar = `$false
`$f.Opacity = 0
`$f.Add_Shown({
    `$hasIcon = (`$null -ne `$f.Icon)
    [System.IO.File]::WriteAllText('$($probe.Replace("'","''"))', "`$Greeting|HAS_ICON=`$hasIcon", [System.Text.Encoding]::UTF8)
    `$f.Close()
})
[void]`$f.ShowDialog()
"@
                    [System.IO.File]::WriteAllText($src, $body, (New-Object System.Text.UTF8Encoding($true)))

                    $testScript = @"
Set-Ps1File '$($src.Replace("'","''"))'
`$txtOut.Text = '$($out.Replace("'","''"))'
`$txtLogo.Text = '$($ctx.StudioPng.Replace("'","''"))'
`$rbTargetPS51.IsChecked = `$true
`$rbGui.IsChecked = `$true
`$chkInProcess.IsChecked = `$true
`$chkEncryptPayload.IsChecked = `$true
`$chkInjectWindowIcon.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
`$script:__e2eOut.Data.LastExe = `$script:LastGeneratedExe
`$script:__e2eOut.Data.OpenEnabled = [bool]`$btnOpenFolder.IsEnabled
"@
                    $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -TimeoutSec 60 -DismissMessageBox
                    Assert-Equal ([System.IO.Path]::GetFullPath($res.Data.LastExe)) ([System.IO.Path]::GetFullPath($out)) 'LastGeneratedExe mismatch'
                    Assert-True ($res.Data.OpenEnabled) 'BtnOpenFolder must be enabled after successful build'
                    Assert-True (Test-Path -LiteralPath $out) 'Compiled EXE missing'

                    $g = Invoke-E2EGuiExe -ExePath $out -TimeoutMs 25000
                    Assert-True (-not $g.TimedOut) 'Real GUI EXE timed out'
                    Assert-Equal $g.ExitCode 0 'Real GUI EXE exit code'
                    Assert-Equal ((Get-Content -LiteralPath $probe -Raw -Encoding UTF8).Trim()) 'PWX_REAL_GUI_OK|HAS_ICON=True' 'Real GUI probe mismatch'
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T4-02'; Tier = 4; Area = 'E1+E3'; RequiresLiveExe = $false
            Name = 'End-to-end live Studio BtnBuild PS7 multi-file build verifies nested OutputPath and executes EXE'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t4_02_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    $src = Join-Path $ws 'studio_ps7_mf.ps1'
                    $reqOut = Join-Path $ws 'studio_ps7_mf.exe'
                    Set-Content -LiteralPath $src -Value "param([string]`$Arg = 'StudioMF')`nWrite-Output `"PS7_MF:`$Arg`"; exit 4" -Encoding UTF8

                    $testScript = @"
Set-Ps1File '$($src.Replace("'","''"))'
`$txtOut.Text = '$($reqOut.Replace("'","''"))'
`$rbTargetPS7.IsChecked = `$true
`$chkSingleFile.IsChecked = `$false
`$chkSmallSize.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
`$script:__e2eOut.Data.LastExe = `$script:LastGeneratedExe
`$script:__e2eOut.Data.OpenEnabled = [bool]`$btnOpenFolder.IsEnabled
`$script:__e2eOut.Data.StatusText = [string]`$txtStatus.Text
"@
                    $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -TimeoutSec 180 -DismissMessageBox
                    $expectedNested = Join-Path (Join-Path $ws 'studio_ps7_mf') 'studio_ps7_mf.exe'
                    Assert-Equal ([System.IO.Path]::GetFullPath($res.Data.LastExe)) ([System.IO.Path]::GetFullPath($expectedNested)) 'Studio PS7 multi-file LastGeneratedExe mismatch'
                    Assert-True ($res.Data.OpenEnabled) 'BtnOpenFolder must be enabled'
                    Assert-True (Test-Path -LiteralPath $expectedNested) 'Nested EXE missing'

                    $outText = (& $expectedNested -Arg 'Verified' | Out-String)
                    Assert-Equal $LASTEXITCODE 4 'PS7 nested EXE exit code'
                    Assert-Match $outText 'PS7_MF:Verified' 'PS7 nested EXE output'
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T4-03'; Tier = 4; Area = 'E3+E4'; RequiresLiveExe = $false
            Name = 'Full interactive Studio UI session (Set-Ps1File, icon preview, palette themes, TR/EN, maximize/restore, close)'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t4_03_'
                try {
                    $sample = Join-Path $ws 'interactive_sample.ps1'
                    Set-Content -LiteralPath $sample -Value "Write-Output 'SAMPLE'" -Encoding UTF8

                    $testScript = @"
Set-Ps1File '$($sample.Replace("'","''"))'
if (`$txtPs1.Text -ne '$($sample.Replace("'","''"))') { throw 'Set-Ps1File did not update TxtPs1' }
if (-not `$txtOut.Text.EndsWith('.exe')) { throw 'Set-Ps1File did not auto-populate TxtOut' }

`$txtLogo.Text = '$($ctx.StudioPng.Replace("'","''"))'
if (`$null -eq `$imgPreview.Source) { throw 'TxtLogo PNG did not populate ImgPreview' }

`$btnPal = `$window.FindName('BtnPalette')
`$popup = `$window.FindName('PalettePopup')
`$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (-not `$popup.IsOpen) { throw 'PalettePopup failed to open' }
Set-AppTheme 'Aurora'
Set-AppTheme 'GunBatimi'
`$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (`$popup.IsOpen) { throw 'PalettePopup failed to close' }

Set-AppLanguage 'EN'
Update-SignUI
if (`$script:currentLanguage -ne 'EN') { throw 'EN switch failed' }
Set-AppLanguage 'TR'
Update-SignUI
if (`$script:currentLanguage -ne 'TR') { throw 'TR switch failed' }

`$btnMax = `$window.FindName('BtnMax')
`$btnMax.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
`$window.UpdateLayout()
if (`$window.WindowState -ne [System.Windows.WindowState]::Maximized) { throw 'Maximize failed' }
`$btnMax.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
`$window.UpdateLayout()
if (`$window.WindowState -ne [System.Windows.WindowState]::Normal) { throw 'Restore failed' }

`$window.FindName('BtnClose').RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
"@
                    $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
                    Assert-Equal $res.ExitCode 0 'Interactive Studio session exited non-zero'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T4-04'; Tier = 4; Area = 'E1+E2'; RequiresLiveExe = $false
            Name = 'Full pwxe module + New-PwxeExecutable alias release pipeline with encryption, PFX signing, metadata, and log'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_t4_04_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $passPlain = 'T4Pipeline!2026'
                    $secPass = ConvertTo-SecureString -String $passPlain -AsPlainText -Force
                    $pfx = Export-E2ETestPfx -Certificate $cert -FilePath (Join-Path $ws 'pipe.pfx') -Password $secPass

                    $src = Join-Path $ws 'pipeline_util.ps1'
                    $out = Join-Path $ws 'pipeline_util.exe'
                    $log = Join-Path $ws 'pipeline_build.log'
                    $marker = 'T4_PIPELINE_UNI_ğüşıöç_8842'
                    $body = @"
param([string]`$User = 'Tahir')
Write-Output "${marker}:`$User"
exit 9
"@
                    [System.IO.File]::WriteAllText($src, $body, (New-Object System.Text.UTF8Encoding($true)))

                    $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$envInfo = Test-PwxeEnvironment
if (-not `$envInfo.PS51Ready) { throw 'Test-PwxeEnvironment reports PS51Ready=false' }
`$sp = ConvertTo-SecureString -String '$passPlain' -AsPlainText -Force
`$res = New-PwxeExecutable -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -HostMode InProcess -EncryptPayload -CertificateFile '$($pfx.Replace("'","''"))' -CertificatePassword `$sp -TimestampServer '' -Icon '$($ctx.StudioIco.Replace("'","''"))' -Title 'PipelineUtil' -CompanyName 'PwX' -FileVersion '2.1.0.0' -ProductVersion '2.1.0.0' -LogPath '$($log.Replace("'","''"))' -Force
Write-Output ('__PWX_JSON__' + (`$res | ConvertTo-Json -Depth 4 -Compress))
"@
                    Assert-Equal $sub.ExitCode 0 "Pipeline build failed: $($sub.StdErr)"
                    $resObj = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut
                    Assert-True ($resObj.Success -and $resObj.Signed) 'Pipeline result expected Success=true and Signed=true'
                    Assert-True (Test-Path -LiteralPath $log) 'Build log missing'
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'Signature thumbprint mismatch'
                    $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($out)
                    Assert-Equal $vi.FileVersion '2.1.0.0' 'FileVersion mismatch'

                    $runOut = (& $out -User 'E2E' | Out-String)
                    Assert-Equal $LASTEXITCODE 9 'Compiled pipeline EXE exit code'
                    Assert-Match $runOut "${marker}:E2E" 'Compiled pipeline EXE stdout mismatch'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'T4-05'; Tier = 4; Area = 'E5'; RequiresLiveExe = $false
            Name = 'Full repository R4 originality, UTF-8 BOM, embedded ZIP, SHA256SUMS, and semver integrity audit'
            Run = {
                param($ctx)
                $forbidden = Get-R4ForbiddenPatterns
                $tracked = @(& git -C $ctx.RepoRoot ls-files)
                $skipExt = @('.png', '.ico', '.exe', '.nupkg', '.zip', '.jpg', '.jpeg', '.gif')
                $issues = New-Object System.Collections.Generic.List[string]

                foreach ($rel in $tracked) {
                    $ext = [System.IO.Path]::GetExtension($rel).ToLowerInvariant()
                    $full = Join-Path $ctx.RepoRoot $rel
                    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }

                    if ($ext -in @('.ps1', '.psm1')) {
                        if (-not (Test-Utf8Bom -FilePath $full)) {
                            $issues.Add("Missing UTF-8 BOM: $rel")
                        }
                    }

                    if ($skipExt -contains $ext) { continue }
                    $txt = [System.IO.File]::ReadAllText($full, [System.Text.Encoding]::UTF8)
                    $urls = Get-RepoGitHubUrls -Text $txt
                    foreach ($bad in $urls.Disallowed) { $issues.Add("Disallowed URL in ${rel}: $bad") }

                    if ($rel -notlike 'tests/e2e/*' -and $rel -notlike 'tests\e2e\*') {
                        foreach ($tok in $forbidden) {
                            if (Test-R4PatternHit -Text $txt -Token $tok) {
                                $issues.Add("Forbidden token in $rel (len=$($tok.Length))")
                            }
                        }
                    }
                }

                Assert-True (Test-Path -LiteralPath $ctx.Sha256Sums) 'SHA256SUMS.txt missing'
                foreach ($line in (Get-Content -LiteralPath $ctx.Sha256Sums -Encoding UTF8 | Where-Object { $_.Trim() -ne '' })) {
                    if ($line -match '^\s*([A-Fa-f0-9]{64})\s+\*?(.+?)\s*$') {
                        $f = Join-Path $ctx.RepoRoot $Matches[2].Trim()
                        if (-not (Test-Path -LiteralPath $f)) { $issues.Add("SHA256SUMS missing file: $($Matches[2])"); continue }
                        $h = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToUpperInvariant()
                        if ($h -ne $Matches[1].ToUpperInvariant()) { $issues.Add("SHA256 mismatch: $($Matches[2])") }
                    } else {
                        $issues.Add("Malformed SHA256SUMS line: $line")
                    }
                }

                Assert-Equal $issues.Count 0 ("Repository integrity audit failed:`n" + ($issues -join "`n"))
            }
        }

        [PSCustomObject]@{
            Id = 'T4-06'; Tier = 4; Area = 'E4+E5'; RequiresLiveExe = $true
            Name = 'Compiled PwX-Studio-v*.exe live launch and Windows UIAutomation smoke check'
            Run = {
                param($ctx)
                Assert-True ($ctx.StudioExe -and (Test-Path -LiteralPath $ctx.StudioExe)) 'Active Studio EXE not found'
                Add-Type -AssemblyName UIAutomationClient
                Add-Type -AssemblyName UIAutomationTypes

                $proc = Start-Process -FilePath $ctx.StudioExe -PassThru
                try {
                    $root = [System.Windows.Automation.AutomationElement]::RootElement
                    $pidCond = New-Object System.Windows.Automation.PropertyCondition(
                        [System.Windows.Automation.AutomationElement]::ProcessIdProperty,
                        [int]$proc.Id
                    )
                    $win = $null
                    $deadline = (Get-Date).AddSeconds(20)
                    while ((Get-Date) -lt $deadline) {
                        if ($proc.HasExited) {
                            throw "Studio EXE exited prematurely with code $($proc.ExitCode)"
                        }
                        $win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $pidCond)
                        if ($null -ne $win) { break }
                        Start-Sleep -Milliseconds 250
                    }
                    Assert-True ($null -ne $win) 'Studio EXE window did not appear in UIAutomation tree within 20s'

                    foreach ($aid in @('BtnPalette', 'BtnMin', 'BtnMax', 'BtnClose')) {
                        $aidCond = New-Object System.Windows.Automation.PropertyCondition(
                            [System.Windows.Automation.AutomationElement]::AutomationIdProperty,
                            $aid
                        )
                        $el = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $aidCond)
                        Assert-True ($null -ne $el) "UIAutomation element '$aid' not found in live Studio EXE"
                        Assert-True ($el.Current.IsEnabled) "UIAutomation element '$aid' is disabled"
                    }

                    $legacyCond = New-Object System.Windows.Automation.PropertyCondition(
                        [System.Windows.Automation.AutomationElement]::AutomationIdProperty,
                        'BtnThemeToggle'
                    )
                    $legacyEl = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $legacyCond)
                    Assert-True ($null -eq $legacyEl) 'Legacy BtnThemeToggle must not exist in live Studio EXE'

                    $closeCond = New-Object System.Windows.Automation.PropertyCondition(
                        [System.Windows.Automation.AutomationElement]::AutomationIdProperty,
                        'BtnClose'
                    )
                    $closeEl = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $closeCond)
                    $inv = $closeEl.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
                    $inv.Invoke()

                    if (-not $proc.WaitForExit(10000)) {
                        throw 'Studio EXE did not exit cleanly within 10s after BtnClose invoke'
                    }
                    Assert-Equal $proc.ExitCode 0 'Studio EXE exited with non-zero code after BtnClose'
                } finally {
                    if ($proc -and -not $proc.HasExited) {
                        try { $proc.Kill() } catch {}
                    }
                }
            }
        }
    )
}
