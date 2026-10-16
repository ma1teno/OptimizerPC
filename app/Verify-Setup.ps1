# ==================================================================
#  ПРОВЕРКА РЕЗУЛЬТАТА — что реально применилось после настройки.
#  Ничего не меняет. Запускать после настройки и перезагрузки.
# ==================================================================

param([string]$Lang = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Lang $global:OptLang"
    exit
}
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — проверка результата' 'PC Optimizer - verify')

$sOK = 'OK'; $sNo = T 'НЕТ' 'NO'
$results = New-Object System.Collections.ArrayList
function Add-Result($status, $what, $detail) {
    [void]$results.Add([pscustomobject]@{ Status = $status; What = $what; Detail = $detail })
    Write-Host ("[{0,-4}] {1}" -f $status, $what) -ForegroundColor $(if ($status -eq $sOK) { 'Green' } else { 'Red' })
    if ($detail) { Write-Host "       $detail" -ForegroundColor DarkGray }
}
function Reg($path, $name) { (Get-ItemProperty -LiteralPath $path -Name $name).$name }
function Installed($pattern) {
    $keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    [bool](Get-ItemProperty $keys | Where-Object { $_.DisplayName -like $pattern })
}
function PowerIndex($sub, $setting) {
    $m = [regex]::Matches((powercfg /query SCHEME_CURRENT $sub $setting | Out-String), '0x([0-9a-fA-F]{8})')
    if ($m.Count -ge 2) { return [Convert]::ToInt32($m[$m.Count - 2].Groups[1].Value, 16) }
    return $null
}

$appliedFile = "$env:ProgramData\OptimizerPC\applied.json"
if (-not (Test-Path $appliedFile)) {
    Write-Host (T 'Настройка ещё не запускалась на этом компьютере.' 'Setup has not been run on this PC yet.') -ForegroundColor Yellow
    Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close')); exit
}
$applied = Get-Content $appliedFile -Raw -Encoding UTF8 | ConvertFrom-Json
Write-Host ((T 'Проверка настройки от {0}' 'Checking setup from {0}') -f $applied.Date) -ForegroundColor Green

$E = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$checks = @{
    CreateRestorePoint      = { [bool](Get-ComputerRestorePoint | Where-Object Description -eq 'OptimizerPC') }
    GamingTweaks            = { (Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled') -eq 1 -and (Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled') -eq 0 -and (Reg 'HKCU:\Control Panel\Mouse' 'MouseSpeed') -eq '0' }
    UltimatePowerPlan       = { (powercfg /getactivescheme) -match 'Ultimate|Максимальная' }
    DisableUsbPowerSaving   = { (PowerIndex '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226') -eq 0 }
    DiskNeverSleep          = { (PowerIndex 'SUB_DISK' 'DISKIDLE') -eq 0 }
    DisableMemoryIntegrity  = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled') -eq 0 }
    PrivacyTweaks           = { (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry') -eq 0 -and (Get-Service DiagTrack).StartType -eq 'Disabled' }
    RemoveBloatware         = { -not (Get-AppxPackage -Name 'Clipchamp.Clipchamp') -and -not (Get-AppxPackage -Name 'Microsoft.BingNews') }
    DisableBackgroundApps   = { (Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled') -eq 1 }
    DisableFastStartup      = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled') -eq 0 }
    DarkTheme               = { (Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme') -eq 0 }
    ClassicContextMenu      = { Test-Path 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' }
    CleanTaskbar            = { (Reg $E 'ShowTaskViewButton') -eq 0 }
    ExplorerTweaks          = { (Reg $E 'HideFileExt') -eq 0 }
    ClipboardHistory        = { (Reg 'HKCU:\Software\Microsoft\Clipboard' 'EnableClipboardHistory') -eq 1 }
    DisableDeliveryOpt      = { (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode') -eq 0 }
    SetCloudflareDNS        = { [bool](Get-DnsClientServerAddress | Where-Object { $_.ServerAddresses -contains '1.1.1.1' }) }
    NoAudioDucking          = { (Reg 'HKCU:\Software\Microsoft\Multimedia\Audio' 'UserDuckingPreference') -eq 3 }
    DisableHibernation      = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled') -eq 0 -or -not (Test-Path "$env:SystemDrive\hiberfil.sys") }
    StorageSense            = { (Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01') -eq 1 }
    BlockDriverUpdates      = { (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'ExcludeWUDriversInQualityUpdate') -eq 1 }
    RemoveOneDrive          = { -not (Installed '*OneDrive*') }
    DisableEdgeBackground   = { (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled') -eq 0 }
    MaintenanceSchedule     = { (Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' 'WakeUp') -eq 0 }
    DisableAppArchiving     = { (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx' 'AllowAutomaticAppArchiving') -eq 0 }
    DisableRemoteAssist     = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp') -eq 0 }
    DisableDeviceEncryption = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption') -eq 1 }
    DisableGpuHDAudio       = { -not (Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match '^HDAUDIO\\.*VEN_(10DE|1002)' -and $_.Status -eq 'OK' }) }
    NicPowerSaving          = {
        $p = Get-NetAdapter -Physical | Where-Object MediaType -eq '802.3' | ForEach-Object { Get-NetAdapterAdvancedProperty -Name $_.Name -AllProperties } | Where-Object RegistryKeyword -in '*EEE', 'EEE', 'EnableGreenEthernet'
        -not ($p | Where-Object { "$($_.RegistryValue)" -ne '0' }) }
    NicNoInterruptModeration = {
        $p = Get-NetAdapter -Physical | Where-Object MediaType -eq '802.3' | ForEach-Object { Get-NetAdapterAdvancedProperty -Name $_.Name -AllProperties } | Where-Object RegistryKeyword -eq '*InterruptModeration'
        $p -and -not ($p | Where-Object { "$($_.RegistryValue)" -ne '0' }) }
    GpuMsiMode              = {
        $g = Get-PnpDevice -PresentOnly | Where-Object { $_.Class -eq 'Display' -and $_.InstanceId -match 'VEN_10DE' } | Select-Object -First 1
        $g -and (Reg "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" 'MSISupported') -eq 1 }
    DiskHealthWatch         = { [bool](Get-ScheduledTask -TaskName 'OptimizerPC Disk Check') }
    MaintenanceShortcut     = { [bool](Get-ChildItem "$env:ProgramData\Microsoft\Windows\Start Menu\Programs" -Filter '*.lnk' | Where-Object { $_.BaseName -in 'Запустить обслуживание', 'Run maintenance' }) }
    DefenderGameExclusions  = { [bool]((Get-MpPreference).ExclusionPath) }
    AtlasTweaks             = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation') -eq 38 -and (Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness') -eq 10 }
    ReduceSvchostRam        = { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache' 'SvcHostSplitDisable') -eq 1 }
    GuidesToDesktop         = { [bool](Get-ChildItem ([Environment]::GetFolderPath('Desktop')) -Filter '*.html' | Where-Object { $_.Name -in 'Гайд по настройке ПК.html', 'PC tuning guide.html' }) }
    MeteredConnection       = { [bool](Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\DusmSvc\Profiles' -Recurse | Where-Object { (Get-ItemProperty -LiteralPath $_.PSPath).UserCost -eq 2 }) }
}

Write-Host ("`n=== " + (T 'Настройки' 'Settings') + " ===") -ForegroundColor Cyan
foreach ($p in $applied.Toggles.PSObject.Properties) {
    if (-not $p.Value -or -not $checks.ContainsKey($p.Name)) { continue }
    $o = $Options | Where-Object Name -eq $p.Name
    $title = if ($o) { Get-OptTitle $o } else { $p.Name }
    if (& $checks[$p.Name]) { Add-Result $sOK $title } else { Add-Result $sNo $title (T 'Не применилось — запусти настройку ещё раз или включи вручную' 'Not applied: run setup again or set it manually') }
}

Write-Host ("`n=== " + (T 'Драйверы' 'Drivers') + " ===") -ForegroundColor Cyan
foreach ($g in Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -match 'VEN_(10DE|1002|8086)' }) {
    if ($g.Name -match 'Microsoft Basic|Базовый') { Add-Result $sNo ((T 'Видеокарта без драйвера: {0}' 'GPU without a driver: {0}') -f $g.Name) (T 'Поставь драйвер с сайта производителя' 'Install the driver from the manufacturer site') }
    else { Add-Result $sOK ("{0} ({1})" -f $g.Name, $g.DriverVersion) }
}
$bad = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -eq 'Error' -and $_.InstanceId -notmatch '^HDAUDIO\\.*VEN_(10DE|1002)' })
if ($bad.Count) { Add-Result $sNo ((T 'Устройств с ошибкой или без драйвера: {0}' 'Devices with errors or no driver: {0}') -f $bad.Count) (($bad | Select-Object -First 5 | ForEach-Object FriendlyName) -join '; ') }
else { Add-Result $sOK (T 'Все устройства работают' 'All devices are working') }

$progs = @($applied.Programs.PSObject.Properties)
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

$report = Join-Path ([Environment]::GetFolderPath('Desktop')) (T 'Отчёт о настройке.txt' 'Setup report.txt')
$lines = @("OptimizerPC — $(Get-Date -Format 'yyyy-MM-dd HH:mm') ($($applied.Date))", "OK $ok / $sNo $no", '')
$lines += $results | ForEach-Object { "[{0}] {1}{2}" -f $_.Status, $_.What, $(if ($_.Detail) { "  —  $($_.Detail)" } else { '' }) }
Set-Content -Path $report -Value $lines -Encoding UTF8
Write-Host ((T 'Отчёт сохранён: {0}' 'Report saved: {0}') -f $report)
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
