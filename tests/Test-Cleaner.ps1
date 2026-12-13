#requires -Version 5.1
<#
    Regression test suite for CleanerSouGouIME scripts:
    - cleaner.ps1: default preset, dynamic version detection, DryRun safety,
      path prefix boundary check, independent BlockSogouNetwork, KeepNativeSettings=0
    - uninstall.ps1: dangerous/non-Sogou directory refusal, dynamic version discovery
    - download.ps1: official host whitelist, HTTPS enforcement, Authenticode verification

    All tests run against temporary directories with DryRun/SkipSystem/VerifyOnly
    and make no registry/service/firewall changes.
#>
[CmdletBinding()]
param(
    [string]$CleanerPath = ''
)

$ErrorActionPreference = 'Stop'
$scriptDir = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($scriptDir)) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
if ([string]::IsNullOrWhiteSpace($CleanerPath)) { $CleanerPath = Join-Path $scriptDir '..\src\cleaner.ps1' }
$cleaner = [System.IO.Path]::GetFullPath($CleanerPath)
$srcDir = Split-Path -Parent $cleaner
$uninstaller = Join-Path $srcDir 'uninstall.ps1'
$downloader = Join-Path $srcDir 'download.ps1'

foreach ($p in @($cleaner, $uninstaller, $downloader)) {
    if (-not (Test-Path -LiteralPath $p)) { throw "required script not found: $p" }
}

$root = Join-Path $env:TEMP ('CleanerSouGouIMETest-' + [guid]::NewGuid().ToString('N'))
$install = Join-Path $root 'install'
$sibling = $install + '_sibling'
$innocentDir = Join-Path $root 'not_sogou'
$options = Join-Path $root 'options.ini'
$dummyScpf = Join-Path $env:TEMP ('CleanerSouGouIME_dryrun_probe_' + [guid]::NewGuid().ToString('N') + '.scpf')

New-Item -ItemType Directory -Force -Path $install, $sibling, $innocentDir | Out-Null

function New-Dummy([string]$Base, [string]$Rel, [string]$Content = 'dummy') {
    $p = Join-Path $Base $Rel
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Set-Content -LiteralPath $p -Value $Content -Encoding ASCII
    return $p
}

$fail = New-Object System.Collections.Generic.List[string]
function Assert-True([bool]$Cond, [string]$Message) {
    if (-not $Cond) { $fail.Add($Message) }
}

try {
    # -----------------------------------------------------------------------
    # Test 1: Default preset + dynamic version directory (non-16.11.0.6387)
    # -----------------------------------------------------------------------
    $ver = '16.12.0.9999'
    foreach ($f in @(
        "$ver\Resource.dll",
        "$ver\ImeFunc.dll",
        "$ver\UIPlugin.dll",
        "$ver\sgim_gd_bigram.bin",
        "$ver\SGTool.exe",
        "$ver\SGWizard.exe",
        "$ver\SGMyInput.exe",
        "$ver\SogouImeRepair.exe",
        "$ver\SogouImeBroker.exe",
        "$ver\Uninstall\Uninstall.exe",
        'SogouExe\SogouExe.exe',
        'SogouExe\SogouSvc.exe'
    )) { [void](New-Dummy $install $f) }

    foreach ($f in @(
        "$ver\SogouCloud.exe",
        "$ver\SearchCand.dll",
        "$ver\PinyinUp.exe",
        "$ver\SGBizLauncher.exe",
        "$ver\beacon_sdk.dll",
        "$ver\AppBox\sa_pandora_list.ini",
        'Components\HandInput\HandInput.dll',
        'Components\PicFace\PicFace.dll',
        'Components\SogouComMgr.exe'
    )) { [void](New-Dummy $install $f) }

    Set-Content -LiteralPath $dummyScpf -Value 'probe' -Encoding ASCII

    @'
; comment line should be ignored
# another comment
[options]
Core=1
KeepSmart=1
KeepTools=1
NoComponentAutoUpdate=1
CleanSystem=0
BlockSogouNetwork=1
NoARM=1
'@ | Set-Content -LiteralPath $options -Encoding ASCII

    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cleaner -InstallDir $install -OptionsFile $options -DryRun -SkipSystem 2>&1
    $exit = $LASTEXITCODE
    $text = ($output | Out-String)

    Assert-True ($exit -eq 0) "Test1: cleaner exited with code $exit"
    Assert-True ($text -match [regex]::Escape($ver)) "Test1: dynamic version dir $ver was not detected"
    foreach ($needle in @('SogouCloud.exe', 'SearchCand.dll', 'PinyinUp.exe', 'SGBizLauncher.exe', 'beacon_sdk.dll', 'AppBox', 'Components')) {
        Assert-True ($text -match [regex]::Escape($needle)) "Test1: expected deletion not logged: $needle"
    }
    foreach ($needle in @('Resource.dll', 'ImeFunc.dll', 'UIPlugin.dll', 'sgim_gd_bigram.bin', 'SGTool.exe', 'SGWizard.exe', 'SGMyInput.exe', 'SogouImeRepair.exe', 'SogouImeBroker.exe', 'SogouSvc.exe')) {
        Assert-True ($text -notmatch ('DRY remove:.*' + [regex]::Escape($needle))) "Test1: core file was marked for deletion: $needle"
    }

    # Test 2: DryRun must NOT delete %TEMP%\*.scpf
    Assert-True (Test-Path -LiteralPath $dummyScpf) 'Test2: DryRun deleted %TEMP%\*.scpf file!'

    # Test 3: BlockSogouNetwork runs independently even when CleanSystem=0
    Assert-True ($text -match 'SKIP network block') 'Test3: BlockSogouNetwork did not execute when CleanSystem=0'

    # -----------------------------------------------------------------------
    # Test 4: Remove-PathSafe blocks sibling prefix traversal
    # -----------------------------------------------------------------------
    $siblingFile = New-Dummy $sibling 'innocent.txt' 'keep me'
    $badModules = Join-Path $root 'bad_modules.json'
    @{
        optional     = @{ KeepBad = @("..\$(Split-Path -Leaf $sibling)\innocent.txt") }
        armPatterns  = @()
        processNames = @()
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $badModules -Encoding UTF8
    $emptyComp = Join-Path $root 'empty_comp.json'
    '[]' | Set-Content -LiteralPath $emptyComp -Encoding UTF8

    $out4 = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cleaner -InstallDir $install -OptionsFile $options -ModulesFile $badModules -ComponentsFile $emptyComp -DryRun -SkipSystem 2>&1
    $text4 = ($out4 | Out-String)
    Assert-True ($text4 -match 'SKIP outside install dir:.*innocent\.txt') 'Test4: Remove-PathSafe failed to block sibling directory prefix bypass'
    Assert-True ($text4 -notmatch 'DRY remove:.*innocent\.txt') 'Test4: sibling file was scheduled for removal'
    Assert-True (Test-Path -LiteralPath $siblingFile) 'Test4: sibling file missing'

    # -----------------------------------------------------------------------
    # Test 5: KeepNativeSettings=0 suppresses false SGMyInput missing warning
    # -----------------------------------------------------------------------
    $noNativeOpt = Join-Path $root 'nonative.ini'
    @'
[options]
KeepNativeSettings=0
CleanSystem=0
'@ | Set-Content -LiteralPath $noNativeOpt -Encoding ASCII
    Remove-Item -LiteralPath (Join-Path $install "$ver\SGMyInput.exe") -Force
    $out5 = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cleaner -InstallDir $install -OptionsFile $noNativeOpt -DryRun -SkipSystem 2>&1
    $text5 = ($out5 | Out-String)
    Assert-True ($LASTEXITCODE -eq 0) "Test5: cleaner exited with $LASTEXITCODE"
    Assert-True ($text5 -notmatch 'WARN SGMyInput\.exe is missing') 'Test5: false WARN emitted when KeepNativeSettings=0'

    # -----------------------------------------------------------------------
    # Test 6: uninstall.ps1 refuses non-Sogou & dangerous dirs, supports dynamic version
    # -----------------------------------------------------------------------
    $innocentFile = New-Dummy $innocentDir 'user_doc.txt' 'important'
    $out6a = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uninstaller -InstallDir $innocentDir -DryRun 2>&1
    Assert-True ($LASTEXITCODE -eq 3) "Test6a: uninstall.ps1 should refuse non-Sogou dir (got exit $LASTEXITCODE)"
    Assert-True ((($out6a | Out-String)) -match 'REFUSED directory deletion') 'Test6a: expected REFUSED directory deletion message'
    Assert-True (Test-Path -LiteralPath $innocentFile) 'Test6a: innocent file must remain untouched'

    $out6b = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uninstaller -InstallDir $env:TEMP -DryRun 2>&1
    Assert-True ($LASTEXITCODE -eq 3) "Test6b: uninstall.ps1 should refuse TEMP dir (got exit $LASTEXITCODE)"

    $out6c = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uninstaller -InstallDir $install -DryRun 2>&1
    $text6c = ($out6c | Out-String)
    Assert-True ($LASTEXITCODE -eq 0) "Test6c: uninstall.ps1 DryRun on valid Sogou dir exited $LASTEXITCODE"
    Assert-True ($text6c -match [regex]::Escape("$ver\Uninstall\Uninstall.exe")) 'Test6c: uninstall.ps1 did not discover dynamic version Uninstall.exe'
    Assert-True (Test-Path -LiteralPath (Join-Path $install 'SogouExe\SogouExe.exe')) 'Test6c: uninstall.ps1 DryRun modified files'

    foreach ($unsafeRoot in @(
        '\\server\share\',
        '\\server\share',
        '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\',
        'C:\'
    )) {
        $out6d = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uninstaller -InstallDir $unsafeRoot -DryRun 2>&1
        Assert-True ($LASTEXITCODE -eq 3) "Test6d: uninstall.ps1 must refuse unsafe/non-drive root '$unsafeRoot' (got exit $LASTEXITCODE)"
        Assert-True ((($out6d | Out-String)) -match 'Refusing unsafe install directory') "Test6d: missing unsafe directory log for '$unsafeRoot'"
    }

    # -----------------------------------------------------------------------
    # Test 7: download.ps1 enforces HTTPS, official domain whitelist, and signature
    # -----------------------------------------------------------------------
    $dlOut = Join-Path $root 'fake_dl.exe'
    $out7a = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $downloader -Url 'https://evil.example.com/sogou_pinyin_guanwang16.11.exe' -OutFile $dlOut 2>&1
    Assert-True ($LASTEXITCODE -ne 0) 'Test7a: download.ps1 must reject untrusted host'
    Assert-True ((($out7a | Out-String)) -match 'host not in official whitelist') 'Test7a: missing whitelist rejection message'

    $out7b = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $downloader -Url 'http://shurufa.sogou.com/sogou_pinyin_guanwang16.11.exe' -OutFile $dlOut 2>&1
    Assert-True ($LASTEXITCODE -ne 0) 'Test7b: download.ps1 must reject plain HTTP URL'

    $fakeExe = Join-Path $root 'unsigned_mz.exe'
    [System.IO.File]::WriteAllBytes($fakeExe, [byte[]]@(0x4D, 0x5A, 0x90, 0x00, 0x03, 0x00))
    $out7c = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $downloader -VerifyOnly -MinSizeMB 0 -OutFile $fakeExe 2>&1
    Assert-True ($LASTEXITCODE -ne 0) 'Test7c: download.ps1 -VerifyOnly must reject unsigned PE'
    Assert-True ((($out7c | Out-String)) -match 'Authenticode signature invalid') 'Test7c: missing signature failure message'
    Assert-True (Test-Path -LiteralPath $fakeExe) 'Test7c: -VerifyOnly must NOT delete user local file on failure'
} finally {
    if (Test-Path -LiteralPath $dummyScpf) { Remove-Item -LiteralPath $dummyScpf -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($fail.Count -gt 0) {
    Write-Host 'TEST FAILED:'
    $fail | ForEach-Object { Write-Host " - $_" }
    exit 1
}
Write-Host 'ALL TESTS PASSED (7/7 suites).'
exit 0
