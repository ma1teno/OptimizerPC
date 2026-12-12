# ==================================================================
#  СПИСОК НАСТРОЕК И ПРОГРАММ — общий для окна, настройки, проверки и отката.
#  Каждый пункт целиком описан здесь:
#   Default  — включено ли по умолчанию (набор «Рекомендуемые»)
#   Laptop   — значение по умолчанию на ноутбуке (если отличается)
#   Optional — пометка «по желанию»: есть плюсы и минусы
#   Requires — nvidia / gpu / ethernet / gpuaudio / desktop (иначе пункт недоступен)
#   Min/Max  — входит ли в наборы «Минимум» / «Максимум» (в «Максимум» входит и всё рекомендуемое)
#   Order    — очерёдность при настройке (0 — первым, 100 — последним; по умолчанию 50)
#   Apply    — что сделать. Изменения через Set-Reg и другие функции Engine.ps1
#              запоминаются, поэтому откат по пункту работает сам.
#   Test     — применено ли сейчас (для бейджа «уже так» и проверки результата)
# ==================================================================

. (Join-Path $PSScriptRoot 'Performance.ps1')

$Categories = @(
    [pscustomobject]@{ Key = 'programs'; Ru = 'Программы';                 En = 'Programs' }
    [pscustomobject]@{ Key = 'drivers';  Ru = 'Драйверы';                  En = 'Drivers' }
    [pscustomobject]@{ Key = 'games';    Ru = 'Игры и производительность'; En = 'Gaming & performance' }
    [pscustomobject]@{ Key = 'network';  Ru = 'Сеть и звук';               En = 'Network & sound' }
    [pscustomobject]@{ Key = 'privacy';  Ru = 'Приватность и вид';         En = 'Privacy & look' }
    [pscustomobject]@{ Key = 'apps';     Ru = 'Удаление приложений';       En = 'Remove apps' }
    [pscustomobject]@{ Key = 'system';   Ru = 'Система и диски';           En = 'System & disks' }
)

$Options = New-Object System.Collections.ArrayList
function Add-Opt {
    param([string]$Name, [string]$Cat, [bool]$Default, [string]$Ru, [string]$En, [string]$DescRu, [string]$DescEn,
          [switch]$Optional, [string]$Requires = '', $Laptop = $null, [int]$Order = 50, [switch]$Min, [switch]$Max,
          [scriptblock]$Apply, [scriptblock]$Test, [switch]$TestNeedsAdmin)
    [void]$Options.Add([pscustomobject]@{
        Kind = 'Toggle'; Name = $Name; Cat = $Cat; Default = $Default; Laptop = $Laptop
        Ru = $Ru; En = $En; DescRu = $DescRu; DescEn = $DescEn; Optional = [bool]$Optional; Requires = $Requires
        Order = $Order; Index = $Options.Count; Min = [bool]$Min; Max = [bool]$Max
        Apply = $Apply; Test = $Test; TestNeedsAdmin = [bool]$TestNeedsAdmin
    })
}

. (Join-Path $PSScriptRoot 'Tuning.ps1')
. (Join-Path $PSScriptRoot 'Operations.ps1')
. (Join-Path $PSScriptRoot 'Planner.ps1')

$AdvKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'

# ==================================================================
#  ДРАЙВЕРЫ
# ==================================================================
Add-Opt InstallGpuDriver drivers $false 'Драйвер видеокарты' 'Graphics driver' `
    'NVIDIA: последний драйвер с официального сайта, только сам драйвер без лишнего. AMD: откроется страница загрузки. Intel: через Центр обновления.' `
    'NVIDIA: latest driver from the official site, driver only, no extras. AMD: opens the download page. Intel: via Windows Update.' `
    -Requires gpu -Order 60 -Apply {
    if ($hw.Vendors -contains 'nvidia') {
        $ok = Install-NvidiaDriver
        while (-not $ok -and (Ask-Retry (T 'драйвер NVIDIA' 'NVIDIA driver'))) { $ok = Install-NvidiaDriver }
        if (-not $ok) { Add-Manual (T 'Драйвер NVIDIA — nvidia.com/drivers' 'NVIDIA driver: nvidia.com/drivers') }
    }
    # Встроенная графика Ryzen рядом с NVIDIA — не повод отправлять на сайт AMD
    if ($hw.Vendors -contains 'amd' -and $hw.Vendors -notcontains 'nvidia') {
        Warn (T 'AMD не даёт скачивать драйвер автоматически. Сейчас откроется официальная страница — скачай «AMD Software: Adrenalin Edition» (кнопка Auto-Detect).' 'AMD does not allow automatic driver downloads. The official page will open: download "AMD Software: Adrenalin Edition" (Auto-Detect button).')
        Info (T 'Пока ставлю базовый драйвер через Центр обновления.' 'Meanwhile a basic driver is installed via Windows Update.')
        Add-Manual (T 'Драйвер AMD — amd.com/support' 'AMD driver — amd.com/support')
        Open-AsUser 'https://www.amd.com/en/support/download/drivers.html'
    }
}

Add-Opt InstallWUDrivers drivers $false 'Остальные драйверы из Центра обновления' 'Other drivers from Windows Update' `
    'Чипсет, сеть, звук, Wi-Fi, Bluetooth — всё, чего не хватает в системе.' `
    'Chipset, network, audio, Wi-Fi, Bluetooth: anything the system is missing.' -Order 61 -Apply {
    if (-not (Install-WUDrivers)) { Add-Manual (T 'Драйверы из Центра обновления' 'Drivers from Windows Update') }
}

# После установки драйверов, а не до: иначе Центр обновления их уже не предложит
Add-Opt BlockDriverUpdates drivers $false 'Запретить драйверы из Windows Update' 'Block drivers from Windows Update' `
    'Windows перестанет сама менять драйверы. Тогда все драйверы ставишь вручную.' `
    'Windows stops replacing drivers on its own. You will then update all drivers manually.' -Optional -Order 62 -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'ExcludeWUDriversInQualityUpdate' 1
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching' 'SearchOrderConfig' 0
    Ok (T 'Windows не будет сама менять драйверы' 'Windows will not replace drivers by itself')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'ExcludeWUDriversInQualityUpdate') -eq 1 }

# ==================================================================
#  ИГРЫ И ПРОИЗВОДИТЕЛЬНОСТЬ
# ==================================================================
Add-Opt AutomaticPagefile games $false 'Файл подкачки под управлением Windows' 'System-managed page file' `
    'Снижает риск исчерпания виртуальной памяти и связанные вылеты. Windows сама выбирает размер; это не замена ОЗУ и не обещание большего FPS. Нужны свободное место и перезагрузка. Ручная конфигурация сохраняется для отката.' `
    'Helps prevent commit-limit crashes. Windows chooses the size; this does not replace RAM or guarantee more FPS. Needs free disk space and a restart. Manual settings are saved for undo.' -Optional -Apply {
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    if (-not $cs.AutomaticManagedPagefile) {
        # При откате сначала возвращаем флаг CIM, затем точную строку ручной конфигурации.
        Save-RegState 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'PagingFiles'
        Add-UndoEntry @{ Type = 'pagefile'; Key = 'pagefile|automatic'; Automatic = [bool]$cs.AutomaticManagedPagefile }
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop | Out-Null
    }
    if (-not (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).AutomaticManagedPagefile) { throw 'AutomaticManagedPagefile was not enabled' }
    Ok (T 'Автоматический файл подкачки включён; после изменения нужна перезагрузка' 'System-managed page file enabled; restart after changing it')
} -Test { [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).AutomaticManagedPagefile }

Add-Opt FixPowerSaver games $true 'Убрать ограничение схемы «Экономия энергии»' 'Remove Power saver plan limits' `
    'Если активна «Экономия энергии», переключает на «Сбалансированная». Другие схемы, включая фирменные схемы ноутбука, сохраняются. Не фиксирует процессор на 100% и не отключает энергосбережение батареи.' `
    'Switches Power saver to Balanced only. Other plans, including OEM laptop plans, are kept. Does not pin the CPU at 100% or disable battery saver.' -Min -Order 9 -Apply {
    $old = Get-ActiveScheme
    if (-not $old) { throw (T 'Не удалось прочитать схему питания' 'Could not read the active power plan') }
    if ($S.UltimatePowerPlan) { Info (T 'Выбрана другая схема питания' 'Another plan was selected'); return }
    if ($old -eq 'a1841308-3541-4fab-bc81-f71556f20b4a') {
        Add-UndoEntry @{ Type = 'scheme'; Key = 'scheme'; Old = $old; Created = '' }
        powercfg /setactive '381b4222-f694-41f0-9685-ff5bb260df2e' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "powercfg: $LASTEXITCODE" }
        if ((Get-ActiveScheme) -ne '381b4222-f694-41f0-9685-ff5bb260df2e') { throw 'Balanced plan was not activated' }
        Ok (T 'Включена сбалансированная схема' 'Balanced plan enabled')
    } else { Ok (T 'Активная схема не ограничена режимом «Экономия энергии»' 'The active plan is not Power saver') }
} -Test { $s = Get-ActiveScheme; $s -and $s -ne 'a1841308-3541-4fab-bc81-f71556f20b4a' }

Add-Opt GameGpuPreference games $false 'Производительная видеокарта для выбранной игры' 'High-performance GPU for the selected game' `
    'Сначала выбери .exe игры кнопкой сверху. Полезно на ПК с несколькими GPU: Windows будет предпочитать производительную карту. Остальные параметры графики сохраняются. Перезапусти игру.' `
    'Choose the game .exe above first. Useful with multiple GPUs: asks Windows to prefer the high-performance GPU. Other graphics preferences are preserved. Restart the game.' -Requires gameexe -Apply {
    Set-GameGpuPreference $script:OptGameExecutable
    if (-not (Test-GameGpuPreference $script:OptGameExecutable)) { throw (T 'Предпочтение GPU не сохранилось' 'GPU preference was not saved') }
    Ok (T 'Для выбранной игры задана производительная видеокарта' 'High-performance GPU requested for the selected game')
} -Test {
    # В проверке после перезапуска проверяем все игры, изменённые этим пунктом.
    $paths = @(Read-UndoJournal | Where-Object { $_.Opt -eq 'GameGpuPreference' -and $_.Type -eq 'reg' } | ForEach-Object Name)
    if ($script:OptGameExecutable) { $paths += $script:OptGameExecutable }
    $paths.Count -gt 0 -and -not ($paths | Where-Object { -not (Test-GameGpuPreference $_) })
}

Add-Opt ReduceDesktopEffects games $false 'Меньше анимаций и прозрачности Windows' 'Reduce Windows animations and transparency' `
    'Убирает анимацию окон, панели задач и прозрачность. Может разгрузить слабую встроенную графику при работе с рабочим столом; заметный прирост FPS в игре не гарантирован.' `
    'Disables window/taskbar animations and transparency. May lighten desktop work on weak integrated GPUs; a noticeable in-game FPS gain is not guaranteed.' -Optional -Apply {
    Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
    Ok (T 'Анимации и прозрачность выключены; для всех изменений выйди и войди в Windows' 'Animations and transparency disabled; sign out and back in for all changes')
} -Test {
    (Get-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate') -eq '0' -and
    (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations') -eq 0 -and
    (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency') -eq 0
}

Add-Opt GamingTweaks games $true 'Включить игровой режим Windows' 'Enable Windows Game Mode' `
    'Включает игровой режим Windows. Остальные настройки выбираются отдельно ниже.' `
    'Enables Windows Game Mode. Other settings can be selected separately below.' -Min -Apply {
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
    Ok (T 'Игровой режим включён' 'Game Mode enabled')
} -Test {
    (Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled') -eq 1 -and
    (Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode') -eq 1
}

Add-Opt HardwareGpuScheduling games $false 'Аппаратное планирование GPU (HAGS)' 'Hardware GPU scheduling (HAGS)' `
    'Эффект зависит от игры и драйвера; некоторым технологиям генерации кадров нужен HAGS. Сравни до/после. Только для поддерживаемых карт: проверь доступность в Параметры → Дисплей → Графика. Нужна перезагрузка.' `
    'Results depend on the game and driver; some frame generation features need HAGS. Compare before/after. Supported GPUs only: check availability in Settings → Display → Graphics. Requires a restart.' -Optional -Apply {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
    Ok (T 'Запрошен HAGS; поддержка зависит от драйвера. Перезагрузи ПК' 'HAGS requested; driver support is required. Restart the PC')
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode') -eq 2 }

Add-Opt WindowedOptimizations games $true 'Оптимизация оконных игр' 'Windowed game optimizations' `
    'Для совместимых игр DirectX 10/11 в окне и без рамки: современный вывод кадров с меньшей задержкой. Для проблемной игры можно выключить отдельно в параметрах графики Windows. Перезапусти игру.' `
    'Uses modern presentation with lower frame latency in compatible windowed/borderless DirectX 10/11 games. Can be disabled per game in Windows graphics settings. Restart the game.' -Requires windowed -Min -Apply {
    $dxPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $dxCur = [string](Get-RegValue $dxPath 'DirectXUserGlobalSettings')
    $parts = @($dxCur -split ';' | Where-Object { $_ -and $_ -notmatch '^\s*SwapEffectUpgradeEnable=' })
    Set-Reg $dxPath 'DirectXUserGlobalSettings' ((($parts + 'SwapEffectUpgradeEnable=1') -join ';') + ';') 'String'
    Ok (T 'Оптимизация оконных игр включена' 'Windowed game optimizations enabled')
} -Test { [string](Get-RegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings') -match '(^|;)\s*SwapEffectUpgradeEnable=1(;|$)' }

Add-Opt DisableGameRecording games $false 'Отключить фоновую запись игр' 'Disable background game recording' `
    'Освобождает ресурсы, если Windows записывала игру. Запись через Xbox Game Bar станет недоступна; Steam, OBS и запись в драйвере настраиваются отдельно.' `
    'Frees resources if Windows was recording gameplay. Xbox Game Bar capture becomes unavailable; Steam, OBS and driver capture are configured separately.' -Optional -Max -Apply {
    Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
    Ok (T 'Фоновая запись игр выключена' 'Background game recording off')
} -Test {
    (Get-RegValue 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled') -eq 0 -and
    (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled') -eq 0
}

Add-Opt DisableMouseAcceleration games $false 'Отключить ускорение мыши' 'Disable mouse acceleration' `
    'Линейное движение курсора Windows. Игры с raw input обычно обходят эту настройку; прироста FPS она не даёт.' `
    'Linear Windows pointer movement. Games using raw input usually bypass this setting; it does not increase FPS.' -Optional -Apply {
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'
    Ok (T 'Ускорение мыши выключено' 'Mouse acceleration off')
} -Test {
    (Get-RegValue 'HKCU:\Control Panel\Mouse' 'MouseSpeed') -eq '0' -and
    (Get-RegValue 'HKCU:\Control Panel\Mouse' 'MouseThreshold1') -eq '0' -and
    (Get-RegValue 'HKCU:\Control Panel\Mouse' 'MouseThreshold2') -eq '0'
}

Add-Opt DisableAccessibilityHotkeys games $false 'Отключить сочетания специальных возможностей' 'Disable accessibility hotkeys' `
    'Убирает вызов залипания и фильтрации клавиш в игре. Не включай, если используешь эти специальные возможности.' `
    'Stops Sticky/Filter Keys prompts during gameplay. Leave off if you use these accessibility features.' -Optional -Apply {
    Set-Reg 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '506' 'String'
    Set-Reg 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags' '58' 'String'
    Set-Reg 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags' '122' 'String'
    Ok (T 'Залипание клавиш выключено' 'Sticky Keys shortcut off')
} -Test {
    (Get-RegValue 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags') -eq '506' -and
    (Get-RegValue 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags') -eq '58' -and
    (Get-RegValue 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags') -eq '122'
}

Add-Opt AtlasTweaks games $false 'Твики из Atlas OS (экспериментально)' 'Atlas OS tweaks (experimental)' `
    'Меняет планировщик, совместимость приложений, таймауты выключения и резерв обновлений. Прирост FPS не гарантирован; сокращённые таймауты могут прервать сохранение работы. Только для самостоятельного тестирования.' `
    'Foreground priority, no menu/startup delays, faster shutdown, no forced restarts, no 7 GB reserved storage. No guaranteed FPS gain; shorter shutdown timeouts can interrupt unsaved work.' -Optional -Apply {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' 10
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\FTH' 'Enabled' 0
    if (Test-Path "$env:SystemRoot\System32\fthsvc.dll") { rundll32.exe fthsvc.dll,FthSysprepSpecialize }
    Save-RegState 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'NtfsDisableLastAccessUpdate'
    fsutil behavior set disablelastaccess 1 | Out-Null
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0
    Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'HungAppTimeout' '2000' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'WaitToKillAppTimeOut' '2000' 'String'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoRebootWithLoggedOnUsers' 1
    Ok (T 'Приоритет игре, без задержек, быстрое выключение, без авто-перезагрузки' 'Game priority, no delays, faster shutdown, no forced restarts')
    if (Get-Command Get-WindowsReservedStorageState -ErrorAction Ignore) {
        if ("$((Get-WindowsReservedStorageState).ReservedStorageState)" -eq 'Enabled') {
            $errs = $Error.Count
            try {
                Set-WindowsReservedStorageState -State Disabled -ErrorAction Stop | Out-Null
                Add-UndoEntry @{ Type = 'action'; Key = 'action|reservedstorage'; Action = 'reservedstorage' }
                Ok (T 'Резерв 7 ГБ под обновления отключён' '7 GB reserved storage disabled')
            } catch {
                Skip-LastError -Since $errs
                Warn (T 'Резерв под обновления сейчас занят (идёт обновление) — запусти настройку ещё раз после перезагрузки' 'Reserved storage is in use by an update right now; run setup again after a restart')
            }
        }
    }
} -Test {
    (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation') -eq 38 -and
    (Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness') -eq 10
}

Add-Opt DisableBackgroundApps games $false 'Запретить фоновые приложения' 'Block background apps' `
    'Может ограничить фоновые задачи и уведомления приложений Store. На обычные программы рабочего стола не распространяется.' 'Microsoft Store apps do not run in the background.' -Apply {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Ok (T 'Приложениям из Store запрещено работать в фоне' 'Store apps can no longer run in the background')
} -Test { (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled') -eq 1 }

# Схема питания — раньше настроек USB и дисков: они меняют текущую схему
Add-Opt UltimatePowerPlan games $false 'Схема «Максимальная производительность»' 'Ultimate Performance power plan' `
    'Прирост обычно нулевой, процессор греется сильнее. Не для ноутбуков от батареи.' `
    'Usually no FPS gain, CPU runs hotter. Not for laptops on battery.' -Optional -Laptop $false -Order 10 -Apply {
    $old = Get-ActiveScheme
    if (-not $old) { throw (T 'Не удалось прочитать схему питания' 'Could not read the active power plan') }
    $guid = $null; $created = ''
    $existing = powercfg /list | Select-String 'e9a42b02-d5df-448d-aa00-03f14749eb61|Ultimate|Максимальная производительность'
    if ($existing -and ($existing[0].ToString() -match '([0-9a-fA-F-]{36})')) { $guid = $Matches[1] }
    else {
        $out = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61
        if ("$out" -match '([0-9a-fA-F-]{36})') { $guid = $Matches[1]; $created = $guid }
    }
    if ($guid) {
        Add-UndoEntry @{ Type = 'scheme'; Key = 'scheme'; Old = $old; Created = $created }
        powercfg /setactive $guid | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive: $LASTEXITCODE" }
        if ((Get-ActiveScheme) -ne $guid) { throw (T 'Схема питания не активировалась.' 'The power plan did not activate.') }
        Ok (T 'Включена' 'Enabled')
    } else { Fail (T 'Схема недоступна на этом ПК, оставлена текущая' 'Plan not available on this PC, current plan kept') }
} -Test { (powercfg /getactivescheme | Out-String) -match 'Ultimate|Максимальная' }

Add-Opt DisableUsbPowerSaving games $false 'USB-устройства не засыпают' 'USB devices never sleep' `
    'Только при реальных отключениях USB-устройств. Не является универсальным ускорением; увеличивает расход энергии. На ноутбуке — только от сети.' `
    'Use for actual USB disconnect problems. Not a general speed boost; increases power use. On laptops only while plugged in.' -Optional -Apply {
    Set-PowerIndex '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' 0 -AcOnly:$hw.IsLaptop
    $count = 0
    if (-not $hw.IsLaptop) {
        $usbIds = @(Get-PnpDevice -PresentOnly -Class USB -ErrorAction Ignore | ForEach-Object InstanceId)
        foreach ($inst in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction Ignore)) {
            if (-not $inst.Enable) { continue }
            if (-not ($usbIds | Where-Object { $inst.InstanceName -like "$_*" })) { continue }
            $errs = $Error.Count
            try {
                Set-CimInstance -InputObject $inst -Property @{ Enable = $false } -ErrorAction Stop
                Add-UndoEntry @{ Type = 'devpower'; Key = "devpower|$($inst.InstanceName)"; Instance = $inst.InstanceName }
                $count++
            } catch { Skip-LastError -Since $errs }   # не у всех устройств это можно поменять — это нормально
        }
    }
    if ($hw.IsLaptop) { Ok (T 'USB не засыпает при работе от сети (от батареи — как раньше)' 'USB stays awake on AC power (battery unchanged)') }
    else { Ok ((T 'USB не засыпает (изменено устройств: {0})' 'USB never sleeps (devices changed: {0})') -f $count) }
} -Test { (Get-PowerIndex '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226').Ac -eq 0 }

Add-Opt DiskNeverSleep games $false 'Диски не засыпают' 'Disks never sleep' `
    'Для игр на HDD, если диск успевает заснуть и задерживает загрузку. Не ускоряет SSD. На ноутбуке — только от сети.' 'For games on HDDs that sleep and delay loading. Does not speed up SSDs. On laptops only while plugged in.' -Optional -Apply {
    Set-PowerIndex 'SUB_DISK' 'DISKIDLE' 0 -AcOnly:$hw.IsLaptop
    Ok (T 'Отключение дисков при простое выключено' 'Disk idle power-down disabled')
} -Test { (Get-PowerIndex 'SUB_DISK' 'DISKIDLE').Ac -eq 0 }

Add-Opt GpuMsiMode games $false 'MSI-режим для видеокарты' 'MSI mode for the GPU' `
    'Принудительно задаёт MSI в реестре устройства. Поддержка зависит от драйвера; прирост не гарантирован. Для самостоятельного тестирования и отката при проблемах.' `
    'Forces MSI in the device registry. Support depends on the driver; gains are not guaranteed. Benchmark and undo if problems occur.' `
    -Requires nvidia -Optional -Order 70 -Apply {
    # После установки драйвера: он переписывает параметры устройства
    foreach ($g in @(Get-PnpDevice -PresentOnly -Class Display -ErrorAction Ignore | Where-Object { $_.InstanceId -match 'VEN_10DE' })) {
        $msi = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        Set-Reg $msi 'MSISupported' 1
        if ((Get-RegValue $msi 'MSISupported') -eq 1) { Ok ((T 'Включён для {0} (после перезагрузки)' 'Enabled for {0} (after restart)') -f $g.FriendlyName) }
        else { Fail ((T 'Не удалось включить для {0}' 'Could not enable for {0}') -f $g.FriendlyName) }
    }
} -Test {
    $g = Get-PnpDevice -PresentOnly -Class Display -ErrorAction Ignore | Where-Object { $_.InstanceId -match 'VEN_10DE' } | Select-Object -First 1
    $g -and (Get-RegValue "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" 'MSISupported') -eq 1
}

Add-Opt DisableMemoryIntegrity games $false 'Выключить «Целостность памяти»' 'Turn off Memory Integrity' `
    'Эффект зависит от оборудования и нагрузки. Снижает защиту от вредоносных драйверов. После перезагрузки сравни производительность, прежде чем оставлять выключенной.' `
    'The effect depends on hardware and workload; reduces protection against malicious drivers. Restart and benchmark before deciding.' -Optional -Apply {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' 0
    Ok (T 'Выключена (после перезагрузки)' 'Turned off (after restart)')
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled') -eq 0 }

Add-Opt ReduceSvchostRam games $false 'Меньше процессов служб' 'Fewer service processes' `
    'Объединяет службы в общие процессы и уменьшает их изоляцию. Польза для игр не гарантирована.' `
    'Services share fewer processes, reducing isolation between services. No guaranteed gaming benefit.' -Optional -Apply {
    # Службы объединяются в общие процессы, если ОЗУ меньше порога (в КБ). Порог чуть больше ОЗУ = объединять всегда.
    $kb = [long][math]::Ceiling((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB) + 1024
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' $kb
    Ok (T 'Включено (после перезагрузки)' 'Enabled (after restart)')
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB') -ge ((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB) }

# После установки программ: появятся папки Steam и других магазинов
Add-Opt DefenderGameExclusions games $false 'Исключения Defender для игр' 'Defender exclusions for games' `
    'Defender не проверяет папки с играми и кэш шейдеров: быстрее обновления и загрузка. Чуть меньше защиты.' `
    'Defender skips game folders and shader caches: faster updates and loading. Slightly less protection.' `
    -Optional -Order 70 -TestNeedsAdmin -Apply {
    $paths = @(Get-SteamLibraries)
    # Типичные папки игр на всех локальных дисках
    foreach ($drv in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
        foreach ($sub in 'SteamLibrary\steamapps', 'Games', 'Epic Games', 'Riot Games', 'XboxGames') { $paths += "$($drv.DeviceID)\$sub" }
    }
    $paths += "$env:ProgramFiles\Epic Games", "$env:ProgramFiles\Riot Games", "$env:ProgramFiles\EA Games", "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games"
    $lad = Get-UserLocalAppData
    if ($hw.Vendors -contains 'nvidia') { $paths += "$lad\NVIDIA\DXCache", "$lad\NVIDIA\GLCache" }
    if ($hw.Vendors -contains 'amd') { $paths += "$lad\AMD\DxCache", "$lad\AMD\DxcCache", "$lad\AMD\VkCache" }
    $have = @((Get-MpPreference -ErrorAction Ignore).ExclusionPath)
    $n = 0
    foreach ($pth in ($paths | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $pth)) { continue }
        if ($have -notcontains $pth) { Add-UndoEntry @{ Type = 'defender'; Key = "defender|$pth"; Path = $pth } }
        Add-MpPreference -ExclusionPath $pth
        Ok ((T 'Исключено: {0}' 'Excluded: {0}') -f $pth); $n++
    }
    if (-not $n) { Ok (T 'Папок с играми пока нет — запусти настройку снова после установки игр' 'No game folders yet, run setup again after installing games') }
} -Test {
    $mine = @(Read-UndoJournal | Where-Object { $_.Type -eq 'defender' } | ForEach-Object Path)
    $have = @((Get-MpPreference -ErrorAction Ignore).ExclusionPath)
    $mine.Count -gt 0 -and -not ($mine | Where-Object { $have -notcontains $_ })
}

# ==================================================================
#  СЕТЬ И ЗВУК
# ==================================================================
Add-Opt NicPowerSaving network $false 'Сетевая карта без энергосбережения' 'Network adapter without power saving' `
    'Для проверки проблем с Ethernet. Перезапускает адаптер и может временно прервать связь. Изменение пинга зависит от сети.' 'For Ethernet troubleshooting. Restarts the adapter and briefly interrupts connectivity. Latency impact varies.' `
    -Requires ethernet -Order 81 -Apply {
    # В самом конце: карта перезапускается, а загрузки уже закончились
    $keys = '*EEE', 'EEE', 'AdvancedEEE', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode', 'EnablePME', '*SelectiveSuspend'
    foreach ($a in Get-WiredAdapters) {
        $props = @(Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties -ErrorAction Ignore | Where-Object { $keys -contains $_.RegistryKeyword })
        foreach ($pr in $props) { [void](Set-NicProp $a $pr.RegistryKeyword '0') }
        Disable-NicPower $a
        Restart-NetAdapter -Name $a.Name
        Ok ((T '{0}: энергосбережение выключено ({1} парам.)' '{0}: power saving off ({1} settings)') -f $a.InterfaceDescription, $props.Count)
    }
} -Test {
    $p = Get-WiredAdapters | ForEach-Object { Get-NetAdapterAdvancedProperty -Name $_.Name -AllProperties -ErrorAction Ignore } | Where-Object RegistryKeyword -in '*EEE', 'EEE', 'EnableGreenEthernet'
    -not ($p | Where-Object { "$($_.RegistryValue)" -ne '0' })
}

Add-Opt NicNoInterruptModeration network $false 'Без Interrupt Moderation' 'No interrupt moderation' `
    'Задержка сети чуть ниже, процессор нагружен чуть больше.' 'Slightly lower network latency, slightly more CPU load.' `
    -Optional -Requires ethernet -Order 80 -Apply {
    foreach ($a in Get-WiredAdapters) {
        if (Set-NicProp $a '*InterruptModeration' '0') {
            if (-not $S.NicPowerSaving) { Restart-NetAdapter -Name $a.Name }
            Ok ((T 'Выключено для: {0}' 'Disabled for: {0}') -f $a.InterfaceDescription)
        } else { Warn ((T 'У {0} нет такой настройки' '{0} has no such setting') -f $a.InterfaceDescription) }
    }
} -Test {
    $p = Get-WiredAdapters | ForEach-Object { Get-NetAdapterAdvancedProperty -Name $_.Name -AllProperties -ErrorAction Ignore } | Where-Object RegistryKeyword -eq '*InterruptModeration'
    $p -and -not ($p | Where-Object { "$($_.RegistryValue)" -ne '0' })
}

Add-Opt DisableDeliveryOpt network $true 'Не раздавать обновления другим ПК' 'Do not share updates with other PCs' `
    'Windows не использует твой интернет для раздачи обновлений.' 'Windows does not use your connection to upload updates to others.' -Requires winpolicy -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0
    Ok (T 'Обновления больше не раздаются другим ПК' 'Updates are no longer shared with other PCs')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode') -eq 0 }

Add-Opt NoAudioDucking network $true 'Не приглушать звук при звонках' 'No volume ducking during calls' `
    'Звук игры не становится тише, когда говоришь в Discord.' 'Game audio is not lowered while you talk in Discord.' -Apply {
    Set-Reg 'HKCU:\Software\Microsoft\Multimedia\Audio' 'UserDuckingPreference' 3
    Ok (T 'Звук не приглушается во время звонков' 'Volume is no longer lowered during calls')
} -Test { (Get-RegValue 'HKCU:\Software\Microsoft\Multimedia\Audio' 'UserDuckingPreference') -eq 3 }

Add-Opt SetCloudflareDNS network $false 'DNS Cloudflare 1.1.1.1' 'Cloudflare DNS 1.1.1.1' `
    'DNS провайдера часто не хуже. Включай, если сайты долго открываются.' 'Your ISP DNS is often just as fast. Enable if sites open slowly.' -Optional -Apply {
    $adapters = @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' })
    foreach ($a in $adapters) {
        Set-DnsServers $a @('1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001')
        Ok "DNS 1.1.1.1: $($a.Name)"
    }
    if (-not $adapters) { Warn (T 'Нет подключённых сетевых карт — DNS не изменён' 'No connected adapters, DNS unchanged') }
    Clear-DnsClientCache
} -Test { [bool](Get-DnsClientServerAddress -ErrorAction Ignore | Where-Object { $_.ServerAddresses -contains '1.1.1.1' }) }

Add-Opt DisableGpuHDAudio network $false 'Отключить звук через видеокарту' 'Disable GPU audio (HDMI/DP)' `
    'Убирает лишние аудиоустройства монитора. Не включай, если звук идёт через монитор или телевизор.' `
    'Removes extra monitor audio devices. Do not enable if your sound goes through the monitor or TV.' `
    -Optional -Requires gpuaudio -Order 70 -Apply {
    $hda = @(Get-PnpDevice -PresentOnly -ErrorAction Ignore | Where-Object { $_.InstanceId -match '^HDAUDIO\\.*VEN_(10DE|1002)' -and $_.Status -eq 'OK' })
    foreach ($d in $hda) {
        Add-UndoEntry @{ Type = 'pnp'; Key = "pnp|$($d.InstanceId)"; Id = $d.InstanceId }
        Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false
    }
    if ($hda) { Ok ((T 'Отключено: {0}' 'Disabled: {0}') -f ($hda.FriendlyName -join ', ')) }
    else { Ok (T 'Устройство не найдено или уже отключено' 'Device not found or already disabled') }
} -Test { -not (Get-PnpDevice -PresentOnly -ErrorAction Ignore | Where-Object { $_.InstanceId -match '^HDAUDIO\\.*VEN_(10DE|1002)' -and $_.Status -eq 'OK' }) }

# Последним: лимитное подключение не должно мешать загрузкам
Add-Opt MeteredConnection network $false 'Лимитное подключение' 'Metered connection' `
    'Windows не качает обновления сама, только показывает. Обновления безопасности не откладывай.' `
    'Windows no longer downloads updates by itself. Do not postpone security updates.' -Optional -Order 90 -Apply {
    for ($i = 0; $i -lt 30; $i++) {
        if (Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }) { break }
        Start-Sleep -Seconds 1
    }
    $meteredOk = $false
    foreach ($a in Get-WiredAdapters | Where-Object { $_.Status -eq 'Up' }) {
        $key = "HKLM:\SOFTWARE\Microsoft\DusmSvc\Profiles\$($a.InterfaceGuid)\*"
        Set-Reg $key 'UserCost' 2
        if ((Get-RegValue $key 'UserCost') -eq 2) { Ok ((T 'Включено для: {0}' 'Enabled for: {0}') -f $a.Name); $meteredOk = $true }
        else { Fail ((T 'Не удалось включить для: {0}' 'Could not enable for: {0}') -f $a.Name) }
    }
    Restart-Service DusmSvc -Force
    if (-not $meteredOk) { Warn (T 'Для Wi-Fi включи вручную: Параметры -> Сеть и Интернет -> Wi-Fi -> свойства сети -> «Лимитное подключение»' 'For Wi-Fi enable it manually: Settings -> Network & internet -> Wi-Fi -> network properties -> "Metered connection"') }
} -Test {
    [bool](Get-WiredAdapters | Where-Object { (Get-RegValue "HKLM:\SOFTWARE\Microsoft\DusmSvc\Profiles\$($_.InterfaceGuid)\*" 'UserCost') -eq 2 })
}

# ==================================================================
#  ПРИВАТНОСТЬ И ВИД
# ==================================================================
Add-Opt PrivacyTweaks privacy $false 'Приватность и реклама' 'Privacy and ads' `
    'Телеметрия, реклама, рекомендации, Bing в Пуске, Recall, журнал действий, недавние файлы.' `
    'Telemetry, ads, suggestions, Bing in Start, Recall, activity history, recent files.' -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Disable-ServiceKeepState 'DiagTrack'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($n in 'SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled',
                   'OemPreInstalledAppsEnabled', 'PreInstalledAppsEnabled', 'SubscribedContent-310093Enabled',
                   'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled',
                   'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled') {
        Set-Reg $cdm $n 0
    }
    Set-Reg $AdvKey 'Start_IrisRecommendations' 0
    Set-Reg $AdvKey 'Start_TrackDocs' 0
    Set-Reg $AdvKey 'Start_TrackProgs' 0
    Set-Reg $AdvKey 'Start_AccountNotifications' 0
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
} -Test {
    (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry') -eq 0 -and
    "$((Get-Service DiagTrack -ErrorAction Ignore).StartType)" -eq 'Disabled'
}

Add-Opt DisableEdgeBackground privacy $true 'Отключить фоновый режим и ускорение запуска Edge' 'Disable Edge background mode and startup boost' `
    'Политики для всего ПК. Запуск Edge может стать медленнее. Другие приложения могут продолжать использовать WebView2.' 'PC-wide policies. Edge may start more slowly. Other apps can still use WebView2.' -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
    Ok (T 'Политики фонового режима и запуска Edge заданы' 'Edge background and startup policies configured')
} -Test {
    (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled') -eq 0 -and
    (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled') -eq 0
}

Add-Opt DarkTheme privacy $false 'Тёмная тема' 'Dark theme' 'Тёмная тема Windows и приложений.' 'Dark mode for Windows and apps.' -Apply {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'SystemUsesLightTheme' 0
    Ok (T 'Включена' 'Enabled')
} -Test { (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme') -eq 0 }

Add-Opt ClassicContextMenu privacy $false 'Классическое контекстное меню' 'Classic context menu' `
    'Без пункта «Показать дополнительные параметры».' 'No more "Show more options".' -Apply {
    Set-Reg 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '' '' 'String'
    Ok (T 'Включено' 'Enabled')
} -Test { Test-RegKey 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' }

Add-Opt CleanTaskbar privacy $false 'Чистая панель задач' 'Clean taskbar' `
    'Без «Представления задач», поиск значком, пункт «Завершить задачу».' `
    'Hide Task View, search as icon, adds "End task".' -Apply {
    Set-Reg $AdvKey 'ShowTaskViewButton' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings' 'TaskbarEndTask' 1
    Ok (T 'Без «Представления задач», поиск значком, «Завершить задачу»' 'Hide Task View, search icon, "End task" added')
} -Test { (Get-RegValue $AdvKey 'ShowTaskViewButton') -eq 0 }

Add-Opt ExplorerTweaks privacy $false 'Удобный проводник' 'Better File Explorer' `
    'Видны расширения файлов, открывается «Этот компьютер», ярлыки без «- Ярлык».' `
    'File extensions shown, opens to This PC, no "- Shortcut" suffix.' -Apply {
    Set-Reg $AdvKey 'HideFileExt' 0
    Set-Reg $AdvKey 'LaunchTo' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\NamingTemplates' 'ShortcutNameTemplate' '%s.lnk' 'String'
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1
    Ok (T 'Расширения видны, открывается «Этот компьютер», длинные пути' 'Extensions shown, opens to This PC, long paths')
} -Test { (Get-RegValue $AdvKey 'HideFileExt') -eq 0 }

Add-Opt ClipboardHistory privacy $false 'Журнал буфера обмена (Win+V)' 'Clipboard history (Win+V)' `
    'Несколько последних скопированных фрагментов.' 'Keeps your last copied items.' -Apply {
    Set-Reg 'HKCU:\Software\Microsoft\Clipboard' 'EnableClipboardHistory' 1
    Ok (T 'Включён (Win + V)' 'Enabled (Win + V)')
} -Test { (Get-RegValue 'HKCU:\Software\Microsoft\Clipboard' 'EnableClipboardHistory') -eq 1 }

# ==================================================================
#  СИСТЕМА И ДИСКИ
# ==================================================================
Add-Opt CreateRestorePoint system $true 'Точка восстановления' 'Restore point' `
    'Включает защиту системного диска и запрашивает точку восстановления до изменений. Сохрани важные файлы отдельно.' 'Enables System Protection and requests a restore point before changes. Back up important files separately.' `
    -Min -Order 0 -TestNeedsAdmin -Apply {
    $script:CurOpt = $null   # сама точка восстановления в журнал отката не пишется
    Enable-ComputerRestore -Drive "$env:SystemDrive\"
    # Windows создаёт не больше одной точки в сутки — снимаем ограничение и возвращаем как было
    $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $srOld = Get-RegValue $srKey 'SystemRestorePointCreationFrequency'
    $lastSeq = [int](Get-ComputerRestorePoint | Measure-Object SequenceNumber -Maximum).Maximum
    $script:RestoreConfirmed = $false
    try {
        Set-Reg $srKey 'SystemRestorePointCreationFrequency' 0
        Checkpoint-Computer -Description 'OptimizerPC' -RestorePointType MODIFY_SETTINGS
    } finally {
        if ($null -eq $srOld) { Remove-RegValue $srKey 'SystemRestorePointCreationFrequency' } else { Set-Reg $srKey 'SystemRestorePointCreationFrequency' $srOld }
    }
    # Проверяем именно новую точку: старая «OptimizerPC» от прошлого запуска не считается
    if (Get-ComputerRestorePoint | Where-Object { $_.SequenceNumber -gt $lastSeq -and $_.Description -eq 'OptimizerPC' }) {
        $Error.Clear()
        Ok (T 'Создана: «OptimizerPC»' 'Created: "OptimizerPC"')
    } else {
        Fail (T 'Не удалось создать точку восстановления' 'Could not create a restore point')
        if (-not (Ask (T 'Точка восстановления не создалась. Продолжить без неё? Откат по отдельным пунктам всё равно будет работать.' 'The restore point was not created. Continue without it? Undoing individual items will still work.'))) {
            $script:Abort = $true
        } else { $script:RestoreConfirmed = $true }
    }
} -Test { [bool](Get-ComputerRestorePoint -ErrorAction Ignore | Where-Object Description -eq 'OptimizerPC') }

Add-Opt DisableFastStartup system $false 'Выключить «Быстрый запуск»' 'Turn off Fast Startup' `
    'Компьютер полноценно выключается — меньше проблем с драйверами и обновлениями.' `
    'The PC fully shuts down: fewer driver and update issues.' -Apply {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0
    Ok (T 'Выключен' 'Turned off')
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled') -eq 0 }

Add-Opt DisableHibernation system $false 'Выключить гибернацию' 'Turn off hibernation' `
    'Освобождает несколько ГБ на диске C:. На ноутбуке по умолчанию не трогается.' `
    'Frees several GB on drive C:. Left alone on laptops by default.' -Laptop $false -Apply {
    $was = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
    Add-UndoEntry @{ Type = 'action'; Key = 'action|hibernate'; Action = 'hibernate'; Data = [int]$was }
    powercfg /hibernate off | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "powercfg /hibernate off: $LASTEXITCODE" }
    Ok (T 'Выключена, hiberfil.sys удалён' 'Off, hiberfil.sys removed')
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled') -eq 0 -or -not (Test-Path "$env:SystemDrive\hiberfil.sys") }

Add-Opt StorageSense system $false 'Автоочистка временных файлов' 'Automatic temp cleanup' `
    'Раз в месяц: временные файлы и корзина старше 30 дней. «Загрузки» не трогаются.' `
    'Monthly: temp files and Recycle Bin items older than 30 days. Downloads are kept.' -Apply {
    $sp = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'
    Set-Reg $sp '01'   1
    Set-Reg $sp '2048' 30
    Set-Reg $sp '04'   1
    Set-Reg $sp '08'   1
    Set-Reg $sp '256'  30
    Set-Reg $sp '512'  0
    Ok (T 'Временные файлы и корзина чистятся раз в месяц' 'Temp files and Recycle Bin cleaned monthly')
} -Test { (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01') -eq 1 }

Add-Opt MaintenanceSchedule system $false 'Обслуживание Windows в 23:00' 'Maintenance at 23:00' `
    'И без пробуждения компьютера ночью.' 'And never wakes the PC at night.' -Apply {
    $mp = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance'
    Set-Reg $mp 'WakeUp' 0
    Set-Reg $mp 'Activation Boundary' '2001-01-01T23:00:00' 'String'
    Ok (T 'В 23:00, без пробуждения компьютера' 'At 23:00, without waking the PC')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' 'WakeUp') -eq 0 }

Add-Opt MaintenanceShortcut system $false 'Ярлык «Запустить обслуживание»' '"Run maintenance" shortcut' `
    'В меню Пуск: запустить обслуживание, пока не играешь.' 'In Start: run maintenance while you are not playing.' -Order 70 -Apply {
    $lnk = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\$(T 'Запустить обслуживание' 'Run maintenance').lnk"
    New-TrackedFile $lnk {
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $sc.TargetPath = "$env:SystemRoot\System32\MSchedExe.exe"
        $sc.Arguments = 'Start'
        $sc.IconLocation = "$env:SystemRoot\System32\shell32.dll,316"
        $sc.Description = T 'Запустить обслуживание Windows сейчас, пока ты не играешь' 'Run Windows maintenance now, while you are not playing'
        $sc.Save()
    }
    Ok ((T 'В меню Пуск: «{0}»' 'In Start: "{0}"') -f (Split-Path $lnk -Leaf).Replace('.lnk', ''))
} -Test {
    $d = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs"
    (Test-Path -LiteralPath "$d\Запустить обслуживание.lnk") -or (Test-Path -LiteralPath "$d\Run maintenance.lnk")
}

Add-Opt DiskHealthWatch system $false 'Еженедельная проверка дисков' 'Weekly disk health check' `
    'Предупредит, если диск начинает сыпаться.' 'Warns you if a drive starts failing.' -Order 70 -TestNeedsAdmin -Apply {
    $dir = Join-Path $OptData 'DiskWatch'
    $task = 'OptimizerPC Disk Check'
    if (Get-ScheduledTask -TaskName $task -ErrorAction Ignore) {
        throw (T 'Задача проверки дисков уже существует.' 'Disk check task already exists.')
    }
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
    New-TrackedFile (Join-Path $dir 'check.ps1') {
        [System.IO.File]::WriteAllText("$dir\check.ps1", $check, (New-Object System.Text.UTF8Encoding($true)))
    }
    Add-UndoEntry @{ Type = 'task'; Key = "task|$task"; Name = $task }
    $action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$dir\check.ps1`""
    $trigger   = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 19:00
    # От имени того, кто сидит за компьютером: предупреждение должно появиться у него на экране
    $principal = New-ScheduledTaskPrincipal -UserId (Get-SessionUser).Name -LogonType Interactive -RunLevel Highest
    $settings  = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries
    Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    if (Get-ScheduledTask -TaskName $task -ErrorAction Ignore) { Ok (T 'Проверка каждое воскресенье в 19:00 (или при следующем включении)' 'Check every Sunday at 19:00 (or at next start)') }
    else { Fail (T 'Не удалось создать задачу' 'Could not create the task') }
} -Test { [bool](Get-ScheduledTask -TaskName 'OptimizerPC Disk Check' -ErrorAction Ignore) }

Add-Opt DisableAppArchiving system $false 'Не архивировать приложения' 'No app archiving' `
    'Windows не удаляет «редко используемые» приложения сама.' 'Windows does not remove "rarely used" apps by itself.' -Apply {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx' 'AllowAutomaticAppArchiving' 0
    Ok (T 'Выключена' 'Off')
} -Test { (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx' 'AllowAutomaticAppArchiving') -eq 0 }

Add-Opt DisableRemoteAssist system $false 'Выключить удалённый помощник' 'Turn off Remote Assistance' `
    'Меньше способов подключиться к компьютеру извне.' 'Fewer ways to connect to this PC from outside.' -Apply {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp' 0
    Ok (T 'Выключен' 'Off')
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp') -eq 0 }

Add-Opt RemoveOneDrive system $false 'Удалить OneDrive' 'Remove OneDrive' `
    'Пропускается, если Рабочий стол или Документы хранятся в OneDrive.' 'Skipped if Desktop or Documents are stored in OneDrive.' -Optional -Apply {
    if ((Get-SessionUser).IsOther) {
        Warn (T 'Настройку подтвердили другой учётной записью — OneDrive удалился бы не у того пользователя. Пропущено.' 'Setup was approved with another account, OneDrive would be removed for the wrong user. Skipped.')
        return
    }
    $usf = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    if ("$(Get-RegValue $usf 'Desktop')$(Get-RegValue $usf 'Personal')$(Get-RegValue $usf 'My Pictures')" -match 'OneDrive') {
        Warn (T 'Рабочий стол, Документы или Изображения хранятся в OneDrive — удаление пропущено, чтобы не потерять файлы.' 'Desktop, Documents or Pictures live in OneDrive, removal skipped so no files are lost.')
        Warn (T 'Сначала отключи резервное копирование папок в настройках OneDrive.' 'Turn off folder backup in OneDrive settings first.')
        return
    }
    Add-UndoEntry @{ Type = 'action'; Key = 'action|onedrive'; Action = 'onedrive' }
    Get-Process -Name OneDrive -ErrorAction Ignore | Stop-Process -Force
    Start-Sleep -Seconds 2
    foreach ($odSetup in "$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") {
        if (Test-Path $odSetup) { Start-Process -FilePath $odSetup -ArgumentList '/uninstall' -Wait }
    }
    if (Get-Command winget -ErrorAction Ignore) { winget uninstall --id Microsoft.OneDrive -e --silent --accept-source-agreements --disable-interactivity | Out-Null }
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' 1
    Set-Reg 'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}' 'System.IsPinnedToNameSpaceTree' 0
    Remove-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' 'OneDrive'
    Ok (T 'OneDrive удалён' 'OneDrive removed')
} -Test { -not (Test-Installed '*OneDrive*') }

Add-Opt DisableDeviceEncryption system $false 'Расшифровать диск C:' 'Decrypt drive C:' `
    'Если Windows сама включила шифрование. Немного быстрее диск, но данные не защищены при краже. Обратно включается только вручную.' `
    'If Windows turned on encryption by itself. Slightly faster disk, but data is unprotected if stolen. Can only be turned back on by hand.' -Optional -Apply {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption' 1
    $vol = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction Ignore
    $st = if ($vol) { (Invoke-CimMethod -InputObject $vol -MethodName GetConversionStatus).ConversionStatus } else { 0 }
    if ($st -and $st -ne 0) {
        Add-UndoEntry @{ Type = 'action'; Key = 'action|bitlocker'; Action = 'bitlocker' }
        manage-bde -off $env:SystemDrive | Out-Null
        Ok (T 'Расшифровка запущена (идёт в фоне)' 'Decryption started (runs in background)')
    } else { Ok (T 'Диск не зашифрован, автошифрование запрещено' 'Drive not encrypted, auto-encryption blocked') }
} -Test { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption') -eq 1 }

Add-Opt GuidesToDesktop system $false 'Гайд на рабочий стол' 'Guide on the desktop' `
    'Что настроить вручную: BIOS, монитор, панель видеокарты, игры.' 'What to set up by hand: BIOS, monitor, GPU panel, games.' -Order 100 -Apply {
    $src = Join-Path $OptAppDir 'Guide.html'
    if (Test-Path -LiteralPath $src) {
        $dst = Join-Path (Get-UserDesktop) (T 'Гайд по настройке ПК.html' 'PC tuning guide.html')
        if ((Test-Path -LiteralPath $dst -PathType Leaf) -and
            (Get-FileHash -LiteralPath $dst -ErrorAction Stop).Hash -eq (Get-FileHash -LiteralPath $src -ErrorAction Stop).Hash) {
            Ok (T 'Гайд уже на рабочем столе.' 'Guide is already on the desktop.')
            return
        }
        New-TrackedFile $dst { [IO.File]::Copy($src, $dst, $false) }
        Ok ((T 'На рабочем столе: «{0}»' 'On the desktop: "{0}"') -f (Split-Path $dst -Leaf))
    } else { Fail (T 'Файл гайда не найден' 'Guide file not found') }
} -Test {
    $d = Get-UserDesktop
    (Test-Path -LiteralPath (Join-Path $d 'Гайд по настройке ПК.html')) -or (Test-Path -LiteralPath (Join-Path $d 'PC tuning guide.html'))
}

# ------------------------------------------------------------------
#  УДАЛЕНИЕ ПРЕДУСТАНОВЛЕННЫХ ПРИЛОЖЕНИЙ (у всех пользователей и из образа)
#  Xbox и Store не трогаются.
# ------------------------------------------------------------------
function Add-App([string]$Name, [string[]]$Packages, [bool]$Default, [string]$Ru, [string]$En, [string]$DescRu, [string]$DescEn, [switch]$Max) {
    [void]$Options.Add([pscustomobject]@{
        Kind = 'Remove'; Name = "App_$Name"; Packages = $Packages; Cat = 'apps'; Default = $Default; Laptop = $null
        Ru = $Ru; En = $En; DescRu = $DescRu; DescEn = $DescEn; Optional = (-not $Default); Requires = ''
        Order = 55; Index = $Options.Count; Min = $false; Max = [bool]$Max
        Apply = $null; Test = $null; TestNeedsAdmin = $false
    })
}

Add-App Journal 'Microsoft.MicrosoftJournal' $false 'Журнал' 'Journal' 'Рукописные заметки. Предварительно сохрани документы.' 'Handwritten notes. Back up your documents first.'
Add-App Recorder 'Microsoft.WindowsSoundRecorder' $false 'Звукозапись' 'Sound Recorder' 'Встроенное приложение записи. Сохрани записи заранее.' 'Built-in recorder. Back up recordings first.'
Add-App Music 'Microsoft.ZuneMusic' $false 'Медиаплеер' 'Media Player' 'Для открытия музыки и видео понадобится другой плеер.' 'Choose a different player for music and video.'
Add-App Movies 'Microsoft.ZuneVideo' $false 'Кино и ТВ' 'Movies & TV' 'Проверь доступ к купленным фильмам.' 'Review access to your purchased movies first.'
Add-App Phone 'Microsoft.YourPhone' $false 'Связь с телефоном' 'Phone Link' 'Пропадут синхронизация уведомлений и звонки с телефона.' 'Phone notification sync and calling will be unavailable.'
Add-App Clock 'Microsoft.WindowsAlarms' $false 'Часы' 'Clock' 'Пропадут будильники, таймеры и сеансы фокусировки.' 'Alarms, timers and focus sessions will be unavailable.'
Add-App Clipchamp     'Clipchamp.Clipchamp'                       $true 'Clipchamp' 'Clipchamp' 'Видеоредактор' 'Video editor'
Add-App News          'Microsoft.BingNews'                        $true 'Новости' 'News' 'Новости Microsoft Start' 'Microsoft Start news'
Add-App Weather       'Microsoft.BingWeather'                     $true 'Погода' 'Weather' 'Приложение «Погода»' 'Weather app'
Add-App BingSearch    'Microsoft.BingSearch'                      $true 'Поиск Bing' 'Bing Search' 'Отдельное приложение поиска Bing' 'Standalone Bing search app'
Add-App GetHelp       'Microsoft.GetHelp'                         $true 'Техническая поддержка' 'Get Help' 'Приложение «Техническая поддержка»' 'Get Help app'
Add-App OfficeHub     'Microsoft.MicrosoftOfficeHub'              $true 'Microsoft 365 (Office)' 'Microsoft 365 (Office)' 'Реклама подписки, сам Office не удаляется' 'Subscription promo; Office itself is kept'
Add-App Solitaire     'Microsoft.MicrosoftSolitaireCollection'    $true 'Solitaire' 'Solitaire' 'Пасьянсы с рекламой' 'Card games with ads'
Add-App FeedbackHub   'Microsoft.WindowsFeedbackHub'              $true 'Центр отзывов' 'Feedback Hub' 'Отзывы для Microsoft' 'Feedback for Microsoft'
Add-App PowerAutomate 'Microsoft.PowerAutomateDesktop'            $true 'Power Automate' 'Power Automate' 'Автоматизация для офиса' 'Office automation'
Add-App Cortana       'Microsoft.549981C3F5F10'                   $true 'Cortana' 'Cortana' 'Старый голосовой помощник' 'Old voice assistant'
Add-App Family        'MicrosoftCorporationII.MicrosoftFamily'    $true 'Семья' 'Family' 'Родительский контроль Microsoft' 'Microsoft parental controls'
Add-App Maps          'Microsoft.WindowsMaps'                     $true 'Карты' 'Maps' 'Карты Windows' 'Windows Maps'
Add-App People        'Microsoft.People'                          $true 'Люди' 'People' 'Старое приложение контактов' 'Old contacts app'
Add-App DevHome       'Microsoft.Windows.DevHome'                 $true 'Dev Home' 'Dev Home' 'Для разработчиков, Microsoft его закрыла' 'For developers, discontinued by Microsoft'
Add-App Widgets       'MicrosoftWindows.Client.WebExperience'     $true 'Виджеты' 'Widgets' 'Панель виджетов с новостями' 'Widgets board with news'
Add-App LinkedIn      '7EE7776C.LinkedInforWindows'               $true 'LinkedIn' 'LinkedIn' 'Ярлык соцсети' 'Social network shortcut'
Add-App Copilot       'Microsoft.Copilot', 'Microsoft.Windows.Ai.Copilot.Provider' $false 'Copilot' 'Copilot' 'ИИ-помощник Microsoft. Легко вернуть из Store.' 'Microsoft AI assistant. Easy to get back from the Store.' -Max
Add-App QuickAssist   'MicrosoftCorporationII.QuickAssist'        $false 'Быстрая помощь' 'Quick Assist' 'Удалённый доступ — им часто пользуются мошенники' 'Remote access, often abused by scammers' -Max
Add-App Outlook       'Microsoft.OutlookForWindows'               $false 'Outlook (новый)' 'Outlook (new)' 'Не удаляй, если читаешь в нём почту' 'Keep it if you read mail in it'
Add-App Teams         'MSTeams', 'MicrosoftTeams'                 $false 'Teams' 'Teams' 'Не удаляй, если пользуешься' 'Keep it if you use it'
Add-App Todo          'Microsoft.Todos'                           $false 'Microsoft To Do' 'Microsoft To Do' 'Список дел' 'To-do list'

# ------------------------------------------------------------------
#  КАТАЛОГ ПРОГРАММ (все выключены — человек сам выбирает нужное)
# ------------------------------------------------------------------
$ProgramGroups = @(
    [pscustomobject]@{ Key = 'launchers'; Ru = 'Игровые магазины'; En = 'Game launchers' }
    [pscustomobject]@{ Key = 'chat';      Ru = 'Общение и VPN';    En = 'Chat & VPN' }
    [pscustomobject]@{ Key = 'browsers';  Ru = 'Браузеры';         En = 'Browsers' }
    [pscustomobject]@{ Key = 'tools';     Ru = 'Полезные программы'; En = 'Useful tools' }
    [pscustomobject]@{ Key = 'monitor';   Ru = 'Железо и мониторинг'; En = 'Hardware & monitoring' }
    [pscustomobject]@{ Key = 'libs';      Ru = 'Библиотеки для игр'; En = 'Game libraries' }
)

function Add-Prog([string]$Name, [string]$Id, [string]$Group, [string]$DescRu, [string]$DescEn, [string]$En = '') {
    [void]$Options.Add([pscustomobject]@{
        Kind = 'Program'; Name = $Name; Id = $Id; Group = $Group; Cat = 'programs'; Default = $false; Laptop = $null
        Ru = $Name; En = $(if ($En) { $En } else { $Name }); DescRu = $DescRu; DescEn = $DescEn; Optional = $false; Requires = ''
        Order = 65; Index = $Options.Count; Min = $false; Max = $false; Apply = $null; Test = $null; TestNeedsAdmin = $false
    })
}

Add-Prog 'Steam'            'Valve.Steam'                  launchers 'CS2, Dota 2 и тысячи игр' 'CS2, Dota 2 and thousands of games'
Add-Prog 'Epic Games'       'EpicGames.EpicGamesLauncher'  launchers 'Fortnite и бесплатные игры каждую неделю' 'Fortnite and weekly free games'
Add-Prog 'EA app'           'ElectronicArts.EADesktop'     launchers 'Battlefield, Apex, EA FC' 'Battlefield, Apex, EA FC'
Add-Prog 'Ubisoft Connect'  'Ubisoft.Connect'              launchers 'Rainbow Six, Assassin''s Creed' 'Rainbow Six, Assassin''s Creed'
Add-Prog 'Battle.net'       'Blizzard.BattleNet'           launchers 'Overwatch, Diablo, WoW' 'Overwatch, Diablo, WoW'
Add-Prog 'GOG Galaxy'       'GOG.Galaxy'                   launchers 'Игры без DRM' 'DRM-free games'

Add-Prog 'Discord'          'Discord.Discord'              chat 'Голосовой чат' 'Voice chat'
Add-Prog 'Telegram'         'Telegram.TelegramDesktop'     chat 'Мессенджер' 'Messenger'
Add-Prog 'TeamSpeak'        'TeamSpeakSystems.TeamSpeakClient' chat 'Голосовая связь с низкой задержкой' 'Low-latency voice chat'
Add-Prog 'AmneziaVPN'       'AmneziaVPN.AmneziaVPN'        chat 'VPN — если что-то не скачивается из-за блокировок' 'VPN, if downloads are blocked in your country'

Add-Prog 'Google Chrome'    'Google.Chrome'                browsers 'Браузер' 'Browser'
Add-Prog 'Mozilla Firefox'  'Mozilla.Firefox'              browsers 'Браузер' 'Browser'
Add-Prog 'Brave'            'Brave.Brave'                  browsers 'Браузер со встроенной блокировкой рекламы' 'Browser with a built-in ad blocker'
Add-Prog 'Opera GX'         'Opera.OperaGX'                browsers 'Игровой браузер с лимитами ОЗУ и ЦП' 'Gaming browser with RAM/CPU limits'
Add-Prog 'Яндекс Браузер'   'Yandex.Browser'               browsers 'Браузер' 'Browser' -En 'Yandex Browser'

Add-Prog '7-Zip'            '7zip.7zip'                    tools 'Архиватор' 'Archiver'
Add-Prog 'VLC'              'VideoLAN.VLC'                 tools 'Видеоплеер' 'Video player'
Add-Prog 'OBS Studio'       'OBSProject.OBSStudio'         tools 'Запись и стримы' 'Recording and streaming'
Add-Prog 'ShareX'           'ShareX.ShareX'                tools 'Скриншоты и запись экрана' 'Screenshots and screen recording'
Add-Prog 'PowerToys'        'Microsoft.PowerToys'          tools 'Полезные утилиты от Microsoft' 'Handy utilities from Microsoft'
Add-Prog 'Everything'       'voidtools.Everything'         tools 'Мгновенный поиск файлов' 'Instant file search'
Add-Prog 'Revo Uninstaller' 'RevoUninstaller.RevoUninstaller' tools 'Удаление программ без остатков' 'Uninstall apps without leftovers'
Add-Prog 'Notepad++'        'Notepad++.Notepad++'          tools 'Текстовый редактор' 'Text editor'
Add-Prog 'qBittorrent'      'qBittorrent.qBittorrent'      tools 'Торрент-клиент без рекламы' 'Ad-free torrent client'
Add-Prog 'WizTree'          'AntibodySoftware.WizTree'     tools 'Что занимает место на диске' 'See what fills up your disk'

Add-Prog 'HWiNFO'           'REALiX.HWiNFO'                monitor 'Температуры и нагрузка' 'Temperatures and load'
Add-Prog 'CrystalDiskInfo'  'CrystalDewWorld.CrystalDiskInfo' monitor 'Здоровье дисков' 'Disk health'
Add-Prog 'CPU-Z'            'CPUID.CPU-Z'                  monitor 'Сведения о процессоре и памяти' 'CPU and memory info'
Add-Prog 'GPU-Z'            'TechPowerUp.GPU-Z'            monitor 'Сведения о видеокарте' 'Graphics card info'
Add-Prog 'MSI Afterburner'  'Guru3D.Afterburner'           monitor 'FPS на экране, разгон и кривая вентиляторов' 'On-screen FPS, overclocking, fan curve'
Add-Prog 'Process Lasso'    'BitSum.ProcessLasso'          monitor 'Только если в играх статтеры' 'Only if games stutter'
Add-Prog 'Intel Driver Assistant' 'Intel.IntelDriverAndSupportAssistant' monitor 'Драйверы для Intel (графика, Wi-Fi)' 'Drivers for Intel (graphics, Wi-Fi)'

Add-Prog 'Visual C++ x64'   'Microsoft.VCRedist.2015+.x64' libs 'Нужен многим играм и программам' 'Needed by many games and apps'
Add-Prog 'Visual C++ x86'   'Microsoft.VCRedist.2015+.x86' libs 'Тоже нужен — для 32-битных игр' 'Also needed, for 32-bit games'
Add-Prog 'DirectX (старые игры)' 'Microsoft.DirectX'       libs 'Библиотеки DirectX 9–11 для старых игр' 'DirectX 9-11 libraries for older games' -En 'DirectX (older games)'
Add-Prog '.NET Desktop Runtime 10' 'Microsoft.DotNet.DesktopRuntime.10' libs 'Нужен некоторым программам и модам' 'Needed by some apps and mods'

# ------------------------------------------------------------------
#  Тексты и значения по умолчанию
# ------------------------------------------------------------------
function Get-OptTitle($o) { if ($global:OptLang -eq 'en') { $o.En } else { $o.Ru } }
function Get-OptDesc($o)  { if ($global:OptLang -eq 'en') { $o.DescEn } else { $o.DescRu } }
function Get-CatTitle($key) { $c = $Categories | Where-Object Key -eq $key; if ($global:OptLang -eq 'en') { $c.En } else { $c.Ru } }

# Значение по умолчанию с учётом железа
function Get-OptDefault($o, $hw) {
    if ($o.Requires -and (Get-RequirementProblem $o.Requires $hw)) { return $false }
    if ($o.Kind -eq 'Remove') { return $false }
    if ($hw.IsLaptop -and $null -ne $o.Laptop) { return [bool]$o.Laptop }
    return [bool]$o.Default
}

# Наборы: min / recommended / max. Программы наборы не трогают ($null).
function Get-OptPreset($o, [string]$preset, $hw) {
    if ($o.Kind -eq 'Program') { return $null }
    if ($o.Requires -and (Get-RequirementProblem $o.Requires $hw)) { return $false }
    if ($o.Kind -eq 'Remove') { return $false }
    $laptopOff = ($hw.IsLaptop -and $o.Laptop -eq $false)
    switch ($preset) {
        'min' { return ($o.Min -and -not $laptopOff) }
        'max' { return (($o.Default -or $o.Max) -and -not $laptopOff) }
    }
    return (Get-OptDefault $o $hw)
}

# Применено ли сейчас: $true / $false, $null — проверить нельзя
function Test-OptApplied($o) {
    if ($o.Kind -eq 'Remove') {
        try { return (-not (Test-AppxPresent $o.Packages)) } catch { Skip-LastError; return $null }
    }
    if (-not $o.Test) { return $null }
    try { return [bool](& $o.Test) } catch { Skip-LastError; return $null }
}
