#requires -Version 5.1
<#
    CleanerSouGouIME force uninstaller.

    Tries the official Sogou uninstaller first (if present), then removes any
    remaining files, services, registry keys, shortcuts and IME registration.
    This is a fallback for installations where the official Uninstall.exe was
    removed or is broken by aggressive cleanup.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = '',
    [switch]$RemoveUserData,
    [switch]$ForceRemoveDir,
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
$script:LogPath = Join-Path $env:TEMP 'CleanerSouGouIME-uninstall.log'
# Actual uninstall should start a fresh log; DryRun tests keep appending.
if (-not $DryRun -and (Test-Path -LiteralPath $script:LogPath)) {
    Remove-Item -LiteralPath $script:LogPath -Force -ErrorAction SilentlyContinue
}
$script:ErrorCount = 0
$script:NeedsReboot = $false
$script:NativeReady = $false

function Write-Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    if (-not $DryRun) {
        try { Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
    }
}

function Initialize-Native {
    if ($script:NativeReady) { return }
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CleanerUninstallNative {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool MoveFileEx(string lpExistingFileName, string lpNewFileName, int dwFlags);
}
"@ -ErrorAction Stop
        $script:NativeReady = $true
    } catch { $script:NativeReady = $false }
}

function Add-PendingDelete([string]$Path) {
    if ($DryRun) { Write-Log "DRY pending delete: $Path"; return $true }
    $sub = $null
    try {
        $sub = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager', $true)
        if (-not $sub) { throw 'Cannot open Session Manager registry key.' }
        $existing = $sub.GetValue('PendingFileRenameOperations', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $list = New-Object System.Collections.Generic.List[string]
        if ($existing) {
            foreach ($s in @($existing)) { $list.Add([string]$s) }
        }
        $list.Add('\??\' + $Path)
        $list.Add('')
        $sub.SetValue('PendingFileRenameOperations', [string[]]$list.ToArray(), [Microsoft.Win32.RegistryValueKind]::MultiString)
        $script:NeedsReboot = $true
        Write-Log "pending delete on reboot: $Path"
        return $true
    } catch {
        Write-Log "WARN pending delete failed: $Path : $($_.Exception.Message)"
        return $false
    } finally {
        if ($sub) { $sub.Dispose() }
    }
}

function Schedule-Delete([string]$Path) {
    if ($DryRun) { Write-Log "DRY schedule delete: $Path"; return $true }
    Initialize-Native
    if ($script:NativeReady) {
        try {
            if ([CleanerUninstallNative]::MoveFileEx($Path, $null, 0x4)) {
                $script:NeedsReboot = $true
                Write-Log "scheduled delete on reboot: $Path"
                return $true
            }
        } catch { }
    }
    return (Add-PendingDelete $Path)
}

function Take-Ownership([string]$Path) {
    if ($DryRun) { return }
    try { & takeown.exe /F "$Path" /A 2>$null | Out-Null } catch { }
    try { & icacls.exe "$Path" /grant "*S-1-5-32-544:F" 2>$null | Out-Null } catch { }
    try { (Get-Item -LiteralPath $Path -Force).Attributes = [System.IO.FileAttributes]::Normal } catch { }
}

function Take-OwnershipTree([string]$Path) {
    if ($DryRun) { return }
    try { & takeown.exe /F "$Path" /R /A /D Y 2>$null | Out-Null } catch { }
    try { & icacls.exe "$Path" /grant "*S-1-5-32-544:F" /T /C 2>$null | Out-Null } catch { }
}

function Remove-File([string]$Path) {
    if ($DryRun) { if (Test-Path -LiteralPath $Path) { Write-Log "DRY remove file: $Path" }; return $true }
    if (-not (Test-Path -LiteralPath $Path)) { return $true }
    for ($i = 1; $i -le 2; $i++) {
        try {
            Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
            Write-Log "removed: $Path"
            return $true
        } catch {
            Start-Sleep -Milliseconds 150
        }
    }
    Take-Ownership $Path
    for ($i = 1; $i -le 3; $i++) {
        try {
            Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
            Write-Log "removed after takeown: $Path"
            return $true
        } catch {
            Start-Sleep -Milliseconds 300
        }
    }
    if (-not (Schedule-Delete $Path)) {
        $script:ErrorCount++
        Write-Log "ERROR remove: $Path"
    }
    return $false
}

function Remove-Tree([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    if ($DryRun) { if (Test-Path -LiteralPath $Path) { Write-Log "DRY remove tree: $Path" }; return }
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }
    if (-not $item.PSIsContainer) { [void](Remove-File $Path); return }

    $hadLocked = $false
    Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending | ForEach-Object {
            if (-not (Remove-File $_.FullName)) { $hadLocked = $true }
        }
    Get-ChildItem -LiteralPath $Path -Recurse -Force -Directory -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending | ForEach-Object {
            try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop }
            catch {
                $hadLocked = $true
                [void](Schedule-Delete $_.FullName)
            }
        }
    try {
        Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
        Write-Log "removed: $Path"
    } catch {
        if ($hadLocked) {
            [void](Schedule-Delete $Path)
            return
        }
        Take-OwnershipTree $Path
        try {
            Remove-Item -LiteralPath $Path -Force -Recurse -ErrorAction Stop
            Write-Log "removed after takeown: $Path"
        } catch {
            [void](Schedule-Delete $Path)
        }
    }
}

function Remove-RegKey([string]$Path) {
    if ($DryRun) { if (Test-Path -LiteralPath $Path) { Write-Log "DRY remove registry: $Path" }; return }
    if (Test-Path -LiteralPath $Path) {
        try {
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            Write-Log "removed registry: $Path"
        } catch {
            $regPath = $Path -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\'
            & reg.exe delete "$regPath" /f 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Log "removed registry (reg.exe): $Path"
            } else {
                $script:ErrorCount++
                Write-Log "ERROR registry: $Path : $($_.Exception.Message)"
            }
        }
    }
}

function Remove-RegValue([string]$Path, [string]$Name) {
    if ($DryRun) { Write-Log "DRY remove value: $Path\$Name"; return }
    if (-not (Test-Path -LiteralPath $Path)) { return }
    try {
        Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue
        Write-Log "removed value: $Path\$Name"
    } catch { }
}

function Get-SogouInstallDirFromRegistry {
    foreach ($view in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
        $base = $null; $sub = $null
        try {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $view)
            $sub = $base.OpenSubKey('Software\SogouInput')
            if ($sub) {
                $val = [string]$sub.GetValue('', '')
                if (-not [string]::IsNullOrWhiteSpace($val)) { return $val.Trim() }
            }
        } catch { } finally {
            if ($sub) { $sub.Dispose() }
            if ($base) { $base.Dispose() }
        }
    }
    return ''
}

function Test-IsDangerousDir([string]$Dir) {
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $true }
    $trimmed = $Dir.Trim().Trim('"')
    # Reject UNC shares (\\server\share), device/volume paths (\\?\..., \\.\...),
    # drive-relative bare letters (C:), and forward-slash network paths before
    # calling GetFullPath (which would resolve bare "C:" to the working directory).
    if ($trimmed.StartsWith('\\') -or $trimmed.StartsWith('//')) { return $true }
    if ($trimmed -match '^[A-Za-z]:\\?$') { return $true }

    $full = ''
    try { $full = [System.IO.Path]::GetFullPath($trimmed) } catch { return $true }
    if ($full.StartsWith('\\') -or $full.StartsWith('//')) { return $true }

    $norm = $full.TrimEnd('\')
    # Only allow a standard local drive-letter subdirectory (e.g. C:\Program Files\SogouInput).
    # This rejects drive roots (C:\ / C:), non-drive volume roots, and relative paths.
    if ($norm -notmatch '^[A-Za-z]:\\.+') { return $true }

    try {
        $root = [System.IO.Path]::GetPathRoot($full).TrimEnd('\')
        if ($norm.Equals($root, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    } catch { return $true }

    # Refuse reparse points (symlinks / junctions / mounted volume roots).
    try {
        if (Test-Path -LiteralPath $norm) {
            $item = Get-Item -LiteralPath $norm -Force -ErrorAction SilentlyContinue
            if ($item -and (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) {
                return $true
            }
        }
    } catch { return $true }

    $blocked = New-Object System.Collections.Generic.List[string]
    foreach ($cand in @(
        $env:WINDIR,
        (Join-Path $env:WINDIR 'System32'),
        (Join-Path $env:WINDIR 'SysWOW64'),
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)},
        $env:ProgramData,
        $env:USERPROFILE,
        (Split-Path -Parent $env:USERPROFILE),
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('MyDocuments'),
        (Join-Path $env:USERPROFILE 'Downloads'),
        $env:APPDATA,
        $env:LOCALAPPDATA,
        $env:TEMP,
        $env:TMP
    )) {
        if (-not [string]::IsNullOrWhiteSpace($cand)) {
            try { $blocked.Add([System.IO.Path]::GetFullPath($cand).TrimEnd('\')) } catch { }
        }
    }
    foreach ($b in $blocked) {
        if ($norm.Equals($b, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Test-HasSogouSignatureFiles([string]$Dir) {
    if ([string]::IsNullOrWhiteSpace($Dir) -or -not (Test-Path -LiteralPath $Dir)) { return $false }
    foreach ($rel in @(
        'SogouExe\SogouExe.exe',
        'SogouExe\SogouSvc.exe',
        'CleanerSouGouIME.json',
        'CleanerSouGouIME.ini',
        'Components\SogouComMgr.exe'
    )) {
        if (Test-Path -LiteralPath (Join-Path $Dir $rel)) { return $true }
    }
    $hasVerCore = $false
    Get-ChildItem -LiteralPath $Dir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Name -match '^\d+(\.\d+){1,3}$') {
            foreach ($f in @('Resource.dll', 'ImeFunc.dll', 'SGTool.exe', 'Uninstall\Uninstall.exe')) {
                if (Test-Path -LiteralPath (Join-Path $_.FullName $f)) { $hasVerCore = $true }
            }
        }
    }
    return $hasVerCore
}

function Get-ProcessExePath {
    param($Process)
    try {
        if (-not [string]::IsNullOrWhiteSpace($Process.Path)) { return $Process.Path }
    } catch { }
    try {
        $cim = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$($Process.Id)" -ErrorAction SilentlyContinue
        if ($cim -and -not [string]::IsNullOrWhiteSpace($cim.ExecutablePath)) { return $cim.ExecutablePath }
    } catch { }
    return $null
}

function Test-IsSogouProcess {
    param($Process)
    $exePath = Get-ProcessExePath $Process
    if (-not [string]::IsNullOrWhiteSpace($exePath)) {
        try {
            $normExe = [System.IO.Path]::GetFullPath($exePath)
            if (-not [string]::IsNullOrWhiteSpace($InstallDir) -and
                $normExe.StartsWith($InstallDir + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
            if ($normExe -match '(?i)\\SogouInput\\') { return $true }
        } catch { }
        return $false
    }
    return ($Process.ProcessName -match '(?i)^(Sogou|SGTool|SGMyInput|SGSmartAssistant|SGBizLauncher|SGWebRender|SGDownload|SGKaomoji|SGPicFace|sgfeedbackhelper|PinyinUp|userNetSchedule|isgpet)')
}

function Stop-Sogou {
    if ($DryRun) { Write-Log 'DRY stop Sogou service/processes'; return }
    $names = @(
        'SogouCloud', 'SGTool', 'SGMyInput', 'SogouImeBroker', 'SOGOUSmartAssistant',
        'SogouPY', 'SogouExe', 'SogouSvc', 'SGDownload', 'PinyinUp', 'SGBizLauncher',
        'SGWebRender', 'screencapture', 'SGKaomoji', 'userNetSchedule', 'SogouComMgr',
        'SogouImeRepair', 'crashrpt', 'sgfeedbackhelper', 'launcher_server',
        'biz_helper', 'biz_notify', 'pdfsdk', 'game_center', 'isgpet',
        'SystemBeautify', 'IChat'
    )
    for ($round = 1; $round -le 3; $round++) {
        $found = $false
        foreach ($name in $names) {
            Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
                if (-not (Test-IsSogouProcess $_)) {
                    Write-Log "SKIP unrelated process: $($_.ProcessName) ($($_.Id))"
                    return
                }
                $found = $true
                try {
                    Stop-Process -Id $_.Id -Force -ErrorAction Stop
                } catch {
                    try { & taskkill.exe /F /PID $_.Id 2>$null | Out-Null } catch { }
                }
            }
        }
        if (-not $found) { break }
        Start-Sleep -Milliseconds 500
    }
    & sc.exe stop SogouSvc 2>$null | Out-Null
    Start-Sleep -Milliseconds 500
    & sc.exe delete SogouSvc 2>$null | Out-Null
}

# Resolve install directory from parameter or registry (never blindly delete $PSScriptRoot).
$InstallDir = $InstallDir.Trim().Trim('"')
if ([string]::IsNullOrWhiteSpace($InstallDir)) {
    $InstallDir = Get-SogouInstallDirFromRegistry
}
if ([string]::IsNullOrWhiteSpace($InstallDir) -and -not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    if (-not (Test-IsDangerousDir $PSScriptRoot) -and (Test-HasSogouSignatureFiles $PSScriptRoot)) {
        $InstallDir = $PSScriptRoot
    }
}

$canDeleteInstallDir = $false
if (-not [string]::IsNullOrWhiteSpace($InstallDir)) {
    if (Test-IsDangerousDir $InstallDir) {
        Write-Log "Refusing unsafe install directory: $InstallDir"
        exit 3
    }
    try {
        $InstallDir = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
    } catch {
        Write-Log "Refusing invalid install directory: $InstallDir"
        exit 3
    }
    if (Test-IsDangerousDir $InstallDir) {
        Write-Log "Refusing unsafe install directory: $InstallDir"
        exit 3
    }
    if (Test-Path -LiteralPath $InstallDir) {
        if ($ForceRemoveDir -or (Test-HasSogouSignatureFiles $InstallDir)) {
            $canDeleteInstallDir = $true
        } else {
            Write-Log "REFUSED directory deletion: $InstallDir does not contain SogouInput/CleanerSouGouIME marker files (pass -ForceRemoveDir to override)."
            exit 3
        }
    }
}

Write-Log "CleanerSouGouIME uninstall starting. InstallDir=$InstallDir DryRun=$DryRun"

# Discover version subdirectories before deleting InstallDir so firewall cleanup
# and official Uninstall.exe lookup work for any Sogou 16.x version.
$versionDirs = New-Object System.Collections.Generic.List[string]
$official = ''
if (-not [string]::IsNullOrWhiteSpace($InstallDir) -and (Test-Path -LiteralPath $InstallDir)) {
    Get-ChildItem -LiteralPath $InstallDir -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+(\.\d+){1,3}$' } |
        Sort-Object -Property @{ Expression = { try { [version]$_.Name } catch { [version]'0.0.0.0' } }; Descending = $true } |
        ForEach-Object {
            $versionDirs.Add($_.Name)
            if ([string]::IsNullOrEmpty($official)) {
                $cand = Join-Path $_.FullName 'Uninstall\Uninstall.exe'
                if (Test-Path -LiteralPath $cand) { $official = $cand }
            }
        }
}
if ($versionDirs.Count -eq 0) { $versionDirs.Add('16.11.0.6387') }

Stop-Sogou

# Prefer the official uninstaller so IME/TSF registration is removed properly.
if (-not [string]::IsNullOrEmpty($official) -and (Test-Path -LiteralPath $official)) {
    Write-Log "official uninstaller present: $official"
    if ($DryRun) {
        Write-Log 'DRY run official uninstaller'
    } else {
        try {
            $p = Start-Process -FilePath $official -ArgumentList '/S' -PassThru -ErrorAction Stop
            if (-not $p.WaitForExit(120000)) {
                Write-Log 'official uninstaller timed out; killing it'
                try { $p.Kill() } catch { }
            } else {
                Write-Log "official uninstaller exit code: $($p.ExitCode)"
            }
        } catch {
            Write-Log "official uninstaller failed: $($_.Exception.Message)"
        }
    }
} else {
    Write-Log 'official uninstaller not found; using force cleanup.'
}

Stop-Sogou
if ($canDeleteInstallDir) {
    Remove-Tree $InstallDir
} else {
    Write-Log 'no verified install directory to delete; cleaning remaining system entries.'
}

# Application registry (both 32/64-bit views).
$keys = @(
    'HKLM:\Software\SogouInput',
    'HKLM:\Software\WOW6432Node\SogouInput',
    'HKLM:\Software\SogouComponents',
    'HKLM:\Software\WOW6432Node\SogouComponents',
    'HKLM:\Software\SogouExtension',
    'HKLM:\Software\WOW6432Node\SogouExtension',
    'HKCU:\Software\SogouInput',
    'HKCU:\Software\SogouInput.ppup',
    'HKCU:\Software\SogouInput.store.user',
    'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input'
)
foreach ($k in $keys) { Remove-RegKey $k }

# TSF text-service registration (SogouTSF.ime). These keys are not under
# SogouInput, so the force cleanup must remove them explicitly.
$tsfGuid = '{E7EA138E-69F8-11D7-A6EA-00065B844310}'
foreach ($k in @(
    "HKLM:\SOFTWARE\Microsoft\CTF\TIP\$tsfGuid",
    "HKLM:\SOFTWARE\Classes\CLSID\$tsfGuid",
    "HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\$tsfGuid",
    "HKLM:\SOFTWARE\WOW6432Node\Classes\CLSID\$tsfGuid"
)) { Remove-RegKey $k }

# Known Sogou shell-extension CLSIDs (biz_center context menu / notify icon).
foreach ($guid in @(
    '{1BB732FA-391B-4648-BC00-8AECA408C065}',
    '{7BCE96FA-77AF-4288-9E16-2388A50EC807}',
    '{85212cfd-77ed-4add-8e24-a0a39e3dbfc3}'
)) {
    Remove-RegKey "HKLM:\SOFTWARE\Classes\CLSID\$guid"
    Remove-RegKey "HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\$guid"
}

# IME keyboard layouts that point at SogouPY.ime / SogouTSF.
$kl = 'HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layouts'
$sogouLayoutIds = @()
Get-ChildItem -LiteralPath $kl -ErrorAction SilentlyContinue | ForEach-Object {
    $ime = (Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue).'Ime File'
    if ($ime -and $ime -match 'Sogou') {
        $sogouLayoutIds += $_.PSChildName
        Remove-RegKey $_.PSPath
    }
}
# Remove stale preload/substitute entries for the deleted layout IDs.
foreach ($id in $sogouLayoutIds) {
    foreach ($preload in @(
        'HKCU:\Keyboard Layout\Preload',
        'HKCU:\Keyboard Layout\Substitutes',
        'HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layout\Preload',
        'HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layout\Substitutes'
    )) {
        if (-not (Test-Path -LiteralPath $preload)) { continue }
        try {
            $props = Get-ItemProperty -LiteralPath $preload -ErrorAction Stop
            $props.PSObject.Properties | Where-Object { $_.Value -eq $id } | ForEach-Object {
                Remove-RegValue $preload $_.Name
            }
        } catch { }
    }
}

# IME binaries copied to System32/SysWOW64 by the official installer.
foreach ($dir in @($env:WINDIR + '\System32', $env:WINDIR + '\SysWOW64')) {
    foreach ($f in @('SogouPY.ime', 'SogouPY64.ime', 'SogouTSF.ime', 'SogouTSF64.ime', 'SogouTSF.dll', 'SogouTSF64.dll', 'SogouImeBroker.exe')) {
        [void](Remove-File (Join-Path $dir $f))
    }
}

# Run values / shortcuts.
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
foreach ($v in @('SogouPyPreloader', 'SogouCloud', 'ImeGuardCom', 'SgImeGuard', 'OlympicExpress')) {
    Remove-RegValue $run $v
}
$desktop = [Environment]::GetFolderPath('Desktop')
foreach ($n in @('搜狗皮肤盒子.lnk', '搜狗输入法修复器.lnk')) {
    [void](Remove-File (Join-Path $desktop $n))
}
foreach ($start in @(
    (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\搜狗输入法'),
    (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\搜狗输入法')
)) { Remove-Tree $start }

# Firewall rules tied to the install directory or created by CleanerSouGouIME.
if ($DryRun) {
    Write-Log 'DRY remove Sogou/CleanerSouGouIME firewall rules'
} else {
    $fwRemoved = $false
    try {
        Get-NetFirewallRule -Group 'CleanerSouGouIME' -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
        if (-not [string]::IsNullOrWhiteSpace($InstallDir)) {
            Get-NetFirewallRule -ErrorAction Stop | ForEach-Object {
                $ruleObj = $_
                $app = Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $ruleObj -ErrorAction SilentlyContinue
                if ($app -and $app.Program -and $app.Program.StartsWith($InstallDir + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                    Remove-NetFirewallRule -Name $ruleObj.Name -ErrorAction SilentlyContinue
                    $fwRemoved = $true
                }
            }
        }
    } catch { }

    if (-not $fwRemoved -and -not [string]::IsNullOrWhiteSpace($InstallDir)) {
        $dirs = New-Object System.Collections.Generic.List[string]
        $dirs.Add($InstallDir)
        foreach ($v in $versionDirs) { $dirs.Add((Join-Path $InstallDir $v)) }
        $dirs.Add((Join-Path $InstallDir 'SogouExe'))
        $dirs.Add((Join-Path $InstallDir 'Components'))

        foreach ($d in $dirs) {
            foreach ($exe in @('SGTool.exe', 'SogouCloud.exe', 'PinyinUp.exe', 'SGDownload.exe', 'SogouComMgr.exe', 'userNetSchedule.exe', 'SGWebRender.exe', 'SGMyInput.exe', 'SGBizLauncher.exe')) {
                & netsh.exe advfirewall firewall delete rule name=all program="$d\$exe" 2>$null | Out-Null
            }
        }
    }
    foreach ($rule in @(
        'CleanerSouGouIME Block SGTool.exe',
        'CleanerSouGouIME Block SogouImeBroker.exe',
        'CleanerSouGouIME Block SogouExe.exe',
        'CleanerSouGouIME Block SogouSvc.exe',
        'CleanerSouGouIME Block SogouComMgr.exe',
        'CleanerSouGouIME Block SogouCloud.exe',
        'CleanerSouGouIME Block PinyinUp.exe',
        'CleanerSouGouIME Block SGDownload.exe'
    )) {
        & netsh.exe advfirewall firewall delete rule name="$rule" 2>$null | Out-Null
    }
}

if ($RemoveUserData) {
    foreach ($p in @(
        (Join-Path $env:APPDATA 'SogouInput'),
        (Join-Path $env:LOCALAPPDATA 'SogouInput'),
        (Join-Path $env:ProgramData 'SogouInput')
    )) { Remove-Tree $p }
} else {
    Write-Log 'user dictionaries/settings kept (pass -RemoveUserData to delete them).'
}

if ($script:NeedsReboot) { Write-Log 'Some files were scheduled for deletion on reboot. Please reboot.' }
if ($script:ErrorCount -gt 0) {
    Write-Log "Uninstall finished with $($script:ErrorCount) error(s)."
    exit 2
}
Write-Log 'Uninstall finished successfully.'
exit 0
