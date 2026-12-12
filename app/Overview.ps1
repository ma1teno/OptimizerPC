# Overview uses the same selection, plan and undo engine as the category pages.
function New-OverviewButton([string]$title, [scriptblock]$action, [bool]$primary = $false) {
    $b = New-Object System.Windows.Controls.Button
    $b.Style = $window.FindResource('Btn')
    $b.Content = $title
    $b.Margin = Thick 0 0 7 6
    $b.Padding = Thick 12 7 12 7
    if ($primary) { $b.Background = Brush '#315FBB' }
    $b.Add_Click($action)
    return $b
}

function Add-OverviewRow([string]$label, [string]$detail, [string]$actionTitle, [scriptblock]$action, [bool]$attention = $false) {
    $card = New-Card
    $grid = New-TwoColumns
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = Thick 0 0 12 0
    $color = if ($attention) { '#F2C14E' } else { '#E8EAF0' }
    [void]$sp.Children.Add((New-Text $label 15 $color 'SemiBold'))
    $body = New-Text $detail 13 '#A8B1C4'
    $body.Margin = Thick 0 3 0 0
    [void]$sp.Children.Add($body)
    [void]$grid.Children.Add($sp)
    $btn = New-OverviewButton $actionTitle $action
    $btn.VerticalAlignment = 'Center'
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
    if ($ui.Nav.SelectedIndex -eq 0 -and -not $ui.Search.Text) { Show-Overview }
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
        if ($ui.Nav.SelectedIndex -eq 0 -and -not $ui.Search.Text) { Show-Overview }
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

function Add-MetricStrip($titles, $values) {
    $grid = New-Object Windows.Controls.Primitives.UniformGrid
    $grid.Columns = $titles.Count
    for ($i = 0; $i -lt $titles.Count; $i++) {
        $card = New-Card; $card.Margin = Thick 0 0 6 8
        $card.Background = Brush '#202939'
        $col = New-Object Windows.Controls.StackPanel
        [void]$col.Children.Add((New-Text $titles[$i] 12 '#B1C1D8'))
        [void]$col.Children.Add((New-Text $values[$i] 19 '#EAF3FF' 'SemiBold'))
        $card.Child = $col; [void]$grid.Children.Add($card)
    }
    [void]$ui.List.Children.Add($grid)
}

function Show-Overview {
    $ui.CatTitle.Text = T 'Обзор производительности' 'Performance overview'
    $ui.List.Children.Clear()
    $scan = $script:overview
    $plan = Get-SelectionSummary $state $problem
    $card = New-Card
    $card.Background = Brush '#163337'
    $card.Padding = Thick 20 17 20 12
    $sp = New-Object Windows.Controls.StackPanel
    $card.Child = $sp
    $quick = @(Get-QuickFixes $scan)
    $title = if ($quick.Count) { (T 'Можно исправить · {0}' 'Suggested fixes · {0}') -f $quick.Count }
        elseif ($scan) { T 'Базовые проверки завершены' 'Basic checks complete' }
        else { T 'Умная оптимизация' 'Smart optimization' }
    [void]$sp.Children.Add((New-Text $title 21 '#86F1D8' 'SemiBold'))
    $details = if ($quick.Count) {
        @(Get-SmartAdvice $scan) + (T 'Будет выбран только этот список и точка восстановления.' 'Only these fixes and a restore point will be selected.')
    } elseif ($scan) { T 'Для доступных проверок нет автоматических исправлений. Проверь рекомендации ниже.' 'No automatic fixes for the available checks. See recommendations below.' }
    else { T 'Во время проверки настройки Windows сохраняются без изменений.' 'Checks leave your settings unchanged.' }
    $t = New-Text ($details -join [Environment]::NewLine) 13 '#CCDFE3'
    $t.Margin = Thick 0 5 0 12
    [void]$sp.Children.Add($t)
    $bar = New-Object Windows.Controls.WrapPanel
    if ($quick.Count) {
        $smart = New-OverviewButton (T 'Применить исправления' 'Apply fixes') {
            $fixes = @(Get-QuickFixes $script:overview)
            if ($fixes.Count) { Set-QuickSelection ($fixes + 'CreateRestorePoint'); Invoke-SelectedPlan }
        }
        $smart.Background = Brush '#70E8CC'; $smart.Foreground = Brush '#102428'; $smart.FontWeight = 'SemiBold'
        [void]$bar.Children.Add($smart)
    }
    [void]$bar.Children.Add((New-OverviewButton ((T 'Мой план · ' 'Plan · ') + $plan.Total) { Show-Plan }))
    [void]$bar.Children.Add((New-OverviewButton (T 'Снять всё' 'Clear all') { Set-QuickSelection @() }))
    [void]$bar.Children.Add((New-OverviewButton (T 'Обновить' 'Refresh') { Start-OverviewScan }))
    [void]$sp.Children.Add($bar)
    [void]$ui.List.Children.Add($card)
    if ($plan.Remove -or $plan.Drivers -or $plan.Install) {
        [void]$ui.List.Children.Add((New-Text ((T 'Драйверы · {0}    Установки · {1}    Удаления · {2}' 'Drivers · {0}    Installs · {1}    Removals · {2}') -f $plan.Drivers,$plan.Install,$plan.Remove) 14 '#F2C14E'))
    }
    if ($plan.Sensitive.Count) {
        [void]$ui.List.Children.Add((New-Text ((T 'Проверь перед запуском · ' 'Review before setup · ') + ($plan.Sensitive -join ', ')) 14 '#F2C14E'))
    }
    if (-not $scan) {
        $msg = if ($script:checkingOverview) { T 'Проверяю питание, память и экраны…' 'Checking power, memory and displays…' } else { T 'Нет данных. Нажми «Обновить».' 'No data available. Click Refresh.' }
        [void]$ui.List.Children.Add((New-Text $msg 14 '#A8B1C4'))
        return
    }
    [void]$ui.List.Children.Add((New-GroupHeader ((T 'Состояние ПК  /  ' 'PC status  /  ') + $scan.Time)))
    $ram = if ($null -ne $scan.Available) { "$($scan.Available) " + (T 'ГБ' 'GB') } else { '—' }
    $hz = if ($scan.Displays.Count) { ($scan.Displays.Hz -join ' / ') + (T ' Гц' ' Hz') } else { '—' }
    $cpuCap = if ($null -ne $scan.MaxCpu) { "$($scan.MaxCpu)%" } else { '—' }
    $free = if ($null -ne $scan.FreeGB) { "$($scan.FreeGB) " + (T 'ГБ' 'GB') } else { '—' }
    Add-MetricStrip @((T 'Доступно ОЗУ' 'Available RAM'),(T 'Предел CPU' 'CPU limit'),(T 'Дисплей' 'Display'),(T 'Свободно' 'Disk free')) @($ram,$cpuCap,$hz,$free)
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
        $detail = if ($script:loadFailed) { T 'Счётчики недоступны. Попробуй ещё раз.' 'Counters unavailable. Try again.' } else { T 'Запусти замер и вернись в игру. Через минуту здесь появятся пики нагрузки CPU и памяти всей системы.' 'Start sampling and return to your game. Check back in a minute for system CPU and memory peaks.' }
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
