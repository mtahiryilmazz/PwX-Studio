#Requires -Version 5.1
<#
.SYNOPSIS
    Tier 1 E2E Feature Coverage Tests (E1-E5 Happy-Path Contracts).
#>

Set-StrictMode -Version 2.0

function Get-E2ETier1Tests {
    [CmdletBinding()]
    param()

    return @(
        # =====================================================================
        # E1: pwxe Engine Parity, Targets & Diagnostics (>=6)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E1-T1-01'; Tier = 1; Area = 'E1'; RequiresLiveExe = $false
            Name = 'Invoke-Pwxe and PwX-Build.ps1 default Target PS51 parity'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_01_'
                try {
                    $src = Join-Path $ws 'hello.ps1'
                    $outMod = Join-Path $ws 'hello_mod.exe'
                    $outCli = Join-Path $ws 'hello_cli.exe'
                    Set-Content -LiteralPath $src -Value "param([string]`$Who = 'World')`nWrite-Output `"HELLO:`$Who`"" -Encoding UTF8

                    $psScript = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r1 = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($outMod.Replace("'","''"))' -Force
`$r2 = & '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($src.Replace("'","''"))' -Output '$($outCli.Replace("'","''"))' -Force
`$json = [PSCustomObject]@{
    R1Success = [bool]`$r1.Success
    R1Target  = [string]`$r1.Target
    R1Out     = [string]`$r1.OutputPath
    R2Success = [bool]`$r2.Success
    R2Target  = [string]`$r2.Target
    R2Out     = [string]`$r2.OutputPath
} | ConvertTo-Json -Depth 4 -Compress
Write-Output ('__PWX_JSON__' + `$json)
"@
                    $sub = Invoke-PS51Script -ScriptText $psScript
                    Assert-Equal $sub.ExitCode 0 "Fresh PS51 subprocess failed: $($sub.StdErr)"
                    $res = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut
                    Assert-True ($res.R1Success) 'Invoke-Pwxe default build failed'
                    Assert-True ($res.R2Success) 'PwX-Build.ps1 default build failed'
                    Assert-Equal $res.R1Target 'PS51' 'Invoke-Pwxe default Target must be PS51'
                    Assert-Equal $res.R2Target 'PS51' 'PwX-Build.ps1 default Target must be PS51'
                    Assert-True (Test-Path -LiteralPath $outMod) 'Module EXE not created'
                    Assert-True (Test-Path -LiteralPath $outCli) 'CLI EXE not created'

                    $o1 = (& $outMod -Who 'Alpha' | Out-String)
                    Assert-Equal $LASTEXITCODE 0 'Module EXE exit code'
                    Assert-Match $o1 'HELLO:Alpha' 'Module EXE stdout'

                    $o2 = (& $outCli -Who 'Beta' | Out-String)
                    Assert-Equal $LASTEXITCODE 0 'CLI EXE exit code'
                    Assert-Match $o2 'HELLO:Beta' 'CLI EXE stdout'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T1-02'; Tier = 1; Area = 'E1'; RequiresLiveExe = $false
            Name = 'Invoke-Pwxe full parameter surface parity and LogPath/KeepTemp execution'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_02_'
                try {
                    $src = Join-Path $ws 'app.ps1'
                    $out = Join-Path $ws 'app.exe'
                    $log = Join-Path $ws 'build.log'
                    Set-Content -LiteralPath $src -Value "Write-Output 'PARAM_OK'" -Encoding UTF8

                    $psScript = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$cmd = Get-Command Invoke-Pwxe
`$keys = @(`$cmd.Parameters.Keys)
`$certPassType = `$cmd.Parameters['CertificatePassword'].ParameterType.FullName
`$res = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -LogPath '$($log.Replace("'","''"))' -KeepTemp -Force
`$json = [PSCustomObject]@{
    Keys         = `$keys
    CertPassType = `$certPassType
    Success      = [bool]`$res.Success
    HasMode      = (`$null -ne `$res.PSObject.Properties['Mode'])
    HasSigned    = (`$null -ne `$res.PSObject.Properties['Signed'])
    HasTs        = (`$null -ne `$res.PSObject.Properties['Timestamped'])
} | ConvertTo-Json -Depth 4 -Compress
Write-Output ('__PWX_JSON__' + `$json)
"@
                    $sub = Invoke-PS51Script -ScriptText $psScript
                    Assert-Equal $sub.ExitCode 0 "Subprocess failed: $($sub.StdErr)"
                    $info = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut

                    foreach ($reqParam in @('PsSdkVersion', 'Framework', 'LogPath', 'KeepTemp', 'TestHooks', 'CertificatePassword')) {
                        Assert-True ($info.Keys -contains $reqParam) "Invoke-Pwxe missing parameter: $reqParam"
                    }
                    Assert-Equal $info.CertPassType 'System.Object' 'CertificatePassword must accept [object]'
                    Assert-True ($info.Success) 'Build with LogPath/KeepTemp failed'
                    Assert-True ($info.HasMode -and $info.HasSigned -and $info.HasTs) 'Return object missing Mode/Signed/Timestamped properties'
                    Assert-True (Test-Path -LiteralPath $log) 'LogPath file was not created'
                    $logLen = (Get-Item -LiteralPath $log).Length
                    Assert-True ($logLen -gt 0) 'LogPath file is empty'
                    $o = (& $out | Out-String)
                    Assert-Match $o 'PARAM_OK' 'Compiled EXE output mismatch'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T1-03'; Tier = 1; Area = 'E1'; RequiresLiveExe = $false
            Name = 'PS51 InProcess console streaming, colors, Turkish UTF-8, Bypass policy, exit code 17'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_03_'
                try {
                    $src = Join-Path $ws 'inproc_app.ps1'
                    $out = Join-Path $ws 'inproc_app.exe'
                    $scriptBody = @'
$ep = Get-ExecutionPolicy
Write-Output ("EP:" + $ep)
Write-Output "OUT_TR:ğüşıöçĞÜŞİÖÇ"
Write-Host "HOST_COLOR_LINE" -ForegroundColor Green
Write-Warning "WARN_LINE_E2E"
Write-Error "ERR_LINE_E2E"
exit 17
'@
                    [System.IO.File]::WriteAllText($src, $scriptBody, (New-Object System.Text.UTF8Encoding($true)))

                    $buildSub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
`$r = & '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -HostMode InProcess -Force
Write-Output ('__PWX_JSON__' + (`$r | ConvertTo-Json -Depth 4 -Compress))
"@
                    Assert-Equal $buildSub.ExitCode 0 "Build failed: $($buildSub.StdErr)"
                    $buildRes = ConvertFrom-E2EMarkedJson -StdOut $buildSub.StdOut
                    Assert-True ($buildRes.Success) 'PS51 InProcess build failed'

                    $psi = New-Object System.Diagnostics.ProcessStartInfo
                    $psi.FileName = $out
                    $psi.UseShellExecute = $false
                    $psi.RedirectStandardOutput = $true
                    $psi.RedirectStandardError = $true
                    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
                    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
                    $psi.CreateNoWindow = $true
                    $p = [System.Diagnostics.Process]::Start($psi)
                    $stdOut = $p.StandardOutput.ReadToEnd()
                    $stdErr = $p.StandardError.ReadToEnd()
                    $p.WaitForExit(30000) | Out-Null

                    Assert-Equal $p.ExitCode 17 "Expected exit code 17, got $($p.ExitCode)"
                    Assert-Match $stdOut 'EP:Bypass' "Expected Bypass ExecutionPolicy inside InProcess host, got stdout: $stdOut"
                    Assert-Match $stdOut 'OUT_TR:ğüşıöçĞÜŞİÖÇ' "Turkish UTF-8 output mismatch: $stdOut"
                    Assert-Match $stdOut 'HOST_COLOR_LINE' "Write-Host output missing: $stdOut"
                    Assert-Match ($stdOut + "`n" + $stdErr) 'WARN_LINE_E2E' 'Write-Warning output missing'
                    Assert-Match $stdErr 'ERR_LINE_E2E' "Write-Error stderr missing: $stdErr"
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T1-04'; Tier = 1; Area = 'E1'; RequiresLiveExe = $false
            Name = 'PS51 EncryptPayload + BindToMachine DPAPI in fresh PS51 subprocess'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_04_'
                try {
                    $src = Join-Path $ws 'dpapi_secret.ps1'
                    $out = Join-Path $ws 'dpapi_secret.exe'
                    $marker = 'PWX_E2E_SECRET_DPAPI_MARKER_9482'
                    Set-Content -LiteralPath $src -Value "Write-Output '$marker'; exit 0" -Encoding UTF8

                    $buildSub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -EncryptPayload -BindToMachine -Force
if (-not `$r.Success) { throw ('Build failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
'BUILD_OK'
"@
                    Assert-Equal $buildSub.ExitCode 0 "DPAPI fresh subprocess build failed: $($buildSub.StdErr) $($buildSub.StdOut)"
                    Assert-True (Test-Path -LiteralPath $out) 'DPAPI EXE not created'

                    $rawBytes = [System.IO.File]::ReadAllBytes($out)
                    $ascii = [System.Text.Encoding]::ASCII.GetString($rawBytes)
                    $utf8 = [System.Text.Encoding]::UTF8.GetString($rawBytes)
                    Assert-True (-not $ascii.Contains($marker) -and -not $utf8.Contains($marker)) 'Plaintext secret marker leaked into encrypted EXE'

                    $runOut = (& $out | Out-String)
                    Assert-Equal $LASTEXITCODE 0 'DPAPI EXE exit code'
                    Assert-Match $runOut $marker 'DPAPI EXE failed to decrypt/execute payload'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T1-05'; Tier = 1; Area = 'E1'; RequiresLiveExe = $false
            Name = 'PS7 Console SingleFile and PS7 Gui TestHooks builds via Invoke-Pwxe'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_05_'
                try {
                    $conSrc = Join-Path $ws 'ps7_con.ps1'
                    $conOut = Join-Path $ws 'ps7_con.exe'
                    Set-Content -LiteralPath $conSrc -Value "param([string]`$Word = 'None')`nWrite-Output `"PS7:`$Word`"; exit 11" -Encoding UTF8

                    $guiSrc = Join-Path $ws 'ps7_gui.ps1'
                    $guiOut = Join-Path $ws 'ps7_gui.exe'
                    $errLog = Join-Path $ws 'gui_err.log'
                    Set-Content -LiteralPath $guiSrc -Value "param([switch]`$Boom, [int]`$Code = 0)`nif (`$Boom) { throw 'E2E_GUI_BOOM' }`nexit `$Code" -Encoding UTF8

                    $buildSub = Invoke-PS51Script -TimeoutMs 240000 -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$rc = Invoke-Pwxe -Source '$($conSrc.Replace("'","''"))' -Output '$($conOut.Replace("'","''"))' -Target PS7 -SingleFile -Force
if (-not `$rc.Success) { throw ('PS7 Console build failed: ' + ((`$rc.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
`$rg = Invoke-Pwxe -Source '$($guiSrc.Replace("'","''"))' -Output '$($guiOut.Replace("'","''"))' -Target PS7 -Mode Gui -SingleFile -TestHooks -Force
if (-not `$rg.Success) { throw ('PS7 Gui build failed: ' + ((`$rg.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
`$json = [PSCustomObject]@{ Con = `$rc.OutputPath; Gui = `$rg.OutputPath } | ConvertTo-Json -Depth 4 -Compress
Write-Output ('__PWX_JSON__' + `$json)
"@
                    Assert-Equal $buildSub.ExitCode 0 "PS7 builds failed: $($buildSub.StdErr) $($buildSub.StdOut)"
                    $paths = ConvertFrom-E2EMarkedJson -StdOut $buildSub.StdOut

                    $conText = (& $paths.Con -Word 'Merhaba' | Out-String)
                    Assert-Equal $LASTEXITCODE 11 'PS7 Console exit code'
                    Assert-Match $conText 'PS7:Merhaba' 'PS7 Console output'

                    $g1 = Invoke-E2EGuiExe -ExePath $paths.Gui -Arguments @('-Code', '19')
                    Assert-True (-not $g1.TimedOut) 'PS7 GUI timed out'
                    Assert-Equal $g1.ExitCode 19 'PS7 GUI exit code'

                    $g2 = Invoke-E2EGuiExe -ExePath $paths.Gui -Arguments @('-Boom') -ErrorLogPath $errLog
                    Assert-True (-not $g2.TimedOut) 'PS7 GUI boom timed out'
                    Assert-Equal $g2.ExitCode 1 'PS7 GUI terminating error exit code'
                    Assert-Match $g2.ErrorLogContent 'E2E_GUI_BOOM' 'PWX_ERROR_LOG did not capture terminating error'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E1-T1-06'; Tier = 1; Area = 'E1'; RequiresLiveExe = $false
            Name = 'PE metadata, custom icon, and UAC highestAvailable manifest embedding'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e1_06_'
                try {
                    $src = Join-Path $ws 'meta.ps1'
                    $out = Join-Path $ws 'meta.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'META_OK'" -Encoding UTF8

                    $buildSub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -Icon '$($ctx.StudioIco.Replace("'","''"))' -Title 'PwXE2EApp' -CompanyName 'PwXTestOrg' -Description 'E2EDesc' -FileVersion '2.1.0.0' -ProductVersion '2.1.0.0' -ExecutionLevel 'highestAvailable' -Force
if (-not `$r.Success) { throw 'Build failed' }
"@
                    Assert-Equal $buildSub.ExitCode 0 "Metadata build failed: $($buildSub.StdErr)"
                    $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($out)
                    Assert-Equal $vi.FileVersion '2.1.0.0' 'FileVersion mismatch'
                    Assert-Equal $vi.ProductName 'PwXE2EApp' 'ProductName mismatch'
                    Assert-Equal $vi.CompanyName 'PwXTestOrg' 'CompanyName mismatch'
                    Assert-Equal $vi.FileDescription 'E2EDesc' 'Description mismatch'

                    $raw = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($out))
                    Assert-Match $raw 'highestAvailable' 'UAC highestAvailable manifest missing in PE'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        # =====================================================================
        # E2: Code Signing Security & Validation (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E2-T1-01'; Tier = 1; Area = 'E2'; RequiresLiveExe = $false
            Name = 'Default TimestampServer uses HTTPS TSA across Invoke-Pwxe and PwX-Build.ps1'
            Run = {
                param($ctx)
                $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$modDefault = [string](Get-Content '$($ctx.PwxeModule.Replace("'","''"))' -Raw | Select-String -Pattern '\`$TimestampServer\s*=\s*''([^'']+)''').Matches[0].Groups[1].Value
`$cliDefault = [string](Get-Content '$($ctx.PwxeBuildScript.Replace("'","''"))' -Raw | Select-String -Pattern '\`$TimestampServer\s*=\s*''([^'']+)''').Matches[0].Groups[1].Value
`$json = [PSCustomObject]@{
    ModDefault = `$modDefault
    CliDefault = `$cliDefault
} | ConvertTo-Json -Depth 3 -Compress
Write-Output ('__PWX_JSON__' + `$json)
"@
                Assert-Equal $sub.ExitCode 0 "Inspect failed: $($sub.StdErr)"
                $info = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut
                Assert-Match $info.ModDefault '^https://' "Invoke-Pwxe TimestampServer default must be HTTPS, got '$($info.ModDefault)'"
                Assert-Match $info.CliDefault '^https://' "PwX-Build.ps1 TimestampServer default must be HTTPS, got '$($info.CliDefault)'"
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T1-02'; Tier = 1; Area = 'E2'; RequiresLiveExe = $false
            Name = 'Ephemeral CodeSigningCert thumbprint signing on PS51 EXE'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_02_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $src = Join-Path $ws 'sign_tp.ps1'
                    $out = Join-Path $ws 'sign_tp.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'SIGNED_TP'" -Encoding UTF8

                    $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateThumbprint '$($cert.Thumbprint)' -TimestampServer '' -Force
if (-not `$r.Success) { throw ('Sign build failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
"@
                    Assert-Equal $sub.ExitCode 0 "Build/sign failed: $($sub.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-True ($null -ne $sig.SignerCertificate) 'Missing SignerCertificate'
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'Signer thumbprint mismatch'
                    Assert-True ($sig.Status -ne 'NotSigned') "Unexpected signature status: $($sig.Status)"
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T1-03'; Tier = 1; Area = 'E2'; RequiresLiveExe = $false
            Name = 'PFX signing with SecureString CertificatePassword'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_03_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $passPlain = 'PwxE2E!SecPass#2026'
                    $secPass = ConvertTo-SecureString -String $passPlain -AsPlainText -Force
                    $pfx = Export-E2ETestPfx -Certificate $cert -FilePath (Join-Path $ws 'test.pfx') -Password $secPass

                    $src = Join-Path $ws 'sign_pfx_sec.ps1'
                    $out = Join-Path $ws 'sign_pfx_sec.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'SIGNED_PFX_SEC'" -Encoding UTF8

                    $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$sp = ConvertTo-SecureString -String '$passPlain' -AsPlainText -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateFile '$($pfx.Replace("'","''"))' -CertificatePassword `$sp -TimestampServer '' -Force
if (-not `$r.Success) { throw ('PFX SecureString sign failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
"@
                    Assert-Equal $sub.ExitCode 0 "PFX SecureString sign failed: $($sub.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-True ($null -ne $sig.SignerCertificate) 'Missing SignerCertificate'
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'Signer thumbprint mismatch'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T1-04'; Tier = 1; Area = 'E2'; RequiresLiveExe = $false
            Name = 'PFX signing with PSCredential CertificatePassword'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_04_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $passPlain = 'PwxE2E!CredPass#2026'
                    $secPass = ConvertTo-SecureString -String $passPlain -AsPlainText -Force
                    $pfx = Export-E2ETestPfx -Certificate $cert -FilePath (Join-Path $ws 'cred.pfx') -Password $secPass

                    $src = Join-Path $ws 'sign_pfx_cred.ps1'
                    $out = Join-Path $ws 'sign_pfx_cred.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'SIGNED_PFX_CRED'" -Encoding UTF8

                    $sub = Invoke-PS51Script -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$sp = ConvertTo-SecureString -String '$passPlain' -AsPlainText -Force
`$cred = New-Object System.Management.Automation.PSCredential('signer', `$sp)
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS51 -CertificateFile '$($pfx.Replace("'","''"))' -CertificatePassword `$cred -TimestampServer '' -Force
if (-not `$r.Success) { throw ('PFX PSCredential sign failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
"@
                    Assert-Equal $sub.ExitCode 0 "PFX PSCredential sign failed: $($sub.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-True ($null -ne $sig.SignerCertificate) 'Missing SignerCertificate'
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'Signer thumbprint mismatch'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E2-T1-05'; Tier = 1; Area = 'E2'; RequiresLiveExe = $false
            Name = 'PS7 SingleFile Authenticode signing with ephemeral store thumbprint'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e2_05_'
                $cert = $null
                try {
                    $cert = New-E2ETestCertificate -CertKind CodeSigning
                    $src = Join-Path $ws 'ps7_sign.ps1'
                    $out = Join-Path $ws 'ps7_sign.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'PS7_SIGNED'" -Encoding UTF8

                    $sub = Invoke-PS51Script -TimeoutMs 240000 -ScriptText @"
`$ErrorActionPreference = 'Stop'
Import-Module '$($ctx.PwxeManifest.Replace("'","''"))' -Force
`$r = Invoke-Pwxe -Source '$($src.Replace("'","''"))' -Output '$($out.Replace("'","''"))' -Target PS7 -SingleFile -CertificateThumbprint '$($cert.Thumbprint)' -TimestampServer '' -Force
if (-not `$r.Success) { throw ('PS7 sign failed: ' + ((`$r.Diagnostics | ForEach-Object { `$_.Code + ' ' + `$_.Message }) -join '; ')) }
"@
                    Assert-Equal $sub.ExitCode 0 "PS7 sign failed: $($sub.StdErr)"
                    $sig = Get-AuthenticodeSignature -FilePath $out
                    Assert-True ($null -ne $sig.SignerCertificate) 'Missing PS7 SignerCertificate'
                    Assert-Equal $sig.SignerCertificate.Thumbprint $cert.Thumbprint 'PS7 signer thumbprint mismatch'
                } finally {
                    if ($cert) { Remove-E2ETestCertificate -Thumbprint $cert.Thumbprint }
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        # =====================================================================
        # E3: PwX Studio P0 Fixes (Icons, AST, PS7 Output, TR/EN, Engine Path) (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E3-T1-01'; Tier = 1; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Studio web icon helper functions (Test-ImageFile, Save-NormalizedPng, Get-IconPngCandidates, Convert-ToIco)'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_01_'
                try {
                    $normPng = Join-Path $ws 'norm.png'
                    $outIco = Join-Path $ws 'out.ico'
                    $testScript = @"
foreach (`$fn in @('Test-ImageFile', 'Save-NormalizedPng', 'Get-IconPngCandidates', 'Convert-ToIco')) {
    if (-not (Get-Command `$fn -ErrorAction SilentlyContinue)) {
        throw "Missing Studio icon helper function at script scope: `$fn"
    }
}
`$validImg = Test-ImageFile '$($ctx.StudioPng.Replace("'","''"))'
if (-not `$validImg) { throw 'Test-ImageFile returned false for valid studio PNG' }

Save-NormalizedPng '$($ctx.StudioPng.Replace("'","''"))' '$($normPng.Replace("'","''"))'
if (-not (Test-Path -LiteralPath '$($normPng.Replace("'","''"))') -or ((Get-Item -LiteralPath '$($normPng.Replace("'","''"))').Length -le 0)) {
    throw 'Save-NormalizedPng failed to generate normalized PNG'
}
Convert-ToIco '$($normPng.Replace("'","''"))' '$($outIco.Replace("'","''"))'
if (-not (Test-Path -LiteralPath '$($outIco.Replace("'","''"))') -or ((Get-Item -LiteralPath '$($outIco.Replace("'","''"))').Length -le 6)) {
    throw 'Convert-ToIco failed to generate ICO'
}
`$mockItem = [pscustomobject]@{
    Name        = 'mdi:home'
    Provider    = 'Iconify'
    PreviewUrl  = `$null
    DownloadUrl = 'https://example.invalid/icon.png'
    License     = 'Open'
}
`$cands = @(Get-IconPngCandidates `$mockItem 256 '0078D4')
`$script:__e2eOut.Data.ValidImg = `$validImg
`$script:__e2eOut.Data.CandCount = `$cands.Count
"@
                    $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
                    $pngBytes = [System.IO.File]::ReadAllBytes($normPng)
                    Assert-True ($pngBytes.Length -gt 8 -and $pngBytes[0] -eq 0x89 -and $pngBytes[1] -eq 0x50 -and $pngBytes[2] -eq 0x4E -and $pngBytes[3] -eq 0x47) 'Normalized file lacks PNG magic header'
                    $icoBytes = [System.IO.File]::ReadAllBytes($outIco)
                    Assert-True ($icoBytes.Length -gt 6 -and $icoBytes[0] -eq 0x00 -and $icoBytes[1] -eq 0x00 -and $icoBytes[2] -eq 0x01 -and $icoBytes[3] -eq 0x00) 'Generated file lacks ICO magic header'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T1-02'; Tier = 1; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Studio ChkInjectWindowIcon opt-in and AST-safe iconBootstrap placement after Requires/using/param'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_02_'
                $snap = Backup-PwXLocalAppDataState
                try {
                    $src = Join-Path $ws 'win_ast.ps1'
                    $out = Join-Path $ws 'win_ast.exe'
                    $probeFile = Join-Path $ws 'icon_probe.txt'
                    $srcBody = @"
#Requires -Version 5.1
using namespace System.Windows.Forms
[CmdletBinding()]
param([string]`$Greeting = 'AST_OK')
Add-Type -AssemblyName System.Windows.Forms
`$form = New-Object System.Windows.Forms.Form
`$form.Text = `$Greeting
`$form.ShowInTaskbar = `$false
`$form.Opacity = 0
`$form.Add_Shown({
    `$hasIcon = (`$null -ne `$form.Icon)
    [System.IO.File]::WriteAllText('$($probeFile.Replace("'","''"))', "`$Greeting|HAS_ICON=`$hasIcon")
    `$form.Close()
})
[void]`$form.ShowDialog()
"@
                    [System.IO.File]::WriteAllText($src, $srcBody, (New-Object System.Text.UTF8Encoding($true)))

                    $testScript = @"
if (-not `$chkInjectWindowIcon) { throw 'ChkInjectWindowIcon control missing from Studio UI' }
if (`$chkInjectWindowIcon.IsChecked) { throw 'ChkInjectWindowIcon must default to unchecked (opt-in)' }
`$txtPs1.Text = '$($src.Replace("'","''"))'
`$txtOut.Text = '$($out.Replace("'","''"))'
`$txtLogo.Text = '$($ctx.StudioIco.Replace("'","''"))'
`$rbTargetPS51.IsChecked = `$true
`$rbGui.IsChecked = `$true
`$chkInjectWindowIcon.IsChecked = `$true
`$btnBuild.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
"@
                    $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript -TimeoutSec 45 -DismissMessageBox
                    Assert-True (Test-Path -LiteralPath $out) "Compiled EXE not found at $out"
                    $g = Invoke-E2EGuiExe -ExePath $out -TimeoutMs 25000
                    Assert-True (-not $g.TimedOut) 'AST-injected GUI EXE timed out'
                    Assert-Equal $g.ExitCode 0 'AST-injected GUI EXE exit code'
                    Assert-True (Test-Path -LiteralPath $probeFile) 'GUI form probe file not written'
                    $probe = (Get-Content -LiteralPath $probeFile -Raw).Trim()
                    Assert-Equal $probe 'AST_OK|HAS_ICON=True' "Window icon injection probe mismatch: $probe"
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T1-03'; Tier = 1; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Studio and engine PS7 non-SingleFile OutputPath resolution contract'
            Run = {
                param($ctx)
                $ws = New-E2EWorkspace -Prefix 'pwx_e3_03_'
                try {
                    $src = Join-Path $ws 'mf_hello.ps1'
                    $reqOut = Join-Path $ws 'mf_hello.exe'
                    Set-Content -LiteralPath $src -Value "Write-Output 'MF_PS7_OK'" -Encoding UTF8

                    $sub = Invoke-PS51Script -TimeoutMs 240000 -ScriptText @"
`$ErrorActionPreference = 'Stop'
`$r = & '$($ctx.PwxeBuildScript.Replace("'","''"))' -Source '$($src.Replace("'","''"))' -Output '$($reqOut.Replace("'","''"))' -Target PS7 -RuntimeMode FrameworkDependent -Force
Write-Output ('__PWX_JSON__' + (`$r | ConvertTo-Json -Depth 4 -Compress))
"@
                    Assert-Equal $sub.ExitCode 0 "PS7 multi-file build failed: $($sub.StdErr)"
                    $res = ConvertFrom-E2EMarkedJson -StdOut $sub.StdOut
                    Assert-True ($res.Success) 'PS7 multi-file build unsuccessful'
                    $expectedNested = Join-Path (Join-Path $ws 'mf_hello') 'mf_hello.exe'
                    Assert-Equal ([System.IO.Path]::GetFullPath($res.OutputPath)) ([System.IO.Path]::GetFullPath($expectedNested)) 'PS7 multi-file OutputPath mismatch'
                    Assert-True (Test-Path -LiteralPath $res.OutputPath) 'Nested PS7 multi-file EXE missing'

                    $studioText = [System.IO.File]::ReadAllText($ctx.StudioPs1, [System.Text.Encoding]::UTF8)
                    Assert-Match $studioText '\$res\.OutputPath' 'Studio must use $res.OutputPath for output validation and folder opening'

                    $outText = (& $res.OutputPath | Out-String)
                    Assert-Equal $LASTEXITCODE 0 'Nested PS7 EXE exit code'
                    Assert-Match $outText 'MF_PS7_OK' 'Nested PS7 EXE stdout'
                } finally {
                    Remove-E2EWorkspace -Path $ws
                }
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T1-04'; Tier = 1; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Studio TR/EN Set-AppLanguage, Update-SignUI, ChkInProcess, and ChkInjectWindowIcon localization parity'
            Run = {
                param($ctx)
                $testScript = @'
Set-AppLanguage 'TR'
Update-SignUI
$trState = [PSCustomObject]@{
    Lang          = $script:currentLanguage
    BtnLang       = [string]$btnLangToggle.Content
    CertLabel     = [string]$lblCertValue.Text
    InProc        = [string]$chkInProcess.Content
    InjectIcon    = [string]$chkInjectWindowIcon.Content
    BuildBtn      = [string]$btnBuild.Content
}
Set-AppLanguage 'EN'
Update-SignUI
$enState = [PSCustomObject]@{
    Lang          = $script:currentLanguage
    BtnLang       = [string]$btnLangToggle.Content
    CertLabel     = [string]$lblCertValue.Text
    InProc        = [string]$chkInProcess.Content
    InjectIcon    = [string]$chkInjectWindowIcon.Content
    BuildBtn      = [string]$btnBuild.Content
}
if ($trState.Lang -ne 'TR' -or $enState.Lang -ne 'EN') { throw "Language state mismatch: TR=$($trState.Lang), EN=$($enState.Lang)" }
if ($trState.CertLabel -eq $enState.CertLabel) { throw "Update-SignUI CertLabel did not localize: $($trState.CertLabel)" }
if ($trState.InProc -eq $enState.InProc) { throw "ChkInProcess did not localize: $($trState.InProc)" }
if ($trState.InjectIcon -eq $enState.InjectIcon) { throw "ChkInjectWindowIcon did not localize: $($trState.InjectIcon)" }
if ($trState.BuildBtn -eq $enState.BuildBtn) { throw "BtnBuild did not localize: $($trState.BuildBtn)" }
$script:__e2eOut.Data.TR = $trState
$script:__e2eOut.Data.EN = $enState
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E3-T1-05'; Tier = 1; Area = 'E3'; RequiresLiveExe = $false
            Name = 'Studio Get-PwXEnginePath ExternalOnly vs Embedded engine precedence'
            Run = {
                param($ctx)
                $snap = Backup-PwXLocalAppDataState
                try {
                    $testScript = @"
`$embPath = Deploy-EmbeddedPwXEngine -Force
if (-not `$embPath -or -not (Test-Path -LiteralPath `$embPath)) { throw 'Deploy-EmbeddedPwXEngine failed' }
`$extPath = Get-PwXEnginePath -ExternalOnly
if (-not `$extPath -or -not (Test-Path -LiteralPath `$extPath)) { throw 'Get-PwXEnginePath -ExternalOnly returned null' }
if (`$extPath -like '*\AppData\Local\PwX-Studio\engine\*') { throw "ExternalOnly must not return AppData embedded cache: `$extPath" }
`$customFile = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PwX-Studio\custom_engine_path.txt'
if (Test-Path -LiteralPath `$customFile) {
    `$c = (Get-Content -LiteralPath `$customFile -Raw).Trim()
    if (`$c -eq `$embPath) { throw 'Deploy-EmbeddedPwXEngine overwrote custom_engine_path.txt' }
}
`$script:__e2eOut.Data.Embedded = `$embPath
`$script:__e2eOut.Data.External = `$extPath
"@
                    $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
                } finally {
                    Restore-PwXLocalAppDataState -Snapshot $snap
                }
            }
        }

        # =====================================================================
        # E4: PwX Studio Frameless Curved Window & 12-Theme Clothing Palette (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E4-T1-01'; Tier = 1; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Studio frameless WindowStyle None, AllowsTransparency, curved OuterWindowBorder and TitleBar'
            Run = {
                param($ctx)
                $testScript = @'
if ([string]$window.WindowStyle -ne 'None') { throw "Expected WindowStyle=None, got $($window.WindowStyle)" }
if (-not $window.AllowsTransparency) { throw 'Expected AllowsTransparency=True' }
$outer = $window.FindName('OuterWindowBorder')
$tb = $window.FindName('TitleBar')
if (-not $outer) { throw 'OuterWindowBorder missing' }
if (-not $tb) { throw 'TitleBar missing' }
if ($outer.CornerRadius.TopLeft -le 0) { throw 'OuterWindowBorder must have positive CornerRadius' }
if ($tb.CornerRadius.TopLeft -le 0 -or $tb.CornerRadius.BottomLeft -ne 0) {
    throw "TitleBar must have curved top corners and flat bottom corners, got $($tb.CornerRadius)"
}
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T1-02'; Tier = 1; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Studio TitleBar BtnMin/BtnMax/BtnClose present and legacy ThemeToggleSwitch removed'
            Run = {
                param($ctx)
                $testScript = @'
foreach ($name in @('BtnMin', 'BtnMax', 'BtnClose', 'BtnPalette')) {
    $ctl = $window.FindName($name)
    if (-not $ctl) { throw "Missing title bar control: $name" }
    if ($ctl.Visibility -ne [System.Windows.Visibility]::Visible) { throw "$name is not Visible" }
    if (-not $ctl.IsEnabled) { throw "$name is not Enabled" }
}
foreach ($legacy in @('BtnThemeToggle', 'ThemeToggleSwitch')) {
    if ($window.FindName($legacy)) { throw "Legacy control must be removed: $legacy" }
}
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T1-03'; Tier = 1; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Studio clothes-icon BtnPalette toggles 12-chip PalettePopup open and closed'
            Run = {
                param($ctx)
                $testScript = @'
$btnPal = $window.FindName('BtnPalette')
$popup = $window.FindName('PalettePopup')
$chipRow = $window.FindName('PaletteChipRow')
if (-not $btnPal -or -not $popup -or -not $chipRow) { throw 'BtnPalette/PalettePopup/PaletteChipRow missing' }
$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (-not $popup.IsOpen) { throw 'PalettePopup did not open on BtnPalette click' }
if ($chipRow.Children.Count -ne 12) { throw "Expected 12 theme chips, got $($chipRow.Children.Count)" }
$btnPal.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if ($popup.IsOpen) { throw 'PalettePopup did not close on second BtnPalette click' }
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T1-04'; Tier = 1; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Studio all 12 themes apply live Window.Resources brush updates'
            Run = {
                param($ctx)
                $testScript = @'
$themes = @('Light','Dark','Antrasit','MidnightBlack','Carbon','Okyanus','Neon','Digital','GunBatimi','Aurora','KuzeyIsigi','Yakut')
$seenBg = @()
foreach ($t in $themes) {
    Set-AppTheme $t
    $bg = $window.Resources['BgBrush']
    $card = $window.Resources['CardBrush']
    $acc = $window.Resources['AccentBrush']
    if ($null -eq $bg -or $null -eq $card -or $null -eq $acc) {
        throw "Theme '$t' left missing brush resources"
    }
    $seenBg += "$t=$($bg.GetType().Name)"
}
$script:__e2eOut.Data.ThemesApplied = $seenBg
'@
                $res = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
                Assert-Equal $res.Data.ThemesApplied.Count 12 'Expected 12 themes applied'
            }
        }

        [PSCustomObject]@{
            Id = 'E4-T1-05'; Tier = 1; Area = 'E4'; RequiresLiveExe = $false
            Name = 'Studio BtnMax maximize/restore within WorkArea, BtnMin minimize, and BtnClose'
            Run = {
                param($ctx)
                $testScript = @'
$btnMax = $window.FindName('BtnMax')
$btnMin = $window.FindName('BtnMin')
$btnClose = $window.FindName('BtnClose')
$wa = [System.Windows.SystemParameters]::WorkArea
if ($window.ActualWidth -gt $wa.Width -or $window.ActualHeight -gt $wa.Height) {
    throw "Initial window exceeds WorkArea ($($window.ActualWidth)x$($window.ActualHeight) vs $($wa.Width)x$($wa.Height))"
}
$btnMax.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if ($window.WindowState -ne [System.Windows.WindowState]::Maximized) { throw 'BtnMax did not maximize window' }
$btnMax.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if ($window.WindowState -ne [System.Windows.WindowState]::Normal) { throw 'Second BtnMax click did not restore Normal state' }
$btnMin.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if ($window.WindowState -ne [System.Windows.WindowState]::Minimized) { throw 'BtnMin did not minimize window' }
$window.WindowState = [System.Windows.WindowState]::Normal
$btnClose.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
'@
                $null = Invoke-PwXStudioLiveTest -StudioPs1 $ctx.StudioPs1 -TestScript $testScript
            }
        }

        # =====================================================================
        # E5: R4 Originality, UTF-8 BOM, Release Artifacts & Smoke (>=5)
        # =====================================================================
        [PSCustomObject]@{
            Id = 'E5-T1-01'; Tier = 1; Area = 'E5'; RequiresLiveExe = $false
            Name = 'R4 GitHub URL allowlist across tracked text files, docs, pwxe, and Studio'
            Run = {
                param($ctx)
                $tracked = @(& git -C $ctx.RepoRoot ls-files)
                $skipExt = @('.png', '.ico', '.exe', '.nupkg', '.zip', '.jpg', '.jpeg', '.gif')
                $violations = New-Object System.Collections.Generic.List[string]
                foreach ($rel in $tracked) {
                    $ext = [System.IO.Path]::GetExtension($rel).ToLowerInvariant()
                    if ($skipExt -contains $ext) { continue }
                    $full = Join-Path $ctx.RepoRoot $rel
                    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
                    $txt = [System.IO.File]::ReadAllText($full, [System.Text.Encoding]::UTF8)
                    $check = Get-RepoGitHubUrls -Text $txt
                    foreach ($bad in $check.Disallowed) {
                        $violations.Add("${rel}: $bad")
                    }
                }
                Assert-Equal $violations.Count 0 ("Disallowed GitHub URLs found:`n" + ($violations -join "`n"))
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T1-02'; Tier = 1; Area = 'E5'; RequiresLiveExe = $false
            Name = 'R4 zero prohibited external tool or comparison tokens in repo and embedded ZIP'
            Run = {
                param($ctx)
                $forbidden = Get-R4ForbiddenPatterns
                $tracked = @(& git -C $ctx.RepoRoot ls-files)
                $skipExt = @('.png', '.ico', '.exe', '.nupkg', '.zip', '.jpg', '.jpeg', '.gif')
                $hits = New-Object System.Collections.Generic.List[string]

                foreach ($rel in $tracked) {
                    if ($rel -like 'tests/e2e/*' -or $rel -like 'tests\e2e\*') { continue }
                    $ext = [System.IO.Path]::GetExtension($rel).ToLowerInvariant()
                    if ($skipExt -contains $ext) { continue }
                    $full = Join-Path $ctx.RepoRoot $rel
                    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
                    $txt = [System.IO.File]::ReadAllText($full, [System.Text.Encoding]::UTF8)
                    foreach ($tok in $forbidden) {
                        if (Test-R4PatternHit -Text $txt -Token $tok) {
                            $hits.Add("$rel matched token len=$($tok.Length)")
                        }
                    }
                }

                # Also scan inside embedded engine ZIP inside Studio PS1
                $studioTxt = [System.IO.File]::ReadAllText($ctx.StudioPs1, [System.Text.Encoding]::UTF8)
                $m = [regex]::Match($studioTxt, "\`$script:EmbeddedPwXEngineZipBase64\s*=\s*'([A-Za-z0-9+/=]+)'")
                Assert-True ($m.Success) 'EmbeddedPwXEngineZipBase64 not found in Studio script'
                Initialize-E2ECompression
                $zipBytes = [Convert]::FromBase64String($m.Groups[1].Value)
                $ms = New-Object System.IO.MemoryStream (,$zipBytes)
                $zip = New-Object System.IO.Compression.ZipArchive($ms, [System.IO.Compression.ZipArchiveMode]::Read)
                try {
                    foreach ($entry in $zip.Entries) {
                        if ($entry.FullName.EndsWith('/')) { continue }
                        $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
                        $entryTxt = $sr.ReadToEnd()
                        $sr.Dispose()
                        foreach ($tok in $forbidden) {
                            if (Test-R4PatternHit -Text $entryTxt -Token $tok) {
                                $hits.Add("EmbeddedZIP/$($entry.FullName) matched token len=$($tok.Length)")
                            }
                        }
                    }
                } finally {
                    $zip.Dispose()
                    $ms.Dispose()
                }

                Assert-Equal $hits.Count 0 ("R4 forbidden token hits:`n" + ($hits -join "`n"))
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T1-03'; Tier = 1; Area = 'E5'; RequiresLiveExe = $false
            Name = 'R4 legacy comparison docs, radar SVGs, and prototype build folders removed'
            Run = {
                param($ctx)
                $forbidden = Get-R4ForbiddenPatterns
                $docFiles = @(Get-ChildItem -LiteralPath $ctx.DocsDir -Recurse -File -ErrorAction SilentlyContinue)
                $badFiles = New-Object System.Collections.Generic.List[string]
                foreach ($f in $docFiles) {
                    foreach ($tok in $forbidden) {
                        if (Test-R4PatternHit -Text $f.Name -Token $tok) {
                            $badFiles.Add($f.FullName)
                        }
                    }
                    if ($f.Name.IndexOf('radar', [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        $badFiles.Add($f.FullName)
                    }
                }
                foreach ($protoDir in @('PwX.Hybrid.Prototype\bin', 'PwX.Hybrid.Prototype\obj')) {
                    $p = Join-Path $ctx.RepoRoot $protoDir
                    if (Test-Path -LiteralPath $p) { $badFiles.Add($p) }
                }
                Assert-Equal $badFiles.Count 0 ("Legacy/artifact paths still present:`n" + ($badFiles -join "`n"))
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T1-04'; Tier = 1; Area = 'E5'; RequiresLiveExe = $false
            Name = 'UTF-8 BOM (0xEF 0xBB 0xBF) compliance across all pwxe, root, and e2e scripts'
            Run = {
                param($ctx)
                $scripts = New-Object System.Collections.Generic.List[string]
                if ($ctx.StudioPs1) { $scripts.Add($ctx.StudioPs1) }
                Get-ChildItem -LiteralPath $ctx.PwxeDir | Where-Object {
                    -not ($_.PSIsContainer -and $_.Name -in @('artifacts', 'bin', 'obj'))
                } | ForEach-Object {
                    if ($_.PSIsContainer) {
                        Get-ChildItem -LiteralPath $_.FullName -Recurse -File | Where-Object {
                            $_.Extension -in '.ps1', '.psm1' -and (-not [regex]::IsMatch($_.FullName, '[\\/](artifacts|bin|obj)[\\/]', ([System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)))
                        }
                    } elseif ($_.Extension -in '.ps1', '.psm1') {
                        $_
                    }
                } | ForEach-Object { $scripts.Add($_.FullName) }
                Get-ChildItem -LiteralPath (Join-Path $ctx.RepoRoot 'tests\e2e') -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1' } | ForEach-Object { $scripts.Add($_.FullName) }

                $missingBom = New-Object System.Collections.Generic.List[string]
                foreach ($s in $scripts) {
                    if (-not (Test-Utf8Bom -FilePath $s)) {
                        $missingBom.Add($s)
                    }
                }
                Assert-Equal $missingBom.Count 0 ("Scripts missing UTF-8 BOM:`n" + ($missingBom -join "`n"))
            }
        }

        [PSCustomObject]@{
            Id = 'E5-T1-05'; Tier = 1; Area = 'E5'; RequiresLiveExe = $false
            Name = 'SHA256SUMS.txt hash integrity and semver parity across repo release artifacts'
            Run = {
                param($ctx)
                Assert-True (Test-Path -LiteralPath $ctx.Sha256Sums) 'SHA256SUMS.txt missing'
                $lines = @(Get-Content -LiteralPath $ctx.Sha256Sums -Encoding UTF8 | Where-Object { $_.Trim() -ne '' })
                Assert-True ($lines.Count -ge 2) 'SHA256SUMS.txt must list at least Studio .exe and .ps1'

                $covered = @()
                foreach ($line in $lines) {
                    if ($line -notmatch '^\s*([A-Fa-f0-9]{64})\s+\*?(.+?)\s*$') {
                        throw "Malformed SHA256SUMS.txt line: $line"
                    }
                    $expectedHash = $Matches[1].ToUpperInvariant()
                    $relPath = $Matches[2].Trim()
                    $fullPath = Join-Path $ctx.RepoRoot $relPath
                    Assert-True (Test-Path -LiteralPath $fullPath -PathType Leaf) "SHA256SUMS target missing: $relPath"
                    $actualHash = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToUpperInvariant()
                    Assert-Equal $actualHash $expectedHash "SHA256 mismatch for $relPath"
                    $covered += [System.IO.Path]::GetFileName($fullPath)
                }

                Assert-True ($covered -contains [System.IO.Path]::GetFileName($ctx.StudioPs1)) 'SHA256SUMS.txt does not cover active Studio .ps1'
                Assert-True ($ctx.StudioExe -and ($covered -contains [System.IO.Path]::GetFileName($ctx.StudioExe))) 'SHA256SUMS.txt does not cover active Studio .exe'

                $psd = Import-PowerShellDataFile -Path $ctx.PwxeManifest
                [xml]$nuspec = Get-Content -LiteralPath $ctx.PwxeNuspec -Raw -Encoding UTF8
                $nuspecVer = [string]$nuspec.package.metadata.version
                Assert-Equal ([string]$psd.ModuleVersion) $ctx.StudioVersion 'pwxe.psd1 ModuleVersion vs StudioVersion mismatch'
                Assert-Equal $nuspecVer $ctx.StudioVersion 'pwxe.nuspec version vs StudioVersion mismatch'

                $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($ctx.StudioExe)
                $expectedWinVer = "$($ctx.StudioVersion).0"
                Assert-Equal $vi.FileVersion $expectedWinVer 'Studio EXE FileVersion mismatch'
                Assert-Equal $vi.ProductVersion $expectedWinVer 'Studio EXE ProductVersion mismatch'

                $rootCl = Get-Content -LiteralPath $ctx.RootChangelog -Raw -Encoding UTF8
                Assert-Match $rootCl ([regex]::Escape($ctx.StudioVersion)) 'Root CHANGELOG missing active version'
                $relNote = Join-Path $ctx.DocsDir ("RELEASE_NOTES_v$($ctx.StudioVersion).md")
                Assert-True (Test-Path -LiteralPath $relNote) "Missing release notes doc: $relNote"
            }
        }
    )
}
