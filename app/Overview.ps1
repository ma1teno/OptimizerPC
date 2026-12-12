# Overview uses the same selection, plan and undo engine as the category pages.
function New-OverviewButton([string]$title, [scriptblock]$action, [bool]$primary = $false) {
    $b = New-Object System.Windows.Controls.Button
    $b.Style = $window.FindResource('Btn')
    $b.Content = $title
    $b.Margin = Thick 0 0 7 6
    $b.Padding = Thick 12 7 12 7
    if ($primary) { $b.Background = Brush '#64E5C6'; $b.Foreground = Brush '#092422'; $b.FontWeight = 'SemiBold' }
    $b.Add_Click($action)
    return $b
}

function Add-OverviewRow([string]$label, [string]$detail, [string]$actionTitle, [scriptblock]$action, [bool]$attention = $false) {
    $card = New-Card
    $grid = New-TwoColumns
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = Thick 0 0 12 0
    $color = if ($attention) { '#F2C14E' } else { '#E8EAF0' }
    if ($script:terminal) {
        $card.Margin = Thick 0 0 0 0
        $card.Padding = Thick 12 9 10 9
        $card.BorderThickness = Thick 0 1 0 0
        $prefix = if ($attention) { '[!] ' } else { ' >  ' }
        [void]$sp.Children.Add((New-Text ($prefix + $label) 14 $color 'SemiBold'))
    } else {
        [void]$sp.Children.Add((New-Text $label 15 $color 'SemiBold'))
    }
    $body = New-Text $detail 13 '#A8B1C4'
    $body.Margin = Thick 0 3 0 0
    if ($script:terminal) { $body.Margin = Thick 30 3 0 0 }
    [void]$sp.Children.Add($body)
    [void]$grid.Children.Add($sp)
    $btn = New-OverviewButton $actionTitle $action
    $btn.VerticalAlignment = 'Center'
    $btn.Margin = Thick 0 0 0 0
    $btn.FontSize = 13
    if ($script:terminal) {
        $btn.Foreground = Brush '#64E5C6'
        $btn.Background = Brush '#161E2C'
        $btn.Content = '[ ' + $actionTitle + ' ]'
        $btn.Padding = Thick 6 6 6 6
    }
    if ($attention) { $card.BorderBrush = Brush '#554330' }
    [Windows.Controls.Grid]::SetColumn($btn, 1)
    [void]$grid.Children.Add($btn)
    $card.Child = $grid
    [void]$ui.List.Children.Add($card)
}

function Set-QuickSelection([string[]]$names) {
    foreach ($o in $Options) { $state[$o.Name] = ($names -contains $o.Name -and -not $problem[$o.Name]) }
    Update-Summary
    Show-Current
}

function Start-OverviewScan {
    if ($script:checkingOverview) { return }
    $script:checkingOverview = $true
    $script:overview = $null
    if ((Test-Page 'overview') -or (Test-Page 'advisor')) { Show-Current }
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Options.ps1')
        . (Join-Path $root 'StartupApps.ps1')
        . (Join-Path $root 'Diagnostics.ps1')
        Get-TuningSnapshot
    } {
        param($res)
        $script:checkingOverview = $false
        $script:overview = $res | Select-Object -Last 1
        if ((Test-Page 'overview') -or (Test-Page 'advisor')) { Show-Current }
    }
}

function Start-LoadCheck {
    Open-WorkspacePage 'monitor'
    Start-LiveChart
}

function Open-WorkspacePage($key) {
    $ui.Search.Clear()
    $ui.Nav.SelectedIndex = [array]::IndexOf($navKeys, $key)
}

function Add-MetricStrip($titles, $values, $icons = @()) {
    $grid = New-Object Windows.Controls.Primitives.UniformGrid
    $grid.Columns = $titles.Count
    $grid.Margin = Thick -5 0 -5 4
    $colors = '#65E7C8','#8BB7FF','#B9A6FF','#F6C27B'
    for ($i = 0; $i -lt $titles.Count; $i++) {
        $card = New-Card
        $card.Margin = Thick 5 0 5 8
        $card.Padding = Thick 14 12 14 12
        $col = New-Object Windows.Controls.StackPanel
        $head = New-Object Windows.Controls.DockPanel
        if ($icons.Count) {
            $icon = New-Text ([string][char]$icons[$i]) 16 $colors[$i]
            $icon.FontFamily = 'Segoe MDL2 Assets'
            $icon.Margin = Thick 0 0 8 0
            $icon.VerticalAlignment = 'Center'
            [void]$head.Children.Add($icon)
        }
        [void]$head.Children.Add((New-Text $titles[$i] 13 '#B9C9E0'))
        [void]$col.Children.Add($head)
        $value = New-Text $values[$i] 23 '#F2F6FF' 'SemiBold'
        $value.Margin = Thick 0 4 0 0
        [void]$col.Children.Add($value)
        $card.Child = $col
        [void]$grid.Children.Add($card)
    }
    [void]$ui.List.Children.Add($grid)
}

function Show-Overview {
    $ui.CatTitle.Text = T 'Обзор производительности' 'Performance overview'
    $ui.List.Children.Clear()
    $scan = $script:overview
    $plan = Get-SelectionSummary $state $problem
    $card = New-Card
    $card.Background = [Windows.Media.LinearGradientBrush]::new((Brush '#15273A').Color,(Brush '#143739').Color,10.0)
    $card.BorderBrush = Brush '#265156'
    $card.Padding = Thick 22 0 6 0
    $grid = New-TwoColumns
    if ($script:terminal) {
        [void]$ui.List.Children.Add((New-ConsoleSummary $scan))
        $card.Background = Brush '#151C29'
        $card.Padding = Thick 16 0 16 0
    } else {
        $chip = $window.FindResource('Chip').LoadContent()
        [Windows.Controls.Grid]::SetColumn($chip,1)
        [void]$grid.Children.Add($chip)
    }
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    $sp.Margin = Thick 0 16 0 10
    [void]$grid.Children.Add($sp)
    $card.Child = $grid
    $quick = @(Get-QuickFixes $scan)
    $title = if ($quick.Count) { T 'Быстрая оптимизация' 'Quick optimization' }
        elseif ($scan) { T 'Проверка завершена' 'Scan complete' }
        elseif ($script:checkingOverview) { T 'Проверяем систему…' 'Checking your system…' }
        else { T 'Проверка системы' 'System check' }
    $head = New-Object Windows.Controls.WrapPanel
    if ($script:terminal) {
        [void]$head.Children.Add((New-Text ('> ' + $title.ToUpper() + ' _') 16 '#64E5C6' 'SemiBold'))
        $sp.Margin = Thick 0 12 0 6
    } else {
        [void]$head.Children.Add((New-Text $title 21 '#F1F8FF' 'SemiBold'))
    }
    if ($quick.Count) {
        [void]$head.Children.Add((New-Badge ((T 'Исправления · ' 'Fixes · ') + $quick.Count) '#214D4E' '#86F1D8'))
    }
    [void]$sp.Children.Add($head)
    $details = if ($quick.Count) {
        @(Get-SmartAdvice $scan) + (T 'Эти исправления и точка восстановления заменят текущий план.' 'These fixes and a restore point will replace your current plan.')
    } elseif ($scan) { T 'Для проверенных настроек нет автоматических исправлений. Ниже можно проверить нагрузку в игре и параметры системы.' 'No automatic fixes for the settings checked. Review system settings or measure load in a game below.' }
    elseif ($script:checkingOverview) { T 'Проверяем питание, память и экраны. Настройки Windows не изменятся.' 'Checking power, memory and displays. Windows settings will stay unchanged.' }
    else { T 'Нет данных. Нажми «Обновить», чтобы повторить проверку.' 'No data available. Click Refresh to retry.' }
    $t = New-Text ($details -join [Environment]::NewLine) 13 '#CDDBEA'
    $t.Margin = Thick 0 6 0 14
    [void]$sp.Children.Add($t)
    $bar = New-Object Windows.Controls.WrapPanel
    if ($quick.Count) {
        $smart = New-OverviewButton (T 'Проверить и применить' 'Review and apply') {
            $fixes = @(Get-QuickFixes $script:overview)
            if ($fixes.Count) { Set-QuickSelection ($fixes + 'CreateRestorePoint'); Invoke-SelectedPlan }
        } $true
        $smart.Name = 'QuickFix'
        [void]$bar.Children.Add($smart)
    }
    $refresh = New-OverviewButton (T 'Обновить' 'Refresh') { Start-OverviewScan }
    $refresh.IsEnabled = -not $script:checkingOverview
    $refresh.Background = Brush '#2C4155'
    if ($navKeys -contains 'advisor') {
        [void]$bar.Children.Add((New-OverviewButton (T 'Подбор настроек' 'Setup advisor') { Open-WorkspacePage 'advisor' }))
    }
    [void]$bar.Children.Add($refresh)
    [void]$sp.Children.Add($bar)
    [void]$ui.List.Children.Add($card)
    if ($plan.Remove -or $plan.Drivers -or $plan.Install) {
        [void]$ui.List.Children.Add((New-Text ((T 'Драйверы · {0}    Установки · {1}    Удаления · {2}' 'Drivers · {0}    Installs · {1}    Removals · {2}') -f $plan.Drivers,$plan.Install,$plan.Remove) 14 '#F2C14E'))
    }
    if ($plan.Sensitive.Count) {
        [void]$ui.List.Children.Add((New-Text ((T 'Проверь перед запуском · ' 'Review before setup · ') + ($plan.Sensitive -join ', ')) 14 '#F2C14E'))
    }
    if (-not $scan) { return }
    if ($script:terminal) {
        [void]$ui.List.Children.Add((New-GroupHeader (T '// ЖУРНАЛ ПРОВЕРКИ' '// SCAN LOG')))
    } else {
        [void]$ui.List.Children.Add((New-GroupHeader ((T 'Состояние ПК   ·   ' 'PC status   ·   ') + $scan.Time)))
        $ram = if ($null -ne $scan.Available) { "$($scan.Available) " + (T 'ГБ' 'GB') } else { '—' }
        $hz = if ($scan.Displays.Count) { ($scan.Displays.Hz -join ' / ') + (T ' Гц' ' Hz') } else { '—' }
        $cpuCap = if ($null -ne $scan.MaxCpu) { "$($scan.MaxCpu)%" } else { '—' }
        $free = if ($null -ne $scan.FreeGB) { "$($scan.FreeGB) " + (T 'ГБ' 'GB') } else { '—' }
        Add-MetricStrip @((T 'Доступно ОЗУ' 'Available RAM'),(T 'Предел CPU' 'CPU limit'),(T 'Дисплей' 'Display'),(T 'Свободно' 'Disk free')) @($ram,$cpuCap,$hz,$free) @(0xE950,0xE945,0xE7F4,0xEDA2)
    }
    $lastSetup = if ($scan.Build) { Read-JsonFile $OptAppliedFile }
    if ($lastSetup.Build -and $scan.Build -and $scan.Build -ne $lastSetup.Build) {
        Add-OverviewRow (T 'Изменилась сборка Windows' 'Windows build changed') (T 'Сверь сохранённые настройки после обновления системы.' 'Verify saved settings after the system update.') (T 'Сверить' 'Verify') $ToolVerify $true
    }
    if ($scan.OnBattery -and $scan.PowerSaver) {
        Add-OverviewRow (T 'Питание от батареи' 'Running on battery') (T 'Схема экономии сохранена. Подключи питание и повтори проверку.' 'Power saver preserved. Plug in and rescan.') (T 'Питание' 'Power') { Start-Process 'ms-settings:powersleep' } $true
    }
    if ($scan.PageOff -and ($null -eq $scan.FreeGB -or $scan.FreeGB -lt 10)) {
        Add-OverviewRow (T 'Подкачка выключена' 'Paging disabled') (T 'Сначала проверь свободное место на системном диске.' 'Check free space before enabling paging.') (T 'Хранилище' 'Storage') { Start-Process 'ms-settings:storagesense' } $true
    }
    if ($scan.DriverAlerts.Count) {
        Add-OverviewRow (T 'Проверь видеодрайвер' 'Check graphics driver') ($scan.DriverAlerts -join ', ') (T 'Драйверы' 'Drivers') { Open-WorkspacePage 'drivers' } $true
    }
    $load = $script:loadResult
    if ($script:live -and -not $script:live.Done) {
        Add-OverviewRow (T 'Идёт минутный замер' 'Measuring for one minute') (T 'Переключись в игру. Результат появится здесь, оставь приложение открытым.' 'Switch to your game. Keep this app open to see the result here.') (T 'Графики' 'Charts') { Open-WorkspacePage 'monitor' }
    } elseif ($load) {
        $line = (T 'Замер в {0}  ·  CPU в среднем {1}%, пик {2}%' 'Sample at {0}  ·  CPU average {1}%, peak {2}%') -f $load.Time,$load.Cpu,$load.PeakCpu
        $detail = (T 'Минимум доступной ОЗУ {0} ГБ. Пик выделения памяти {1}% лимита.' 'Minimum available RAM {0} GB. Peak commit usage {1}% of limit.') -f $load.MinRam,$load.MaxCommit
        $pressure = $load.MaxCommit -ge 90 -or $load.MinRam -lt 1
        if ($pressure) { $detail += T ' Проверь фоновые процессы и файл подкачки.' ' Check background apps and paging.' }
        Add-OverviewRow $line $detail (T 'Повторить' 'Repeat') { Start-LoadCheck } $pressure
    } else {
        $detail = if ($script:loadFailed) { T 'Счётчики недоступны. Попробуй ещё раз.' 'Counters unavailable. Try again.' } else { T 'Вернись в игру после запуска замера. Через минуту здесь появится результат.' 'Start sampling and return to your game. Check back in a minute for system CPU and memory peaks.' }
        Add-OverviewRow (T 'Нагрузка во время игры' 'System load while gaming') $detail (T 'Замерить 60 с' 'Sample 60 s') { Start-LoadCheck } ([bool]$script:loadFailed)
    }
    if ($scan.Recorders -contains 'GameBarFTServer') {
        Add-OverviewRow (T 'Проверь захват Game Bar' 'Review Game Bar capture') (T 'Запущен процесс записи. Если клипы не нужны, проверь фоновую запись.' 'A capture process is running. Check background recording if you do not need clips.') (T 'Захват' 'Capture') { Start-Process 'ms-settings:gaming-gamedvr' }
    }
    $number = 0
    foreach ($display in $scan.Displays) {
        $number++
        $warn = $display.MaxHz -gt $display.Hz + 5
        $line = (T '{0} × {1}  ·  {2} Гц из {3} Гц' '{0} × {1}  ·  {2} Hz of {3} Hz') -f $display.Width,$display.Height,$display.Hz,$display.MaxHz
        if ($scan.Displays.Count -gt 1) { $line = "#$number  ·  $line" }
        $detail = (T 'Дисплей → Расширенный дисплей. Сравни режимы при этом разрешении.' 'Display → Advanced display. Compare modes at this resolution.')
        Add-OverviewRow $line $detail (T 'Дисплей' 'Display') { Start-Process 'ms-settings:display-advanced' } $warn
    }
    if ($null -ne $scan.MaxCpu) {
        $line = (T 'Предел CPU от сети  ·  {0}%' 'AC processor ceiling  ·  {0}%') -f $scan.MaxCpu
        $detail = if ($scan.MaxCpu -lt 100) { T 'Проверь, нужен ли лимит для охлаждения. Его можно снять в разделе «Игры».' 'Check whether the cap is needed for cooling. You can lift it under Gaming.' } else { T 'Максимум в схеме питания. Реальная частота зависит от нагрузки и температуры.' 'Power plan limit. Actual clock speed depends on load and temperature.' }
        Add-OverviewRow $line $detail (T 'Предел CPU' 'CPU limit') { $ui.Search.Text = 'RestoreCpuCeiling' } ($scan.MaxCpu -lt 100)
    }
    if ($null -ne $scan.Commit) {
        $line = (T 'Доступно {0} ГБ ОЗУ  ·  Выделено {1}% лимита памяти' 'Available RAM {0} GB  ·  Commit usage {1}%') -f $scan.Available,$scan.Commit
        Add-OverviewRow $line (T 'Обнови данные во время игры, чтобы оценить запас памяти.' 'Refresh while gaming to check memory headroom.') (T 'Процессы' 'Processes') { Show-ResourceUsage } ($scan.Commit -ge 90 -or $scan.Available -lt 1)
    }
    if ($null -ne $scan.FreeGB) {
        Add-OverviewRow ((T 'Системный диск  ·  свободно {0} ГБ' 'System drive  ·  {0} GB free') -f $scan.FreeGB) (T 'Оставь место для подкачки, обновлений и кэша шейдеров.' 'Leave space for paging, updates and shader caches.') (T 'Хранилище' 'Storage') { Start-Process 'ms-settings:storagesense' } ($scan.FreeGB -lt 20)
    }
    if ($null -ne $scan.Startup) {
        Add-OverviewRow ((T 'Автозагрузка  ·  включено {0}' 'Startup  ·  {0} enabled') -f $scan.Startup) (T 'Проверь приложения из разделов Run и папок автозагрузки.' 'Review apps from Run keys and startup folders.') (T 'Управление' 'Manage') { Show-Startup }
    }
    if ($scan.Recorders.Count) {
        Add-OverviewRow (T 'Приложения с записью или оверлеем' 'Apps with capture or overlay features') (($scan.Recorders -join ', ') + (T '. Запущенный процесс не означает, что запись включена.' '. A running process does not confirm active capture.')) (T 'Захват Windows' 'Windows capture') { Start-Process 'ms-settings:gaming-gamedvr' }
    }
    Add-OverviewRow (T 'Проверка плавности' 'Frame pacing') (T 'Сравни две записи PresentMon из одной сцены до и после изменений.' 'Compare two PresentMon captures of the same scene before and after changes.') (T 'Сравнить CSV' 'Compare CSV') { Show-FrameComparison }
    Add-OverviewRow (T 'Полная диагностика' 'Full diagnostics') (T 'Проверь память, диски, подключение монитора и драйверы.' 'Review memory, disks, display connections and drivers.') (T 'Проверить' 'Check') { Show-Diagnostics }
}
