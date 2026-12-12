function Show-Advisor {
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'Подбор настроек' 'Setup advisor'
    $tabs = [ordered]@{
        plan = (T 'Подбор' 'Plan')
        hardware = (T 'Оборудование' 'Hardware')
        compare = (T 'До и после' 'Before & after')
        portable = (T 'Перенос плана' 'Portable plan')
    }
    if (-not $script:advisorTab) { $script:advisorTab = 'plan' }
    $buttons = foreach ($key in $tabs.Keys) {
        $b = New-OverviewButton $tabs[$key] { param($c) $script:advisorTab=$c.Tag; Show-Current } ($key -eq $script:advisorTab)
        $b.Tag = $key
        $b
    }
    Add-Actions $buttons
    if ($script:advisorTab -eq 'portable') {
        Add-Line (T 'Сохрани план на флешку или перенеси его на другой ПК. В JSON попадут только идентификаторы настроек и программ. Пароли, пути к играм, автозагрузка, временная остановка служб и область удаления не переносятся.' 'Save the plan to a USB drive or move it to another PC. JSON contains option and app identifiers only. No passwords, game paths, startup entries, temporary service stops or removal scope.')
        Add-Actions @((New-OverviewButton (T 'Сохранить JSON' 'Export JSON') $ToolSave $true),(New-OverviewButton (T 'Загрузить JSON' 'Import JSON') $ToolLoad))
        Add-Line (T 'Импорт покажет предварительный список, пропустит несовместимые пункты и чувствительные изменения. Проверь установки и удаления. Применение отдельно через «Применить план».' 'Import previews the selection and skips incompatible or sensitive changes. Review installs and removals. Apply the plan separately.')
        Add-Line (T 'Локальные настройки работают без интернета. Установка программ, поиск драйверов и сетевые проверки требуют подключения.' 'Local settings work offline. Installing software, finding drivers and network probes require a connection.')
        return
    }
    $scan = $script:overview
    $refresh = New-OverviewButton (T 'Проверить заново' 'Rescan') { Start-StateCheck; Start-OverviewScan }
    $refresh.IsEnabled = -not $script:checkingOverview
    if (-not $scan) {
        Add-Line $(if ($script:checkingOverview) { T 'Проверяю компьютер…' 'Checking this PC…' } else { T 'Данные недоступны.' 'No data available.' })
        Add-Actions @($refresh)
        return
    }
    if ($script:advisorTab -eq 'compare') { Show-Comparison $scan $refresh; return }
    if ($script:advisorTab -eq 'hardware') { Show-HardwareAdvice $scan $refresh; return }

    $advice = @(Get-AdviceOptions $scan $hw $script:applied $problem)
    $fixes = @($advice | Where-Object Automatic | ForEach-Object Key)
    $review = @($advice | Where-Object { -not $_.Automatic } | ForEach-Object Key)
    $drift = @(Get-ChangedSettings (Read-JsonFile $OptAppliedFile) $script:applied $problem)
    $card = New-Card
    $body = New-Object Windows.Controls.StackPanel
    $summary = (T 'Исправления {0}   /   На выбор {1}   /   Изменились {2}' 'Fixes {0}   /   Optional {1}   /   Changed {2}') -f $fixes.Count,$review.Count,$drift.Count
    [void]$body.Children.Add((New-Text $summary 16 '#64E5C6' 'SemiBold'))
    $explain = T 'Автоподбор заменит текущий план найденными исправлениями и точкой восстановления. Дополнительные пункты можно отметить вручную. До подтверждения Windows не изменится.' 'Auto-select replaces the plan with detected fixes and a restore point. Add optional items manually. Nothing changes in Windows until you confirm.'
    $info = New-Text $explain 13 '#A8B1C4'
    $info.Margin = Thick 0 6 0 10
    [void]$body.Children.Add($info)
    $actions = New-Object Windows.Controls.WrapPanel
    $pick = New-OverviewButton (T 'Собрать план' 'Auto-select') { param($c) Set-QuickSelection (@($c.Tag) + 'CreateRestorePoint') } $true
    $pick.Tag = $fixes
    $pick.IsEnabled = $fixes.Count -gt 0
    foreach ($b in $pick,$refresh,(New-OverviewButton (T 'Автозагрузка' 'Startup') { Show-Startup }),(New-OverviewButton (T 'Приложения' 'Debloat') { Open-WorkspacePage 'apps' })) {
        [void]$actions.Children.Add($b)
    }
    [void]$body.Children.Add($actions)
    $card.Child = $body
    [void]$ui.List.Children.Add($card)
    if ($scan.Audit.Utilities.Count) {
        Add-Line ((T 'Запущены утилиты · ' 'Running utilities · ') + ($scan.Audit.Utilities -join ', ') + (T '. Проверь пересечение настроек. Наличие процесса само по себе не доказывает конфликт.' '. Check for overlapping settings. A running process does not prove a conflict.')) '#F2C14E'
    }
    if ($scan.Audit.PowerTools.Count) {
        Add-Line (T 'Автоподбор пропустил питание, пока активен другой менеджер питания.' 'Auto-select skipped power changes while a power manager is active.') '#F2C14E'
    }
    $groups = @(
        @{ Title=(T 'Обнаруженные ограничения' 'Detected limits'); Keys=$fixes }
        @{ Title=(T 'Ранее применено, сейчас отличается' 'Previously applied, now different'); Keys=$drift }
        @{ Title=(T 'По ситуации · проверь перед выбором' 'Optional · review before choosing'); Keys=$review }
    )
    $shown = @{}
    foreach ($group in $groups) {
        $keys = @($group.Keys | Where-Object { -not $shown[$_] })
        if (-not $keys.Count) { continue }
        [void]$ui.List.Children.Add((New-GroupHeader $group.Title))
        foreach ($key in $keys) {
            $o = $Options | Where-Object Name -eq $key
            [void]$ui.List.Children.Add((New-OptionCard $o))
            $shown[$key] = $true
        }
    }
    if (-not $shown.Count) { Add-Line (T 'Проверенные параметры не требуют исправлений.' 'No fixes found for the checked settings.') }
    [void]$ui.List.Children.Add((New-GroupHeader (T 'Игровые библиотеки · установка по выбору' 'Game libraries · install as needed')))
    foreach ($opt in $Options | Where-Object Group -eq 'libs') {
        if ($opt.Id -match 'VCRedist.*\.(x64|x86)' -and $scan.Audit.VC -contains $Matches[1]) {
            Add-Line ((Get-OptTitle $opt) + (T ' · обнаружено' ' · detected')) '#7ADFCC'
        } else { [void]$ui.List.Children.Add((New-OptionCard $opt)) }
    }
}

function Show-Comparison($scan,$refresh) {
    $file = Join-Path $cfgDir 'before.json'
    $before = Read-JsonFile $file
    $now = New-ComparisonPoint $scan
    Add-Line (T 'Сохрани исходные показатели, примени план и повтори проверку с теми же открытыми программами. Снимок хранится на этом ПК. Для сравнения FPS используй две записи одной сцены.' 'Save a baseline, apply changes, then rescan with the same apps open. The baseline stays on this PC. Use two recordings of the same scene to compare FPS.')
    $save = New-OverviewButton (T 'Сохранить «до»' 'Save baseline') {
        param($c)
        if ((Test-Path -LiteralPath $c.Tag.File) -and [Windows.MessageBox]::Show($window,(T 'Заменить исходный снимок?' 'Replace baseline?'),'OptimizerPC','YesNo') -ne 'Yes') { return }
        try { Write-JsonFile $c.Tag.File $c.Tag.Data; Show-Current }
        catch { [void][Windows.MessageBox]::Show($window,$_.Exception.Message,'OptimizerPC') }
    } $true
    $save.Tag = @{ File=$file; Data=$now }
    Add-Actions @($save,$refresh,(New-OverviewButton (T 'Сравнить FPS' 'Compare FPS') { Show-FrameComparison }))
    if (-not $before.Time) { return }
    Add-Line ("$($before.Time)  →  $($now.Time)") '#7ADFCC'
    $names = [ordered]@{
        Build=(T 'Сборка Windows' 'Windows build'); MaxCpu=(T 'Предел CPU, %' 'CPU limit, %')
        Available=(T 'Доступно ОЗУ, ГБ' 'Free RAM, GB'); Commit=(T 'Выделение памяти, %' 'Commit, %')
        FreeGB=(T 'Свободно на диске, ГБ' 'Disk free, GB'); Startup=(T 'Автозагрузка' 'Startup apps')
        Processes=(T 'Процессы' 'Processes'); AutoServices=(T 'Необязательные автослужбы' 'Optional auto services')
    }
    foreach ($key in $names.Keys) {
        $card = New-Card
        $grid = New-TwoColumns
        [void]$grid.Children.Add((New-Text $names[$key] 14 '#E8EAF0'))
        $old = if ($null -ne $before.$key) { $before.$key } else { '—' }
        $current = if ($null -ne $now.$key) { $now.$key } else { '—' }
        $data = New-Text "$old   →   $current" 14 '#64E5C6'
        [Windows.Controls.Grid]::SetColumn($data,1)
        [void]$grid.Children.Add($data)
        $card.Child = $grid
        [void]$ui.List.Children.Add($card)
    }
}

function Show-HardwareAdvice($scan,$refresh) {
    $audit = $scan.Audit
    Add-Actions @($refresh,(New-OverviewButton (T 'Диагностика' 'Diagnostics') { Show-Diagnostics }),(New-OverviewButton (T 'Состояние SSD' 'Disk health') { Open-WorkspacePage 'maintenance'; Start-Review 'storage' }),(New-OverviewButton (T 'Проверка сети' 'Network tests') { Open-WorkspacePage 'internet' }))
    Add-Line $ui.SysLine.Text '#64E5C6'
    [void]$ui.List.Children.Add((New-GroupHeader (T 'Питание, память и накопитель' 'Power, memory and storage')))
    $trim = if ($null -eq $audit.Trim) { T 'нет данных' 'unknown' } elseif ($audit.Trim) { T 'уведомления включены' 'notifications enabled' } else { T 'уведомления отключены' 'notifications disabled' }
    Add-Line ('NTFS TRIM  /  ' + $trim + (T '. Это настройка Windows, состояние накопителя проверяется отдельно.' '. This is a Windows preference. Drive health is a separate check.'))
    if ($scan.OnBattery) { Add-Line (T 'Питание от сети не подтверждено. Повтори проверку после подключения.' 'AC power not confirmed. Connect to AC and rescan.') '#F2C14E' }
    if ($scan.PageOff) { Add-Line (T 'Подкачка отключена. Перед включением проверь место на системном диске.' 'Paging disabled. Review free disk space before switching it on.') '#F2C14E' }
    Add-Line ((T 'Лимит CPU от сети  /  ' 'AC processor ceiling  /  ') + (Format-Reading $scan.MaxCpu '%') + '    RAM  /  ' + (Format-Reading $scan.Available ' GB' 1) + '    Commit  /  ' + (Format-Reading $scan.Commit '%'))
    $bios = @($audit.Board,$audit.Firmware,$audit.Memory | Where-Object { $_ })
    if ($bios.Count) { Add-Line ('BOARD  /  BIOS  /  RAM     ' + ($bios -join '  ·  ')) }
    Add-Line (T 'Сверь скорость памяти с документацией модулей и платы. Windows не подтверждает статус XMP/EXPO по одной скорости. Проверку выполняй в UEFI.' 'Compare memory speed to board and module specifications. Speed alone cannot confirm XMP/EXPO. Check UEFI.')
    [void]$ui.List.Children.Add((New-GroupHeader (T 'Видеокарта и оверлеи' 'Graphics and overlays')))
    foreach ($vendor in $hw.Vendors) {
        switch ($vendor) {
            'nvidia' { Add-Line (T 'NVIDIA · открой «Информация о системе» в панели NVIDIA и проверь Resizable BAR.' 'NVIDIA · check Resizable BAR in NVIDIA Control Panel under System Information.') }
            'amd' { Add-Line (T 'AMD · проверь Smart Access Memory в AMD Software, если оборудование поддерживается.' 'AMD · check Smart Access Memory in AMD Software on supported hardware.') }
            'intel' { Add-Line (T 'Intel · для дискретной Arc проверь поддерживаемую конфигурацию и Resizable BAR по инструкции производителя платы.' 'Intel · for discrete Arc, check Resizable BAR and platform support in your board documentation.') }
        }
    }
    $hags = switch ($audit.Hags) { 2 { T 'запрошено включение' 'requested on' } 1 { T 'запрошено отключение' 'requested off' } default { T 'системный выбор' 'system default' } }
    Add-Line ("HAGS  /  $hags" + (T '. Поддержка зависит от драйвера. Сравни плавность до и после.' '. Driver support varies. Compare frame times before and after.'))
    if ($scan.Recorders.Count) { Add-Line ((T 'Обнаружены процессы · ' 'Processes detected · ') + ($scan.Recorders -join ', ')) '#F2C14E' }
    Add-Line (T 'Процесс не доказывает, что оверлей активен. Проверь Steam → Настройки → В игре и Discord → Настройки пользователя → Игровой оверлей. Отключай по одному и сравнивай плавность.' 'A running process does not confirm an active overlay. Check Steam → Settings → In Game and Discord → User Settings → Game Overlay. Disable one at a time and compare frame times.')
    Add-Actions @((New-OverviewButton (T 'Графика Windows' 'Windows graphics') { Start-Process 'ms-settings:display-advancedgraphics' }),(New-OverviewButton (T 'Захват Windows' 'Windows capture') { Start-Process 'ms-settings:gaming-gamedvr' }),(New-OverviewButton (T 'Драйверы' 'Drivers') { Open-WorkspacePage 'drivers' }))
    Add-Actions @(
        (New-OverviewButton 'Game Bar' { Start-Process 'ms-settings:gaming-gamebar' })
        (New-OverviewButton (T 'Оверлей Steam · справка' 'Steam overlay · help') { Start-Process 'https://help.steampowered.com/en/faqs/view/3978-072C-18DF-FBF9' })
        (New-OverviewButton (T 'Оверлей Discord · справка' 'Discord overlay · help') { Start-Process 'https://support.discord.com/hc/en-us/articles/217659737-Game-Overlay-101' })
    )
    [void]$ui.List.Children.Add((New-OptionCard ($Options | Where-Object Name -eq 'DisableGameRecording')))
}
