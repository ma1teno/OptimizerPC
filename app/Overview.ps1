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
    if ($ui.Nav.SelectedIndex -eq 0) { Show-Overview }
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
        if ($ui.Nav.SelectedIndex -eq 0) { Show-Overview }
    }
}

function Start-LoadCheck {
    if ($script:measuring) { return }
    $script:measuring = $true
    $script:loadFailed = $false
    $script:loadResult = $null
    Show-Overview
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Options.ps1')
        . (Join-Path $root 'Diagnostics.ps1')
        Measure-SystemLoad
    } {
        param($res)
        $script:measuring = $false
        $script:loadResult = $res | Select-Object -Last 1
        $script:loadFailed = -not $script:loadResult
        if ($ui.Nav.SelectedIndex -eq 0) { Show-Overview }
    }
}

function Show-Overview {
    $ui.CatTitle.Text = T 'Обзор производительности' 'Performance overview'
    $ui.List.Children.Clear()
    $scan = $script:overview
    $plan = Get-SelectionSummary $state $problem
    $card = New-Card
    $card.Background = Brush '#1B2940'
    $sp = New-Object System.Windows.Controls.StackPanel
    $card.Child = $sp
    $title = (T 'В плане — {0}  ·  Драйверы — {1}  ·  Установка — {2}  ·  Удаление — {3}' 'Selected {0}  ·  Drivers {1}  ·  Installs {2}  ·  Removals {3}') -f $plan.Total, $plan.Drivers, $plan.Install, $plan.Remove
    [void]$sp.Children.Add((New-Text $title 15 '#E8EAF0' 'SemiBold'))
    $quick = @(Get-QuickFixes $scan)
    $line = if ($quick.Count) {
        $titles = @($Options | Where-Object { $quick -contains $_.Name } | ForEach-Object { Get-OptTitle $_ })
        (T 'Предложения · ' 'Available fixes · ') + ($titles -join ', ') + (T '. Кнопка заменит текущий выбор и добавит точку восстановления.' '. Selecting fixes replaces the current selection and adds a restore point.')
    } elseif ($scan) {
        T 'Явных отключений в доступных проверках не найдено. Проверь план перед запуском.' 'No explicit restrictions found in available checks. Review your selection before applying.'
    } else { T 'Проверка не меняет Windows. Настройки применяются только после подтверждения.' 'Scanning makes no changes. Setup requires confirmation.' }
    $t = New-Text $line 13 '#BBCBE5'
    $t.Margin = Thick 0 5 0 10
    [void]$sp.Children.Add($t)
    $bar = New-Object System.Windows.Controls.WrapPanel
    if ($quick.Count) {
        [void]$bar.Children.Add((New-OverviewButton (T 'Выбрать исправления' 'Select fixes') {
            $fixes = @(Get-QuickFixes $script:overview)
            if ($fixes.Count) { Set-QuickSelection ($fixes + 'CreateRestorePoint'); Show-Plan }
        } $true))
    }
    [void]$bar.Children.Add((New-OverviewButton (T 'План изменений' 'Review plan') { Show-Plan }))
    [void]$bar.Children.Add((New-OverviewButton (T 'Снять всё' 'Clear all') { Set-QuickSelection @() }))
    [void]$bar.Children.Add((New-OverviewButton (T 'Обновить' 'Refresh') { Start-OverviewScan }))
    [void]$sp.Children.Add($bar)
    [void]$ui.List.Children.Add($card)
    if ($plan.Sensitive.Count) {
        [void]$ui.List.Children.Add((New-Text ((T 'Проверь перед запуском · ' 'Review before setup · ') + ($plan.Sensitive -join ', ')) 14 '#F2C14E'))
    }
    if (-not $scan) {
        $msg = if ($script:checkingOverview) { T 'Проверяю питание, память и экраны…' 'Checking power, memory and displays…' } else { T 'Нет данных. Нажми «Обновить».' 'No data available. Click Refresh.' }
        [void]$ui.List.Children.Add((New-Text $msg 14 '#A8B1C4'))
        return
    }
    [void]$ui.List.Children.Add((New-GroupHeader ((T 'Состояние ПК  /  ' 'PC status  /  ') + $scan.Time)))
    $load = $script:loadResult
    if ($script:measuring) {
        Add-OverviewRow (T 'Идёт минутный замер' 'Measuring for one minute') (T 'Переключись в игру. Результат появится здесь, оставь приложение открытым.' 'Switch to your game. Keep this app open to see the result here.') (T 'Процессы' 'Processes') { Show-ResourceUsage }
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
        Add-OverviewRow $line $detail (T 'К настройкам' 'Gaming') { $ui.Nav.SelectedIndex = [array]::IndexOf($navKeys, 'games') } ($scan.MaxCpu -lt 100)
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
