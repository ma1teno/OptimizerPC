# No real Windows settings are changed: fake registry and mocked CIM/powercfg.
param([string]$App = (Join-Path (Join-Path $PSScriptRoot '..') 'app'))
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$global:OptLang = 'en'
if (-not $env:ProgramData) { $env:ProgramData = [IO.Path]::GetTempPath() }
. (Join-Path $App 'Common.ps1')
. (Join-Path $App 'Engine.ps1')
. (Join-Path $App 'Options.ps1')
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('opt-performance-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
$OptJournalFile = Join-Path $tmp 'undo.json'
$fakeRoot = New-Object FakeKey
function Split-RegPath([string]$path) {
    $sub = $path -replace '^(HKLM|HKCU|HKU):?\\', ''
    return @{ Root = $fakeRoot; Sub = $sub; Id = 'HKLM\' + $sub }
}
function Undo-TestOption([string]$name) {
    $entries = @($script:Journal | Where-Object Opt -eq $name); [array]::Reverse($entries)
    foreach ($entry in $entries) { $null = Undo-Entry $entry }
    Remove-JournalOpt $name
}
try {
    $hw = [pscustomobject]@{ Vendors = @('nvidia'); IsLaptop = $false; HasEthernet = $true; HasGpuAudio = $true }
    foreach ($preset in 'min', 'recommended', 'max') {
        $picked = @($Options | Where-Object { Get-OptPreset $_ $preset $hw })
        Check "$preset leaves experimental options off" (-not ($picked | Where-Object Name -in @('AtlasTweaks', 'GpuMsiMode', 'DisableMemoryIntegrity', 'DefenderGameExclusions', 'ReduceSvchostRam', 'NicNoInterruptModeration', 'UltimatePowerPlan', 'DisableUsbPowerSaving', 'HardwareGpuScheduling')))
        Check "$preset respects custom paging and enables windowed optimization" ($picked.Name -notcontains 'AutomaticPagefile' -and $picked.Name -contains 'WindowedOptimizations')
    }
    Check 'Home skips policy controls' ([bool](Get-RequirementProblem 'winpolicy' @{ Build = 26100; Edition = 'Core' }))
    Check 'Pro supports policy controls' (-not (Get-RequirementProblem 'winpolicy' @{ Build = 26100; Edition = 'Professional' }))
    Check 'unknown scans do not suggest changes' (@(Get-QuickFixes @{}).Count -eq 0)
    Check 'quick selection contains only detected issues' ((@(Get-QuickFixes @{ GameOff = $true; PageOff = $true; MaxCpu = 80 }) -join ',') -eq 'GamingTweaks,AutomaticPagefile')
    Check 'no installs, drivers or removals by default' (-not ($Options | Where-Object { ($_.Kind -ne 'Toggle' -or $_.Cat -eq 'drivers') -and (Get-OptDefault $_ $hw) }))
    $oldSize = $fakeRoot.TotalCount()
    foreach ($name in 'GamingTweaks', 'WindowedOptimizations', 'DisableGameRecording', 'DisableMouseAcceleration', 'DisableAccessibilityHotkeys', 'HardwareGpuScheduling', 'ReduceDesktopEffects', 'SleepEdgeTabs', 'DisableWidgets', 'HideSearchHighlights', 'LimitBackgroundDownloads') {
        $o = $Options | Where-Object Name -eq $name
        Check "$name false before apply" (-not (Test-OptApplied $o))
        $script:CurOpt = $name; & $o.Apply
        Check "$name true after apply" (Test-OptApplied $o)
        Undo-TestOption $name
        Check "$name undone" (-not (Test-OptApplied $o))
    }
    Check 'registry restored after independent options' ($fakeRoot.TotalCount() -eq $oldSize)

    $dx = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $script:CurOpt = $null
    Set-Reg $dx 'DirectXUserGlobalSettings' 'AutoHDREnable=1;SwapEffectUpgradeEnable=0;Custom=4;' 'String'
    $script:CurOpt = 'WindowedOptimizations'
    & ($Options | Where-Object Name -eq 'WindowedOptimizations').Apply
    Check 'windowed mode preserves unrelated flags' ((Get-RegValue $dx 'DirectXUserGlobalSettings') -eq 'AutoHDREnable=1;Custom=4;SwapEffectUpgradeEnable=1;')
    Undo-TestOption 'WindowedOptimizations'
    Check 'windowed mode restores exact flags' ((Get-RegValue $dx 'DirectXUserGlobalSettings') -eq 'AutoHDREnable=1;SwapEffectUpgradeEnable=0;Custom=4;')

    Check 'GPU merge removes duplicate preferences' ((Merge-GpuPreference 'AutoHDREnable=1;GpuPreference=1;Custom=3;GpuPreference=0;') -eq 'AutoHDREnable=1;Custom=3;GpuPreference=2;')
    $game1 = Join-Path $tmp 'game [one].exe'; $game2 = Join-Path $tmp 'second.exe'
    [IO.File]::WriteAllText($game1, 'fixture, never executed'); [IO.File]::WriteAllText($game2, 'fixture, never executed')
    Check 'literal brackets in executable accepted' (Test-GameExecutable $game1)
    Check 'missing and non-exe rejected' (-not (Test-GameExecutable (Join-Path $tmp 'missing.exe')) -and -not (Test-GameExecutable $OptJournalFile))
    Check 'GPU option unavailable until game selected' ([bool](Get-RequirementProblem 'gameexe' $hw))
    $script:CurOpt = $null; Set-Reg $dx $game1 'AutoHDREnable=1;GpuPreference=1;' 'String'
    $script:CurOpt = 'GameGpuPreference'; $script:OptGameExecutable = $game1
    & ($Options | Where-Object Name -eq 'GameGpuPreference').Apply
    Set-GameGpuPreference $game2
    Save-Journal; Open-Journal
    Check 'GPU stored and journal survives reload' ((Test-GameGpuPreference $game1) -and (Test-GameGpuPreference $game2) -and (Test-OptApplied ($Options | Where-Object Name -eq 'GameGpuPreference')))
    Undo-TestOption 'GameGpuPreference'
    Check 'GPU original restored and newly created value removed' ((Get-RegValue $dx $game1) -eq 'AutoHDREnable=1;GpuPreference=1;' -and $null -eq (Get-RegValue $dx $game2))
    $script:OptGameExecutable = ''

    # Emulate CIM replacing a custom PagingFiles string when automatic mode is enabled.
    $memory = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    $script:MockAutomatic = $false
    function Get-CimInstance { [pscustomobject]@{ AutomaticManagedPagefile = $script:MockAutomatic } }
    function Set-CimInstance { param($InputObject, $Property)
        $script:MockAutomatic = [bool]$Property.AutomaticManagedPagefile
        $p = Split-RegPath $memory
        $p.Root.CreateSubKey($p.Sub).SetValue('PagingFiles', [string[]]@('C:\pagefile.sys 0 0'), 'MultiString')
    }
    $script:CurOpt = $null; Set-Reg $memory 'PagingFiles' @('D:\pagefile.sys 4096 8192', 'C:\pagefile.sys 1024 2048') 'MultiString'
    $script:CurOpt = 'AutomaticPagefile'; $o = $Options | Where-Object Name -eq 'AutomaticPagefile'; & $o.Apply
    Check 'automatic pagefile enabled' (Test-OptApplied $o)
    Save-Journal; Open-Journal
    Undo-TestOption 'AutomaticPagefile'
    Check 'manual pagefile flag restored' (-not $script:MockAutomatic)
    Check 'custom pagefile locations and sizes restored' (((Get-RegValue $memory 'PagingFiles') -join '|') -eq 'D:\pagefile.sys 4096 8192|C:\pagefile.sys 1024 2048')
    $script:MockAutomatic = $true; $script:CurOpt = 'AutomaticPagefile'; $count = $script:Journal.Count; & $o.Apply
    Check 'already automatic does not add undo entries' ($script:Journal.Count -eq $count)

    function Get-CimInstance {
        param($ClassName, $ErrorAction)
        if ($script:MissingCounter) { throw 'unavailable' }
        if ($ClassName -eq 'Win32_ComputerSystem') { return @{ AutomaticManagedPagefile = $script:MockAutomatic } }
        if ($ClassName -eq $script:PageClass) { return @{ Name = 'pagefile.sys' } }
    }
    $script:MockAutomatic = $false
    Check 'disabled paging detected' (Test-PagefileDisabled)
    foreach ($script:PageClass in 'Win32_PageFileUsage', 'Win32_PageFileSetting') {
        Check "manual or active file preserved $script:PageClass" (-not (Test-PagefileDisabled))
    }
    $script:MissingCounter = $true
    Check 'unreadable paging state never triggers quick fix' (-not (Test-PagefileDisabled))
    $script:MockScheme = 'a1841308-3541-4fab-bc81-f71556f20b4a'; $script:Switches = 0
    function powercfg {
        $global:LASTEXITCODE = 0
        if ($args[0] -eq '/getactivescheme') { "Power Scheme GUID: $script:MockScheme" }
        elseif ($args[0] -eq '/setactive') { $script:MockScheme = $args[1]; $script:Switches++ }
    }
    $o = $Options | Where-Object Name -eq 'FixPowerSaver'; $script:CurOpt = 'FixPowerSaver'; & $o.Apply
    Check 'power saver replaced by balanced' ($script:MockScheme -eq '381b4222-f694-41f0-9685-ff5bb260df2e' -and (Test-OptApplied $o))
    Undo-TestOption 'FixPowerSaver'
    Check 'original power saver restored' ($script:MockScheme -eq 'a1841308-3541-4fab-bc81-f71556f20b4a')
    $script:MockScheme = '12345678-1111-2222-3333-123456789abc'; $count = $script:Switches; & $o.Apply
    Check 'OEM plan preserved' ($script:Switches -eq $count -and $script:Journal.Count -eq 0)
    function powercfg { $global:LASTEXITCODE = 5; if ($args[0] -eq '/getactivescheme') { 'Power Scheme GUID: a1841308-3541-4fab-bc81-f71556f20b4a' } }
    $threw = $false; try { & $o.Apply } catch { $threw = $true }
    Check 'failed power change throws instead of reporting success' $threw

    $Error.Clear()
    $script:MockAc = 85; $script:DcWrites = 0
    function powercfg {
        $global:LASTEXITCODE = 0
        switch ($args[0]) {
            '/getactivescheme' { "Power Scheme GUID: $script:MockScheme" }
            '/query' { '0x{0:X8} 0x00000032' -f $script:MockAc }
            '/setacvalueindex' { $script:MockAc = [int]$args[4] }
            '/setdcvalueindex' { $script:DcWrites++ }
        }
    }
    $script:CurOpt = 'RestoreCpuCeiling'
    & ($Options | Where-Object Name -eq $script:CurOpt).Apply
    Check 'AC ceiling restored without battery change' ($script:MockAc -eq 100 -and $script:DcWrites -eq 0)
    Save-Journal; Open-Journal
    Undo-TestOption 'RestoreCpuCeiling'
    Check 'AC ceiling undo leaves battery alone' ($script:MockAc -eq 85 -and $script:DcWrites -eq 0)
    Check 'journal replacement retains backup' (Test-Path -LiteralPath "$OptJournalFile.bak")

    $load = Get-LoadSummary @(
        @{ Total = 100; Idle = 10; CommitLimit = 100; CommittedBytes = 20; AvailableMBytes = 2048 }
        @{ Total = 200; Idle = 30; CommitLimit = 100; CommittedBytes = 95; AvailableMBytes = 512 }
        @{ Total = 500; Idle = 210; CommitLimit = 200; CommittedBytes = 100; AvailableMBytes = 4096 }
    )
    Check 'CPU average weighted by time and busiest interval' ($load.Cpu -eq 50 -and $load.PeakCpu -eq 80)
    Check 'headroom uses lowest RAM and highest commit ratio' ($load.MinRam -eq 0.5 -and $load.MaxCommit -eq 95)
    Check 'unavailable load does not show fake zeros' ($null -eq (Get-LoadSummary @(@{ CommitLimit = 0 })))
    foreach ($preset in 'min','recommended','max') {
        $pro = @{ Build = 26100; Edition = 'Professional' }
        $plan = @($Options | Where-Object { Get-OptPreset $_ $preset $pro })
        Check "bounded preset $preset" ($plan.Count -eq @{ min = 4; recommended = 7; max = 8 }[$preset] -and -not ($plan | Where-Object Kind -ne 'Toggle'))
    }

    # Exact expected frame statistics; NaN/zero/negative data cannot skew results.
    $csv = Join-Path $tmp 'capture.csv'
    $lines = @('Application,ProcessID,SwapChainAddress,MsBetweenPresents')
    $lines += 1..1000 | ForEach-Object { 'game.exe,20,0xABC,' + $(if ($_ -le 980) { '10' } else { '40' }) }
    $lines += 'game.exe,20,0xABC,NaN', 'game.exe,20,0xABC,0', 'game.exe,20,0xABC,-1'
    [IO.File]::WriteAllLines($csv, $lines)
    $stats = Get-FrameTimeSummary $csv
    Check 'mean FPS uses total time, not mean instantaneous FPS' ([math]::Abs($stats.AverageFps - (1000000.0 / 10600)) -lt 0.0001)
    Check 'slowest 1 percent and nearest-rank P99 correct' ($stats.Low1Fps -eq 25 -and $stats.P99Ms -eq 40)
    Check 'invalid intervals counted' ($stats.Frames -eq 1000 -and $stats.Skipped -eq 3)
    Add-Content -LiteralPath $csv -Value 'other.exe,30,0xDEF,10'
    $threw = $false; try { Get-FrameTimeSummary $csv } catch { $threw = $true }
    Check 'mixed processes rejected' $threw
    [IO.File]::WriteAllLines($csv, @('Application,ProcessID,SwapChainAddress,MsBetweenPresents', 'game.exe,20,0xABC,10', 'game.exe,20,0xABC,20'))
    $threw = $false; try { Get-FrameTimeSummary $csv } catch { $threw = $true }
    Check 'short capture rejected' $threw
    [IO.File]::WriteAllLines($csv, @('GpuTime', '10', '20'))
    $threw = $false; try { Get-FrameTimeSummary $csv } catch { $threw = $true }
    Check 'unrelated GPU timing cannot be mistaken for frame time' $threw
    [IO.File]::WriteAllLines($csv, @('Presented Frame Time') + @('10') * 120)
    $threw = $false; try { Get-FrameTimeSummary $csv } catch { $threw = $true }
    Check 'missing stream identity rejected' $threw
    $lines = @('Application Name,Process ID,Swap Chain Address,Presented Frame Time') + @('game.exe,20,0xABC,10') * 120
    [IO.File]::WriteAllLines($csv, $lines)
    Check 'spaced PresentMon column names supported' ((Get-FrameTimeSummary $csv).AverageFps -eq 100)
    Add-Content -LiteralPath $csv -Value 'game.exe,20,0xDEF,10'
    $threw = $false; try { Get-FrameTimeSummary $csv } catch { $threw = $true }
    Check 'multiple swap chains in same process rejected' $threw

    $script:PersistBeforeChange = $true
    $script:CurOpt = 'SleepEdgeTabs'
    $savedPath = $OptJournalFile
    $OptJournalFile = Join-Path $game2 'cannot-write.json'
    $beforeCount = $fakeRoot.TotalCount()
    Set-Reg 'HKLM:\SOFTWARE\JournalTest' 'MustNotAppear' 1
    Check 'journal failure blocks registry write' ($script:JournalFailed -and $fakeRoot.TotalCount() -eq $beforeCount)
    $script:PersistBeforeChange = $false
    $OptJournalFile = $savedPath

    $legacy = @(
        @{ Type = 'reg'; Opt = 'GamingTweaks'; Path = 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name = 'HwSchMode'; Value = 1 }
        @{ Type = 'reg'; Opt = 'GamingTweaks'; Path = 'HKU\sid\Software\Microsoft\DirectX\UserGpuPreferences'; Name = 'DirectXUserGlobalSettings'; Value = 'Custom=1;' }
        @{ Type = 'reg'; Opt = 'GamingTweaks'; Path = 'HKU\sid\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 1 }
        @{ Type = 'reg'; Opt = 'GamingTweaks'; Path = 'HKU\sid\Control Panel\Mouse'; Name = 'MouseSpeed'; Value = '1' }
        @{ Type = 'reg'; Opt = 'GamingTweaks'; Path = 'HKU\sid\Control Panel\Accessibility\StickyKeys'; Name = 'Flags'; Value = '510' }
        @{ Type = 'reg'; Opt = 'GamingTweaks'; Path = 'HKU\sid\Software\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; Value = 0 }
    )
    Write-JsonFile $OptJournalFile @{ Version = 1; Entries = $legacy }
    $migrated = @(Read-UndoJournal)
    Check 'legacy gaming journal split without losing original values' (($migrated.Opt -join ',') -eq 'HardwareGpuScheduling,WindowedOptimizations,DisableGameRecording,DisableMouseAcceleration,DisableAccessibilityHotkeys,GamingTweaks' -and $migrated[1].Value -eq 'Custom=1;' -and $migrated[4].Value -eq '510')
    Check 'journal migration is read-only until saved' ((Read-JsonFile $OptJournalFile).Entries[0].Opt -eq 'GamingTweaks')
} finally {
    # Delete only the generated test directory after checking its exact parent/name.
    $resolved = [IO.Path]::GetFullPath($tmp)
    if ((Split-Path $resolved -Parent) -eq ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())).TrimEnd('\', '/') -and
        (Split-Path $resolved -Leaf) -like 'opt-performance-*') { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
[Console]::WriteLine("passed: $global:TestPasses, failed: $global:TestFails")
exit ([int]($global:TestFails -gt 0))
