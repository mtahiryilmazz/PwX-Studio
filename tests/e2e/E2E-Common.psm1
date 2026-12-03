#Requires -Version 5.1
<#
.SYNOPSIS
    Shared opaque-box E2E test harness helpers for PwX-Studio and pwxe.
#>

Set-StrictMode -Version 2.0

function Resolve-PwXStudioArtifacts {
    [CmdletBinding()]
    param(
        [string]$RepoRoot
    )

    if (-not $RepoRoot) {
        $RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
    } else {
        $RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path
    }

    $selectHighest = {
        param([string]$Extension)
        $candidates = @(Get-ChildItem -LiteralPath $RepoRoot -File -Filter ("PwX-Studio-v*." + $Extension) -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -match '^PwX-Studio-v(\d+\.\d+\.\d+)\.') {
                $ver = [version]$Matches[1]
                [PSCustomObject]@{
                    File    = $_
                    Version = $ver
                    IsTarget = ($ver -eq [version]'2.1.0')
                }
            }
        } | Sort-Object -Property @{ Expression = 'IsTarget'; Descending = $true }, @{ Expression = 'Version'; Descending = $true })
        if ($candidates.Count -gt 0) { return $candidates[0] }
        return $null
    }

    $ps1Pick = & $selectHighest 'ps1'
    $exePick = & $selectHighest 'exe'

    $studioVersion = if ($ps1Pick) { $ps1Pick.Version.ToString() } elseif ($exePick) { $exePick.Version.ToString() } else { $null }

    $pwxeDir = Join-Path $RepoRoot 'pwxe'
    $icoDir = Join-Path $RepoRoot 'ico'

    return [PSCustomObject]@{
        RepoRoot         = $RepoRoot
        StudioPs1        = if ($ps1Pick) { $ps1Pick.File.FullName } else { $null }
        StudioExe        = if ($exePick) { $exePick.File.FullName } else { $null }
        StudioVersion    = $studioVersion
        PwxeDir          = $pwxeDir
        PwxeManifest     = Join-Path $pwxeDir 'pwxe.psd1'
        PwxeModule       = Join-Path $pwxeDir 'pwxe.psm1'
        PwxeBuildScript  = Join-Path $pwxeDir 'scripts\PwX-Build.ps1'
        PwxeCheckScript  = Join-Path $pwxeDir 'scripts\Check-Environment.ps1'
        PwxeNuspec       = Join-Path $pwxeDir 'pwxe.nuspec'
        PwxeChangelog    = Join-Path $pwxeDir 'CHANGELOG.md'
        IcoDir           = $icoDir
        StudioIco        = Join-Path $icoDir 'PwX-Studio.ico'
        StudioPng        = Join-Path $icoDir 'pwx_logo.png'
        StudioSvg        = Join-Path $icoDir 'PwX-Studio-Logo.svg'
        Sha256Sums       = Join-Path $RepoRoot 'SHA256SUMS.txt'
        DocsDir          = Join-Path $RepoRoot 'docs'
        RootChangelog    = Join-Path $RepoRoot 'CHANGELOG.md'
        RootReadme       = Join-Path $RepoRoot 'README.md'
        ChronicleDoc     = Join-Path $RepoRoot 'PROJECT_CHRONICLE_v2.0.0.md'
    }
}

function New-E2EWorkspace {
    [CmdletBinding()]
    param(
        [string]$Prefix = 'pwx_e2e_'
    )
    $path = Join-Path $env:TEMP ($Prefix + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($path)
    return $path
}

function Remove-E2EWorkspace {
    [CmdletBinding()]
    param(
        [string]$Path
    )
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function New-E2ETestCertificate {
    [CmdletBinding()]
    param(
        [ValidateSet('CodeSigning', 'Expired', 'NonCodeSigning')]
        [string]$CertKind = 'CodeSigning',
        [string]$SubjectPrefix = 'CN=PwX-E2E-'
    )

    $cn = $SubjectPrefix + ([guid]::NewGuid().ToString('N').Substring(0, 12))
    $now = Get-Date

    switch ($CertKind) {
        'CodeSigning' {
            return New-SelfSignedCertificate -Type CodeSigningCert -Subject $cn -CertStoreLocation 'Cert:\CurrentUser\My' `
                -NotBefore $now.AddMinutes(-5) -NotAfter $now.AddYears(1)
        }
        'Expired' {
            return New-SelfSignedCertificate -Type CodeSigningCert -Subject $cn -CertStoreLocation 'Cert:\CurrentUser\My' `
                -NotBefore $now.AddDays(-10) -NotAfter $now.AddDays(-1)
        }
        'NonCodeSigning' {
            return New-SelfSignedCertificate -Type SSLServerAuthentication -Subject $cn -CertStoreLocation 'Cert:\CurrentUser\My' `
                -KeyUsage DigitalSignature -NotBefore $now.AddMinutes(-5) -NotAfter $now.AddYears(1)
        }
    }
}

function Export-E2ETestPfx {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][securestring]$Password
    )
    $parent = Split-Path -Parent $FilePath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    Export-PfxCertificate -Cert $Certificate -FilePath $FilePath -Password $Password | Out-Null
    return $FilePath
}

function Export-E2ETestCer {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [Parameter(Mandatory)][string]$FilePath
    )
    $parent = Split-Path -Parent $FilePath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    Export-Certificate -Cert $Certificate -FilePath $FilePath -Type CERT | Out-Null
    return $FilePath
}

function Remove-E2ETestCertificate {
    [CmdletBinding()]
    param(
        [string]$Thumbprint
    )
    if (-not $Thumbprint) { return }
    $clean = ($Thumbprint -replace '\s+', '').ToUpperInvariant()
    $certPath = Join-Path 'Cert:\CurrentUser\My' $clean
    if (Test-Path -LiteralPath $certPath) {
        Remove-Item -LiteralPath $certPath -Force -ErrorAction SilentlyContinue
    }
}

function ConvertTo-E2EArgString {
    [CmdletBinding()]
    param([string[]]$Arguments)
    if (-not $Arguments -or $Arguments.Count -eq 0) { return '' }
    $parts = foreach ($a in $Arguments) {
        if ($null -eq $a) { '""' }
        elseif ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' }
        else { $a }
    }
    return ($parts -join ' ')
}

function Invoke-E2EGuiExe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExePath,
        [string[]]$Arguments = @(),
        [string]$ErrorLogPath,
        [int]$TimeoutMs = 30000
    )

    $prevErrLog = $env:PWX_ERROR_LOG
    if ($ErrorLogPath) {
        if (Test-Path -LiteralPath $ErrorLogPath) {
            Remove-Item -LiteralPath $ErrorLogPath -Force -ErrorAction SilentlyContinue
        }
        $env:PWX_ERROR_LOG = $ErrorLogPath
    }

    $timedOut = $false
    $exitCode = -1
    try {
        $sp = @{
            FilePath    = $ExePath
            PassThru    = $true
            WindowStyle = 'Hidden'
        }
        $argStr = ConvertTo-E2EArgString -Arguments $Arguments
        if ($argStr) { $sp.ArgumentList = $argStr }

        $proc = Start-Process @sp
        $null = $proc.Handle
        if (-not $proc.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { $proc.Kill() } catch {}
            $exitCode = -999
        } else {
            $exitCode = $proc.ExitCode
        }
    } finally {
        if ($ErrorLogPath) {
            if ($null -eq $prevErrLog) {
                Remove-Item Env:PWX_ERROR_LOG -ErrorAction SilentlyContinue
            } else {
                $env:PWX_ERROR_LOG = $prevErrLog
            }
        }
    }

    $errContent = ''
    if ($ErrorLogPath -and (Test-Path -LiteralPath $ErrorLogPath)) {
        $errContent = Get-Content -LiteralPath $ErrorLogPath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    }

    return [PSCustomObject]@{
        ExitCode        = $exitCode
        TimedOut        = $timedOut
        ErrorLogContent = $errContent
    }
}

function Invoke-SubprocessPowerShell {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)][string]$ScriptText,
        [switch]$STA,
        [hashtable]$EnvVars = @{},
        [int]$TimeoutMs = 120000,
        [string]$WorkingDirectory
    )

    $ws = New-E2EWorkspace -Prefix 'pwx_e2e_sub_'
    $scriptPath = Join-Path $ws 'runner.ps1'
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($scriptPath, $ScriptText, $utf8Bom)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Executable
    $argList = New-Object System.Collections.Generic.List[string]
    $argList.Add('-NoProfile')
    if ($STA) { $argList.Add('-STA') }
    $argList.Add('-ExecutionPolicy')
    $argList.Add('Bypass')
    $argList.Add('-File')
    $argList.Add('"' + $scriptPath + '"')
    $psi.Arguments = ($argList -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $psi.CreateNoWindow = $true
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }

    foreach ($k in $EnvVars.Keys) {
        $psi.EnvironmentVariables[$k] = [string]$EnvVars[$k]
    }

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $sbOut = New-Object System.Text.StringBuilder
    $sbErr = New-Object System.Text.StringBuilder

    try {
        [void]$proc.Start()
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()

        $timedOut = $false
        if (-not $proc.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { $proc.Kill() } catch {}
        } else {
            $proc.WaitForExit()
        }

        $outText = ''
        $errText = ''
        try { $outText = $outTask.GetAwaiter().GetResult() } catch {}
        try { $errText = $errTask.GetAwaiter().GetResult() } catch {}

        return [PSCustomObject]@{
            ExitCode = if ($timedOut) { -999 } else { $proc.ExitCode }
            TimedOut = $timedOut
            StdOut   = $outText
            StdErr   = $errText
        }
    } finally {
        try { $proc.Dispose() } catch {}
        Remove-E2EWorkspace -Path $ws
    }
}

function Invoke-PS51Script {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptText,
        [switch]$STA,
        [hashtable]$EnvVars = @{},
        [int]$TimeoutMs = 120000,
        [string]$WorkingDirectory
    )
    $exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    return Invoke-SubprocessPowerShell -Executable $exe -ScriptText $ScriptText -STA:$STA -EnvVars $EnvVars -TimeoutMs $TimeoutMs -WorkingDirectory $WorkingDirectory
}

function Invoke-PS7Script {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptText,
        [switch]$STA,
        [hashtable]$EnvVars = @{},
        [int]$TimeoutMs = 120000,
        [string]$WorkingDirectory
    )
    $pwshCmd = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if (-not $pwshCmd) {
        throw 'pwsh.exe was not found on PATH.'
    }
    return Invoke-SubprocessPowerShell -Executable $pwshCmd.Source -ScriptText $ScriptText -STA:$STA -EnvVars $EnvVars -TimeoutMs $TimeoutMs -WorkingDirectory $WorkingDirectory
}

function Backup-PwXLocalAppDataState {
    [CmdletBinding()]
    param()
    $localApp = [Environment]::GetFolderPath('LocalApplicationData')
    $targetDir = Join-Path $localApp 'PwX-Studio'
    $backupDir = New-E2EWorkspace -Prefix 'pwx_e2e_lad_'
    $existed = Test-Path -LiteralPath $targetDir
    if ($existed) {
        $snap = Join-Path $backupDir 'PwX-Studio'
        Copy-Item -LiteralPath $targetDir -Destination $snap -Recurse -Force
    }
    return [PSCustomObject]@{
        TargetDir = $targetDir
        BackupDir = $backupDir
        Existed   = $existed
    }
}

function Restore-PwXLocalAppDataState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Snapshot
    )
    try {
        if (Test-Path -LiteralPath $Snapshot.TargetDir) {
            Remove-Item -LiteralPath $Snapshot.TargetDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($Snapshot.Existed) {
            $snap = Join-Path $Snapshot.BackupDir 'PwX-Studio'
            if (Test-Path -LiteralPath $snap) {
                $parent = Split-Path -Parent $Snapshot.TargetDir
                if (-not (Test-Path -LiteralPath $parent)) {
                    [void][System.IO.Directory]::CreateDirectory($parent)
                }
                Copy-Item -LiteralPath $snap -Destination $Snapshot.TargetDir -Recurse -Force
            }
        }
    } finally {
        Remove-E2EWorkspace -Path $Snapshot.BackupDir
    }
}

function Invoke-PwXStudioLiveTest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StudioPs1,
        [Parameter(Mandatory)][string]$TestScript,
        [int]$TimeoutSec = 25,
        [switch]$DismissMessageBox,
        [string]$OwnedWindowWatcherScript = '',
        [string]$BeforeShowDialogScript = '',
        [string]$ScriptRootOverride = '',
        [switch]$KeepWindowAliveForTest
    )

    if (-not (Test-Path -LiteralPath $StudioPs1)) {
        throw "Studio script not found: $StudioPs1"
    }

    $raw = [System.IO.File]::ReadAllText($StudioPs1, [System.Text.Encoding]::UTF8)
    $parseErrors = $null
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($raw, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        $msg = ($parseErrors | ForEach-Object { "Line $($_.Extent.StartLineNumber): $($_.Message)" }) -join '; '
        throw "Studio script failed AST parse: $msg"
    }

    $effectiveRoot = if ($ScriptRootOverride) { $ScriptRootOverride } else { Split-Path -Parent $StudioPs1 }
    $safeRootLiteral = "'" + $effectiveRoot.Replace("'", "''") + "'"
    $raw = [regex]::Replace($raw, '\$PSScriptRoot\b', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $safeRootLiteral })

    $showPattern = '(?m)^\s*(?:\[void\]\s*)?\$window\.ShowDialog\(\)\s*(?:#.*)?$'
    $showMatches = [regex]::Matches($raw, $showPattern)
    if ($showMatches.Count -eq 0) {
        throw "Could not locate ShowDialog() call in $StudioPs1"
    }

    $ws = New-E2EWorkspace -Prefix 'pwx_e2e_ui_'
    $jsonOut = Join-Path $ws 'studio_result.json'
    $harnessPs1 = Join-Path $ws 'studio_harness.ps1'

    $dismisserSetup = ''
    if ($DismissMessageBox) {
        $dismisserSetup = @'
$script:__e2eStopFlag = Join-Path '__E2E_WS__' 'stop_dismisser.flag'
$script:__e2eDismissLog = Join-Path '__E2E_WS__' 'dismissed_dialogs.txt'
$script:__e2eHostPid = $PID
$script:__e2eRs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
$script:__e2eRs.Open()
$script:__e2ePs = [System.Management.Automation.PowerShell]::Create()
$script:__e2ePs.Runspace = $script:__e2eRs
[void]$script:__e2ePs.AddScript({
    param($TargetPid, $StopFlag, $LogPath)
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class PwxE2EDlgHelper {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll", CharSet = CharSet.Auto)] public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll", CharSet = CharSet.Auto)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr hDlg, int nIDDlgItem);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    public const uint WM_COMMAND = 0x0111;
    public const uint WM_CLOSE = 0x0010;
}
"@
    $seenHwnds = New-Object System.Collections.Generic.HashSet[long]
    while (-not (Test-Path -LiteralPath $StopFlag)) {
        [PwxE2EDlgHelper]::EnumWindows({
            param($hwnd, $lparam)
            $wpid = [uint32]0
            [void][PwxE2EDlgHelper]::GetWindowThreadProcessId($hwnd, [ref]$wpid)
            if ($wpid -eq [uint32]$TargetPid -and [PwxE2EDlgHelper]::IsWindowVisible($hwnd)) {
                $cls = New-Object System.Text.StringBuilder 64
                [void][PwxE2EDlgHelper]::GetClassName($hwnd, $cls, 64)
                if ($cls.ToString() -eq '#32770') {
                    $hKey = $hwnd.ToInt64()
                    if ($seenHwnds.Add($hKey)) {
                        $ttl = New-Object System.Text.StringBuilder 256
                        [void][PwxE2EDlgHelper]::GetWindowText($hwnd, $ttl, 256)
                        $msgCtl = [PwxE2EDlgHelper]::GetDlgItem($hwnd, 0xFFFF)
                        $msgSb = New-Object System.Text.StringBuilder 1024
                        if ($msgCtl -ne [IntPtr]::Zero) {
                            [void][PwxE2EDlgHelper]::GetWindowText($msgCtl, $msgSb, 1024)
                        }
                        Add-Content -LiteralPath $LogPath -Value ("{0} | {1}" -f $ttl.ToString(), ($msgSb.ToString() -replace "`r?`n", ' ')) -Encoding UTF8
                    }
                    $btn = [IntPtr]::Zero
                    $btnId = 0
                    foreach ($cid in @(1, 6, 2)) {
                        $h = [PwxE2EDlgHelper]::GetDlgItem($hwnd, $cid)
                        if ($h -ne [IntPtr]::Zero) { $btn = $h; $btnId = $cid; break }
                    }
                    if ($btn -ne [IntPtr]::Zero) {
                        [void][PwxE2EDlgHelper]::PostMessage($hwnd, [PwxE2EDlgHelper]::WM_COMMAND, [IntPtr]$btnId, $btn)
                    }
                    [void][PwxE2EDlgHelper]::PostMessage($hwnd, [PwxE2EDlgHelper]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
                }
            }
            return $true
        }, [IntPtr]::Zero) | Out-Null
        Start-Sleep -Milliseconds 120
    }
}).AddArgument($script:__e2eHostPid).AddArgument($script:__e2eStopFlag).AddArgument($script:__e2eDismissLog)
$script:__e2eAsync = $script:__e2ePs.BeginInvoke()
'@
        $dismisserSetup = $dismisserSetup.Replace('__E2E_WS__', $ws.Replace("'", "''"))
    }

    $ownedWatcherBlock = ''
    if ($OwnedWindowWatcherScript) {
        $ownedWatcherBlock = @"
`$script:__e2eOwnedResults = New-Object System.Collections.Generic.List[object]
`$script:__e2eOwnedTimer = New-Object System.Windows.Threading.DispatcherTimer
`$script:__e2eOwnedTimer.Interval = [TimeSpan]::FromMilliseconds(150)
`$script:__e2eOwnedTimer.Add_Tick({
    try {
$OwnedWindowWatcherScript
    } catch {
        `$script:__e2eOwnedResults.Add([PSCustomObject]@{ Error = `$_.Exception.Message })
    }
})
`$script:__e2eOwnedTimer.Start()
"@
    }

    $injection = @"
# === E2E HARNESS INJECTION ===
`$script:__e2eOut = [ordered]@{ HarnessOk = `$false; Error = `$null; Data = @{} }
`$script:__e2eJsonOut = '$($jsonOut.Replace("'", "''"))'
`$script:__e2eRenderedOnce = `$false
`$script:__e2eTimedOut = `$false
`$script:__e2eStopFlag = `$null
`$script:__e2eDismissLog = `$null
`$script:__e2eHostPid = `$PID
`$script:__e2eRs = `$null
`$script:__e2ePs = `$null
`$script:__e2eAsync = `$null
`$script:__e2eOwnedTimer = `$null
`$script:__e2eOwnedResults = `$null
`$script:__e2eWatchdog = `$null
`$window.ShowActivated = `$false
$BeforeShowDialogScript
$dismisserSetup
$ownedWatcherBlock
`$script:__e2eWatchdog = New-Object System.Windows.Threading.DispatcherTimer
`$script:__e2eWatchdog.Interval = [TimeSpan]::FromSeconds($TimeoutSec)
`$script:__e2eWatchdog.Add_Tick({
    try {
        `$script:__e2eWatchdog.Stop()
        `$script:__e2eTimedOut = `$true
        try { if (`$script:__e2eOwnedTimer) { `$script:__e2eOwnedTimer.Stop() } } catch {}
        `$script:__e2eOut.HarnessOk = `$false
        `$script:__e2eOut.Error = 'E2E WPF watchdog timeout after ${TimeoutSec}s'
        `$script:__e2eOut | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath `$script:__e2eJsonOut -Encoding UTF8
        try { foreach (`$ow in @(`$window.OwnedWindows)) { `$ow.Close() } } catch {}
        `$window.Close()
    } catch {}
})
`$script:__e2eWatchdog.Start()

`$window.Add_ContentRendered({
    if (`$script:__e2eRenderedOnce) { return }
    `$script:__e2eRenderedOnce = `$true
    try {
$TestScript
        if (-not `$script:__e2eTimedOut) {
            `$script:__e2eOut.HarnessOk = `$true
        }
    } catch {
        if (-not `$script:__e2eTimedOut) {
            `$script:__e2eOut.HarnessOk = `$false
            `$script:__e2eOut.Error = `$_.Exception.Message + ' | ' + `$_.ScriptStackTrace
        }
    } finally {
        try { if (`$script:__e2eOwnedTimer) { `$script:__e2eOwnedTimer.Stop() } } catch {}
        try { if (`$script:__e2eWatchdog) { `$script:__e2eWatchdog.Stop() } } catch {}
        try { if (`$script:__e2eStopFlag) { Set-Content -LiteralPath `$script:__e2eStopFlag -Value '1' -Encoding UTF8 } } catch {}
        try {
            if (`$script:__e2eDismissLog -and (Test-Path -LiteralPath `$script:__e2eDismissLog)) {
                `$script:__e2eOut.Data.DismissedDialogs = @([System.IO.File]::ReadAllLines(`$script:__e2eDismissLog, [System.Text.Encoding]::UTF8))
            }
        } catch {}
        if (-not `$script:__e2eTimedOut) {
            try {
                `$script:__e2eOut | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath `$script:__e2eJsonOut -Encoding UTF8
            } catch {}
        }
        if (-not `$$($KeepWindowAliveForTest.IsPresent)) {
            try { foreach (`$ow in @(`$window.OwnedWindows)) { `$ow.Close() } } catch {}
            try { `$window.Close() } catch {}
        }
    }
})

try {
    [void]`$window.ShowDialog()
} finally {
    try {
        if (`$script:__e2eStopFlag) { Set-Content -LiteralPath `$script:__e2eStopFlag -Value '1' -Encoding UTF8 }
        if (`$script:__e2ePs -and `$script:__e2eAsync) {
            if (`$script:__e2eAsync.AsyncWaitHandle.WaitOne(2000)) {
                `$null = `$script:__e2ePs.EndInvoke(`$script:__e2eAsync)
            } else {
                try { `$script:__e2ePs.Stop() } catch {}
            }
            `$script:__e2ePs.Dispose()
            `$script:__e2eRs.Dispose()
        }
    } catch {}
}
"@

    # Replace the last ShowDialog() match
    $lastMatch = $showMatches[$showMatches.Count - 1]
    $instrumented = $raw.Substring(0, $lastMatch.Index) + $injection + $raw.Substring($lastMatch.Index + $lastMatch.Length)

    # Also ensure $PSScriptRoot-like relative paths resolve from the real repo directory if needed by passing RepoRoot env var
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($harnessPs1, $instrumented, $utf8Bom)

    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $procTimeout = ($TimeoutSec + 20) * 1000
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + $harnessPs1 + '"'
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $effectiveRoot

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        [void]$proc.Start()
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($procTimeout)) {
            try { $proc.Kill() } catch {}
            throw "Studio live harness subprocess timed out after ${procTimeout}ms"
        }
        $proc.WaitForExit()
        $stdOut = $outTask.GetAwaiter().GetResult()
        $stdErr = $errTask.GetAwaiter().GetResult()

        if (-not (Test-Path -LiteralPath $jsonOut)) {
            throw "Studio live harness did not emit result JSON. ExitCode=$($proc.ExitCode). StdErr=$stdErr StdOut=$stdOut"
        }

        $parsed = Get-Content -LiteralPath $jsonOut -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $parsed.HarnessOk) {
            throw "Studio live test failed: $($parsed.Error)"
        }
        return [PSCustomObject]@{
            ExitCode = $proc.ExitCode
            StdOut   = $stdOut
            StdErr   = $stdErr
            Data     = $parsed.Data
        }
    } finally {
        try { $proc.Dispose() } catch {}
        Remove-E2EWorkspace -Path $ws
    }
}

function Initialize-E2ECompression {
    [CmdletBinding()]
    param()
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
}

function Get-R4ForbiddenPatterns {
    [CmdletBinding()]
    param()
    # Constructed exclusively at runtime from Base64 so zero literal tokens exist in test files.
    $b64List = @(
        'UFNFQlVJTERFUg==',
        'cHMyZXhl',
        'd2luLXBzMmV4ZQ==',
        'UFMyRVhF',
        'S0lZQVM=',
        'ZGF2cmFuxLHFnyBrYXLFn8SxbGHFn3TEsXJtYXPEsQ==',
        'ZGF2cmFuaXMga2Fyc2lsYXN0aXJtYXNp',
        'Q09NUEFSSVNPTiBNQVRSSVg=',
        'Q09NUEFSSVNPTiBUQUJMRQ==',
        'RkVBVFVSRSBDT01QQVJJU09O',
        'Q09NUEVUSVRPUiBDT01QQVJJU09O',
        'VE9PTCBDT01QQVJJU09O',
        'QUxURVJOQVRJVkUgQ09NUEFSSVNPTg==',
        'Q09NUEFSSVNPTiBBTkQgSU1QUk9WRU1FTlQgUExBTg=='
    )
    $patterns = New-Object System.Collections.Generic.List[string]
    foreach ($b in $b64List) {
        $patterns.Add([System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b)))
    }
    return $patterns.ToArray()
}

$script:__e2eTrCulture = [System.Globalization.CultureInfo]::GetCultureInfo('tr-TR')

function Test-R4PatternHit {
    [CmdletBinding()]
    param(
        [AllowEmptyString()][string]$Text,
        [Parameter(Mandatory)][string]$Token
    )
    if ([string]::IsNullOrEmpty($Text) -or [string]::IsNullOrEmpty($Token)) {
        return $false
    }
    return (
        ($Text.IndexOf($Token, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) -or
        ($Text.IndexOf($Token, [System.StringComparison]::CurrentCultureIgnoreCase) -ge 0) -or
        ($script:__e2eTrCulture.CompareInfo.IndexOf($Text, $Token, [System.Globalization.CompareOptions]::IgnoreCase) -ge 0)
    )
}

function Test-Utf8Bom {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath
    )
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return $false }
    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        if ($fs.Length -lt 3) { return $false }
        $buf = New-Object byte[] 3
        $read = $fs.Read($buf, 0, 3)
        if ($read -lt 3) { return $false }
        return ($buf[0] -eq 0xEF -and $buf[1] -eq 0xBB -and $buf[2] -eq 0xBF)
    } finally {
        $fs.Dispose()
    }
}

function Get-RepoGitHubUrls {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Text
    )
    $rxOpts = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    $urlMatches = [regex]::Matches($Text, 'https?://github\.com/[^\s)"''<>`]+', $rxOpts)
    $all = New-Object System.Collections.Generic.List[string]
    $disallowed = New-Object System.Collections.Generic.List[string]
    $allowPattern = '^https?://github\.com/mtahiryilmazz/(PwX-Studio|pwxe)(/|$|\.git|#)'
    foreach ($m in $urlMatches) {
        $u = $m.Value
        $all.Add($u)
        if (-not [regex]::IsMatch($u, $allowPattern, $rxOpts)) {
            $disallowed.Add($u)
        }
    }
    return [PSCustomObject]@{
        All        = $all.ToArray()
        Disallowed = $disallowed.ToArray()
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message = 'Assertion failed')
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Actual, $Expected, [string]$Message = '')
    if ($Actual -ne $Expected) {
        $prefix = if ($Message) { "$Message. " } else { '' }
        throw "${prefix}Expected: '$Expected', Actual: '$Actual'"
    }
}

function Assert-Match {
    param([string]$InputString, [string]$Pattern, [string]$Message = '')
    if ($InputString -notmatch $Pattern) {
        $prefix = if ($Message) { "$Message. " } else { '' }
        throw "${prefix}Pattern '$Pattern' did not match input."
    }
}

function Assert-NotMatch {
    param([string]$InputString, [string]$Pattern, [string]$Message = '')
    if ($InputString -match $Pattern) {
        $prefix = if ($Message) { "$Message. " } else { '' }
        throw "${prefix}Forbidden pattern '$Pattern' matched input."
    }
}

function ConvertFrom-E2EMarkedJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StdOut,
        [string]$Marker = '__PWX_JSON__'
    )
    foreach ($line in ($StdOut -split "`r?`n")) {
        if ($line.StartsWith($Marker)) {
            return ($line.Substring($Marker.Length) | ConvertFrom-Json)
        }
    }
    throw "Marked JSON line '$Marker' not found in output: $StdOut"
}

Export-ModuleMember -Function @(
    'Resolve-PwXStudioArtifacts',
    'New-E2EWorkspace',
    'Remove-E2EWorkspace',
    'New-E2ETestCertificate',
    'Export-E2ETestPfx',
    'Export-E2ETestCer',
    'Remove-E2ETestCertificate',
    'ConvertTo-E2EArgString',
    'Invoke-E2EGuiExe',
    'Invoke-PS51Script',
    'Invoke-PS7Script',
    'Backup-PwXLocalAppDataState',
    'Restore-PwXLocalAppDataState',
    'Invoke-PwXStudioLiveTest',
    'Initialize-E2ECompression',
    'Get-R4ForbiddenPatterns',
    'Test-R4PatternHit',
    'Test-Utf8Bom',
    'Get-RepoGitHubUrls',
    'ConvertFrom-E2EMarkedJson',
    'Assert-True',
    'Assert-Equal',
    'Assert-Match',
    'Assert-NotMatch'
)
