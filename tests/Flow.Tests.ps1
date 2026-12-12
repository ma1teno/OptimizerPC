# ==================================================================
#  СКВОЗНОЙ ТЕСТ: настоящие Setup-Windows.ps1 и Undo-Setup.ps1 целиком,
#  но команды Windows подменены (реестр — FakeKey, точка восстановления,
#  winget, Store — заглушки). Проверяется то, что видит окно приложения:
#  события хода работы, итоговый отчёт, журнал отката, applied.json —
#  и что откат возвращает реестр в исходное состояние.
#  Запуск: pwsh ./tests/Flow.Tests.ps1
# ==================================================================

param([string]$App = (Join-Path (Join-Path $PSScriptRoot '..') 'app'))
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

$work = Join-Path ([IO.Path]::GetTempPath()) ('opt-flow-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
Copy-Item (Join-Path $App '*') $work
foreach ($d in 'data', 'desk', 'run1', 'run2', 'run3', 'run4', 'mixed') { New-Item -ItemType Directory -Path (Join-Path $work $d) | Out-Null }

$global:FakeHKLM = New-Object FakeKey
$global:FakeHKU = New-Object FakeKey
$global:FakeSid = 'S-1-5-21-FLOW'
[void]$global:FakeHKU.CreateSubKey($global:FakeSid)
# Этот раздел в Windows есть всегда (точка восстановления пишет туда без журнала)
[void]$global:FakeHKLM.CreateSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore')
$global:FakeWork = $work
$global:FakeRestoreCreates = $true
$global:FakeAsk = $false
$global:FakeWinget = New-Object System.Collections.ArrayList
$global:FakeRemoved = New-Object System.Collections.ArrayList

# Заглушки подключаются в скрипт сразу после Options.ps1 и перекрывают функции из Common/Engine
@'
function Test-IsAdmin { $true }
function Get-SessionUser { [pscustomobject]@{ Name = 'PC\user'; Sid = $global:FakeSid; IsOther = $false; Profile = $global:FakeWork } }
function Get-UserDesktop { Join-Path $global:FakeWork 'desk' }
function Split-RegPath([string]$path) {
    if ($path -match '^(HKLM|HKEY_LOCAL_MACHINE):?\\(.*)$') { return @{ Root = $global:FakeHKLM; Sub = $Matches[2]; Id = 'HKLM\' + $Matches[2] } }
    if ($path -match '^(HKCU|HKEY_CURRENT_USER):?\\(.*)$') { $rest = $Matches[2]; return @{ Root = $global:FakeHKU; Sub = "$($global:FakeSid)\$rest"; Id = "HKU\$($global:FakeSid)\$rest" } }
    if ($path -match '^(HKU|HKEY_USERS):?\\(.*)$') { return @{ Root = $global:FakeHKU; Sub = $Matches[2]; Id = 'HKU\' + $Matches[2] } }
    throw "bad $path"
}
function Get-HwInfo { [pscustomobject]@{ Vendors = @('intel'); Gpus = @(); IsLaptop = $false; RamGB = 16; HasEthernet = $false; HasGpuAudio = $false; Build = 26100; Edition = 'Professional' } }
function Enable-ComputerRestore { }
function Get-ComputerRestorePoint { $global:FakePoints }
function Checkpoint-Computer { if ($global:FakeRestoreCreates) { $global:FakePoints = @($global:FakePoints) + [pscustomobject]@{ SequenceNumber = @($global:FakePoints).Count + 1; Description = 'OptimizerPC' } } else { Write-Error 'restore off' } }
function Get-AppxPackage { if ($args -notcontains '-Name' -or $args -contains 'Clipchamp.Clipchamp') { [pscustomobject]@{ Name = 'Clipchamp.Clipchamp'; PackageFullName = 'Clipchamp.Clipchamp_1.0_x64'; PackageFamilyName = 'Clipchamp.Clipchamp_yxz26nhyzhsrt' } } }
function Remove-AppxPackage { [void]$global:FakeRemoved.Add('appx') }
function Get-AppxProvisionedPackage { [pscustomobject]@{ DisplayName = 'Clipchamp.Clipchamp'; PackageName = 'Clipchamp.Clipchamp_1.0_neutral' } }
function Remove-AppxProvisionedPackage { [void]$global:FakeRemoved.Add('prov') }
function winget { [void]$global:FakeWinget.Add(($args -join ' ')); $global:LASTEXITCODE = $(if ($args[0] -eq 'list' -or $args[2] -eq $global:FakeFailedId) { 1 } else { 0 }) }
function Get-Command { [CmdletBinding()] param([Parameter(Position = 0)][string]$Name) if ($Name -eq 'winget') { 'winget' } else { Microsoft.PowerShell.Core\Get-Command @PSBoundParameters } }
function Get-Process { }
function Get-StartupApps { [pscustomobject]@{ Location='HKCU'; Name='test'; Command='launch'; Enabled=$true } }
function Get-ScheduledTask { $global:MockTask }
function Export-ScheduledTask { "<Task><Settings><Enabled>$($global:MockTask.State -ne 'Disabled')</Enabled></Settings><Label>Demo</Label></Task>" }
function Disable-ScheduledTask { $global:MockTask.State = 'Disabled' }
function Enable-ScheduledTask { $global:MockTask.State = 'Ready' }
function Open-AsUser { }
function Get-PnpDevice { throw 'unavailable' }
function Get-CimInstance { }
function Read-Host { }
function Start-Transcript { }
function Stop-Transcript { }
function Write-Host { }
$OptData = Join-Path $global:FakeWork 'data'
$OptJournalFile = Join-Path $OptData 'undo.json'
$OptAppliedFile = Join-Path $OptData 'applied.json'
if ($global:FakeAskOverride) { function Ask { $global:FakeAsk } }
if ($global:FakeUndoError) { function Undo-Entry { throw 'simulated undo failure' } }
# Use the common registry value only, never touch the actual telemetry service.
($Options | Where-Object Name -eq PrivacyTweaks).Apply = ($Options | Where-Object Name -eq AdIdentifierOff).Apply
if ($global:FakeFailOption) { ($Options | Where-Object Name -eq 'DarkTheme').Apply = { Fail 'simulated failure' } }
'@ | Set-Content (Join-Path $work 'Mocks.ps1') -Encoding UTF8
foreach ($s in 'Setup-Windows.ps1', 'Undo-Setup.ps1', 'Verify-Setup.ps1') {
    $p = Join-Path $work $s
    $text = [IO.File]::ReadAllText($p) -replace '(?m)^\$Host.UI.RawUI.WindowTitle.*',''
    $text = $text.Replace(". (Join-Path `$PSScriptRoot 'Options.ps1')", ". (Join-Path `$PSScriptRoot 'Options.ps1')`r`n. (Join-Path `$PSScriptRoot 'Mocks.ps1')")
    [IO.File]::WriteAllText($p, $text, (New-Object System.Text.UTF8Encoding($true)))
}
if (-not $env:ProgramData) { $env:ProgramData = [IO.Path]::GetTempPath() }

function Read-Events([string]$dir) {
    $f = Join-Path $dir 'progress.jsonl'
    if (-not (Test-Path $f)) { return @() }
    @(Get-Content $f -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
}

# Что выбрано: только «реестровые» пункты, точка восстановления, одно приложение и одна программа
$regOnly = 'GamingTweaks', 'DarkTheme', 'ClassicContextMenu', 'ExplorerTweaks', 'StorageSense', 'DisableDeliveryOpt', 'BlockDriverUpdates'
$global:OptLang = 'ru'
. (Join-Path $App 'Common.ps1'); . (Join-Path $App 'Options.ps1')
$toggles = [ordered]@{}; $remove = [ordered]@{}
foreach ($o in $Options) {
    if ($o.Kind -eq 'Toggle') { $toggles[$o.Name] = ($o.Name -in $regOnly -or $o.Name -eq 'CreateRestorePoint') }
    if ($o.Kind -eq 'Remove') { $remove[$o.Name] = ($o.Name -eq 'App_Clipchamp') }
}
$settings = Join-Path $work 'settings.json'
[ordered]@{ Toggles = $toggles; Remove = $remove; RemoveAllUsers = $true; Programs = @{ Steam = $true } } | ConvertTo-Json -Depth 4 | Set-Content $settings -Encoding UTF8
$snapLM = $global:FakeHKLM.TotalCount(); $snapU = $global:FakeHKU.TotalCount()

# ---------- Настройка ----------
$run1 = Join-Path $work 'run1'
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir $run1 -GuiPid 0
$ev = Read-Events $run1
$steps = @($ev | Where-Object t -eq 'step')
$done = $ev | Where-Object t -eq 'done' | Select-Object -Last 1
Check 'start event first' ($ev[0].t -eq 'start' -and $ev[0].n -eq $steps.Count)
Check 'steps: restore + 7 tweaks + apps + programs + explorer' ($steps.Count -eq 11)
Check 'steps numbered 1..n' (($steps | ForEach-Object { [int]$_.i }) -join ',' -eq ((1..$steps.Count) -join ','))
Check 'restore point step first' ($steps[0].text -eq 'Точка восстановления')
Check 'explorer restart is the last step' ([array]::IndexOf(@($steps.text), 'Перезапуск проводника') -eq $steps.Count - 1)
Check 'no fail events' (-not ($ev | Where-Object t -eq 'fail'))
if ($ev | Where-Object t -eq 'fail') { $ev | Where-Object t -eq 'fail' | ForEach-Object { [Console]::WriteLine("  fail: $($_.text)") } }
Check 'done event ok' ($done -and -not $done.aborted -and $done.problems -eq 0 -and $done.restart)
Check 'summary report written' ($done -and (Test-Path $done.report) -and ((Get-Content $done.report -Raw) -match 'Шаги завершены без ошибок'))
Check 'app removed for all users and image' ($global:FakeRemoved -contains 'appx' -and $global:FakeRemoved -contains 'prov')
Check 'winget install Steam' ([bool]($global:FakeWinget | Where-Object { $_ -match '^install --id Valve.Steam' }))
foreach ($name in $regOnly) { $o = $Options | Where-Object Name -eq $name; Check "$name applied" ([bool](& { . (Join-Path $work 'Mocks.ps1'); Test-OptApplied $o })) }
$journal = Get-Content (Join-Path $work 'data\undo.json') -Raw | ConvertFrom-Json
$outcome = $journal.History[0].Results
Check 'completion references the exact run' ($done.runId -eq $journal.History[0].Id -and $done.runId.Length -eq 32)
Check 'per-item results include installs and removals' ($outcome.Steam -eq 'done' -and $outcome.GamingTweaks -eq 'done' -and $outcome.App_Clipchamp -eq 'done')
$jOpts = @($journal.Entries | ForEach-Object Opt | Select-Object -Unique)
Check 'journal has every applied item and the app' (-not ($regOnly | Where-Object { $jOpts -notcontains $_ }) -and $jOpts -contains 'App_Clipchamp')
Check 'restore point not in journal' ($jOpts -notcontains 'CreateRestorePoint' -and -not ($journal.Entries | Where-Object Name -eq 'SystemRestorePointCreationFrequency'))
Check 'restore frequency value cleaned up' ($null -eq $global:FakeHKLM.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore', $false) -or -not ($global:FakeHKLM.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore', $false).GetValueNames() -contains 'SystemRestorePointCreationFrequency'))
$applied = Get-Content (Join-Path $work 'data\applied.json') -Raw | ConvertFrom-Json
Check 'applied.json marks applied items' ($applied.Toggles.GamingTweaks -and $applied.Toggles.App_Clipchamp -and -not $applied.Toggles.AtlasTweaks -and $applied.Programs.Steam -eq 'Valve.Steam')

# ---------- Остановка, если точка восстановления не создалась ----------
$global:FakeRestoreCreates = $false; $global:FakeAskOverride = $true; $global:FakeAsk = $false
$before = $global:FakeHKU.TotalCount()
$run2 = Join-Path $work 'run2'
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir $run2 -GuiPid 0
$ev2 = Read-Events $run2
$done2 = $ev2 | Where-Object t -eq 'done' | Select-Object -Last 1
Check 'aborted when restore point fails and user says no' ($done2.aborted -and @($ev2 | Where-Object t -eq 'step').Count -eq 1 -and -not $done2.restart)
Check 'nothing changed after abort' ($global:FakeHKU.TotalCount() -eq $before)
$applied2 = Get-Content (Join-Path $work 'data\applied.json') -Raw | ConvertFrom-Json
Check 'applied.json keeps earlier run' ($applied2.Toggles.GamingTweaks -and $applied2.Programs.Steam)
$stopped = (Read-JsonFile (Join-Path $work 'data/undo.json')).History[0].Results
Check 'stopped run distinguishes error and unstarted items' ($stopped.CreateRestorePoint -eq 'failed' -and $stopped.Steam -eq 'pending' -and $stopped.GamingTweaks -eq 'pending')
$global:FakeFailedId = 'Discord.Discord'
Write-JsonFile $settings @{ Toggles=@{}; Programs=@{ Discord=$true; 'Mozilla Firefox'=$true } }
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'mixed') -GuiPid 0
$mixed = (Read-JsonFile (Join-Path $work 'data/undo.json')).History[0]
$installed = (Read-JsonFile (Join-Path $work 'data/applied.json')).Programs
Check 'partial installs tracked individually' ($mixed.Status -eq 'partial' -and $mixed.Results.Discord -eq 'manual' -and $mixed.Results.'Mozilla Firefox' -eq 'done')
Check 'unsuccessful install excluded from verification' (-not $installed.Discord -and $installed.'Mozilla Firefox' -and $installed.Steam)
$global:FakeFailedId = $null
$global:FakeAskOverride = $false; $global:FakeRestoreCreates = $true

# ---------- Откат всего ----------
$run3 = Join-Path $work 'run3'
& (Join-Path $work 'Undo-Setup.ps1') -Lang ru -RunDir $run3 -GuiPid 0
$ev3 = Read-Events $run3
$done3 = $ev3 | Where-Object t -eq 'done' | Select-Object -Last 1
Check 'undo: one step per item + finishing' (@($ev3 | Where-Object t -eq 'step').Count -eq $jOpts.Count + 1)
Check 'undo: no fail events' (-not ($ev3 | Where-Object t -eq 'fail'))
if ($ev3 | Where-Object t -eq 'fail') { $ev3 | Where-Object t -eq 'fail' | ForEach-Object { [Console]::WriteLine("  fail: $($_.text)") } }
Check 'undo done' ($done3 -and $done3.problems -eq 0)
Check 'registry back to original (HKLM)' ($global:FakeHKLM.TotalCount() -eq $snapLM)
Check 'registry back to original (HKU)' ($global:FakeHKU.TotalCount() -eq $snapU)
$journal3 = Get-Content (Join-Path $work 'data\undo.json') -Raw | ConvertFrom-Json
$original = $journal3.History | Where-Object Id -eq $done.runId
Check 'Store links are not a completed reinstall' ($original.Results.App_Clipchamp -eq 'manualUndo' -and $original.Results.GamingTweaks -eq 'undone')
Check 'journal empty after undo' (@($journal3.Entries | Where-Object { $_ }).Count -eq 0)
$applied3 = Get-Content (Join-Path $work 'data\applied.json') -Raw | ConvertFrom-Json
Check 'applied.json cleared for undone items' (-not $applied3.Toggles.GamingTweaks -and -not $applied3.Toggles.App_Clipchamp)
Check 'store links page for removed app' (Test-Path (Join-Path $work 'desk\OptimizerPC\Вернуть приложения.html'))

# GUI batch. All Windows actions here use fake registry, task and Appx commands.
$global:MockTask = [pscustomobject]@{ TaskName='app'; TaskPath='\'; State='Ready'
    Principal=@{UserId=$global:FakeSid;RunLevel='Limited';LogonType='Interactive'}
    Actions=@(@{CimClass=@{CimClassName='MSFT_TaskExecAction'};Execute='C:\Games\Steam.exe'})
    Triggers=@(@{CimClass=@{CimClassName='MSFT_TaskLogonTrigger'}}) }
$global:FakeRemoved.Clear()
foreach ($dirName in 'batch','undoBatch') { New-Item -ItemType Directory -Path (Join-Path $work $dirName) | Out-Null }
$taskId = Get-StartupId @('task',$global:FakeSid,'\','app','<Task><Settings></Settings><Label>Demo</Label></Task>')
$batch = @(
    @{ Kind='run'; Id=(Get-StartupId @('run','HKCU','test','launch')); Enabled=$false }
    @{ Kind='task'; Id=$taskId; Enabled=$false }
)
Write-JsonFile $settings @{ Toggles=@{StartupBatch=$true}; Startup=$batch; Remove=@{App_Clipchamp=$true} }
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'batch') -GuiPid 0
$batchJournal = Read-JsonFile (Join-Path $work 'data/undo.json')
Check 'run and task changes recorded before write' ($batchJournal.Entries.Type -contains 'reg' -and $batchJournal.Entries.Type -contains 'logontask' -and $global:MockTask.State -eq 'Disabled')
Check 'current account removal leaves image alone' ($global:FakeRemoved -contains 'appx' -and $global:FakeRemoved -notcontains 'prov')
& (Join-Path $work 'Verify-Setup.ps1') -Lang en
$verification = Get-Content (Join-Path $work 'desk/OptimizerPC/Verify report.txt') -Encoding UTF8 -Raw
Check 'verification reports one-time edits as information' ($verification -match '\[INFO\].*Review the selected entries manually')
Check 'verification distinguishes unavailable device and program checks' ($verification -match '\[INFO\] Device list unavailable' -and $verification -match '\[INFO\] Steam .*winget')
& (Join-Path $work 'Undo-Setup.ps1') -OnlyRun $batchJournal.History[0].Id -Lang en -RunDir (Join-Path $work 'undoBatch') -GuiPid 0
Check 'per-run undo restores task and startup registry entry' ($global:MockTask.State -eq 'Ready' -and $global:FakeHKU.TotalCount() -eq $snapU)

# Failed options must not be recorded as successfully applied.
$global:FakeFailOption = $true
$allOff = [ordered]@{}; $removeOff = [ordered]@{}
foreach ($o in $Options) {
    if ($o.Kind -eq 'Toggle') { $allOff[$o.Name] = ($o.Name -eq 'DarkTheme') }
    if ($o.Kind -eq 'Remove') { $removeOff[$o.Name] = $false }
}
Write-JsonFile $settings @{ Toggles = $allOff; Remove = $removeOff; Programs = @{} }
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir (Join-Path $work 'run4') -GuiPid 0
$failedDone = Read-Events (Join-Path $work 'run4') | Where-Object t -eq 'done' | Select-Object -Last 1
$afterFailure = Read-JsonFile (Join-Path $work 'data\applied.json')
Check 'failed option reported and not marked applied' ($failedDone.problems -eq 1 -and -not $afterFailure.Toggles.DarkTheme)
$global:FakeFailOption = $false

foreach ($fixture in 'single','failedUndo','retry','corrupt') { New-Item -ItemType Directory -Path (Join-Path $work $fixture) | Out-Null }
# A GUI run with bad input must never fall back to recommended switches.
foreach ($bad in 'missing','{','{"Toggles":{"GamingTweaks":"false"}}','{"Toggles":{"Steam":true}}','{"Toggles":{}}') {
    $dir = Join-Path $work ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $dir | Out-Null
    $source = "$dir.json"
    if ($bad -ne 'missing') { [IO.File]::WriteAllText($source, $bad) }
    & (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $source -Lang ru -RunDir $dir -GuiPid 0
    $events = Read-Events $dir
    Check "refuse unsafe selection $bad" (($events | Where-Object t -eq 'done').aborted -and -not ($events | Where-Object t -eq 'step'))
}
Write-JsonFile $settings @{ Toggles = @{ GamingTweaks = $true } }
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir (Join-Path $work 'single') -GuiPid 0
Check 'partial selection applies one option without Explorer restart' (@(Read-Events (Join-Path $work 'single') | Where-Object t -eq 'step').Count -eq 1)
$global:FakeUndoError = $true
& (Join-Path $work 'Undo-Setup.ps1') -Lang ru -RunDir (Join-Path $work 'failedUndo') -GuiPid 0
Check 'failed undo retains journal' ((Read-JsonFile (Join-Path $work 'data/undo.json')).Entries.Opt -contains 'GamingTweaks')
Check 'failed undo reported' (($null -ne (Read-Events (Join-Path $work 'failedUndo') | Where-Object t -eq 'fail')))
$global:FakeUndoError = $false
& (Join-Path $work 'Undo-Setup.ps1') -Lang ru -RunDir (Join-Path $work 'retry') -GuiPid 0
Check 'retry clears journal' ((Read-JsonFile (Join-Path $work 'data/undo.json')).Entries.Count -eq 0)
$journalPath = Join-Path $work 'data/undo.json'
# 1.3 stored Version and Entries only. A 2.0 run touching those same values
# must retain the old snapshots and allow both generations to be undone.
foreach ($dirName in 'legacy','upgrade','undoUpgrade','undoLegacy') {
    New-Item -ItemType Directory -Path (Join-Path $work $dirName) | Out-Null
}
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'legacy')
$legacyEntries = @((Read-JsonFile $journalPath).Entries | Select-Object -Property * -ExcludeProperty RunId)
Write-JsonFile $journalPath @{Version=1;Entries=$legacyEntries} 8
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'upgrade')
$upgrade = Read-JsonFile $journalPath
Check '1.3 journal retained alongside 2.0 history' ($upgrade.History.Count -eq 1 -and $upgrade.Entries.Count -eq 4 -and @($upgrade.Entries | Where-Object { -not $_.RunId }).Count -eq 2)
& (Join-Path $work 'Undo-Setup.ps1') -OnlyRun $upgrade.History[0].Id -Lang en -RunDir (Join-Path $work 'undoUpgrade')
$kept = (Read-JsonFile $journalPath).Entries
Check 'undo upgraded run keeps the prior settings and both legacy records' ($kept.Count -eq 2 -and -not ($kept | Where-Object RunId) -and (& { . (Join-Path $work 'Mocks.ps1'); Test-OptApplied ($Options | Where-Object Name -eq GamingTweaks) }))
& (Join-Path $work 'Undo-Setup.ps1') -Items GamingTweaks -Lang en -RunDir (Join-Path $work 'undoLegacy')
Check 'undo legacy item after upgrade restores original registry' ((Read-JsonFile $journalPath).Entries.Count -eq 0 -and $global:FakeHKU.TotalCount() -eq $snapU)

foreach ($dirName in 'old','new','blocked','undoNew','undoOld','conflict') {
    New-Item -ItemType Directory -Path (Join-Path $work $dirName) | Out-Null
}
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir (Join-Path $work 'old')
$first = (Read-JsonFile $journalPath).History[0]
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir (Join-Path $work 'new')
$recent = Read-JsonFile $journalPath
$second = $recent.History[0]
Check 'two runs keep separate snapshots' ($first.Id -ne $second.Id -and $second.Status -eq 'done' -and @($recent.Entries | Where-Object RunId -eq $second.Id).Count -eq 2)
& (Join-Path $work 'Undo-Setup.ps1') -Lang ru -OnlyRun $first.Id -RunDir (Join-Path $work 'blocked')
Check 'cannot overwrite newer user state' ((Read-Events (Join-Path $work 'blocked') | Where-Object t -eq 'done').aborted -and (Read-JsonFile $journalPath).Entries.Count -eq 4)
& (Join-Path $work 'Undo-Setup.ps1') -Lang ru -OnlyRun $second.Id -RunDir (Join-Path $work 'undoNew')
$historyAfter = (Read-JsonFile $journalPath).History
Check 'only the newer result is marked undone' ($historyAfter[0].Results.GamingTweaks -eq 'undone' -and $historyAfter[1].Results.GamingTweaks -eq 'done')
Check 'second run undo restores first result' ((Read-JsonFile $journalPath).Entries.Count -eq 2 -and (& { . (Join-Path $work 'Mocks.ps1'); Test-OptApplied ($Options | Where-Object Name -eq GamingTweaks) }))
& (Join-Path $work 'Undo-Setup.ps1') -Lang ru -OnlyRun $first.Id -RunDir (Join-Path $work 'undoOld')
Check 'first run undo restores original' ((Read-JsonFile $journalPath).Entries.Count -eq 0 -and $global:FakeHKU.TotalCount() -eq $snapU)
Write-JsonFile $settings @{ Toggles = @{ InstallWUDrivers=$true; BlockDriverUpdates=$true } }
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir (Join-Path $work 'conflict')
Check 'contradictory driver options refused' ((Read-Events (Join-Path $work 'conflict') | Where-Object t -eq 'done').aborted)
Write-JsonFile $settings @{ Toggles = @{ GamingTweaks = $true } }
foreach ($dir in 'guide','guideUndo','guideEdit','guideKeep','guideExisting') {
    New-Item -ItemType Directory -Path (Join-Path $work $dir) | Out-Null
}
Write-JsonFile $settings @{Toggles=@{GuidesToDesktop=$true}}
$guide = Join-Path $work 'desk/PC tuning guide.html'
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'guide')
Check 'guide fingerprint recorded' ((Test-Path -LiteralPath $guide) -and (Read-JsonFile $journalPath).Entries[0].Hash -eq (Get-FileHash -LiteralPath $guide).Hash)
& (Join-Path $work 'Undo-Setup.ps1') -Items GuidesToDesktop -Lang en -RunDir (Join-Path $work 'guideUndo')
Check 'unchanged guide removed by undo' (-not (Test-Path -LiteralPath $guide))
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'guideEdit')
[IO.File]::WriteAllText($guide,'user edit')
& (Join-Path $work 'Undo-Setup.ps1') -Items GuidesToDesktop -Lang en -RunDir (Join-Path $work 'guideKeep')
Check 'edited guide preserved with manual note' ((Test-Path -LiteralPath $guide) -and (Read-JsonFile $journalPath).History[0].Results.GuidesToDesktop -eq 'manualUndo')
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work 'guideExisting')
Check 'existing guide cannot be overwritten' ([IO.File]::ReadAllText($guide) -eq 'user edit' -and (Read-JsonFile $journalPath).History[0].Results.GuidesToDesktop -eq 'failed')
foreach ($dir in 'firstAd','bundle','blockedAd','lastAd','undoAds','emptyItems') {
    New-Item -ItemType Directory -Path (Join-Path $work $dir) | Out-Null
}
foreach ($step in 'firstAd','bundle','lastAd') {
    $optionName = if ($step -eq 'bundle') { 'PrivacyTweaks' } else { 'AdIdentifierOff' }
    Write-JsonFile $settings @{Toggles=@{ $optionName=$true }}
    & (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang en -RunDir (Join-Path $work $step)
    if ($step -eq 'bundle') {
        & (Join-Path $work 'Undo-Setup.ps1') -Items 'AdIdentifierOff' -Lang en -RunDir (Join-Path $work 'blockedAd')
        Check 'selective undo cannot overwrite a newer bundle' ((Read-Events (Join-Path $work 'blockedAd') | Where-Object t -eq 'done').aborted -and (Read-JsonFile $journalPath).Entries.Count -eq 2)
    }
}
& (Join-Path $work 'Undo-Setup.ps1') -Items ' , ' -Lang en -RunDir (Join-Path $work 'emptyItems')
Check 'empty selection never falls back to undo all' ((Read-Events (Join-Path $work 'emptyItems') | Where-Object t -eq 'done').aborted -and (Read-JsonFile $journalPath).Entries.Count -eq 3)
& (Join-Path $work 'Undo-Setup.ps1') -Lang en -RunDir (Join-Path $work 'undoAds')
Check 'interleaved single, bundle, single undo returns original state' ((Read-JsonFile $journalPath).Entries.Count -eq 0 -and $global:FakeHKU.TotalCount() -eq $snapU)
Write-JsonFile $settings @{ Toggles = @{ GamingTweaks = $true } }
[IO.File]::WriteAllText($journalPath, 'broken')
& (Join-Path $work 'Setup-Windows.ps1') -SettingsFile $settings -Lang ru -RunDir (Join-Path $work 'corrupt') -GuiPid 0
Check 'bad journal preserved without starting setup' ([IO.File]::ReadAllText($journalPath) -eq 'broken' -and (Read-Events (Join-Path $work 'corrupt') | Where-Object t -eq 'done').aborted)
Remove-Item -Recurse -Force $work
[Console]::WriteLine("passed: $global:TestPasses, failed: $global:TestFails")
exit ([int]($global:TestFails -gt 0))
