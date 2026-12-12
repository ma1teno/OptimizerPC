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
    . (Join-Path $App 'Network.ps1')
    . (Join-Path $App 'Maintenance.ps1')
    . (Join-Path $App 'Updates.ps1')
    . (Join-Path $App 'Measure.ps1')
    # Advisor must distinguish measured issues from opt-in changes.
    $finding = @{ GameOff=$true; PowerSaver=$true; MaxCpu=80; PageOff=$true; FreeGB=25; Commit=90; Audit=@{ PowerTools=@('ParkControl'); Edge=$true; AutoServices=@('Fax'); Advertising=1 } }
    $choices = @(Get-AdviceOptions $finding @{RamGB=16} @{} @{})
    Check 'power manager suppresses power changes' ($choices.Key -notcontains 'FixPowerSaver' -and $choices.Key -notcontains 'RestoreCpuCeiling')
    Check 'only detected safe fixes automatic' ((@($choices | Where-Object Automatic).Key -join ',') -eq 'GamingTweaks,AutomaticPagefile')
    Check 'service and privacy suggestions opt-in' ($choices.Key -contains 'ManualFax' -and $choices.Key -contains 'AdIdentifierOff' -and $choices.Key -contains 'SleepEdgeTabs')
    $choices = @(Get-AdviceOptions @{ MaxCpu=80; GameOff=$true } @{IsLaptop=$true} @{GamingTweaks=$true} @{})
    Check 'no laptop overrule or duplicate' ($choices.Count -eq 0)
    $delta = @(Get-ChangedSettings @{Toggles=@{NoAudioDucking=$true; DisableMemoryIntegrity=$true; SleepEdgeTabs=$true}} @{NoAudioDucking=$false; DisableMemoryIntegrity=$false} @{})
    Check 'drift requires observed supported setting' ($delta.Count -eq 1 -and $delta[0] -eq 'NoAudioDucking')
    Check 'TRIM signal parses localized messages' ((Get-TrimState @('NTFS DisableDeleteNotify = 0 (Disabled)')) -eq $true -and (Get-TrimState 'NTFS DisableDeleteNotify = 1') -eq $false -and $null -eq (Get-TrimState 'ReFS DisableDeleteNotify = 0'))
    $snapshot = New-ComparisonPoint @{ Captured='time'; Available=4; Startup=3; Audit=@{ Processes=80; AutoServices=@('Fax') } }
    Check 'snapshot keeps scan timestamp and counts only' ($snapshot.Time -eq 'time' -and $snapshot.AutoServices -eq 1 -and $snapshot.Processes -eq 80)
    $portable = New-PortablePlan @{Steam=$true; GamingTweaks=$true; GameGpuPreference=$true; StartupBatch=$true; PauseFax=$true} @{}
    $json = $portable | ConvertTo-Json -Depth 5
    $loaded = Read-PortablePlan ($json | ConvertFrom-Json) @{}
    Check 'portable plan only saves portable choices' ($loaded.Summary.Total -eq 2 -and $loaded.Summary.Install -eq 1 -and $json -notmatch 'StartupBatch|GameGpuPreference|PauseFax')
    $legacyChoice = Read-PortablePlan ('{"Choice":{"Unknown":true,"DisableMemoryIntegrity":true,"PcieLinkPower":true,"Steam":true},"GameExecutable":"ignored"}' | ConvertFrom-Json) @{PcieLinkPower='unavailable'}
    Check 'import filters sensitive, unknown and incompatible' ($legacyChoice.Summary.Total -eq 1 -and $legacyChoice.Skipped.Count -eq 3)
    foreach ($bad in '{"Choice":{"Steam":"true"}}','{"Choice":{"UltimatePowerPlan":true,"FixPowerSaver":true}}','{"App":"other","Choice":{"Steam":true}}') {
        $blocked = $false
        try { $null = Read-PortablePlan ($bad | ConvertFrom-Json) @{} } catch { $blocked = $true }
        Check 'invalid plans rejected before mutation' $blocked
    }
    $opt = $Options | Where-Object Name -eq App_Clipchamp
    $package = [pscustomobject]@{Name='Clipchamp.Clipchamp'; PackageFullName='Clip_1'; NonRemovable=$false}
    Check 'catalog match removable by itself' (-not (Get-RemovalBlock $opt @($package)))
    Check 'dependent app blocks removal' ((Get-RemovalBlock $opt @($package,@{Name='other';Dependencies=@(@{Name=$package.Name})})) -match 'other')
    $package.NonRemovable = $true
    Check 'protected app blocked' ([bool](Get-RemovalBlock $opt @($package)))
    Check 'incompatible service modes rejected' (@(Get-PlanConflict @{ManualFax=$true;PauseFax=$true}).Count -eq 1)
    Check 'overlapping privacy changes rejected' (@(Get-PlanConflict @{PrivacyTweaks=$true;AdIdentifierOff=$true}).Count -eq 1)
    $task = @{ TaskName='sample'; TaskPath='\'; Principal=@{UserId='user';RunLevel='Limited';LogonType='Interactive'}
        Actions=@(@{CimClass=@{CimClassName='MSFT_TaskExecAction'};Execute='C:\Games\Steam.exe'})
        Triggers=@(@{CimClass=@{CimClassName='MSFT_TaskLogonTrigger'}}) }
    Check 'known interactive logon task eligible' (Test-LauncherTask $task 'user')
    Check 'task owned by different user excluded' (-not (Test-LauncherTask $task 'other'))
    $task.Principal.RunLevel = 'Highest'
    Check 'elevated task excluded' (-not (Test-LauncherTask $task 'user'))
    $task.Principal.RunLevel = 'Limited'; $task.TaskPath='\Microsoft\Windows\'
    Check 'system task excluded' (-not (Test-LauncherTask $task 'user'))
    Check 'cannot enable unknown task from plan' (-not (Test-StartupBatch @(@{Id=('0'*64);Kind='task';Enabled=$true})))
    Check 'startup plan without entries rejected' (-not (Test-SetupSelection ('{"Toggles":{"StartupBatch":true}}' | ConvertFrom-Json)))
    Check 'automatic fixes respect low storage and battery' (@(Get-QuickFixes @{ FreeGB=9; PageOff=$true; PowerSaver=$true; OnBattery=$true }).Count -eq 0)
    Check 'missing disk signal skips paging' (@(Get-QuickFixes @{PageOff=$true}).Count -eq 0)
    Check 'power plan conflict' (@(Get-PlanConflict @{ FixPowerSaver=$true; UltimatePowerPlan=$true }).Count -eq 1)
    $network = Get-PingStats @(5,9,-1,7)
    Check 'loss and jitter' ($network.Loss -eq 25 -and $network.Jitter -eq 3 -and $network.Average -eq 7)
    $network = Get-PingStats @(-1,-1)
    Check 'timeouts do not look like zero latency' ($network.Loss -eq 100 -and $null -eq $network.Average -and $null -eq $network.Jitter)
    $asset = @{ name='OptimizerPC.exe'; browser_download_url='https://github.com/ma1teno/OptimizerPC/releases/download/v2.0.1/OptimizerPC.exe'; digest=('sha256:' + 'b'*64) }
    $release = @{ tag_name='v2.0.1'; assets=@($asset) }
    $finalAsset = $asset.Clone()
    $finalAsset.browser_download_url = $asset.browser_download_url.Replace('v2.0.1','v2.0.0')
    $final = @{tag_name='v2.0.0';assets=@($finalAsset)}
    Check 'stable 1.3 can discover the 2.0 release' ((Get-ReleaseAsset $final '1.3.0').Tag -eq 'v2.0.0')
    Check 'RC can upgrade to its own final version' ((Get-ReleaseAsset $final '2.0.0-rc.1').Tag -eq 'v2.0.0')
    Check 'same final release is not offered again' ($null -eq (Get-ReleaseAsset $final '2.0.0'))
    Check 'RC cannot downgrade to earlier stable' ($null -eq (Get-ReleaseAsset $final '2.1.0-rc.1'))
    $final.prerelease = $true
    Check 'pre-release cannot become an automatic update' ($null -eq (Get-ReleaseAsset $final '1.3.0'))
    Check 'RC can upgrade to a later stable release' ((Get-ReleaseAsset $release '2.0.0-rc.1').Tag -eq 'v2.0.1')
    Check 'verified release candidate' ((Get-ReleaseAsset $release '2.0.0').Tag -eq 'v2.0.1')
    Check 'no downgrade' ($null -eq (Get-ReleaseAsset $release '2.1.0'))
    $asset.browser_download_url = 'https://example.com/OptimizerPC.exe'
    Check 'unexpected download rejected' ($null -eq (Get-ReleaseAsset $release '2.0.0'))
    $asset.browser_download_url = 'https://github.com/ma1teno/OptimizerPC/releases/download/v2.0.1/OptimizerPC.exe'
    $asset.digest = ''
    Check 'missing digest rejected' ($null -eq (Get-ReleaseAsset $release '2.0.0'))
    $testCache = Join-Path $tmp 'cache'
    [void][IO.Directory]::CreateDirectory((Join-Path $testCache 'ShaderCache'))
    [IO.File]::WriteAllText((Join-Path $testCache 'ShaderCache/keep.bin'),'shader')
    $file = Join-Path $testCache 'fixture.tmp'
    [IO.File]::WriteAllText($file,'test')
    Check 'unverified tool refused' (-not (Test-CaptureTool $file))
    Check 'new files excluded' (@(Get-StaleFiles $testCache ([datetime]::UtcNow.AddDays(-7))).Count -eq 0)
    $cutoff = [datetime]::UtcNow.AddDays(1)
    $preview = @(Get-StaleFiles $testCache $cutoff)
    Check 'shader directories excluded' ($preview.Count -eq 1 -and $preview[0].Name -eq 'fixture.tmp')
    function Get-CacheFolders { @{ Key='test'; Path=$testCache } }
    $choice = @{ Name='test'; Files=$preview; Cutoff=$cutoff }
    [IO.File]::AppendAllText($file,'edited')
    Check 'cleanup skips changed files' ((Clear-CacheSelection @($choice)).Skipped -eq 1 -and (Test-Path -LiteralPath $file))
    $choice.Files = @(Get-StaleFiles $testCache $cutoff)
    Check 'only selected fixture deleted' ((Clear-CacheSelection @($choice)).Deleted -eq 1 -and (Test-Path -LiteralPath (Join-Path $testCache 'ShaderCache/keep.bin')))
    $hw = [pscustomobject]@{ Build = 26100; Vendors = @('nvidia'); IsLaptop = $false; HasEthernet = $true; HasGpuAudio = $true }
    foreach ($preset in 'min', 'recommended', 'max') {
        $picked = @($Options | Where-Object { Get-OptPreset $_ $preset $hw })
        Check "$preset leaves experimental options off" (-not ($picked | Where-Object Name -in @('AtlasTweaks', 'GpuMsiMode', 'DisableMemoryIntegrity', 'DefenderGameExclusions', 'ReduceSvchostRam', 'NicNoInterruptModeration', 'UltimatePowerPlan', 'DisableUsbPowerSaving', 'HardwareGpuScheduling')))
        Check "$preset respects custom paging and enables windowed optimization" ($picked.Name -notcontains 'AutomaticPagefile' -and $picked.Name -contains 'WindowedOptimizations')
    }
    $windowed = $Options | Where-Object Name -eq WindowedOptimizations
    foreach ($preset in 'min','recommended','max') {
        Check "$preset excludes windowed optimization before 22H2" (-not (Get-OptPreset $windowed $preset @{Build=22000}))
        Check "$preset includes windowed optimization on 22H2 Home" (Get-OptPreset $windowed $preset @{Build=22621; Edition='Core'})
    }
    Check 'unknown build never enables windowed optimization' (-not (Get-OptDefault $windowed @{}))
    Check 'Home skips policy controls' ([bool](Get-RequirementProblem 'winpolicy' @{ Build = 26100; Edition = 'Core' }))
    Check 'Pro supports policy controls' (-not (Get-RequirementProblem 'winpolicy' @{ Build = 26100; Edition = 'Professional' }))
    Check 'unknown scans do not suggest changes' (@(Get-QuickFixes @{}).Count -eq 0)
    Check 'quick selection contains only detected issues' ((@(Get-QuickFixes @{ GameOff = $true; PageOff = $true; FreeGB = 50; MaxCpu = 80 }) -join ',') -eq 'GamingTweaks,AutomaticPagefile')
    Check 'no installs, drivers or removals by default' (-not ($Options | Where-Object { ($_.Kind -ne 'Toggle' -or $_.Cat -eq 'drivers') -and (Get-OptDefault $_ $hw) }))
    Check 'windowed optimization only on compatible builds' (@(Get-QuickFixes @{ WindowOff=$true; Build=22000 }).Count -eq 0 -and @(Get-QuickFixes @{ WindowOff=$true; Build=26100 }).Count -eq 1)
    Check 'service controls gated' ([bool](Get-RequirementProblem 'faxsvc' @{}) -and -not (Get-RequirementProblem 'faxsvc' @{ Services=@('Fax') }))
    function Get-Service { [pscustomobject]@{ Status=$(if ($script:mockStopped -and -not $script:mockStarted) { 'Stopped' } else { 'Running' }); CanStop=$true; DependentServices=$script:serviceDependencies } }
    function Stop-Service { $script:mockStopped = $true }
    function Start-Service { $script:mockStarted = $true }
    $script:serviceDependencies = @([pscustomobject]@{ Status='Running' })
    $script:CurOpt = 'PauseFax'
    $refused = $false
    try { Stop-OptionalService Fax } catch { $refused=$true }
    Check 'active dependencies prevent stop' ($refused -and -not $script:mockStopped)
    $script:serviceDependencies = @()
    $Error.Clear()
    Stop-OptionalService Fax
    Check 'service status reads stopped' (Test-OptApplied ($Options | Where-Object Name -eq PauseFax))
    Undo-TestOption 'PauseFax'
    Check 'service status reads running' (-not (Test-OptApplied ($Options | Where-Object Name -eq PauseFax)))
    Check 'temporary pause can be undone' ($script:mockStopped -and $script:mockStarted)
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
    & {
        function powercfg {
            $global:LASTEXITCODE = 0
            switch ($args[0]) {
                '/getactivescheme' { 'Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e' }
                '/list' { 'Power Scheme GUID: e9a42b02-d5df-448d-aa00-03f14749eb61 (Ultimate Performance)' }
                default { $global:LASTEXITCODE = 5 }
            }
        }
        function Add-UndoEntry { }
        foreach ($name in 'UltimatePowerPlan','DisableHibernation') {
            $threw = $false
            try { & ($Options | Where-Object Name -eq $name).Apply } catch { $threw = $true }
            Check "powercfg failure propagates for $name" $threw
        }
        $threw = $false
        try { Undo-Entry @{Type='action'; Action='hibernate'; Data=1} } catch { $threw = $true }
        Check 'failure to restore hibernation keeps undo available' $threw
    }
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
    Check '0.1 percent low' ($stats.Low01Fps -eq 25)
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

    & {
        . (Join-Path $App 'StartupApps.ps1')
        function Get-SessionUser { [pscustomobject]@{ Sid='user'; IsOther=$false } }
        function Get-StartupApps { [pscustomobject]@{ Location='HKCU'; Name='test'; Command='launch'; Enabled=$true } }
        $appRow = @(Get-AppStartupRows)[0]
        $script:CurOpt = 'StartupBatch'
        $batch = @([pscustomobject]@{ Kind='run'; Id=$appRow.Id; Enabled=$false })
        $Error.Clear()
        Invoke-StartupBatch $batch
        $approved = $StartupLocations[0].Approved
        Check 'startup changes use existing journal' (-not (Test-StartupEnabled $approved 'test') -and @($script:Journal | Where-Object Opt -eq 'StartupBatch').Count -eq 1)
        Undo-TestOption 'StartupBatch'
        Check 'startup undo restores absence of original value' ($null -eq (Get-RegValue $approved 'test'))
        $batch[0].Id = 'a' * 64
        $rejected = $false
        try { Invoke-StartupBatch $batch } catch { $rejected = $true }
        Check 'entry replaced after selection is rejected' $rejected
        $script:CurOpt = 'ManualFax'
        $script:fakeMode = 'Automatic'
        function Get-Service { [pscustomobject]@{ StartType=$script:fakeMode; DependentServices=@() } }
        function Set-Service { param($Name,$StartupType) $script:fakeMode = $StartupType }
        $Error.Clear()
        Set-OptionalManual 'Fax'
        Check 'optional service mode journalled' ($script:fakeMode -eq 'Manual' -and @($script:Journal | Where-Object Type -eq 'svcmode').Count -eq 1)
        $rejected = $false
        try { Set-OptionalManual 'Other' } catch { $rejected = $true }
        Check 'service scope is restricted' $rejected
        function Set-AutomaticMode($serviceName,$delayed) { $script:fakeMode = 'Automatic' }
        Undo-TestOption 'ManualFax'
        Check 'manual service undo restores automatic' ($script:fakeMode -eq 'Automatic')
        $script:CurOpt = $null
    }
    $script:PersistBeforeChange = $true
    $script:CurOpt = 'SleepEdgeTabs'
    $savedPath = $OptJournalFile
    $OptJournalFile = Join-Path $game2 'cannot-write.json'
    $beforeCount = $fakeRoot.TotalCount()
    Set-Reg 'HKLM:\SOFTWARE\JournalTest' 'MustNotAppear' 1
    Check 'journal failure blocks registry write' ($script:JournalFailed -and $fakeRoot.TotalCount() -eq $beforeCount)
    $script:PersistBeforeChange = $false
    $OptJournalFile = $savedPath

    $legacyDir = Join-Path $tmp 'legacyDiskWatch'
    [void][IO.Directory]::CreateDirectory($legacyDir)
    $log = Join-Path $legacyDir 'log.txt'
    [IO.File]::WriteAllText($log,'keep')
    $note = Undo-Entry @{Type='file'; Path=$legacyDir}
    Check 'legacy directory undo preserves contents and requests review' ($note -and (Test-Path -LiteralPath $log))
    Check 'legacy files without hashes are preserved' ((Undo-Entry @{Type='file'; Path=$log}) -and (Test-Path -LiteralPath $log))

    $outcomes = [pscustomobject]@{
        GamingTweaks='done'; DarkTheme='done'; NoAudioDucking='done'; DisableDeliveryOpt='done'
        StartupBatch='done'; GameGpuPreference='done'; Steam='done'; Discord='manual'
        App_Clipchamp='done'; DisableMouseAcceleration='undone'; DisableWidgets='failed'
        DisableGameRecording='pending'; BlockDriverUpdates='done'
    }
    $record = [pscustomobject]@{Options=$outcomes.PSObject.Properties.Name; Results=$outcomes}
    $observed = @{GamingTweaks=$false;DarkTheme=$true;DisableDeliveryOpt=$false;StartupBatch=$false;GameGpuPreference=$false
        App_Clipchamp=$false;DisableMouseAcceleration=$false;DisableWidgets=$true;DisableGameRecording=$false;BlockDriverUpdates=$false}
    $rows = @(Get-RunResults $record $observed @{DisableDeliveryOpt='blocked'})
    Check 'only available mismatched safe preferences offered' ((@($rows | Where-Object Retry).Name -join ',') -eq 'GamingTweaks')
    Check 'current settings separate from manual work and errors' (@($rows | Where-Object Group -eq 'match').Count -eq 1 -and @($rows | Where-Object Group -eq 'attention').Count -eq 2)
    Check 'temporary, unknown and undone items have no false mismatches' (@($rows | Where-Object Group -eq 'record').Count -eq 6)
    Check 'old journal cannot trigger a retry' ((Get-RunResults @{Options=@('GamingTweaks')} $observed @{}).Group -eq 'record')
    Check 'missing probe cannot trigger a retry' ((Get-RunResults @{Options=@('GamingTweaks');Results=$outcomes} @{} @{}).Group -eq 'record')
    & {
        function Get-AppxPackage { throw 'unavailable' }
        $script:OptAppxNames = $null
        Check 'failed package enumeration does not mean removed' ($null -eq (Test-OptApplied ($Options | Where-Object Name -eq App_Clipchamp)))
    }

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
