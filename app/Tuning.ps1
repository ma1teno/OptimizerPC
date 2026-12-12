# Selection files are data only. Missing switches never inherit unrelated defaults.
function Test-SetupSelection($selection) {
    if ($null -eq $selection -or $selection.Toggles -isnot [pscustomobject]) { return $false }
    $known = 0
    foreach ($section in 'Toggles', 'Remove', 'Programs') {
        $items = $selection.$section
        if ($null -eq $items) { continue }
        if ($items -isnot [pscustomobject]) { return $false }
        $kind = switch ($section) { 'Toggles' { 'Toggle' } 'Remove' { 'Remove' } 'Programs' { 'Program' } }
        $names = @($Options | Where-Object Kind -eq $kind | ForEach-Object Name)
        foreach ($prop in $items.PSObject.Properties) {
            if ($prop.Value -isnot [bool] -or $names -notcontains $prop.Name) { return $false }
            if ($prop.Value) { $known++ }
        }
    }
    if ($selection.Toggles.StartupBatch -and -not (Test-StartupBatch $selection.Startup)) { return $false }
    return ($known -gt 0)
}

function Test-ExplorerRestart($names) {
    return [bool]($names | Where-Object { $_ -in 'CleanTaskbar','ClassicContextMenu','DarkTheme','ExplorerTweaks','PrivacyTweaks','ReduceDesktopEffects','AtlasTweaks','DisableWidgets','HideSearchHighlights' })
}

function Get-QuickFixes($scan) {
    # Never infer a problem from an unreadable or missing value.
    if ($scan.GameOff) { 'GamingTweaks' }
    if ($scan.WindowOff -and $scan.Build -ge 22621) { 'WindowedOptimizations' }
    if ($scan.PowerSaver -and -not $scan.OnBattery -and -not $scan.Audit.PowerTools.Count) { 'FixPowerSaver' }
    if ($scan.PageOff -and $scan.FreeGB -ge 10) { 'AutomaticPagefile' }
}

function Get-TuningSnapshot {
    $data = [ordered]@{
        Captured = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        GameOff = (Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled') -eq 0
        WindowOff = [string](Get-RegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings') -match '(^|;)\s*SwapEffectUpgradeEnable=0(;|$)'
        PowerSaver = (Get-ActiveScheme) -eq 'a1841308-3541-4fab-bc81-f71556f20b4a'
        OnBattery = $false
        DriverAlerts = @()
        MaxCpu = (Get-PowerIndex 'SUB_PROCESSOR' 'PROCTHROTTLEMAX').Ac
        PageOff = Test-PagefileDisabled
        Startup = $null
        Available = $null
        Commit = $null
        FreeGB = $null
        Displays = @()
        Recorders = @()
        Time = Get-Date -Format 'HH:mm:ss'
    }
    try {
        $mem = $OptDisplayType::ReadLoad()
        if ($mem.CommitLimit -gt 0) {
            $data.Commit = [math]::Round(100.0 * $mem.CommittedBytes / $mem.CommitLimit)
            $data.Available = [math]::Round($mem.AvailableMBytes / 1024, 1)
        }
    } catch { Skip-LastError }
    try { $data.Startup = @(Get-StartupApps | Where-Object Enabled).Count } catch { Skip-LastError }
    try { $data.FreeGB = [math]::Round((Get-PSDrive $env:SystemDrive.TrimEnd(':') -ErrorAction Stop).Free / 1GB, 1) } catch { Skip-LastError }
    try { $data.Displays = @($OptDisplayType::Get()) } catch { Skip-LastError }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $data.OnBattery = [Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -ne 'Online'
    } catch { Skip-LastError; $data.OnBattery = $true }
    try {
        $data.DriverAlerts = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.ConfigManagerErrorCode -gt 0 -or $_.Name -match 'Basic Display|Базовый видеоадаптер' } | ForEach-Object Name)
    } catch { Skip-LastError }
    $data.Build = [int](Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'CurrentBuild')
    $data.Recorders = @(Get-Process -Name 'obs64','obs32','NVIDIA Overlay','GameBar','GameBarFTServer','RTSS','Discord','Medal','Overwolf','RadeonSoftware','steamwebhelper' -ErrorAction Ignore |
        ForEach-Object ProcessName | Sort-Object -Unique)
    $data.Audit = Get-LocalAudit
    return [pscustomobject]$data
}

# Measure whole-system headroom without hooking or polling individual games.
function Get-LoadSummary($samples) {
    $valid = @($samples | Where-Object { $_.CommitLimit -gt 0 -and $null -ne $_.AvailableMBytes })
    if ($valid.Count -lt 2) { return }
    $previous = $valid[0]
    $busy = 0.0; $total = 0.0; $peak = 0.0
    $lowest = $previous.AvailableMBytes; $maxCommit = 0.0
    foreach ($s in $valid) {
        $lowest = [Math]::Min([double]$lowest, [double]$s.AvailableMBytes)
        $maxCommit = [Math]::Max($maxCommit, 100.0 * $s.CommittedBytes / $s.CommitLimit)
        $elapsed = $s.Total - $previous.Total
        $idle = $s.Idle - $previous.Idle
        $previous = $s
        if ($elapsed -le 0 -or $idle -lt 0 -or $idle -gt $elapsed) { continue }
        $busy += $elapsed - $idle; $total += $elapsed
        $peak = [Math]::Max($peak, 100.0 * ($elapsed - $idle) / $elapsed)
    }
    if ($total -le 0) { return }
    [pscustomobject]@{
        Cpu = [Math]::Round(100.0 * $busy / $total)
        PeakCpu = [Math]::Round($peak)
        MinRam = [Math]::Round($lowest / 1024, 1)
        MaxCommit = [Math]::Round($maxCommit)
        Samples = $valid.Count
        Time = Get-Date -Format 'HH:mm:ss'
    }
}

function Get-SelectionSummary($values, $unavailable) {
    $on = @($Options | Where-Object { $values[$_.Name] -and -not $unavailable[$_.Name] })
    [pscustomobject]@{
        Total = $on.Count
        Remove = @($on | Where-Object Kind -eq 'Remove').Count
        Install = @($on | Where-Object Kind -eq 'Program').Count
        Drivers = @($on | Where-Object Name -in 'InstallGpuDriver','InstallWUDrivers').Count
        Sensitive = @($on | Where-Object Name -in 'DisableMemoryIntegrity','DefenderGameExclusions','DisableDeviceEncryption','RemoveOneDrive','AtlasTweaks','DisableGpuHDAudio','BlockDriverUpdates' | ForEach-Object { Get-OptTitle $_ })
    }
}

function Get-PlanConflict($values) {
    foreach ($service in 'Fax','MapsBroker','WMPNetworkSvc') {
        if ($values["Manual$service"] -and $values["Pause$service"]) {
            T "Выбери одно действие для $service." "Choose one action for $service."
        }
    }
    if ($values.PrivacyTweaks -and ($values.AdIdentifierOff -or $values.HideWindowsTips)) {
        T '«Приватность и реклама» уже включает рекламный идентификатор и подсказки. Выбери общий пункт или отдельные.' 'Privacy and ads already includes advertising ID and tips. Choose the bundle or the individual settings.'
    }
    if ($values.FixPowerSaver -and $values.UltimatePowerPlan) {
        T 'Выбери только одну схему питания в разделе игр.' 'Choose only one power plan under Gaming.'
    }
    if ($values.InstallWUDrivers -and $values.BlockDriverUpdates) {
        T 'Установка и блокировка драйверов через Windows Update выбраны вместе.' 'Windows Update driver installation and blocking are both selected.'
    }
}

function Get-SmartAdvice($scan) {
    if ($scan.GameOff) { T 'Игровой режим выключен. Windows сможет отдавать приоритет игре.' 'Game Mode is off. Let Windows prioritize games.' }
    if ($scan.WindowOff -and $scan.Build -ge 22621) { T 'Включить современный вывод кадров для совместимых оконных игр DX10/11.' 'Enable modern presentation for compatible DX10/11 windowed games.' }
    if ($scan.PowerSaver -and -not $scan.OnBattery -and -not $scan.Audit.PowerTools.Count) { T 'Перейти с экономии энергии на сбалансированное питание.' 'Switch from Power saver to Balanced.' }
    if ($scan.PageOff -and $scan.FreeGB -ge 10) { T 'Подкачка выключена. Дать Windows управлять ею для запаса виртуальной памяти.' 'Paging is off. Allow Windows to manage the page file for more commit headroom.' }
}

# Each change is an independent, journalled switch.
Add-Opt PcieLinkPower games $false 'Отключить энергосбережение PCIe от сети' 'Turn off PCIe link power saving on AC' `
    'Только для проверки задержек перехода устройств между режимами питания. Может повысить расход энергии и нагрев. Сравни плавность до и после.' `
    'Test device power transition latency. Can increase power use and heat. Compare frame times before and after.' -Optional -Order 16 -Apply {
    $old = Get-PowerIndex SUB_PCIEXPRESS ASPM
    if ($null -eq $old.Ac) { throw (T 'Настройка PCIe недоступна' 'PCIe setting unavailable') }
    if ($old.Ac -ne 0) { Set-PowerIndex SUB_PCIEXPRESS ASPM 0 -AcOnly }
    $now = Get-PowerIndex SUB_PCIEXPRESS ASPM
    if ($now.Ac -ne 0 -or $now.Dc -ne $old.Dc) { throw 'PCIe ASPM' }
    Ok (T 'Энергосбережение PCIe от сети выключено' 'AC PCIe link power saving disabled')
} -Test { (Get-PowerIndex SUB_PCIEXPRESS ASPM).Ac -eq 0 }

Add-Opt RestoreCpuCeiling games $false 'Вернуть максимум CPU до 100% от сети' 'Restore the AC processor ceiling to 100%' `
    'Для схем с заниженным максимумом CPU. Минимум и питание от батареи сохраняются. Под нагрузкой могут вырасти нагрев и шум. Оставь выключенным, если ограничение задано намеренно.' `
    'For a capped CPU power plan. Keeps minimum and battery settings. May increase heat and fan noise under load. Keep off if the cap is intentional.' -Optional -Order 15 -Apply {
    $index = Get-PowerIndex 'SUB_PROCESSOR' 'PROCTHROTTLEMAX'
    if ($null -eq $index.Ac -or $index.Ac -lt 0 -or $index.Ac -gt 100) { throw (T 'Не удалось прочитать предел CPU' 'Cannot read CPU ceiling') }
    if ($index.Ac -ne 100) { Set-PowerIndex 'SUB_PROCESSOR' 'PROCTHROTTLEMAX' 100 -AcOnly }
    $after = Get-PowerIndex 'SUB_PROCESSOR' 'PROCTHROTTLEMAX'
    if ($after.Ac -ne 100 -or $after.Dc -ne $index.Dc) { throw (T 'Проверь схему питания' 'Check the power plan') }
    Ok (T 'Максимум CPU от сети установлен на 100%' 'AC processor ceiling set to 100%')
} -Test { (Get-PowerIndex 'SUB_PROCESSOR' 'PROCTHROTTLEMAX').Ac -eq 100 }

Add-Opt LimitBackgroundDownloads network $false 'Фоновые обновления Windows до 1 024 КБ/с' 'Limit Windows background downloads to 1,024 KB/s' `
    'Для загруженного канала. Общий предел для фоновых загрузок Delivery Optimization на этом ПК. Обновления займут больше времени. Не ограничивает загрузки Steam и браузера.' `
    'For a busy connection. Caps combined Delivery Optimization background traffic on this PC. Updates may take longer. Does not limit Steam or browser downloads.' -Requires winpolicy -Optional -Apply {
    $path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
    Set-Reg $path 'DOMaxBackgroundDownloadBandwidth' 1024
    Ok (T 'Задан лимит фоновых загрузок Windows' 'Windows background download limit configured')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DOMaxBackgroundDownloadBandwidth') -eq 1024 }

Add-Opt DisableWidgets privacy $false 'Отключить панель виджетов Windows' 'Disable the Windows Widgets board' `
    'Скрывает виджеты и их ленту для всех пользователей. Пакеты остаются установленными. После отката перезайди в Windows.' `
    'Disables widgets and their feed for all users. Keeps packages installed. Sign out after undo.' -Requires winpolicy -Optional -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Ok (T 'Панель виджетов отключена политикой' 'Widgets disabled by policy')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests') -eq 0 }

Add-Opt HideSearchHighlights privacy $false 'Убрать подборки из поиска Windows' 'Turn off Windows search highlights' `
    'Отключает динамические подборки и иллюстрации для всех пользователей. Поиск файлов и индексирование продолжают работать.' `
    'Removes dynamic highlights and illustrations for all users. Keeps file search and indexing.' -Requires winpolicy -Optional -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'EnableDynamicContentInWSB' 0
    Ok (T 'Подборки поиска отключены' 'Search highlights disabled')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'EnableDynamicContentInWSB') -eq 0 }

Add-Opt SleepEdgeTabs games $false 'Усыплять неактивные вкладки Edge через 5 минут' 'Put idle Edge tabs to sleep after 5 minutes' `
    'Помогает освободить память, если браузер остаётся открытым во время игры. Политика для всего ПК. Не действует в профиле с личной учётной записью Microsoft. Edge может оставить активными вкладки с видео и звуком.' `
    'Can free memory if Edge stays open while gaming. PC policy. Does not apply to profiles signed in with a personal Microsoft account. Audio and video tabs may stay active.' -Optional -Apply {
    $path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    Set-Reg $path 'SleepingTabsEnabled' 1
    Set-Reg $path 'SleepingTabsTimeout' 300
    Ok (T 'Для Edge задан таймер сна вкладок 5 минут' 'Edge sleeping tab timeout set to 5 minutes')
} -Test {
    (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'SleepingTabsEnabled') -eq 1 -and
    (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'SleepingTabsTimeout') -eq 300
}

# Only voluntary, temporary pauses. Never change service startup type or stop dependents.
function Stop-OptionalService([ValidateSet('Fax','MapsBroker','WMPNetworkSvc')][string]$name) {
    $svc = Get-Service -Name $name -ErrorAction Stop
    if ($svc.Status -eq 'Stopped') { Info (T 'Служба уже остановлена.' 'Service already stopped.'); return }
    if ($svc.Status -ne 'Running' -or -not $svc.CanStop -or ($svc.DependentServices | Where-Object Status -ne 'Stopped')) {
        throw (T 'Служба занята или от неё зависят другие службы.' 'Service is busy or has active dependents.')
    }
    Add-UndoEntry @{ Type='svc'; Key="svc|$name"; Name=$name; WasRunning=$true }
    Stop-Service -Name $name -ErrorAction Stop
    Ok (T 'Служба временно остановлена. Тип запуска сохранён.' 'Service stopped temporarily. Startup type preserved.')
}
$pauseRu = 'Только если функция не нужна. Служба может запуститься снова по запросу или при перезагрузке. Можно вернуть через откат.'
$pauseEn = 'Only when unused. Windows may restart the service on demand or on reboot. Undo can start it again.'
Add-Opt PauseFax system $false 'Приостановить службу факса' 'Stop fax service for now' $pauseRu $pauseEn -Optional -Requires faxsvc -Apply { Stop-OptionalService Fax } -Test { (Get-Service -Name Fax -ErrorAction Ignore).Status -eq 'Stopped' }
Add-Opt PauseMapsBroker system $false 'Приостановить службу загруженных карт' 'Stop offline map service for now' $pauseRu $pauseEn -Optional -Requires mapsvc -Apply { Stop-OptionalService MapsBroker } -Test { (Get-Service -Name MapsBroker -ErrorAction Ignore).Status -eq 'Stopped' }
Add-Opt PauseWMPNetworkSvc system $false 'Приостановить общий доступ к медиатеке' 'Stop media sharing for now' $pauseRu $pauseEn -Optional -Requires mediasvc -Apply { Stop-OptionalService WMPNetworkSvc } -Test { (Get-Service -Name WMPNetworkSvc -ErrorAction Ignore).Status -eq 'Stopped' }
