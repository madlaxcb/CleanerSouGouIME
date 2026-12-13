#requires -Version 5.1
<#
    CleanerSouGouIME post-install cleaner.

    This script is invoked by the CleanerSouGouIME installer after the official
    Sogou Pinyin installer has completed. It removes optional modules, disables
    background/promotion surfaces, and applies conservative clean defaults.

    It never patches Sogou binaries. It only deletes optional files, removes
    integration points, and writes configuration values.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InstallDir,
    [Parameter(Mandatory = $true)][string]$OptionsFile,
    [string]$ModulesFile = '',
    [string]$ComponentsFile = '',
    [switch]$DryRun,
    [switch]$SkipSystem
)

$ErrorActionPreference = 'Continue'
$script:ScriptDir = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($script:ScriptDir)) {
    $script:ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
if ([string]::IsNullOrWhiteSpace($ModulesFile)) { $ModulesFile = Join-Path $script:ScriptDir 'config\modules.json' }
if ([string]::IsNullOrWhiteSpace($ComponentsFile)) { $ComponentsFile = Join-Path $script:ScriptDir 'config\components.json' }
$script:ErrorCount = 0
$script:Options = @{}
$script:NeedsReboot = $false
$script:NativeFileReady = $false
$script:VersionDirs = @()
$script:PrimaryVersionDir = '16.11.0.6387'

$InstallDir = $InstallDir.Trim().Trim('"')
try {
    $InstallDir = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
} catch {
    Write-Host "[ERROR] Invalid InstallDir: $InstallDir : $($_.Exception.Message)"
    exit 3
}
$script:LogPath = Join-Path $InstallDir 'CleanerSouGouIME.log'

function Write-Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    if (-not $DryRun) {
        try { Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
    }
}

function Read-Options {
    if (-not (Test-Path -LiteralPath $OptionsFile)) {
        Write-Log "Options file not found: $OptionsFile (using defaults)"
        return
    }
    Get-Content -LiteralPath $OptionsFile -Encoding UTF8 | ForEach-Object {
        $trimmed = $_.Trim()
        if ([string]::IsNullOrEmpty($trimmed)) { return }
        if ($trimmed.StartsWith('[') -or $trimmed.StartsWith(';') -or $trimmed.StartsWith('#')) { return }
        if ($trimmed -match '^([^=]+?)\s*=\s*(.*)$') {
            $script:Options[$matches[1].Trim()] = $matches[2].Trim()
        }
    }
}

function Get-Opt {
    param([string]$Key, [bool]$Default = $false)
    if ($script:Options.ContainsKey($Key)) { return ($script:Options[$Key] -eq '1') }
    return $Default
}

function Resolve-VersionDirs {
    $found = New-Object System.Collections.Generic.List[object]
    if (Test-Path -LiteralPath $InstallDir) {
        Get-ChildItem -LiteralPath $InstallDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -match '^\d+(\.\d+){1,3}$') {
                $verObj = $null
                try { $verObj = [version]$_.Name } catch { $verObj = [version]'0.0.0.0' }
                $hasCore = (Test-Path -LiteralPath (Join-Path $_.FullName 'Resource.dll')) -or
                           (Test-Path -LiteralPath (Join-Path $_.FullName 'ImeFunc.dll')) -or
                           (Test-Path -LiteralPath (Join-Path $_.FullName 'SGTool.exe'))
                $found.Add([PSCustomObject]@{
                    Name    = $_.Name
                    Version = $verObj
                    HasCore = $hasCore
                })
            }
        }
    }

    if ($found.Count -gt 0) {
        $sorted = @($found | Sort-Object -Property @{ Expression = { $_.HasCore }; Descending = $true }, @{ Expression = { $_.Version }; Descending = $true })
        $script:VersionDirs = @($sorted | ForEach-Object { $_.Name })
        $script:PrimaryVersionDir = $script:VersionDirs[0]
        Write-Log "detected version dir(s): $($script:VersionDirs -join ', ') (primary=$($script:PrimaryVersionDir))"
        return
    }

    if (-not $SkipSystem) {
        foreach ($view in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
            $base = $null; $sub = $null
            try {
                $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $view)
                $sub = $base.OpenSubKey('Software\SogouInput')
                if ($sub) {
                    $regVer = [string]$sub.GetValue('Version', '')
                    if (-not [string]::IsNullOrWhiteSpace($regVer)) {
                        $script:VersionDirs = @($regVer.Trim())
                        $script:PrimaryVersionDir = $regVer.Trim()
                        Write-Log "using version from registry: $($script:PrimaryVersionDir)"
                        return
                    }
                }
            } catch { } finally {
                if ($sub) { $sub.Dispose() }
                if ($base) { $base.Dispose() }
            }
        }
    }

    $script:VersionDirs = @('16.11.0.6387')
    $script:PrimaryVersionDir = '16.11.0.6387'
    Write-Log "no version subdir found; falling back to $($script:PrimaryVersionDir)"
}

function Initialize-NativeFile {
    if ($script:NativeFileReady) { return }
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CleanerNativeFile {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool MoveFileEx(string lpExistingFileName, string lpNewFileName, int dwFlags);
}
"@ -ErrorAction Stop
        $script:NativeFileReady = $true
    } catch {
        $script:NativeFileReady = $false
    }
}

function Add-PendingDelete {
    param([string]$Path)
    if ($DryRun -or $SkipSystem) {
        Write-Log "SKIP pending delete on reboot: $Path"
        return $false
    }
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

function Schedule-DeleteOnReboot {
    param([string]$Path)
    if ($DryRun -or $SkipSystem) {
        Write-Log "SKIP schedule delete on reboot: $Path"
        return $false
    }
    Initialize-NativeFile
    if ($script:NativeFileReady) {
        try {
            if ([CleanerNativeFile]::MoveFileEx($Path, $null, 0x4)) {
                $script:NeedsReboot = $true
                Write-Log "scheduled delete on reboot: $Path"
                return $true
            }
        } catch { }
    }
    return (Add-PendingDelete $Path)
}

function Remove-FileWithRetry {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if ($DryRun) {
        if (Test-Path -LiteralPath $Path) { Write-Log "DRY remove: $Path" }
        return $true
    }
    $lastError = $null
    for ($i = 1; $i -le 4; $i++) {
        try {
            Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
            Write-Log "removed: $Path"
            return $true
        } catch {
            $lastError = $_.Exception.Message
            Start-Sleep -Milliseconds 350
        }
    }
    if (Schedule-DeleteOnReboot $Path) { return $true }
    $script:ErrorCount++
    Write-Log "ERROR remove $Path : $lastError"
    return $false
}

function Remove-TreeWithRetry {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    if ($DryRun) { Write-Log "DRY remove: $Path"; return }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }

    if (-not $item.PSIsContainer) {
        [void](Remove-FileWithRetry $Path)
        return
    }

    Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending |
        ForEach-Object { [void](Remove-FileWithRetry $_.FullName) }

    Get-ChildItem -LiteralPath $Path -Recurse -Force -Directory -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending |
        ForEach-Object {
            try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop }
            catch { [void](Schedule-DeleteOnReboot $_.FullName) }
        }

    try {
        Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
        Write-Log "removed: $Path"
    } catch {
        [void](Schedule-DeleteOnReboot $Path)
    }
}

function Remove-PathSafe {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try { $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { return }
    $requiredPrefix = $InstallDir + '\'
    if (-not $full.StartsWith($requiredPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Log "SKIP outside install dir: $full"
        return
    }
    if (-not (Test-Path -LiteralPath $full)) { return }
    if ($DryRun) { Write-Log "DRY remove: $full"; return }
    Remove-TreeWithRetry $full
}

function Remove-KnownPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try { $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { return }
    $allowed = @(
        (Join-Path $env:ProgramData 'SogouInput'),
        (Join-Path $env:APPDATA 'SogouInput'),
        (Join-Path $env:LOCALAPPDATA 'SogouInput')
    )
    $ok = $false
    foreach ($root in $allowed) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        $normRoot = [System.IO.Path]::GetFullPath($root).TrimEnd('\')
        if ($full.Equals($normRoot, [System.StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($normRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            $ok = $true
            break
        }
    }
    if (-not $ok) { Write-Log "SKIP external path: $full"; return }
    if (-not (Test-Path -LiteralPath $full)) { return }
    if ($DryRun) { Write-Log "DRY remove: $full"; return }
    Remove-TreeWithRetry $full
}

function Remove-RelativePattern {
    param([string]$Relative)
    if ([string]::IsNullOrWhiteSpace($Relative)) { return }
    $expandedList = @()
    if ($Relative.Contains('{VERSION}')) {
        foreach ($v in $script:VersionDirs) {
            $expandedList += $Relative.Replace('{VERSION}', $v)
        }
    } else {
        $expandedList += $Relative
    }

    foreach ($rel in $expandedList) {
        $base = Join-Path $InstallDir $rel
        if ($rel -match '[\*\?]') {
            Get-ChildItem -Path $base -Force -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-PathSafe $_.FullName
            }
        } else {
            Remove-PathSafe $base
        }
    }
}

function Remove-RegKeySafe {
    param([string]$Path)
    if ($DryRun -or $SkipSystem) { Write-Log "SKIP registry key: $Path"; return }
    if (Test-Path -LiteralPath $Path) {
        try {
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            Write-Log "removed registry key: $Path"
        } catch {
            $script:ErrorCount++
            Write-Log "ERROR registry key $Path : $($_.Exception.Message)"
        }
    }
}

function Remove-RegValueSafe {
    param([string]$Path, [string]$Name)
    if ($DryRun -or $SkipSystem) { Write-Log "SKIP registry value: $Path\$Name"; return }
    if (Test-Path -LiteralPath $Path) {
        try {
            Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction Stop
            Write-Log "removed registry value: $Path\$Name"
        } catch { }
    }
}

function Set-RegDword {
    param([string]$Path, [string]$Name, [int]$Value)
    if ($DryRun -or $SkipSystem) { Write-Log "SKIP registry set: $Path\$Name=$Value"; return }
    try {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -LiteralPath $Path -Name $Name -PropertyType DWord -Value $Value -Force -ErrorAction Stop | Out-Null
        Write-Log "set registry: $Path\$Name=$Value"
    } catch {
        Write-Log "WARN registry set failed: $Path\$Name : $($_.Exception.Message)"
    }
}

function Remove-Shortcut {
    param([string]$Path)
    if ($DryRun) {
        if (Test-Path -LiteralPath $Path) { Write-Log "DRY remove shortcut: $Path" }
        return
    }
    if (Test-Path -LiteralPath $Path) {
        try {
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            Write-Log "removed shortcut: $Path"
        } catch {
            Write-Log "WARN shortcut remove failed: $Path"
        }
    }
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
            if ($normExe.StartsWith($InstallDir + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
            if ($normExe -match '(?i)\\SogouInput\\') { return $true }
        } catch { }
        return $false
    }
    # If process path cannot be queried, only allow unambiguously Sogou-specific names.
    return ($Process.ProcessName -match '(?i)^(Sogou|SGTool|SGMyInput|SGSmartAssistant|SGBizLauncher|SGWebRender|SGDownload|SGKaomoji|SGPicFace|sgfeedbackhelper|PinyinUp|userNetSchedule|isgpet)')
}

function Stop-SogouProcesses {
    param([string[]]$Names)
    if ($DryRun) {
        foreach ($name in $Names) {
            Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
                if (Test-IsSogouProcess $_) {
                    Write-Log "DRY stop process: $($_.ProcessName) ($($_.Id))"
                }
            }
        }
        return
    }
    for ($round = 1; $round -le 3; $round++) {
        $found = $false
        foreach ($name in $Names) {
            Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
                if (-not (Test-IsSogouProcess $_)) {
                    Write-Log "SKIP unrelated process: $($_.ProcessName) ($($_.Id))"
                    return
                }
                $found = $true
                try {
                    Stop-Process -Id $_.Id -Force -ErrorAction Stop
                    Write-Log "stopped process: $($_.ProcessName) ($($_.Id))"
                } catch {
                    try {
                        & taskkill.exe /F /PID $_.Id 2>$null | Out-Null
                        Write-Log "stopped process (taskkill): $($_.ProcessName) ($($_.Id))"
                    } catch { }
                }
            }
        }
        if (-not $found) { break }
        Start-Sleep -Milliseconds 500
    }
}

function Remove-Components {
    param($Components)
    if (-not $DryRun) {
        Stop-SogouProcesses -Names @($modules.processNames)
    }
    $compDir = Join-Path $InstallDir 'Components'
    if (-not (Test-Path -LiteralPath $compDir)) { return }

    $selected = @{}
    foreach ($c in $Components) {
        if (Get-Opt ('Keep' + $c.key)) { $selected[$c.key] = $true }
    }

    if ($selected.Count -eq 0) {
        $comgr = Join-Path $compDir 'SogouComMgr.exe'
        if ((Test-Path -LiteralPath $comgr) -and -not $DryRun) {
            try {
                Start-Process -FilePath $comgr -ArgumentList '-disableallcom' -Wait -WindowStyle Hidden -ErrorAction SilentlyContinue
                Write-Log 'SogouComMgr: disableallcom'
            } catch { Write-Log 'WARN SogouComMgr disableallcom failed' }
        }

        if (Get-Opt 'NoComponentAutoUpdate' $false) {
            Write-Log 'No optional components selected: removing Components including SogouComMgr to stop auto-download.'
            Remove-PathSafe $compDir
            Remove-RegKeySafe 'HKLM:\Software\SogouComponents'
            Remove-RegKeySafe 'HKLM:\Software\WOW6432Node\SogouComponents'
        } else {
            Write-Log 'No optional components selected: removing component folders, keeping SogouComMgr.'
            Get-ChildItem -LiteralPath $compDir -Force -Directory -ErrorAction SilentlyContinue |
                ForEach-Object { Remove-PathSafe $_.FullName }
        }
        return
    }

    $comgr = Join-Path $compDir 'SogouComMgr.exe'
    if ((Test-Path -LiteralPath $comgr) -and -not $DryRun) {
        try {
            Start-Process -FilePath $comgr -ArgumentList '-disableallcom' -Wait -WindowStyle Hidden -ErrorAction SilentlyContinue
            Write-Log 'SogouComMgr: disableallcom'
        } catch { Write-Log 'WARN SogouComMgr disableallcom failed' }
    }

    foreach ($c in $Components) {
        $keep = $selected.ContainsKey($c.key)
        if ($keep) {
            if ((Test-Path -LiteralPath $comgr) -and -not $DryRun) {
                $uids = New-Object System.Collections.Generic.List[string]
                if ($null -ne $c.uid) { $uids.Add([string]$c.uid) }
                if ($c.PSObject.Properties.Name -contains 'extraUids' -and $c.extraUids) {
                    foreach ($eu in @($c.extraUids)) {
                        $s = [string]$eu
                        if (-not [string]::IsNullOrWhiteSpace($s) -and -not $uids.Contains($s)) { $uids.Add($s) }
                    }
                }
                foreach ($uid in $uids) {
                    try {
                        Start-Process -FilePath $comgr -ArgumentList "-enablecom $uid" -Wait -WindowStyle Hidden -ErrorAction SilentlyContinue
                        Write-Log "SogouComMgr: enablecom $uid ($($c.name))"
                    } catch { Write-Log "WARN SogouComMgr enablecom $uid failed" }
                }
            }
        } else {
            $folders = @($c.folder)
            if ($c.PSObject.Properties.Name -contains 'extraFolders' -and $c.extraFolders) {
                $folders += @($c.extraFolders)
            }
            foreach ($folder in $folders) {
                if ([string]::IsNullOrWhiteSpace($folder)) { continue }
                Remove-PathSafe (Join-Path $compDir $folder)
            }
        }
    }
}

function Remove-FirewallRules {
    if ($SkipSystem -or $DryRun) { Write-Log 'SKIP firewall cleanup'; return }

    $exes = @(
        'SGTool.exe', 'PinyinUp.exe', 'SGDownload.exe', 'SogouCloud.exe',
        'SogouComMgr.exe', 'userNetSchedule.exe', 'SGWebRender.exe',
        'SGMyInput.exe', 'SGBizLauncher.exe'
    )
    $dirs = New-Object System.Collections.Generic.List[string]
    foreach ($v in $script:VersionDirs) { $dirs.Add((Join-Path $InstallDir $v)) }
    $dirs.Add((Join-Path $InstallDir 'SogouExe'))
    $dirs.Add((Join-Path $InstallDir 'Components'))

    $removed = $false
    try {
        Get-NetFirewallRule -ErrorAction Stop | ForEach-Object {
            $rule = $_
            $app = Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $rule -ErrorAction SilentlyContinue
            if ($app -and $app.Program) {
                foreach ($d in $dirs) {
                    if ($app.Program.StartsWith($d + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                        Remove-NetFirewallRule -Name $rule.Name -ErrorAction SilentlyContinue
                        Write-Log "removed firewall rule: $($rule.Name) ($($app.Program))"
                        $removed = $true
                        break
                    }
                }
            }
        }
    } catch {
        Write-Log 'Get-NetFirewallRule unavailable; falling back to netsh.'
    }

    if (-not $removed) {
        foreach ($e in $exes) {
            foreach ($d in $dirs) {
                $p = Join-Path $d $e
                & netsh.exe advfirewall firewall delete rule name=all program="$p" 2>$null | Out-Null
            }
        }
        Write-Log 'netsh firewall cleanup completed'
    }
}

function Block-SogouNetwork {
    if ($SkipSystem -or $DryRun) { Write-Log 'SKIP network block'; return }

    $keepCloud = Get-Opt 'KeepCloud' $false
    $keepUpdate = Get-Opt 'KeepUpdate' $false

    $programs = New-Object System.Collections.Generic.List[string]
    foreach ($v in $script:VersionDirs) {
        $vDir = Join-Path $InstallDir $v
        $programs.Add((Join-Path $vDir 'SGTool.exe'))
        if (-not $keepCloud) {
            $programs.Add((Join-Path $vDir 'SogouCloud.exe'))
        }
        if (-not $keepUpdate) {
            $programs.Add((Join-Path $vDir 'PinyinUp.exe'))
            $programs.Add((Join-Path $vDir 'SGDownload.exe'))
        }
    }
    $programs.Add((Join-Path $InstallDir 'Components\SogouComMgr.exe'))

    $idx = 0
    foreach ($p in $programs) {
        $leaf = Split-Path -Leaf $p
        $rule = if ($script:VersionDirs.Count -gt 1 -and $p -notlike '*\Components\*') {
            $parentVer = Split-Path -Leaf (Split-Path -Parent $p)
            "CleanerSouGouIME Block $leaf ($parentVer)"
        } else {
            "CleanerSouGouIME Block $leaf"
        }
        try {
            Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
            New-NetFirewallRule -DisplayName $rule -Group 'CleanerSouGouIME' -Direction Outbound -Action Block -Program $p -Profile Any -Enabled True -ErrorAction Stop | Out-Null
            Write-Log "network block rule: $rule -> $p"
        } catch {
            try {
                & netsh.exe advfirewall firewall delete rule name="$rule" 2>$null | Out-Null
                & netsh.exe advfirewall firewall add rule name="$rule" dir=out action=block program="$p" enable=yes profile=any 2>$null | Out-Null
                if ($LASTEXITCODE -eq 0) {
                    Write-Log "network block rule (netsh): $rule -> $p"
                } else {
                    Write-Log "WARN network block failed: $rule : $($_.Exception.Message)"
                }
            } catch {
                Write-Log "WARN network block failed: $rule : $($_.Exception.Message)"
            }
        }
        $idx++
    }
}

function Repair-SettingsShortcut {
    if ($DryRun) { return }
    $verDir = Join-Path $InstallDir $script:PrimaryVersionDir
    $sgtool = Join-Path $verDir 'SGTool.exe'
    $myinput = Join-Path $verDir 'SGMyInput.exe'

    # Native property page is SGMyInput.exe -page=confignormal. Use it as the
    # shortcut target directly; the SogouExe wrapper can exit without opening
    # settings when the service is stopped or unavailable.
    $settings = Join-Path $InstallDir 'CleanerSouGouIMESettings.exe'
    if (Test-Path -LiteralPath $myinput) {
        $target = $myinput
        $arguments = '-page=confignormal'
        $description = '搜狗输入法设置'
        $linkName = '设置.lnk'
    } elseif (Test-Path -LiteralPath $settings) {
        $target = $settings
        $arguments = ''
        $description = 'CleanerSouGouIME 纯净设置'
        $linkName = '设置.lnk'
    } elseif (Test-Path -LiteralPath $sgtool) {
        $target = $sgtool
        $arguments = '-line 0 -border --appid=config /m'
        $description = '搜狗输入法管理器'
        $linkName = '输入法管理器.lnk'
    } else {
        return
    }

    $dirs = @(
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\搜狗输入法'),
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\搜狗输入法')
    )
    foreach ($dir in $dirs) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        if ($linkName -eq '输入法管理器.lnk') {
            Remove-Item -LiteralPath (Join-Path $dir '设置.lnk') -Force -ErrorAction SilentlyContinue
        }
        try {
            $ws = New-Object -ComObject WScript.Shell
            $lnk = $ws.CreateShortcut((Join-Path $dir $linkName))
            $lnk.TargetPath = $target
            $lnk.Arguments = $arguments
            $lnk.WorkingDirectory = Split-Path -Parent $target
            $lnk.IconLocation = "$target,0"
            $lnk.Description = $description
            $lnk.Save()
            Write-Log "recreated settings shortcut: $dir\$linkName"
        } catch {
            Write-Log "WARN settings shortcut failed: $dir : $($_.Exception.Message)"
        }
    }
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------
Write-Log "CleanerSouGouIME starting. InstallDir=$InstallDir DryRun=$DryRun SkipSystem=$SkipSystem"
Read-Options

if (-not (Test-Path -LiteralPath $InstallDir)) {
    Write-Log "InstallDir does not exist: $InstallDir"
    exit 3
}

Resolve-VersionDirs

$modules = $null
$components = $null
try { $modules = Get-Content -LiteralPath $ModulesFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Write-Log "ERROR reading modules.json: $($_.Exception.Message)" }
try { $components = Get-Content -LiteralPath $ComponentsFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Write-Log "ERROR reading components.json: $($_.Exception.Message)" }

if ($modules) {
    # Keep the IME keep-alive service and its helper processes. Stopping
    # SogouSvc / SogouImeBroker / SogouPY can make the input method disappear
    # from the language bar until the next login.
    Stop-SogouProcesses -Names @($modules.processNames)

    # Optional modules: delete any group that was not explicitly kept.
    # KeepTools and KeepNativeSettings default to true so a standalone run
    # never removes settings/wizard/repair by accident.
    foreach ($prop in $modules.optional.PSObject.Properties) {
        $defaultKeep = ($prop.Name -eq 'KeepTools' -or $prop.Name -eq 'KeepNativeSettings')
        if (-not (Get-Opt $prop.Name $defaultKeep)) {
            if (@('KeepSmartAssistant', 'KeepCloud', 'KeepTelemetry', 'KeepPromo') -contains $prop.Name) {
                Stop-SogouProcesses -Names @($modules.processNames)
            }
            Write-Log "clean module group: $($prop.Name)"
            foreach ($rel in @($prop.Value)) { Remove-RelativePattern $rel }
        } else {
            Write-Log "keep module group: $($prop.Name)"
        }
    }

    # ARM64-only files.
    if (Get-Opt 'NoARM' $false) {
        Write-Log 'clean ARM-only files'
        foreach ($pat in @($modules.armPatterns)) { Remove-RelativePattern $pat }
    }
}

if ($components) { Remove-Components -Components $components }

# Stop component re-download: remove SogouComMgr suggestion lists and the
# ProgramData/user component caches that feed automatic extension installs.
if (Get-Opt 'NoComponentAutoUpdate' $false) {
    Write-Log 'block component auto-download'
    foreach ($pat in @('Components\SuggList.ini', 'Components\SuggList.*.ini')) {
        Remove-RelativePattern $pat
    }
    foreach ($p in @(
        (Join-Path $env:ProgramData 'SogouInput\Components'),
        (Join-Path $env:APPDATA 'SogouInput\Components'),
        (Join-Path $env:LOCALAPPDATA 'SogouInput\Components')
    )) { Remove-KnownPath $p }
    # Downloaded .scpf component packages left in the user temp folder.
    Get-ChildItem -LiteralPath $env:TEMP -Filter '*.scpf' -File -ErrorAction SilentlyContinue |
        ForEach-Object { [void](Remove-FileWithRetry $_.FullName) }
}

# System integration cleanup is independent from file cleanup so that a user
# can keep optional modules but still remove service/autostart if desired.
if (Get-Opt 'CleanSystem' $false) {
    Write-Log 'clean system integration'
    if (-not $SkipSystem -and -not $DryRun) {
        # Keep SogouSvc and SogouImeMgr: they are the IME keep-alive path.
        # Start the service if the official installer left it stopped.
        $keepAliveSvc = Get-Service -Name 'SogouSvc' -ErrorAction SilentlyContinue
        if ($keepAliveSvc -and $keepAliveSvc.Status -ne 'Running') {
            try {
                Start-Service -Name 'SogouSvc' -ErrorAction Stop
                Write-Log 'started keepalive service: SogouSvc'
            } catch {
                Write-Log "WARN could not start SogouSvc: $($_.Exception.Message)"
            }
        }
    } else {
        Write-Log 'SKIP service/task cleanup'
    }

    # Keep SogouPyPreloader (boot auto-start), ImeGuardCom and SgImeGuard:
    # they are part of the IME keep-alive path and are controlled from the
    # CleanerSouGouIME settings tool, not removed at install time.
    foreach ($v in @('SogouCloud', 'OlympicExpress')) {
        Remove-RegValueSafe 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' $v
    }
    Remove-RegKeySafe 'HKLM:\Software\SogouExtension'
    Remove-RegKeySafe 'HKLM:\Software\WOW6432Node\SogouExtension'
    Remove-RegKeySafe 'HKCU:\Software\SogouInput\ErrorReport'
    Remove-RegKeySafe 'HKCU:\Software\SogouInput.store.user'

    Remove-FirewallRules

    foreach ($guid in @(
        '{FBBA17BD-857A-4793-9F59-0312BAD807CB}',
        '{0E62FED1-557C-4298-9CB0-D525489F98B9}',
        '{89026B3A-1A6A-4AE0-9A6F-53D332D895BD}',
        '{3F753661-85A6-4AF9-9CC0-48C1532C2F23}',
        '{A8BECFF3-390D-4BEB-A74B-E43BB9F30FE6}'
    )) {
        Remove-RegKeySafe "HKLM:\SOFTWARE\Microsoft\Internet Explorer\Low Rights\ElevationPolicy\$guid"
    }
    Remove-RegValueSafe 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Internet Explorer\Main\FeatureControl\FEATURE_BROWSER_EMULATION' 'SGMyinput.exe'
    Remove-RegValueSafe 'HKLM:\SOFTWARE\Microsoft\Internet Explorer\Main\FeatureControl\FEATURE_BROWSER_EMULATION' 'SGMyinput.exe'

    # Shortcuts created by the official installer.
    $desktop = [Environment]::GetFolderPath('Desktop')
    Remove-Shortcut (Join-Path $desktop '搜狗皮肤盒子.lnk')
    # Keep 搜狗输入法修复器.lnk: it is a practical repair entry.
    foreach ($start in @(
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\搜狗输入法'),
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\搜狗输入法')
    )) {
        Remove-Shortcut (Join-Path $start '链接')
        Remove-Shortcut (Join-Path $start '皮肤盒子.lnk')
        # Keep 设置向导.lnk and 修复器.lnk: default IME setup / repair entries.
    }
}

# Outbound firewall blocking is an independent installer option.
if (Get-Opt 'BlockSogouNetwork' $false) {
    Block-SogouNetwork
}

# Clean defaults (safe to apply even if the values are not present).
$zeroValues = @(
    'EnableSearchSuggestion', 'EnableAdsDispatch', 'EnableImePop',
    'EnableStatusSkinPop', 'EnablePetAutoRun', 'CandWangzaiSwitch',
    'CandWangzaiIconSwitch', 'StatusPandoraSwitch', 'AutoChangeSkin',
    'EnableAiPicComp', 'EnableCollect', 'ShowAuthTips', 'SendUserExperience',
    'RunWizard', 'UpUseBT', 'EnableCloudInput', 'EnableCloudCandidate',
    'AutoUpdate', 'ForcedAutoUpdate', 'Component_UpdateTimesToday',
    'LastDownloadConfigSuc', 'LastUpdateConfig'
)
foreach ($v in $zeroValues) { Set-RegDword 'HKCU:\Software\SogouInput' $v 0 }

Set-RegDword 'HKCU:\Software\SogouInput.ppup' 'NewsSwitch' 0
Set-RegDword 'HKCU:\Software\SogouInput.ppup' 'NewsNewUser' 0
Set-RegDword 'HKCU:\Software\SogouInput.ppup' 'NewsDisabledEx' 1

# Check native settings UI only when user chose to keep it.
$myInput = Join-Path (Join-Path $InstallDir $script:PrimaryVersionDir) 'SGMyInput.exe'
if (Get-Opt 'KeepNativeSettings' $true) {
    if (-not (Test-Path -LiteralPath $myInput)) {
        Write-Log 'WARN SGMyInput.exe is missing; native settings page will not open. Reinstall the official package or uninstall first.'
    }
} else {
    Write-Log 'KeepNativeSettings=0: native settings UI removed by user choice; using CleanerSouGouIMESettings.exe.'
}
Repair-SettingsShortcut

# Marker
if (-not $DryRun) {
    try {
        $marker = [ordered]@{
            tool       = 'CleanerSouGouIME'
            version    = '1.0.1'
            date       = (Get-Date).ToString('s')
            installDir = $InstallDir
            sogouVer   = $script:PrimaryVersionDir
            options    = $script:Options
        }
        $marker | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $InstallDir 'CleanerSouGouIME.json') -Encoding UTF8
    } catch { }
}

if ($script:NeedsReboot) {
    Write-Log 'Some locked files were scheduled for deletion on reboot. Please reboot to finish cleanup.'
}
if ($script:ErrorCount -gt 0) {
    Write-Log "Finished with $($script:ErrorCount) error(s)."
    exit 2
}
Write-Log 'Finished successfully.'
exit 0
