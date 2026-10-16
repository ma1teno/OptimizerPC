# ==================================================================
#  НАСТРОЙКА WINDOWS 11 ДЛЯ ИГР — универсальная версия
#  Запускается из приложения "Оптимизация ПК" (выбор передаётся файлом).
#  Без файла применяет рекомендуемые настройки для этого компьютера.
#  Перед изменениями создаётся точка восстановления.
# ==================================================================

param([string]$SettingsFile = '', [string]$Lang = '')

if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')

# --- Перезапуск с правами администратора ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Lang $global:OptLang"
    if ($SettingsFile) { $argLine += " -SettingsFile `"$SettingsFile`"" }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine
    exit
}

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — настройка' 'PC Optimizer - setup')
$desk = [Environment]::GetFolderPath('Desktop')
Start-Transcript -Path (Join-Path $desk 'optimizer-log.txt') -Force | Out-Null

function Set-Reg {
    param($Path, $Name, $Value, $Type = 'DWord')
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}
function Step($text) { Write-Host "`n>> $text" -ForegroundColor Cyan }
function Ok($text)   { Write-Host "   [OK] $text" -ForegroundColor Green }
function Warn($text) { Write-Host "   [!] $text" -ForegroundColor Yellow }

# ------------------------------------------------------------------
#  Что делать: рекомендуемое для этого железа + выбор из приложения
# ------------------------------------------------------------------
Write-Host (T 'Определяю железо...' 'Detecting hardware...')
$hw = Get-HwInfo
$S = @{}      # переключатели
$P = [ordered]@{}   # программы: имя -> Id
foreach ($o in $Options) { if ($o.Kind -eq 'Toggle') { $S[$o.Name] = Get-OptDefault $o $hw } }

if ($SettingsFile -and (Test-Path -LiteralPath $SettingsFile)) {
    $cfg = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($prop in $cfg.Toggles.PSObject.Properties) { if ($S.ContainsKey($prop.Name)) { $S[$prop.Name] = [bool]$prop.Value } }
    foreach ($prop in $cfg.Programs.PSObject.Properties) {
        $o = $Options | Where-Object { $_.Kind -eq 'Program' -and $_.Name -eq $prop.Name }
        if ($o -and [bool]$prop.Value) { $P[$o.Name] = $o.Id }
    }
}
# Пункты, которым нужно отсутствующее железо, не выполняются в любом случае
foreach ($o in $Options) {
    if ($o.Kind -eq 'Toggle' -and $o.Requires -and (Get-RequirementProblem $o.Requires $hw)) { $S[$o.Name] = $false }
}

# Запоминаем, что применяется: по этому файлу работает "Проверить результат"
try {
    $appliedDir = "$env:ProgramData\OptimizerPC"
    New-Item -ItemType Directory -Path $appliedDir -Force | Out-Null
    $tg = [ordered]@{}; foreach ($o in $Options) { if ($o.Kind -eq 'Toggle') { $tg[$o.Name] = [bool]$S[$o.Name] } }
    [pscustomobject]@{ Date = (Get-Date -Format 's'); Lang = $global:OptLang; Toggles = $tg; Programs = $P } | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath "$appliedDir\applied.json" -Encoding UTF8
} catch { $null = $_ }

$kind = if ($hw.IsLaptop) { T 'ноутбук' 'laptop' } else { T 'настольный ПК' 'desktop PC' }
$gpuNames = ($hw.Gpus | ForEach-Object Name) -join ', '
Write-Host "==============================================" -ForegroundColor Green
Write-Host ("   " + (T 'Оптимизация Windows 11 для игр' 'Windows 11 gaming optimization')) -ForegroundColor Green
Write-Host "==============================================" -ForegroundColor Green
Write-Host ("   {0}: {1}, {2} {3} ОЗУ/RAM, {4}" -f (T 'Компьютер' 'Computer'), $kind, $hw.RamGB, (T 'ГБ' 'GB'), $gpuNames)

$failed = @()

# ==================================================================
if ($S.CreateRestorePoint) {
    Step (T 'Точка восстановления' 'Restore point')
    Enable-ComputerRestore -Drive "$env:SystemDrive\"
    # Windows создаёт не больше одной точки в сутки — снимаем ограничение на время создания и возвращаем как было
    $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $srOld = (Get-ItemProperty -Path $srKey -Name 'SystemRestorePointCreationFrequency' -ErrorAction Ignore).SystemRestorePointCreationFrequency
    $lastSeq = [int](Get-ComputerRestorePoint | Measure-Object SequenceNumber -Maximum).Maximum
    Set-Reg $srKey 'SystemRestorePointCreationFrequency' 0
    Checkpoint-Computer -Description 'OptimizerPC' -RestorePointType MODIFY_SETTINGS
    if ($null -eq $srOld) { Remove-ItemProperty -Path $srKey -Name 'SystemRestorePointCreationFrequency' -ErrorAction Ignore }
    else { Set-Reg $srKey 'SystemRestorePointCreationFrequency' $srOld }
    # Проверяем именно новую точку: старая «OptimizerPC» от прошлого запуска не считается
    if (Get-ComputerRestorePoint | Where-Object { $_.SequenceNumber -gt $lastSeq -and $_.Description -eq 'OptimizerPC' }) {
        Ok (T 'Создана: «OptimizerPC»' 'Created: "OptimizerPC"')
    } else {
        Warn (T 'Не удалось создать точку восстановления — откатить изменения через неё будет нельзя.' 'Could not create a restore point, changes cannot be undone through it.')
        $r = Read-Host ("   " + (T 'Продолжить без точки восстановления? (Y/N)' 'Continue without a restore point? (Y/N)'))
        if ($r -notmatch '^[YyДд]') {
            Warn (T 'Настройка отменена, ничего не изменено.' 'Setup cancelled, nothing was changed.')
            Stop-Transcript | Out-Null
            Read-Host (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close')
            exit 1
        }
    }
}

# ==================================================================
if ($S.GamingTweaks) {
    Step (T 'Игровые настройки Windows' 'Windows gaming settings')
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
    # Аппаратное планирование GPU работает только на поддерживающих картах — Windows сама игнорирует его на старых
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
    $dxPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $dxCur = (Get-ItemProperty -Path $dxPath -Name 'DirectXUserGlobalSettings').DirectXUserGlobalSettings
    if (-not $dxCur) { $dxCur = '' }
    if ($dxCur -notmatch 'SwapEffectUpgradeEnable=1') {
        $dxCur = ($dxCur -replace 'SwapEffectUpgradeEnable=\d;?', '') + 'SwapEffectUpgradeEnable=1;'
        Set-Reg $dxPath 'DirectXUserGlobalSettings' $dxCur 'String'
    }
    Ok (T 'Игровой режим, HAGS, оптимизация оконных игр' 'Game Mode, HAGS, windowed game optimizations')

    Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
    Ok (T 'Фоновая запись игр выключена' 'Background game recording off')

    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'
    Ok (T 'Ускорение мыши выключено' 'Mouse acceleration off')

    Set-Reg 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '506' 'String'
    Set-Reg 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags' '58' 'String'
    Set-Reg 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags' '122' 'String'
    Ok (T 'Залипание клавиш выключено' 'Sticky Keys shortcut off')
}

# ==================================================================
if ($S.UltimatePowerPlan) {
    Step (T 'Схема «Максимальная производительность»' 'Ultimate Performance power plan')
    $guid = $null
    $existing = powercfg /list | Select-String 'e9a42b02-d5df-448d-aa00-03f14749eb61|Ultimate|Максимальная производительность'
    if ($existing -and ($existing[0].ToString() -match '([0-9a-fA-F-]{36})')) { $guid = $Matches[1] }
    else {
        $out = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61
        if ($out -match '([0-9a-fA-F-]{36})') { $guid = $Matches[1] }
    }
    if ($guid) { powercfg -setactive $guid; Ok (T 'Включена' 'Enabled') }
    else { Warn (T 'Схема недоступна на этом ПК, оставлена текущая' 'Plan not available on this PC, current plan kept') }
}

# ==================================================================
if ($S.DisableUsbPowerSaving) {
    Step (T 'Энергосбережение USB' 'USB power saving')
    powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
    if (-not $hw.IsLaptop) { powercfg /setdcvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 }
    powercfg /setactive SCHEME_CURRENT
    $count = 0
    if (-not $hw.IsLaptop) {
        $usbIds = Get-PnpDevice -PresentOnly | Where-Object { $_.Class -eq 'USB' } | ForEach-Object { $_.InstanceId }
        Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable | ForEach-Object {
            $inst = $_
            if ($usbIds | Where-Object { $inst.InstanceName -like "$_*" }) {
                if ($inst.Enable) { Set-CimInstance -InputObject $inst -Property @{ Enable = $false }; $count++ }
            }
        }
    }
    if ($hw.IsLaptop) { Ok (T 'USB не засыпает при работе от сети (от батареи — как раньше)' 'USB stays awake on AC power (battery unchanged)') }
    else { Ok ((T 'USB не засыпает (изменено устройств: {0})' 'USB never sleeps (devices changed: {0})') -f $count) }
}

# ==================================================================
if ($S.DiskNeverSleep) {
    Step (T 'Диски не засыпают' 'Disks never sleep')
    powercfg /setacvalueindex SCHEME_CURRENT SUB_DISK DISKIDLE 0
    if (-not $hw.IsLaptop) { powercfg /setdcvalueindex SCHEME_CURRENT SUB_DISK DISKIDLE 0 }
    powercfg /setactive SCHEME_CURRENT
    Ok (T 'Отключение дисков при простое выключено' 'Disk idle power-down disabled')
}

# ==================================================================
if ($S.DisableMemoryIntegrity) {
    Step (T 'Целостность памяти' 'Memory Integrity')
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' 0
    Ok (T 'Выключена (после перезагрузки)' 'Turned off (after restart)')
}

# ==================================================================
if ($S.PrivacyTweaks) {
    Step (T 'Приватность и реклама' 'Privacy and ads')
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Stop-Service DiagTrack -Force
    Set-Service DiagTrack -StartupType Disabled
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($n in 'SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled',
                   'OemPreInstalledAppsEnabled', 'PreInstalledAppsEnabled', 'SubscribedContent-310093Enabled',
                   'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled',
                   'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled') {
        Set-Reg $cdm $n 0
    }
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Reg $adv 'Start_IrisRecommendations' 0
    Set-Reg $adv 'Start_TrackDocs' 0
    Set-Reg $adv 'Start_TrackProgs' 0
    Set-Reg $adv 'Start_AccountNotifications' 0
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1
    Set-Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1
    Set-Reg 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0
    Set-Reg 'HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy' 'HasAccepted' 0
    Set-Reg 'HKCU:\Software\Microsoft\Input\Settings' 'InsightsEnabled' 0
    Set-Reg 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' 1
    $ss = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings'
    Set-Reg $ss 'IsMSACloudSearchEnabled' 0
    Set-Reg $ss 'IsAADCloudSearchEnabled' 0
    Set-Reg $ss 'IsDeviceSearchHistoryEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowRecent' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowFrequent' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowCloudFilesInQuickAccess' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' 'Disabled' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' 'DontShowUI' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows' 'CEIPEnable' 0
    if ($hw.Vendors -contains 'nvidia') { Set-Reg 'HKCU:\Software\NVIDIA Corporation\NVControlPanel2\Client' 'OptInOrOutPreference' 0 }
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableMulticast' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1
    Ok (T 'Телеметрия, реклама, рекомендации, Bing, Recall и журнал действий выключены' 'Telemetry, ads, suggestions, Bing, Recall and activity history off')
}

# ==================================================================
if ($S.DisableBackgroundApps) {
    Step (T 'Фоновые приложения' 'Background apps')
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Ok (T 'Приложениям из Store запрещено работать в фоне' 'Store apps can no longer run in the background')
}

# ==================================================================
if ($S.DisableFastStartup) {
    Step (T 'Быстрый запуск' 'Fast Startup')
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0
    Ok (T 'Выключен' 'Turned off')
}

# ==================================================================
if ($S.DarkTheme) {
    Step (T 'Тёмная тема' 'Dark theme')
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'SystemUsesLightTheme' 0
    Ok (T 'Включена' 'Enabled')
}

# ==================================================================
if ($S.ClassicContextMenu) {
    Step (T 'Классическое контекстное меню' 'Classic context menu')
    $cm = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    if (-not (Test-Path $cm)) { New-Item -Path $cm -Force | Out-Null }
    Set-ItemProperty -Path $cm -Name '(default)' -Value ''
    Ok (T 'Включено' 'Enabled')
}

# ==================================================================
if ($S.CleanTaskbar) {
    Step (T 'Панель задач' 'Taskbar')
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowTaskViewButton' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings' 'TaskbarEndTask' 1
    Ok (T 'Без виджетов и «Представления задач», поиск значком, «Завершить задачу»' 'No widgets or Task View, search icon, "End task" added')
}

# ==================================================================
if ($S.ExplorerTweaks) {
    Step (T 'Проводник' 'File Explorer')
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'LaunchTo' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\NamingTemplates' 'ShortcutNameTemplate' '%s.lnk' 'String'
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1
    Ok (T 'Расширения видны, открывается «Этот компьютер», длинные пути' 'Extensions shown, opens to This PC, long paths')
}

# ==================================================================
if ($S.ClipboardHistory) {
    Step (T 'Журнал буфера обмена' 'Clipboard history')
    Set-Reg 'HKCU:\Software\Microsoft\Clipboard' 'EnableClipboardHistory' 1
    Ok (T 'Включён (Win + V)' 'Enabled (Win + V)')
}

# ==================================================================
if ($S.DisableDeliveryOpt) {
    Step (T 'Оптимизация доставки' 'Delivery Optimization')
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0
    Ok (T 'Обновления больше не раздаются другим ПК' 'Updates are no longer shared with other PCs')
}

# ==================================================================
if ($S.SetCloudflareDNS) {
    Step 'DNS Cloudflare'
    $adapters = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }
    foreach ($a in $adapters) {
        Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses '1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001'
        Ok "DNS 1.1.1.1: $($a.Name)"
    }
    if (-not $adapters) { Warn (T 'Нет подключённых сетевых карт — DNS не изменён' 'No connected adapters, DNS unchanged') }
    Clear-DnsClientCache
}

# ==================================================================
if ($S.NoAudioDucking) {
    Step (T 'Звук' 'Sound')
    Set-Reg 'HKCU:\Software\Microsoft\Multimedia\Audio' 'UserDuckingPreference' 3
    Ok (T 'Звук не приглушается во время звонков' 'Volume is no longer lowered during calls')
}

# ==================================================================
if ($S.DisableHibernation) {
    Step (T 'Гибернация' 'Hibernation')
    powercfg /hibernate off
    Ok (T 'Выключена, hiberfil.sys удалён' 'Off, hiberfil.sys removed')
}

# ==================================================================
if ($S.StorageSense) {
    Step (T 'Контроль памяти' 'Storage Sense')
    $sp = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'
    Set-Reg $sp '01'   1
    Set-Reg $sp '2048' 30
    Set-Reg $sp '04'   1
    Set-Reg $sp '08'   1
    Set-Reg $sp '256'  30
    Set-Reg $sp '512'  0
    Ok (T 'Временные файлы и корзина чистятся раз в месяц' 'Temp files and Recycle Bin cleaned monthly')
}

# ==================================================================
if ($S.BlockDriverUpdates) {
    Step (T 'Драйверы через Windows Update' 'Drivers via Windows Update')
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'ExcludeWUDriversInQualityUpdate' 1
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching' 'SearchOrderConfig' 0
    Ok (T 'Windows не будет сама менять драйверы' 'Windows will not replace drivers by itself')
}

# ==================================================================
if ($S.RemoveOneDrive) {
    Step (T 'Удаление OneDrive' 'Removing OneDrive')
    $usf = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    if ("$($usf.Desktop)$($usf.Personal)$($usf.'My Pictures')" -match 'OneDrive') {
        Warn (T 'Рабочий стол, Документы или Изображения хранятся в OneDrive — удаление пропущено, чтобы не потерять файлы.' 'Desktop, Documents or Pictures live in OneDrive, removal skipped so no files are lost.')
        Warn (T 'Сначала отключи резервное копирование папок в настройках OneDrive.' 'Turn off folder backup in OneDrive settings first.')
    } else {
        Stop-Process -Name OneDrive -Force
        Start-Sleep -Seconds 2
        # Не $s: имена переменных в PowerShell не различают регистр, $s затёр бы $S с выбором пунктов
        foreach ($odSetup in "$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") {
            if (Test-Path $odSetup) { Start-Process -FilePath $odSetup -ArgumentList '/uninstall' -Wait }
        }
        if (Get-Command winget) { winget uninstall --id Microsoft.OneDrive -e --silent --accept-source-agreements --disable-interactivity | Out-Null }
        Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' 1
        Set-Reg 'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}' 'System.IsPinnedToNameSpaceTree' 0
        Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'OneDrive'
        Ok (T 'OneDrive удалён' 'OneDrive removed')
    }
}

# ==================================================================
if ($S.DisableEdgeBackground) {
    Step 'Microsoft Edge'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
    Ok (T 'Edge больше не работает в фоне' 'Edge no longer runs in the background')
}

# ==================================================================
if ($S.RemoveBloatware) {
    Step (T 'Удаление предустановленного мусора' 'Removing preinstalled bloat')
    $bloat = @(
        'Clipchamp.Clipchamp', 'Microsoft.BingNews', 'Microsoft.BingWeather', 'Microsoft.BingSearch',
        'Microsoft.GetHelp', 'Microsoft.MicrosoftOfficeHub', 'Microsoft.MicrosoftSolitaireCollection',
        'Microsoft.WindowsFeedbackHub', 'Microsoft.PowerAutomateDesktop', 'Microsoft.549981C3F5F10',
        'MicrosoftCorporationII.MicrosoftFamily', 'Microsoft.WindowsMaps', 'Microsoft.People',
        'Microsoft.Windows.DevHome', 'MicrosoftWindows.Client.WebExperience'
    )
    $removed = 0
    foreach ($app in $bloat) {
        $pkg = Get-AppxPackage -Name $app
        if ($pkg) { $pkg | Remove-AppxPackage; Ok ((T 'Удалено: {0}' 'Removed: {0}') -f $app); $removed++ }
    }
    if (-not $removed) { Ok (T 'Нечего удалять' 'Nothing to remove') }
}

# ==================================================================
if ($S.AtlasTweaks) {
    Step (T 'Твики из Atlas OS' 'Atlas OS tweaks')
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' 10
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\FTH' 'Enabled' 0
    if (Test-Path "$env:SystemRoot\System32\fthsvc.dll") { rundll32.exe fthsvc.dll,FthSysprepSpecialize }
    fsutil behavior set disablelastaccess 1 | Out-Null
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0
    Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'HungAppTimeout' '2000' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'WaitToKillAppTimeOut' '2000' 'String'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoRebootWithLoggedOnUsers' 1
    DISM.exe /Online /Set-ReservedStorageState /State:Disabled /Quiet | Out-Null
    Ok (T 'Приоритет игре, без задержек, быстрое выключение, без авто-перезагрузки и резерва 7 ГБ' 'Game priority, no delays, faster shutdown, no forced restarts or 7 GB reserve')
}

# ==================================================================
if ($S.ReduceSvchostRam) {
    Step (T 'Меньше процессов служб' 'Fewer service processes')
    # Штатная настройка Windows: службы объединяются в общие процессы, если ОЗУ меньше порога (в КБ).
    # Порог чуть больше объёма ОЗУ — объединять всегда. Одно значение, легко вернуть.
    $kb = [long][math]::Ceiling((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB) + 1024
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' $kb
    Ok (T 'Включено (после перезагрузки)' 'Enabled (after restart)')
}

# ==================================================================
if ($S.MaintenanceSchedule) {
    Step (T 'Обслуживание Windows' 'Windows maintenance')
    $mp = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance'
    Set-Reg $mp 'WakeUp' 0
    Set-Reg $mp 'Activation Boundary' '2001-01-01T23:00:00' 'String'
    Ok (T 'В 23:00, без пробуждения компьютера' 'At 23:00, without waking the PC')
}

# ==================================================================
if ($S.DisableAppArchiving) {
    Step (T 'Архивация приложений' 'App archiving')
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx' 'AllowAutomaticAppArchiving' 0
    Ok (T 'Выключена' 'Off')
}

# ==================================================================
if ($S.DisableRemoteAssist) {
    Step (T 'Удалённый помощник' 'Remote Assistance')
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp' 0
    Ok (T 'Выключен' 'Off')
}

# ==================================================================
if ($S.DisableDeviceEncryption) {
    Step (T 'Шифрование диска' 'Drive encryption')
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption' 1
    $vol = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$env:SystemDrive'"
    if ($vol) {
        $st = (Invoke-CimMethod -InputObject $vol -MethodName GetConversionStatus).ConversionStatus
        if ($st -and $st -ne 0) {
            manage-bde -off $env:SystemDrive | Out-Null
            Ok (T 'Расшифровка запущена (идёт в фоне)' 'Decryption started (runs in background)')
        } else { Ok (T 'Диск не зашифрован, автошифрование запрещено' 'Drive not encrypted, auto-encryption blocked') }
    } else { Ok (T 'Автошифрование запрещено' 'Auto-encryption blocked') }
}

# ==================================================================
#  ДРАЙВЕРЫ И ПРОГРАММЫ (нужен интернет)
# ==================================================================
function Ask-Retry([string]$what) {
    Write-Host ("   " + (T "Не получилось: $what. Если в твоей стране загрузка заблокирована — включи VPN." "Failed: $what. If downloads are blocked in your country, turn on a VPN.")) -ForegroundColor Yellow
    $r = Read-Host ("   " + (T 'Нажми Enter, чтобы повторить, или введи N, чтобы пропустить' 'Press Enter to retry, or type N to skip'))
    return ($r -notmatch '^[NnНн]')
}

function Test-Installed($namePattern) {
    $keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    return [bool](Get-ItemProperty $keys | Where-Object { $_.DisplayName -like $namePattern })
}

$script:NvidiaHandled = $false

# Файл подписан и подпись действительна, издатель — указанная организация
function Test-Publisher([string]$file, [string]$org) {
    $sig = Get-AuthenticodeSignature -FilePath $file
    return ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match ('(^|,\s*)O="?' + [regex]::Escape($org)))
}

function Install-NvidiaDriver {
    $pnp = Get-PnpDevice -PresentOnly -Class Display | Where-Object { $_.InstanceId -match 'VEN_10DE&DEV_[0-9A-Fa-f]{4}' } | Select-Object -First 1
    if (-not $pnp) { Warn (T 'Видеокарта NVIDIA не найдена' 'NVIDIA graphics card not found'); return $true }
    $name = $pnp.FriendlyName
    $null = $pnp.InstanceId -match 'DEV_([0-9A-Fa-f]{4})'
    $devId = [Convert]::ToInt32($Matches[1], 16)
    # Последние драйверы выходят для GTX 16 и RTX (код устройства от 0x1E00, начиная с Turing).
    # Для GTX 10 и старше — драйвер из Центра обновления.
    if ($devId -lt 0x1E00) {
        Warn ((T '{0}: свежие драйверы NVIDIA для неё больше не выходят — ставлю через Центр обновления' '{0}: new NVIDIA drivers no longer support it, using Windows Update') -f $name)
        return $true
    }
    try {
        # Игровой драйвер GeForce один для всех настольных RTX/GTX 16; для ноутбуков — версия notebook
        $api = 'https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=107&pfid=887&osID=57&languageCode=1033&isWHQL=1&dch=1&sort1=0&numberOfResults=1'
        $info = (Invoke-RestMethod -Uri $api -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).IDS[0].downloadInfo
        $latest = [version]$info.Version
        $url = [string]$info.DownloadURL
        if (-not $url) { throw (T 'сайт NVIDIA не вернул ссылку' 'NVIDIA site returned no link') }
        if ($hw.IsLaptop) {
            $url = $url -replace '-desktop-', '-notebook-'
            Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop | Out-Null
        }

        $cur = (Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -match 'VEN_10DE' } | Select-Object -First 1).DriverVersion
        if ($cur -and $cur -match '^\d+\.\d+\.\d+\.\d+$' -and $name -notmatch 'Microsoft Basic|Базовый') {
            $d = ($cur -replace '\.', ''); $d = $d.Substring($d.Length - 5)
            $curVer = [version]("{0}.{1}" -f $d.Substring(0, 3).TrimStart('0'), $d.Substring(3))
            if ($curVer -ge $latest) {
                Ok ((T 'Драйвер NVIDIA уже последний ({0})' 'NVIDIA driver is already the latest ({0})') -f $curVer)
                $script:NvidiaHandled = $true   # иначе Центр обновления может поставить поверх более старый
                return $true
            }
            Write-Host ((T '   Установлен {0}, доступен {1}' '   Installed {0}, available {1}') -f $curVer, $latest)
        }

        $file = Join-Path $env:TEMP "nvidia-$($info.Version).exe"
        Write-Host ((T '   Скачиваю драйвер NVIDIA {0} (~700 МБ, это займёт время)...' '   Downloading NVIDIA driver {0} (~700 MB, this takes a while)...') -f $info.Version)
        Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -ErrorAction Stop
        if (-not (Test-Publisher $file 'NVIDIA Corporation')) {
            Remove-Item $file -Force
            throw (T 'у скачанного файла нет действительной подписи NVIDIA — он удалён' 'the downloaded file has no valid NVIDIA signature, it was deleted')
        }
        Write-Host (T '   Устанавливаю (экран может мигнуть — это нормально)...' '   Installing (the screen may flicker, that is normal)...')
        $p = Start-Process -FilePath $file -ArgumentList '-passive', '-noreboot', '-noeula', 'Display.Driver' -Wait -PassThru
        Remove-Item $file -Force
        if ($p.ExitCode -in 0, 1) { Ok ((T 'Драйвер NVIDIA {0} установлен' 'NVIDIA driver {0} installed') -f $info.Version); $script:NvidiaHandled = $true; return $true }
        Warn ((T 'Установщик NVIDIA завершился с кодом {0}' 'NVIDIA installer exited with code {0}') -f $p.ExitCode)
        return $false
    } catch {
        Warn ((T 'Не удалось скачать драйвер NVIDIA: {0}' 'Could not download NVIDIA driver: {0}') -f $_.Exception.Message)
        return $false
    }
}

function Install-WUDrivers {
    try {
        $session  = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        Write-Host (T '   Ищу драйверы в Центре обновления Windows...' '   Searching Windows Update for drivers...')
        $res  = $searcher.Search("IsInstalled=0 and Type='Driver'")
        $coll = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $res.Updates) {
            if ($u.Title -match 'NVIDIA' -and $script:NvidiaHandled) { continue }
            if (-not $u.EulaAccepted) { $u.AcceptEula() }
            [void]$coll.Add($u)
            Write-Host "     - $($u.Title)"
        }
        if ($coll.Count -eq 0) { Ok (T 'Все драйверы уже установлены' 'All drivers are already installed'); return $true }
        $dl = $session.CreateUpdateDownloader(); $dl.Updates = $coll; [void]$dl.Download()
        $inst = $session.CreateUpdateInstaller(); $inst.Updates = $coll
        $res2 = $inst.Install()
        $okCount = 0
        for ($i = 0; $i -lt $coll.Count; $i++) {
            $rc = $res2.GetUpdateResult($i).ResultCode
            if ($rc -eq 2 -or $rc -eq 3) { $okCount++ } else { Warn ((T 'Не установился: {0}' 'Not installed: {0}') -f $coll.Item($i).Title) }
        }
        Ok ((T 'Установлено драйверов: {0} из {1}' 'Drivers installed: {0} of {1}') -f $okCount, $coll.Count)
        return ($okCount -eq $coll.Count)
    } catch {
        Warn ((T 'Центр обновления не ответил: {0}' 'Windows Update did not respond: {0}') -f $_.Exception.Message)
        return $false
    }
}

function Install-WingetApp($name, $id) {
    winget list --id $id -e --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) { Ok ((T '{0} уже установлен' '{0} is already installed') -f $name); return $true }
    Write-Host ((T '   Устанавливаю {0}...' '   Installing {0}...') -f $name)
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) { Ok $name; return $true }
    Warn ((T '{0} не установился (код {1})' '{0} failed to install (code {1})') -f $name, $LASTEXITCODE)
    return $false
}

# AmneziaVPN, если не встаёт через winget, — с GitHub (официальные релизы)
function Install-AmneziaGitHub {
    if (Test-Installed '*Amnezia*') { return $true }
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/amnezia-vpn/amnezia-client/releases/latest' -Headers @{ 'User-Agent' = 'optimizer-pc' } -ErrorAction Stop
        $asset = $rel.assets | Where-Object { $_.name -match 'windows_x64\.exe$' } | Select-Object -First 1
        if (-not $asset) { throw 'no installer' }
        $file = Join-Path $env:TEMP $asset.name
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $file -UseBasicParsing -ErrorAction Stop
        # GitHub отдаёт SHA-256 файла релиза — сверяем; подпись, если есть, должна быть действительной
        if ([string]$asset.digest -match '^sha256:([0-9a-fA-F]{64})$' -and (Get-FileHash $file -Algorithm SHA256).Hash -ne $Matches[1]) {
            Remove-Item $file -Force; throw 'hash mismatch'
        }
        if ((Get-AuthenticodeSignature -FilePath $file).Status -notin 'Valid', 'NotSigned') { Remove-Item $file -Force; throw 'bad signature' }
        Write-Host (T '   Откроется установщик AmneziaVPN — пройди его (Далее -> Установить).' '   The AmneziaVPN installer will open, click through it (Next -> Install).') -ForegroundColor Yellow
        Start-Process -FilePath $file -Wait
        return (Test-Installed '*Amnezia*')
    } catch { return $false }
}

$gpuVendors = $hw.Vendors
if ($S.InstallGpuDriver) {
    Step (T 'Драйвер видеокарты' 'Graphics driver')
    if ($gpuVendors -contains 'nvidia') {
        $ok = Install-NvidiaDriver
        while (-not $ok -and (Ask-Retry (T 'драйвер NVIDIA' 'NVIDIA driver'))) { $ok = Install-NvidiaDriver }
        if (-not $ok) { $failed += (T 'Драйвер NVIDIA (nvidia.com/drivers)' 'NVIDIA driver (nvidia.com/drivers)') }
    }
    # Встроенная графика Ryzen рядом с NVIDIA — не повод отправлять на сайт AMD
    if ($gpuVendors -contains 'amd' -and $gpuVendors -notcontains 'nvidia') {
        Warn (T 'AMD не даёт скачивать драйвер автоматически. Сейчас откроется официальная страница — скачай «AMD Software: Adrenalin Edition» (кнопка Auto-Detect).' 'AMD does not allow automatic driver downloads. The official page will open: download "AMD Software: Adrenalin Edition" (Auto-Detect button).')
        Write-Host (T '   Пока ставлю базовый драйвер через Центр обновления.' '   Meanwhile a basic driver is installed via Windows Update.')
        Start-Process 'https://www.amd.com/en/support/download/drivers.html'
    }
    if ($gpuVendors -contains 'intel' -and -not ($gpuVendors | Where-Object { $_ -in 'nvidia', 'amd' })) {
        Ok (T 'Графика Intel: драйвер поставится через Центр обновления (или Intel Driver Assistant из каталога программ)' 'Intel graphics: driver comes via Windows Update (or Intel Driver Assistant from the program list)')
    }
}

if ($S.InstallWUDrivers) {
    Step (T 'Остальные драйверы (Центр обновления Windows)' 'Other drivers (Windows Update)')
    if (-not (Install-WUDrivers)) { $failed += (T 'Драйверы из Центра обновления' 'Drivers from Windows Update') }
}

if ($P.Count -gt 0) {
    Step (T 'Программы через winget' 'Programs via winget')
    if (-not (Get-Command winget)) {
        Write-Host (T '   winget не найден, пробую активировать...' '   winget not found, trying to register it...')
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe
        Start-Sleep -Seconds 5
    }
    if (-not (Get-Command winget)) {
        Warn (T 'winget недоступен. Обнови «Установщик приложений» (App Installer) в Microsoft Store и запусти настройку ещё раз.' 'winget is unavailable. Update "App Installer" in the Microsoft Store and run setup again.')
        $failed += @($P.Keys)
    } else {
        # VPN первым: он может понадобиться для остальных загрузок
        $order = @($P.Keys | Sort-Object { if ($_ -eq 'AmneziaVPN') { 0 } else { 1 } })
        $progFailed = @()
        foreach ($name in $order) {
            $ok = Install-WingetApp $name $P[$name]
            if (-not $ok -and $name -eq 'AmneziaVPN') { $ok = Install-AmneziaGitHub; if ($ok) { Ok 'AmneziaVPN (GitHub)' } }
            if (-not $ok) { $progFailed += $name }
        }
        if ($progFailed.Count -gt 0 -and (Ask-Retry ($progFailed -join ', '))) {
            $retry = $progFailed; $progFailed = @()
            foreach ($name in $retry) { if (-not (Install-WingetApp $name $P[$name])) { $progFailed += $name } }
        }
        $failed += $progFailed
    }
}

# ==================================================================
if ($S.DefenderGameExclusions) {
    Step (T 'Исключения Defender для игр' 'Defender exclusions for games')
    $paths = @()
    $steam = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam').InstallPath
    if (-not $steam) { $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam').SteamPath -replace '/', '\' }
    if ($steam) {
        $paths += Join-Path $steam 'steamapps'
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            Select-String -Path $vdf -Pattern '"path"\s+"(.+)"' | ForEach-Object {
                $paths += (Join-Path ($_.Matches[0].Groups[1].Value -replace '\\\\', '\') 'steamapps')
            }
        }
    }
    # Типичные папки игр на всех локальных дисках
    foreach ($drv in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
        foreach ($sub in 'SteamLibrary\steamapps', 'Games', 'Epic Games', 'Riot Games', 'XboxGames') {
            $paths += "$($drv.DeviceID)\$sub"
        }
    }
    $paths += "$env:ProgramFiles\Epic Games", "$env:ProgramFiles\Riot Games", "$env:ProgramFiles\EA Games", "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games"
    if ($gpuVendors -contains 'nvidia') { $paths += "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache" }
    if ($gpuVendors -contains 'amd') { $paths += "$env:LOCALAPPDATA\AMD\DxCache", "$env:LOCALAPPDATA\AMD\DxcCache", "$env:LOCALAPPDATA\AMD\VkCache" }
    $n = 0
    foreach ($pth in ($paths | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $pth) { Add-MpPreference -ExclusionPath $pth; Ok ((T 'Исключено: {0}' 'Excluded: {0}') -f $pth); $n++ }
    }
    if (-not $n) { Ok (T 'Папок с играми пока нет — запусти настройку снова после установки игр' 'No game folders yet, run setup again after installing games') }
}

# ==================================================================
if ($S.DisableGpuHDAudio) {
    Step (T 'Звук через видеокарту' 'GPU audio')
    $hda = Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match '^HDAUDIO\\.*VEN_(10DE|1002)' -and $_.Status -eq 'OK' }
    if ($hda) {
        $hda | Disable-PnpDevice -Confirm:$false
        Ok ((T 'Отключено: {0}' 'Disabled: {0}') -f ($hda.FriendlyName -join ', '))
    } else { Ok (T 'Устройство не найдено или уже отключено' 'Device not found or already disabled') }
}

# ==================================================================
if ($S.DiskHealthWatch) {
    Step (T 'Слежение за здоровьем дисков' 'Disk health monitoring')
    $dir = "$env:ProgramData\OptimizerPC\DiskWatch"
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $msgTitle = T 'Проверка дисков' 'Disk check'
    $msgBody  = T 'Проблемы с диском:' 'Disk problems:'
    $msgTail  = T 'Скопируй важные файлы с этого диска и проверь его в CrystalDiskInfo.' 'Back up important files from this disk and check it in CrystalDiskInfo.'
    $check = @"
`$problems = @()
foreach (`$d in Get-PhysicalDisk) {
    `$rc = `$d | Get-StorageReliabilityCounter
    if (`$d.HealthStatus -ne 'Healthy') { `$problems += "`$(`$d.FriendlyName): `$(`$d.HealthStatus)" }
    if (`$rc.Wear -ge 80) { `$problems += "`$(`$d.FriendlyName): wear `$(`$rc.Wear)%" }
    if (`$rc.ReadErrorsUncorrected -gt 0) { `$problems += "`$(`$d.FriendlyName): uncorrectable read errors (`$(`$rc.ReadErrorsUncorrected))" }
}
"`$(Get-Date -Format 'yyyy-MM-dd HH:mm')  `$(if (`$problems) { `$problems -join '; ' } else { 'OK' })" | Add-Content '$dir\log.txt'
if (`$problems) {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show("$msgBody``n``n" + (`$problems -join "``n") + "``n``n$msgTail", '$msgTitle', 'OK', 'Warning') | Out-Null
}
"@
    [System.IO.File]::WriteAllText("$dir\check.ps1", $check, (New-Object System.Text.UTF8Encoding($true)))
    $action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$dir\check.ps1`""
    $trigger   = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 19:00
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
    $settings  = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries
    Register-ScheduledTask -TaskName 'OptimizerPC Disk Check' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    if (Get-ScheduledTask -TaskName 'OptimizerPC Disk Check') { Ok (T 'Проверка каждое воскресенье в 19:00 (или при следующем включении)' 'Check every Sunday at 19:00 (or at next start)') }
    else { Warn (T 'Не удалось создать задачу' 'Could not create the task') }
}

# ==================================================================
if ($S.MaintenanceShortcut) {
    Step (T 'Ярлык обслуживания' 'Maintenance shortcut')
    $lnkName = T 'Запустить обслуживание' 'Run maintenance'
    $lnk = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\$lnkName.lnk"
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut($lnk)
    $sc.TargetPath = "$env:SystemRoot\System32\MSchedExe.exe"
    $sc.Arguments = 'Start'
    $sc.IconLocation = "$env:SystemRoot\System32\shell32.dll,316"
    $sc.Description = T 'Запустить обслуживание Windows сейчас, пока ты не играешь' 'Run Windows maintenance now, while you are not playing'
    $sc.Save()
    Ok ((T 'В меню Пуск: «{0}»' 'In Start: "{0}"') -f $lnkName)
}

# ==================================================================
if ($S.GpuMsiMode) {
    Step (T 'MSI-режим для видеокарты' 'MSI mode for the GPU')
    $gpus = Get-PnpDevice -PresentOnly | Where-Object { $_.Class -eq 'Display' -and $_.InstanceId -match 'VEN_10DE' }
    foreach ($g in $gpus) {
        $msi = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        Set-Reg $msi 'MSISupported' 1
        if ((Get-ItemProperty -LiteralPath $msi -Name 'MSISupported').MSISupported -eq 1) { Ok ((T 'Включён для {0} (после перезагрузки)' 'Enabled for {0} (after restart)') -f $g.FriendlyName) }
        else { Warn ((T 'Не удалось включить для {0}' 'Could not enable for {0}') -f $g.FriendlyName) }
    }
}

# ==================================================================
if ($S.NicNoInterruptModeration) {
    Step 'Interrupt Moderation'
    foreach ($a in Get-WiredAdapters) {
        $im = Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties | Where-Object { $_.RegistryKeyword -eq '*InterruptModeration' }
        if ($im) {
            Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword '*InterruptModeration' -RegistryValue 0 -NoRestart
            if (-not $S.NicPowerSaving) { Restart-NetAdapter -Name $a.Name }
            Ok ((T 'Выключено для: {0}' 'Disabled for: {0}') -f $a.InterfaceDescription)
        } else { Warn ((T 'У {0} нет такой настройки' '{0} has no such setting') -f $a.InterfaceDescription) }
    }
}

# ==================================================================
if ($S.NicPowerSaving) {
    Step (T 'Сетевая карта' 'Network adapter')
    $keys = '*EEE', 'EEE', 'AdvancedEEE', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode', 'EnablePME', '*SelectiveSuspend'
    foreach ($a in Get-WiredAdapters) {
        $props = @(Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties | Where-Object { $keys -contains $_.RegistryKeyword })
        foreach ($pr in $props) {
            Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $pr.RegistryKeyword -RegistryValue 0 -NoRestart
        }
        Disable-NetAdapterPowerManagement -Name $a.Name -NoRestart
        Restart-NetAdapter -Name $a.Name
        Ok ((T '{0}: энергосбережение выключено ({1} парам.)' '{0}: power saving off ({1} settings)') -f $a.InterfaceDescription, $props.Count)
    }
}

# ==================================================================
# Лимитное подключение — в самом конце, чтобы не мешать загрузкам
if ($S.MeteredConnection) {
    Step (T 'Лимитное подключение' 'Metered connection')
    for ($i = 0; $i -lt 30; $i++) {
        if (Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }) { break }
        Start-Sleep -Seconds 1
    }
    $meteredOk = $false
    foreach ($a in Get-WiredAdapters | Where-Object { $_.Status -eq 'Up' }) {
        $parent = "HKLM:\SOFTWARE\Microsoft\DusmSvc\Profiles\$($a.InterfaceGuid)"
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -Path $parent -Force | Out-Null }
        $path = "$parent\*"
        if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $parent -Name '*' -Force | Out-Null }
        New-ItemProperty -LiteralPath $path -Name 'UserCost' -Value 2 -PropertyType DWord -Force | Out-Null
        if ((Get-ItemProperty -LiteralPath $path -Name 'UserCost').UserCost -eq 2) { Ok ((T 'Включено для: {0}' 'Enabled for: {0}') -f $a.Name); $meteredOk = $true }
    }
    Restart-Service DusmSvc -Force
    if (-not $meteredOk) { Warn (T 'Для Wi-Fi включи вручную: Параметры -> Сеть и Интернет -> Wi-Fi -> свойства сети -> «Лимитное подключение»' 'For Wi-Fi enable it manually: Settings -> Network & internet -> Wi-Fi -> network properties -> "Metered connection"') }
}

# ==================================================================
Step (T 'Перезапуск проводника' 'Restarting Explorer')
Stop-Process -Name explorer -Force
Ok (T 'Готово' 'Done')

# ==================================================================
if ($S.GuidesToDesktop) {
    Step (T 'Гайд на рабочий стол' 'Guide to desktop')
    $src = Join-Path $PSScriptRoot 'Guide.html'
    if (Test-Path $src) {
        $dst = Join-Path $desk (T 'Гайд по настройке ПК.html' 'PC tuning guide.html')
        Copy-Item $src $dst -Force
        Ok ((T 'На рабочем столе: «{0}»' 'On the desktop: "{0}"') -f (Split-Path $dst -Leaf))
    } else { Warn (T 'Файл гайда не найден' 'Guide file not found') }
}

if ($failed.Count -gt 0) {
    $txt = @((T 'Это не установилось автоматически — поставь вручную с официальных сайтов.' 'These were not installed automatically, install them manually from the official sites.'),
             (T 'Если сайт заблокирован в твоей стране, может понадобиться VPN.' 'If a site is blocked in your country, you may need a VPN.'), '') + ($failed | ForEach-Object { "- $_" })
    Set-Content -Path (Join-Path $desk (T 'Что не установилось.txt' 'Not installed.txt')) -Value $txt -Encoding UTF8
}

Write-Host "`n==============================================" -ForegroundColor Green
Write-Host ("   " + (T 'ВСЁ ГОТОВО' 'ALL DONE')) -ForegroundColor Green
Write-Host "==============================================" -ForegroundColor Green
if ($failed.Count -gt 0) { Warn ((T 'Поставь вручную: {0} (список на рабочем столе)' 'Install manually: {0} (list on the desktop)') -f ($failed -join ', ')) }
Write-Host (T 'Лог: optimizer-log.txt на рабочем столе.' 'Log: optimizer-log.txt on the desktop.')
Write-Host (T 'Откатить всё: приложение -> Инструменты -> «Откатить настройку».' 'Undo everything: app -> Tools -> "Undo setup".')
Stop-Transcript | Out-Null

$r = Read-Host ("`n" + (T 'Для применения изменений нужна перезагрузка. Перезагрузить сейчас? (Y/N)' 'A restart is needed to apply the changes. Restart now? (Y/N)'))
if ($r -match '^[YyДд]') { Restart-Computer -Force }
