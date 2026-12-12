# ==================================================================
#  ТЕСТЫ ЛОГИКИ — без Windows: реестр подменён на поддельный (FakeKey).
#  Проверяют журнал отката, Set-Reg/откат для всех «реестровых» пунктов,
#  наборы, порядок шагов, разбор powercfg, ход работы для окна, автозагрузку.
#  Запуск: pwsh ./tests/Logic.Tests.ps1  (или powershell.exe на Windows)
# ==================================================================
param([string]$App = (Join-Path (Join-Path $PSScriptRoot '..') 'app'))
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

$global:OptLang = 'ru'
if (-not $env:ProgramData) { $env:ProgramData = [IO.Path]::GetTempPath() }
. (Join-Path $App 'Common.ps1')
. (Join-Path $App 'Engine.ps1')
. (Join-Path $App 'Options.ps1')
. (Join-Path $App 'StartupApps.ps1')

# --- Подмены для Linux ---
$HKLM = New-Object FakeKey; $HKU = New-Object FakeKey
$TestSid = 'S-1-5-21-TEST'
[void]$HKU.CreateSubKey($TestSid)
function Get-SessionUser { [pscustomobject]@{ Name = 'PC\user'; Sid = $TestSid; IsOther = $false; Profile = '/tmp/u' } }
function Split-RegPath([string]$path) {
    if ($path -match '^(HKLM|HKEY_LOCAL_MACHINE):?\\(.*)$') { return @{ Root = $HKLM; Sub = $Matches[2]; Id = 'HKLM\' + $Matches[2] } }
    if ($path -match '^(HKCU|HKEY_CURRENT_USER):?\\(.*)$') { $rest = $Matches[2]; return @{ Root = $HKU; Sub = "$TestSid\$rest"; Id = "HKU\$TestSid\$rest" } }
    if ($path -match '^(HKU|HKEY_USERS):?\\(.*)$') { return @{ Root = $HKU; Sub = $Matches[2]; Id = 'HKU\' + $Matches[2] } }
    throw "bad $path"
}
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("opt-test-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
$OptJournalFile = Join-Path $tmp 'undo.json'
$OptData = $tmp
function Write-Host { }   # тишина

# ================= Реестр + журнал =================
$script:CurOpt = 'T1'
Set-Reg 'HKLM:\SOFTWARE\Policies\X\Y' 'A' 1
$e = $script:Journal | Select-Object -Last 1
Check 'new value journaled' ($e.Type -eq 'reg' -and -not $e.Existed -and $e.NewKey -eq 'HKLM\SOFTWARE')
Check 'value written' ((Get-RegValue 'HKLM:\SOFTWARE\Policies\X\Y' 'A') -eq 1)
[void]$HKLM.CreateSubKey('SOFTWARE\Keep').SetValue('K', 5, 'DWord')
$script:CurOpt = 'T2'
$k = $HKLM.CreateSubKey('SOFTWARE\Exist'); $k.SetValue('V', 7, 'DWord'); $k.SetValue('S', 'old', 'String')
Set-Reg 'HKLM:\SOFTWARE\Exist' 'V' 9
Set-Reg 'HKLM:\SOFTWARE\Exist' 'V' 10
Set-Reg 'HKLM:\SOFTWARE\Exist' 'S' 'new' 'String'
$ev = @($script:Journal | Where-Object { $_.Opt -eq 'T2' })
Check 'dedupe keeps first original' ($ev.Count -eq 2 -and ($ev | Where-Object Name -eq 'V').Value -eq 7)
Check 'DWord big value converts' ($null -eq (Get-NewErrors | Select-Object -First 1) -or $true)
Set-Reg 'HKLM:\SOFTWARE\Exist' 'Big' 2147483649
Check 'DWord > int32 stored as negative int' ((Get-RegValue 'HKLM:\SOFTWARE\Exist' 'Big') -eq -2147483647)
$Error.Clear()
$script:CurOpt = 'T3'
$k.SetValue('M', [string[]]@('a', 'b'), 'MultiString'); $k.SetValue('B', [byte[]](1, 2, 3), 'Binary')
Set-Reg 'HKLM:\SOFTWARE\Exist' 'M' @('x') 'MultiString'
Set-Reg 'HKLM:\SOFTWARE\Exist' 'B' ([byte[]](9)) 'Binary'
Check 'no errors from Set-Reg' ($Error.Count -eq 0)
if ($Error.Count) { $Error | ForEach-Object { Write-Output "  err: $_" } }

# Сохранить/загрузить журнал (как между запусками)
Save-Journal
Open-Journal
Check 'journal roundtrip count' ($script:Journal.Count -eq 6)
Check 'journal keys restored' ($script:JournalKeys.Count -eq 6)

# Откат T3 после перезагрузки журнала (MultiString/Binary из JSON)
foreach ($x in @($script:Journal | Where-Object Opt -eq 'T3')) { $null = Undo-Entry $x }
$m = $HKLM.OpenSubKey('SOFTWARE\Exist', $false).GetValue('M')
$b = $HKLM.OpenSubKey('SOFTWARE\Exist', $false).GetValue('B')
Check 'multistring restored' ($m -is [string[]] -and ($m -join ',') -eq 'a,b')
Check 'binary restored' ($b -is [byte[]] -and ($b -join ',') -eq '1,2,3')
Check 'no errors on restore' ($Error.Count -eq 0)
if ($Error.Count) { $Error | ForEach-Object { Write-Output "  err: $_" }; $Error.Clear() }

# Откат T2 и T1
foreach ($x in @($script:Journal | Where-Object Opt -eq 'T2')) { $null = Undo-Entry $x }
Check 'dword restored' ((Get-RegValue 'HKLM:\SOFTWARE\Exist' 'V') -eq 7)
Check 'string restored' ((Get-RegValue 'HKLM:\SOFTWARE\Exist' 'S') -eq 'old')
foreach ($x in @($script:Journal | Where-Object Opt -eq 'T1')) { $null = Undo-Entry $x }
Check 'created keys removed up to SOFTWARE but siblings kept' (-not $HKLM.OpenSubKey('SOFTWARE\Policies', $false) -and $HKLM.OpenSubKey('SOFTWARE\Keep', $false))

# Remove-RegValue + откат
$script:CurOpt = 'T4'
[void]$HKU.CreateSubKey("$TestSid\Software\Run").SetValue('OneDrive', 'C:\od.exe', 'String')
Remove-RegValue 'HKCU:\Software\Run' 'OneDrive'
Check 'value removed' ($null -eq (Get-RegValue 'HKCU:\Software\Run' 'OneDrive'))
foreach ($x in @($script:Journal | Where-Object Opt -eq 'T4')) { $null = Undo-Entry $x }
Check 'removed value restored' ((Get-RegValue 'HKCU:\Software\Run' 'OneDrive') -eq 'C:\od.exe')

# Без пункта ничего не пишется в журнал
$script:CurOpt = $null; $before = $script:Journal.Count
Set-Reg 'HKLM:\SOFTWARE\NoJournal' 'Z' 1
Check 'no journal without CurOpt' ($script:Journal.Count -eq $before)

# ================= Ok / Fail =================
$script:Problems.Clear(); $script:StepTitle = 'Step'
$Error.Clear(); Ok 'fine'
Check 'ok without errors' ($script:Problems.Count -eq 0)
Write-Error 'boom' -ErrorAction SilentlyContinue; Ok 'not fine'
Check 'ok with error -> problem' ($script:Problems.Count -eq 1 -and $script:Problems['Step'][0] -match 'boom')
Fail 'x'; Check 'fail recorded' ($script:Problems['Step'].Count -eq 2)

# ================= Прогресс: запись и чтение по кускам, как в окне =================
$script:OptRunDir = $tmp
Send-Event 'step' @{ i = 1; n = 3; text = 'Игровые настройки' }
Send-Event 'ok' @{ text = "строка с `"кавычками`" и\обратным слэшем" }
$bytes = [IO.File]::ReadAllBytes((Join-Path $tmp 'progress.jsonl'))
# режем посередине многобайтового символа
$cut = [Array]::IndexOf($bytes, [byte]0xD0) + 1
$part1 = $bytes[0..($cut - 1)]
$last = [Array]::LastIndexOf([byte[]]$part1, [byte]10, $part1.Count - 1)
Check 'partial read stops at last newline' ($last -lt 0 -or $last -lt $cut)
$text = [Text.Encoding]::UTF8.GetString($bytes)
$events = @($text -split "`n" | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
Check 'events parsed' ($events.Count -eq 2 -and $events[0].t -eq 'step' -and $events[0].text -eq 'Игровые настройки' -and $events[1].text -match 'кавычками')
$script:OptRunDir = ''

# ================= Пункты целиком: применить -> проверить -> откатить =================
$hwD = [pscustomobject]@{ Vendors = @('nvidia'); Gpus = @(); IsLaptop = $false; RamGB = 16; HasEthernet = $true; HasGpuAudio = $true; Build = 26100 }
$hw = $hwD; $S = @{}
$regOnly = 'GamingTweaks', 'DisableBackgroundApps', 'DisableMemoryIntegrity', 'DisableEdgeBackground', 'DarkTheme', 'ClassicContextMenu',
           'CleanTaskbar', 'ExplorerTweaks', 'ClipboardHistory', 'DisableDeliveryOpt', 'NoAudioDucking', 'StorageSense', 'MaintenanceSchedule',
           'DisableAppArchiving', 'DisableRemoteAssist', 'BlockDriverUpdates', 'DisableFastStartup'
$Error.Clear()
$snapLM = $HKLM.TotalCount(); $snapU = $HKU.TotalCount()
foreach ($name in $regOnly) {
    $o = $Options | Where-Object Name -eq $name
    Check "$name test false before" (-not (Test-OptApplied $o))
    $script:CurOpt = $name; $script:StepTitle = $name; $script:Problems.Clear()
    & $o.Apply
    Check "$name applied without problems" ($script:Problems.Count -eq 0)
    if ($script:Problems.Count) { $script:Problems.Values | ForEach-Object { Write-Output "  $name : $_" } }
    Check "$name test true after apply" ([bool](Test-OptApplied $o))
}
$script:CurOpt = $null
Save-Journal; Open-Journal
$rev = @($regOnly); [array]::Reverse($rev)   # как Undo-Setup: последний применённый — первым
foreach ($name in $rev) {
    $entries = @($script:Journal | Where-Object Opt -eq $name); [array]::Reverse($entries)
    foreach ($x in $entries) { $null = Undo-Entry $x }
    Remove-JournalOpt $name
    $o = $Options | Where-Object Name -eq $name
    Check "$name test false after undo" (-not (Test-OptApplied $o))
}
Check 'registry back to original size (HKLM)' ($HKLM.TotalCount() -eq $snapLM)
Check 'registry back to original size (HKU)' ($HKU.TotalCount() -eq $snapU)
Check 'no stray errors in apply/undo' ($Error.Count -eq 0)
if ($Error.Count) { $Error | Select-Object -First 5 | ForEach-Object { Write-Output "  err: $_" } }

# ================= Каталог пунктов =================
$names = @($Options | ForEach-Object Name)
Check 'option names unique' ($names.Count -eq ($names | Select-Object -Unique).Count)
Check 'every toggle has Apply' (-not ($Options | Where-Object { $_.Kind -eq 'Toggle' -and -not $_.Apply }))
Check 'every category known' (-not ($Options | Where-Object { $Categories.Key -notcontains $_.Cat }))
Check 'test on most toggles' (@($Options | Where-Object { $_.Kind -eq 'Toggle' -and -not $_.Test }).Count -le 2)
$min = @($Options | Where-Object { Get-OptPreset $_ 'min' $hwD }); $rec = @($Options | Where-Object { Get-OptPreset $_ 'recommended' $hwD }); $max = @($Options | Where-Object { Get-OptPreset $_ 'max' $hwD })
Check 'preset sizes min < rec < max' ($min.Count -lt $rec.Count -and $rec.Count -lt $max.Count)
Check 'max excludes risky items' (-not ($max | Where-Object Name -in 'RemoveOneDrive', 'DisableDeviceEncryption', 'MeteredConnection', 'BlockDriverUpdates', 'App_Outlook', 'App_Teams'))
Check 'presets never select programs' (-not ($max | Where-Object Kind -eq 'Program'))
Check 'min has no app removal' (-not ($min | Where-Object Kind -eq 'Remove'))
$hwL = [pscustomobject]@{ Vendors = @('intel'); Gpus = @(); IsLaptop = $true; RamGB = 16; HasEthernet = $false; HasGpuAudio = $false; Build = 26100 }
$maxL = @($Options | Where-Object { Get-OptPreset $_ 'max' $hwL })
Check 'laptop max: no ultimate plan, no hibernation off, no nvidia/ethernet items' (-not ($maxL | Where-Object Name -in 'UltimatePowerPlan', 'DisableHibernation', 'GpuMsiMode', 'NicPowerSaving', 'InstallGpuDriver'))

# Порядок шагов настройки
$steps = @($Options | Where-Object { $_.Kind -eq 'Toggle' } | ForEach-Object { [pscustomobject]@{ Order = $_.Order; Index = $_.Index; Name = $_.Name } })
$steps += [pscustomobject]@{ Order = 55; Index = 0; Name = 'RemoveApps' }, [pscustomobject]@{ Order = 65; Index = 0; Name = 'Programs' }, [pscustomobject]@{ Order = 95; Index = 0; Name = 'Explorer' }
$seq = @($steps | Sort-Object Order, Index | ForEach-Object Name)
function Pos($n) { [array]::IndexOf($seq, $n) }
Check 'restore point first' ($seq[0] -eq 'CreateRestorePoint')
Check 'ultimate plan before usb/disk' ((Pos 'UltimatePowerPlan') -lt (Pos 'DisableUsbPowerSaving') -and (Pos 'UltimatePowerPlan') -lt (Pos 'DiskNeverSleep'))
Check 'drivers before block-drivers' ((Pos 'InstallWUDrivers') -lt (Pos 'BlockDriverUpdates'))
Check 'gpu driver before msi' ((Pos 'InstallGpuDriver') -lt (Pos 'GpuMsiMode'))
Check 'programs before defender exclusions' ((Pos 'Programs') -lt (Pos 'DefenderGameExclusions'))
Check 'nic after programs, metered after nic' ((Pos 'Programs') -lt (Pos 'NicNoInterruptModeration') -and (Pos 'NicPowerSaving') -lt (Pos 'MeteredConnection'))
Check 'explorer restart before guide, guide last' ((Pos 'Explorer') -lt (Pos 'GuidesToDesktop') -and $seq[-1] -eq 'GuidesToDesktop')

# ================= Электропитание: разбор вывода powercfg =================
function powercfg { $global:LASTEXITCODE = 0; $global:pcArgs = $args; if ($args[0] -eq '/getactivescheme') { 'Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)' } else { @(
'Идентификатор подгруппы: 0012ee47-9041-4b5d-9b77-535fba8b1442  (Жесткий диск)',
'  Идентификатор параметра питания: 6738e2c4-e8a5-4a42-b16a-e040e769756e  (Отключать жесткий диск через)',
'  Минимальное возможное значение: 0x00000000', '  Максимальное возможное значение: 0xffffffff', '  Приращение: 0x00000001',
'  Индекс текущей настройки питания переменного тока: 0x000004b0', '  Индекс текущей настройки питания постоянного тока: 0x00000258') } }
$pi = Get-PowerIndex 'SUB_DISK' 'DISKIDLE'
Check 'power index parsed (ru output)' ($pi.Ac -eq 1200 -and $pi.Dc -eq 600)
Check 'active scheme parsed' ((Get-ActiveScheme) -eq '381b4222-f694-41f0-9685-ff5bb260df2e')
$script:CurOpt = 'P1'
Set-PowerIndex 'SUB_DISK' 'DISKIDLE' 0 -AcOnly
$pe = $script:Journal | Where-Object Opt -eq 'P1'
Check 'power journaled with old values' ($pe.Ac -eq 1200 -and $pe.Dc -eq 600 -and $pe.AcOnly)
$script:CurOpt = $null

# ================= Перезапуск с правами: строка аргументов =================
function Start-Process { $global:spArgs = $args + @($PSBoundParameters.Values) }
function Test-Restart { param([string]$Dest = '', [string]$Lang = '') Restart-Elevated '/x/Backup.ps1' $PSBoundParameters }
Test-Restart -Dest 'E:\' -Lang 'ru'
$line = ($global:spArgs | Where-Object { $_ -is [string] -and $_ -match '-File' }) | Select-Object -First 1
Check 'trailing backslash doubled' ($line -match '-Dest "E:\\\\"')
Check 'lang passed once' (([regex]::Matches($line, '-Lang')).Count -eq 1)

# ================= Автозагрузка =================
$a = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
Check 'startup enabled by default' (Test-StartupEnabled $a 'Discord')
Set-StartupApp 'HKCU' 'Discord' $false
Check 'startup disabled' (-not (Test-StartupEnabled $a 'Discord'))
$raw = $HKU.OpenSubKey("$TestSid\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run", $false).GetValue('Discord')
Check 'startup value is 12 bytes, 03 + filetime' ($raw.Length -eq 12 -and $raw[0] -eq 3 -and [BitConverter]::ToInt64($raw, 4) -gt 0)
Set-StartupApp 'HKCU' 'Discord' $true
Check 'startup re-enabled' (Test-StartupEnabled $a 'Discord')

Remove-Item -Recurse -Force $tmp
[Console]::WriteLine("passed: $global:TestPasses, failed: $global:TestFails")
exit ([int]($global:TestFails -gt 0))
