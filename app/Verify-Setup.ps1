# ==================================================================
#  ПРОВЕРКА РЕЗУЛЬТАТА — что реально применилось после настройки.
#  Ничего не меняет. Запускать после настройки и перезагрузки.
#  Проверки пунктов — в Options.ps1 (Test).
# ==================================================================

param([string]$Lang = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')

if (-not (Test-IsAdmin)) { Restart-Elevated $PSCommandPath $PSBoundParameters; exit }
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — проверка результата' 'PC Optimizer - verify')

$sInfo = 'INFO'; $sOK = 'OK'; $sNo = T 'НЕТ' 'NO'
$results = New-Object System.Collections.ArrayList
function Add-Result($status, $what, $detail) {
    [void]$results.Add([pscustomobject]@{ Status = $status; What = $what; Detail = $detail })
    Write-Host ("[{0,-4}] {1}" -f $status, $what) -ForegroundColor $(if ($status -eq $sOK) { 'Green' } elseif ($status -eq $sInfo) { 'Cyan' } else { 'Red' })
    if ($detail) { Write-Host "       $detail" -ForegroundColor DarkGray }
}

$applied = Read-JsonFile $OptAppliedFile
if (-not $applied) {
    Write-Host (T 'Настройка ещё не запускалась на этом компьютере.' 'Setup has not been run on this PC yet.') -ForegroundColor Yellow
    Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close')); exit
}
Write-Host ((T 'Проверка настройки от {0}' 'Checking setup from {0}') -f $applied.Date) -ForegroundColor Green

Write-Host ("`n=== " + (T 'Настройки' 'Settings') + " ===") -ForegroundColor Cyan
$journalNames = @(Read-UndoJournal | ForEach-Object Opt | Select-Object -Unique)
foreach ($o in $Options | Where-Object { $_.Kind -ne 'Program' }) {
    if (-not ($applied.Toggles -and [bool]$applied.Toggles.($o.Name)) -and $journalNames -notcontains $o.Name) { continue }
    $res = Test-OptApplied $o
    if ($null -eq $res) { continue }
    if ($o.Name -like 'Pause*' -and -not $res) {
        Add-Result $sInfo (Get-OptTitle $o) (T 'Временная остановка завершилась.' 'Temporary pause ended.')
        continue
    }
    if ($res) { Add-Result $sOK (Get-OptTitle $o) }
    else { Add-Result $sNo (Get-OptTitle $o) (T 'Не применилось — запусти настройку ещё раз или включи вручную' 'Not applied: run setup again or set it manually') }
}

Write-Host ("`n=== " + (T 'Драйверы' 'Drivers') + " ===") -ForegroundColor Cyan
foreach ($g in Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -match 'VEN_(10DE|1002|8086)' }) {
    if ($g.Name -match 'Microsoft Basic|Базовый') { Add-Result $sNo ((T 'Видеокарта без драйвера: {0}' 'GPU without a driver: {0}') -f $g.Name) (T 'Поставь драйвер с сайта производителя' 'Install the driver from the manufacturer site') }
    else { Add-Result $sOK ("{0} ({1})" -f $g.Name, $g.DriverVersion) }
}
$bad = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -eq 'Error' -and $_.InstanceId -notmatch '^HDAUDIO\\.*VEN_(10DE|1002)' })
if ($bad.Count) { Add-Result $sNo ((T 'Устройств с ошибкой или без драйвера: {0}' 'Devices with errors or no driver: {0}') -f $bad.Count) (($bad | Select-Object -First 5 | ForEach-Object FriendlyName) -join '; ') }
else { Add-Result $sOK (T 'Все устройства работают' 'All devices are working') }

$progs = @(if ($applied.Programs) { $applied.Programs.PSObject.Properties })
if ($progs) {
    Write-Host ("`n=== " + (T 'Программы' 'Programs') + " ===") -ForegroundColor Cyan
    foreach ($p in $progs) {
        winget list --id $p.Value -e --accept-source-agreements --disable-interactivity | Out-Null
        if ($LASTEXITCODE -eq 0) { Add-Result $sOK $p.Name } else { Add-Result $sNo $p.Name (T 'Не установлена — поставь вручную' 'Not installed, install it manually') }
    }
}

$ok = @($results | Where-Object Status -eq $sOK).Count
$no = @($results | Where-Object Status -eq $sNo).Count
Write-Host "`n==============================================" -ForegroundColor Green
if ($no -eq 0) { Write-Host ("   " + ((T 'ИТОГ: всё применилось ({0})' 'RESULT: everything applied ({0})') -f $ok)) -ForegroundColor Green }
else { Write-Host ("   " + ((T 'ИТОГ: применилось {0}, не применилось {1}' 'RESULT: {0} applied, {1} not applied') -f $ok, $no)) -ForegroundColor Yellow }
Write-Host "==============================================" -ForegroundColor Green
Write-Host (T 'MSI-режим, целостность памяти и объединение служб действуют только после перезагрузки.' 'MSI mode, Memory Integrity and service grouping only take effect after a restart.') -ForegroundColor DarkGray

$report = Join-Path (Get-ReportDir -Create) (T 'Проверка результата.txt' 'Verify report.txt')
$lines = @("OptimizerPC $OptVersion — $(Get-Date -Format 'yyyy-MM-dd HH:mm') ($($applied.Date))", "OK $ok / $sNo $no", '')
$lines += $results | ForEach-Object { "[{0}] {1}{2}" -f $_.Status, $_.What, $(if ($_.Detail) { "  —  $($_.Detail)" } else { '' }) }
Set-Content -Path $report -Value $lines -Encoding UTF8
Write-Host ((T 'Отчёт сохранён: {0}' 'Report saved: {0}') -f $report)
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
