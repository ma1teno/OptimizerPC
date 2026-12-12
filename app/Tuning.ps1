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
    return ($known -gt 0)
}

function Test-ExplorerRestart($names) {
    return [bool]($names | Where-Object { $_ -in 'CleanTaskbar','ClassicContextMenu','DarkTheme','ExplorerTweaks','PrivacyTweaks','ReduceDesktopEffects','AtlasTweaks','DisableWidgets','HideSearchHighlights' })
}

function Get-QuickFixes($scan) {
    # Never infer a problem from an unreadable or missing value.
    if ($scan.GameOff) { 'GamingTweaks' }
    if ($scan.WindowOff) { 'WindowedOptimizations' }
    if ($scan.PowerSaver) { 'FixPowerSaver' }
    if ($scan.PageOff) { 'AutomaticPagefile' }
}

function Get-TuningSnapshot {
    $data = [ordered]@{
        GameOff = (Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled') -eq 0
        WindowOff = [string](Get-RegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings') -match '(^|;)\s*SwapEffectUpgradeEnable=0(;|$)'
        PowerSaver = (Get-ActiveScheme) -eq 'a1841308-3541-4fab-bc81-f71556f20b4a'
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
    $data.Recorders = @(Get-Process -Name 'obs64','obs32','NVIDIA Overlay','GameBar','GameBarFTServer','RTSS','Discord','Medal','Overwolf','RadeonSoftware','steamwebhelper' -ErrorAction Ignore |
        ForEach-Object ProcessName | Sort-Object -Unique)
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

function Measure-SystemLoad([int]$seconds = 60) {
    $samples = for ($i = 0; $i -le $seconds; $i++) {
        if ($i) { Start-Sleep -Milliseconds 1000 }
        $sample = $OptDisplayType::ReadLoad()
        if ($null -eq $sample) { return }
        $sample
    }
    Get-LoadSummary $samples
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

# Each change is an independent, journalled switch.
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
