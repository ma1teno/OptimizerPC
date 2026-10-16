# ==================================================================
#  ПРОВЕРКА ПЕРЕД НАСТРОЙКОЙ — ничего не меняет, только читает.
#  Подходит ли Windows, есть ли winget, доступны ли источники загрузки.
#  Отчёт сохраняется на рабочий стол.
# ==================================================================

param([string]$Lang = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — проверка' 'PC Optimizer - check')

$sOK = 'OK'; $sWarn = T 'ВНИМАНИЕ' 'WARNING'; $sErr = T 'ОШИБКА' 'ERROR'; $sInfo = T 'ИНФО' 'INFO'
$results = New-Object System.Collections.ArrayList
function Add-Result($status, $what, $detail) {
    [void]$results.Add([pscustomobject]@{ Status = $status; What = $what; Detail = $detail })
    $color = if ($status -eq $sOK) { 'Green' } elseif ($status -eq $sWarn) { 'Yellow' } elseif ($status -eq $sErr) { 'Red' } else { 'Gray' }
    Write-Host ("[{0,-8}] {1}" -f $status, $what) -ForegroundColor $color
    if ($detail) { Write-Host "           $detail" -ForegroundColor DarkGray }
}
function Section($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }

Write-Host (T 'Проверка перед настройкой (ничего не меняется). Займёт 1–3 минуты.' 'Pre-setup check (nothing is changed). Takes 1-3 minutes.') -ForegroundColor Green

# ------------------------------------------------------------------
Section (T '1. Windows' '1. Windows')
$cv      = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$build   = [int]$cv.CurrentBuild
$release = if ($cv.DisplayVersion) { $cv.DisplayVersion } else { $cv.ReleaseId }
$edition = [string]$cv.EditionID
$verText = (T 'сборка {0}' 'build {0}') -f $build
$isArm   = ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64')
$custom  = @()
if ((Test-Path "$env:SystemRoot\AtlasModules") -or (Test-Path 'HKLM:\SOFTWARE\AtlasOS')) { $custom += 'Atlas OS' }
if (Test-Path 'HKLM:\SOFTWARE\Revision') { $custom += 'ReviOS' }
$hasStore = [bool](Get-AppxPackage -Name Microsoft.WindowsStore)

if ($custom) {
    Add-Result $sWarn ((T 'Это сборка {0} — запускать настройку на ней не нужно' 'This is {0}, do not run setup on it') -f ($custom -join ', ')) (T 'Приложение рассчитано на обычную Windows 11' 'The app is designed for regular Windows 11')
} elseif ($edition -match 'EnterpriseS|IoTEnterpriseS') {
    Add-Result $sWarn ("Windows 11 LTSC ($verText) — " + (T 'работает частично' 'partly supported')) (T 'Нет Microsoft Store и winget — программы не установятся автоматически' 'No Microsoft Store or winget, programs will not install automatically')
} elseif ($isArm) {
    Add-Result $sWarn ((T 'Windows на ARM ({0}) — не поддерживается' 'Windows on ARM ({0}) is not supported') -f $verText) (T 'Драйверы и часть программ не подойдут' 'Drivers and some programs will not fit')
} elseif ($build -ge 22000) {
    Add-Result $sOK "Windows 11 $release ($verText)"
} elseif ($build -ge 19041) {
    Add-Result $sWarn ("Windows 10 $release ($verText) — " + (T 'работает частично' 'partly supported')) (T 'Пункты для Windows 11 (меню, панель задач) ничего не сделают' 'Windows 11 items (menus, taskbar) will do nothing')
} else {
    Add-Result $sErr ((T 'Слишком старая Windows ({0})' 'Windows is too old ({0})') -f $verText) (T 'Нужна Windows 11' 'Windows 11 is required')
}
if (-not $hasStore -and $edition -notmatch 'EnterpriseS') {
    Add-Result $sWarn (T 'Microsoft Store не найден' 'Microsoft Store not found') (T 'Похоже на урезанную сборку — winget может не работать' 'Looks like a stripped build, winget may not work')
}
if (Get-Command Checkpoint-Computer) { Add-Result $sOK (T 'Точки восстановления поддерживаются' 'Restore points are supported') }
else { Add-Result $sErr (T 'Нет точек восстановления' 'No restore point support') }
try { $null = New-Object -ComObject Microsoft.Update.Session; Add-Result $sOK (T 'Центр обновления доступен (драйверы)' 'Windows Update is available (drivers)') }
catch { Add-Result $sErr (T 'Центр обновления недоступен' 'Windows Update is unavailable') (T 'Драйверы через него не установятся' 'Drivers cannot be installed through it') }
$free = [math]::Round((Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free / 1GB)
if ($free -lt 10) { Add-Result $sWarn ((T 'На диске C: свободно {0} ГБ' 'Drive C: has {0} GB free') -f $free) (T 'Для драйверов и программ лучше иметь от 10 ГБ' 'At least 10 GB is better for drivers and programs') }
else { Add-Result $sOK ((T 'На диске C: свободно {0} ГБ' 'Drive C: has {0} GB free') -f $free) }

# ------------------------------------------------------------------
Section (T '2. Железо' '2. Hardware')
$hw = Get-HwInfo
Add-Result $sInfo ((T 'Тип: {0}, ОЗУ {1} ГБ' 'Type: {0}, RAM {1} GB') -f $(if ($hw.IsLaptop) { T 'ноутбук' 'laptop' } else { T 'настольный ПК' 'desktop' }), $hw.RamGB)
if ($hw.Gpus) { foreach ($g in $hw.Gpus) { Add-Result $sInfo ((T 'Видеокарта: {0} (драйвер {1})' 'GPU: {0} (driver {1})') -f $g.Name, $g.DriverVersion) } }
else { Add-Result $sWarn (T 'Видеокарта не определена' 'No graphics card detected') }
$pnp = Get-PnpDevice -PresentOnly -Class Display -ErrorAction Ignore | Where-Object { $_.InstanceId -match 'VEN_10DE&DEV_([0-9A-Fa-f]{4})' } | Select-Object -First 1
if ($pnp -and $pnp.InstanceId -match 'DEV_([0-9A-Fa-f]{4})') {
    if ([Convert]::ToInt32($Matches[1], 16) -ge 0x1E00) { Add-Result $sOK (T 'NVIDIA: свежий драйвер поставится с официального сайта' 'NVIDIA: latest driver will come from the official site') }
    else { Add-Result $sInfo (T 'NVIDIA GTX 10 или старше: свежие драйверы не выходят, будет драйвер из Центра обновления' 'NVIDIA GTX 10 or older: no new drivers, Windows Update driver will be used') }
}
if ($hw.Vendors -contains 'amd') { Add-Result $sInfo (T 'AMD: драйвер Adrenalin нужно будет скачать с amd.com (страница откроется сама)' 'AMD: Adrenalin driver must be downloaded from amd.com (the page will open)') }
if ($hw.HasEthernet) { Add-Result $sOK (T 'Проводная сетевая карта найдена' 'Wired network adapter found') }
else { Add-Result $sInfo (T 'Проводной сети нет — пункты для сетевой карты пропустятся' 'No wired network, adapter tweaks will be skipped') }
$bad = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -eq 'Error' })
if ($bad.Count) { Add-Result $sInfo ((T 'Устройств без драйвера: {0} — настройка попробует найти драйверы' 'Devices without a driver: {0}, setup will try to find drivers') -f $bad.Count) }

# ------------------------------------------------------------------
Section (T '3. Интернет' '3. Internet')
$net = Test-NetConnection -ComputerName 'www.microsoft.com' -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue
if ($net) { Add-Result $sOK (T 'Интернет есть' 'Internet is available') } else { Add-Result $sErr (T 'Нет интернета' 'No internet') (T 'Для драйверов и программ нужен интернет' 'Internet is required for drivers and programs') }
if ($hw.Vendors -contains 'nvidia') {
    try {
        $api  = 'https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=107&pfid=887&osID=57&languageCode=1033&isWHQL=1&dch=1&sort1=0&numberOfResults=1'
        $info = (Invoke-RestMethod -Uri $api -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop).IDS[0].downloadInfo
        $url = [string]$info.DownloadURL
        if ($hw.IsLaptop) { $url = $url -replace '-desktop-', '-notebook-' }
        Add-Result $sOK ((T 'Сайт NVIDIA отвечает: последний драйвер {0}' 'NVIDIA site responds: latest driver {0}') -f $info.Version)
        try { Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop | Out-Null; Add-Result $sOK (T 'Файл драйвера NVIDIA доступен' 'NVIDIA driver file is reachable') }
        catch { Add-Result $sWarn (T 'Файл драйвера NVIDIA не скачивается' 'NVIDIA driver file cannot be downloaded') (T 'Возможно, блокировка по стране — при настройке включи VPN' 'Possibly blocked in your country, use a VPN during setup') }
    } catch { Add-Result $sWarn (T 'Сайт NVIDIA не ответил' 'NVIDIA site did not respond') (T 'При настройке может понадобиться VPN' 'You may need a VPN during setup') }
}

# ------------------------------------------------------------------
Section 'winget'
if (-not (Get-Command winget)) {
    Add-Result $sWarn (T 'winget сейчас не найден' 'winget not found right now') (T 'Обнови «Установщик приложений» (App Installer) в Microsoft Store' 'Update "App Installer" in the Microsoft Store')
} else {
    Add-Result $sOK ("winget $(winget --version)")
    $choice = $null
    try { $choice = Get-Content -LiteralPath (Join-Path $env:APPDATA 'OptimizerPC\choice.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null = $_ }
    $picked = @($Options | Where-Object { $_.Kind -eq 'Program' -and $choice -and $choice.($_.Name) })
    if (-not $picked) { Add-Result $sInfo (T 'Программы не выбраны — проверять нечего' 'No programs selected, nothing to check') }
    foreach ($p in $picked) {
        winget show --id $p.Id -e --accept-source-agreements --disable-interactivity | Out-Null
        if ($LASTEXITCODE -eq 0) { Add-Result $sOK ((T '{0}: найдена в winget' '{0}: found in winget') -f $p.Ru) }
        else { Add-Result $sWarn ((T '{0}: winget её не нашёл (код {1})' '{0}: not found by winget (code {1})') -f $p.Ru, $LASTEXITCODE) (T 'Возможно, нет интернета или источник заблокирован' 'Maybe no internet or the source is blocked') }
    }
}

# ------------------------------------------------------------------
$fail = @($results | Where-Object Status -eq $sErr).Count
$warn = @($results | Where-Object Status -eq $sWarn).Count
$okc  = @($results | Where-Object Status -eq $sOK).Count
Write-Host "`n==============================================" -ForegroundColor Green
if ($fail -eq 0) { Write-Host ("   " + ((T 'ИТОГ: можно запускать настройку ({0} OK, предупреждений: {1})' 'RESULT: ready for setup ({0} OK, warnings: {1})') -f $okc, $warn)) -ForegroundColor Green }
else { Write-Host ("   " + ((T 'ИТОГ: ошибок {0}, предупреждений {1}' 'RESULT: {0} errors, {1} warnings') -f $fail, $warn)) -ForegroundColor Red }
Write-Host "==============================================" -ForegroundColor Green

$report = Join-Path (Get-ReportDir -Create) (T 'Проверка перед настройкой.txt' 'Pre-setup check.txt')
$lines = @("OptimizerPC $OptVersion — $(Get-Date -Format 'yyyy-MM-dd HH:mm')", "OK $okc / $sWarn $warn / $sErr $fail", '')
$lines += $results | ForEach-Object { "[{0}] {1}{2}" -f $_.Status, $_.What, $(if ($_.Detail) { "  —  $($_.Detail)" } else { '' }) }
Set-Content -Path $report -Value $lines -Encoding UTF8
Write-Host ((T 'Отчёт сохранён: {0}' 'Report saved: {0}') -f $report)
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
