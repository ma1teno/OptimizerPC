function Start-Review($task,$data=$null) {
    if ($script:reviewBusy) { return }
    $script:reviewBusy = $true
    $script:reviewTask = $task
    $script:reviewPage = $navKeys[$ui.Nav.SelectedIndex]
    $script:review = @()
    Show-Current
    Start-Background {
        param($root,$lang,$arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Performance.ps1')
        . (Join-Path $root 'Network.ps1')
        . (Join-Path $root 'Maintenance.ps1')
        try {
            switch ($arg.Task) {
                'ping' { Test-ConnectionQuality $false }
                'load' { Test-ConnectionQuality $true }
                'dns' { Measure-DnsQueries }
                'link' { Get-LinkInfo }
                'apps' { Get-BackgroundReview }
                'services' { Get-ServicesReview | Sort-Object Level,Name }
                'tasks' { Get-ExtraTasks }
                'storage' { Get-StorageReview }
                'sizes' { Get-DirectorySizes $arg.Data }
                'cache' { Get-CachePreview }
                'clean' { Clear-CacheSelection $arg.Data }
            }
        } catch { [pscustomobject]@{ Failure=$_.Exception.Message } }
    } {
        param($res)
        $script:reviewBusy = $false
        $script:review = @($res | Where-Object { $_ })
        if (Test-Page $script:reviewPage) { Show-Current }
    } @{ Task=$task; Data=$data }
}

function Test-Review {
    if ($script:reviewBusy) { Add-Line (T 'Выполняется проверка…' 'Checking…') '#7ADFCC'; return $false }
    if (-not (Test-Page $script:reviewPage)) { return $false }
    if (-not $script:review.Count) { Add-Line (T 'Нет доступных данных.' 'No data available.'); return $false }
    if ($script:review.Failure) { Add-Line ($script:review.Failure -join ' ') '#FFA788'; return $false }
    return $true
}

function Show-Internet {
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'Проверка сети' 'Network tests'
    Add-Line (T 'Проверка отправит 12 запросов ICMP к 1.1.1.1. Для теста под нагрузкой дополнительно загрузится до 32 МБ с speed.cloudflare.com. Отдельная проверка DNS обращается к системному серверу, Cloudflare и Google.' 'Ping sends 12 ICMP requests to 1.1.1.1. The load test also downloads up to 32 MB from speed.cloudflare.com. DNS tests use the system resolver, Cloudflare and Google.')
    Add-Actions @(
        (New-OverviewButton (T 'Пинг и потери' 'Ping & loss') { Start-Review 'ping' } $true)
        (New-OverviewButton (T 'Под нагрузкой' 'Loaded latency') { Start-Review 'load' })
        (New-OverviewButton 'DNS' { Start-Review 'dns' })
        (New-OverviewButton (T 'Адаптеры и Wi-Fi' 'Adapters & Wi-Fi') { Start-Review 'link' })
        (New-OverviewButton (T 'Трафик приложений' 'App traffic') { Start-Process resmon.exe })
    )
    if (Test-Review) {
        $r = $script:review[0]
        if ($r.Idle) {
            foreach ($m in @($r.Idle,$r.Loaded)) {
                if (-not $m) { continue }
                $label = if ($m -eq $r.Idle) { T 'Без тестовой загрузки' 'Baseline' } else { T 'Во время загрузки' 'During download' }
                [void]$ui.List.Children.Add((New-GroupHeader $label))
                Add-MetricStrip @((T 'Средний пинг' 'Mean ping'),(T 'Джиттер' 'Jitter'),(T 'Потери' 'Loss'),(T 'Ответы' 'Replies')) @((Format-Reading $m.Average ' ms' 1),(Format-Reading $m.Jitter ' ms' 1),(Format-Reading $m.Loss '%' 1),"$($m.Received) / $($m.Count)")
            }
            if ($r.Requested) {
                if ($r.Loaded.Received -ge 5) {
                    $diff = $r.Loaded.Average - $r.Idle.Average
                    Add-Line ((T 'Изменение задержки · {0:+0.0;-0.0;0.0} мс. Получено {1} МБ. При повторяемом росте проверь фоновые загрузки и управление очередями роутера.' 'Latency change · {0:+0.0;-0.0;0.0} ms. Received {1} MB. For repeated spikes, check background downloads and router queues.') -f $diff,$r.MB) '#7ADFCC'
                } else { Add-Line (T 'Недостаточно ответов во время загрузки. Оценка недоступна.' 'Too few replies during download to estimate latency.') '#F5BF69' }
            }
            Add-Line (T 'Джиттер — средняя разница соседних успешных ответов. ICMP может блокироваться. Тест оценивает путь до Cloudflare, задержка до сервера игры может отличаться.' 'Jitter is the mean absolute difference between consecutive replies. ICMP may be blocked. Game server latency may differ from this Cloudflare route.')
        } elseif ($script:reviewTask -eq 'dns') {
            foreach ($row in $script:review) { Add-Line ("$($row.Server)   ·   $($row.Success) / 3   ·   " + (Format-Reading $row.Time ' ms' 1)) }
            Add-Line (T 'Время разрешения имён зависит от кэша. Смена DNS обычно не влияет на пинг в уже открытой игре.' 'DNS results depend on caching. Switching DNS usually has no effect on ping in a running game.')
        } else {
            foreach ($row in $script:review) {
                $detail = if ($row.Sleep) { (T 'Разрешено выключение адаптера · ' 'Power off allowed · ') + $row.Sleep } else { '' }
                Add-Line ("$($row.Name)   ·   $($row.Speed)     $detail")
            }
        }
    }
    Add-OverviewRow (T 'Ограничение фоновых загрузок' 'Limit background downloads') (T 'Проверь настройки доставки обновлений Windows. В мониторе ресурсов выбери вкладку «Сеть» для трафика по процессам.' 'Review Windows update delivery. Use the Network tab in Resource Monitor to see traffic per process.') (T 'К настройкам' 'Settings') { Open-WorkspacePage 'network' }
}

function Request-CloseApp($info) {
    $p = Get-Process -Id $info.Id -ErrorAction Ignore
    if (-not $p -or $p.StartTime.Ticks -ne $info.Started -or $p.ProcessName -ne $info.Name) { Start-Review 'apps'; return }
    $q = (T 'Попросить {0} закрыться? Сначала сохрани работу.' 'Ask {0} to close? Save your work first.') -f $info.Name
    if ([Windows.MessageBox]::Show($window,$q,'OptimizerPC','YesNo','Question') -eq 'Yes') {
        [void]$p.CloseMainWindow()
        Start-Review 'apps'
    }
}
function Start-SelectedCleanup {
    $selection = @($script:cacheChecks | Where-Object IsChecked | ForEach-Object Tag)
    if (-not $selection.Count) { return }
    $mb = ($selection | Measure-Object Bytes -Sum).Sum / 1MB
    $q = ((T 'Навсегда удалить выбранные файлы старше 7 дней ({0:N1} МБ)?' 'Permanently delete selected files older than 7 days ({0:N1} MB)?') -f $mb) + [Environment]::NewLine + ($selection.Name -join ', ')
    if ([Windows.MessageBox]::Show($window,$q,'OptimizerPC','YesNo','Warning') -eq 'Yes') { Start-Review 'clean' $selection }
}
function Show-Maintenance {
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'Фоновые задачи и очистка' 'Background activity & cleanup'
    Add-Actions @(
        (New-OverviewButton (T 'Приложения' 'Apps') { Start-Review 'apps' } $true)
        (New-OverviewButton (T 'Автозагрузка' 'Startup') { Show-Startup })
        (New-OverviewButton (T 'Службы' 'Services') { Start-Review 'services' })
        (New-OverviewButton (T 'Планировщик' 'Scheduled tasks') { Start-Review 'tasks' })
        (New-OverviewButton (T 'Анализ файлов' 'Analyze files') { Start-Review 'cache' })
        (New-OverviewButton (T 'Размер папок' 'Folder sizes') {
            Add-Type -AssemblyName System.Windows.Forms
            $picker = New-Object Windows.Forms.FolderBrowserDialog
            $picker.ShowNewFolderButton = $false
            try { if ($picker.ShowDialog() -eq 'OK') { Start-Review 'sizes' $picker.SelectedPath } } finally { $picker.Dispose() }
        })
        (New-OverviewButton (T 'Состояние SSD' 'Disk health') { Start-Review 'storage' })
    )
    if (Test-Review) {
        switch ($script:reviewTask) {
            'cache' {
                Add-Line (T 'Только старые локальные файлы. Ссылки и папки шейдеров пропускаются. Сохрани дампы, если они нужны для диагностики.' 'Only old local files. Links and shader directories are skipped. Keep dumps if needed for diagnostics.')
                $script:cacheChecks = @()
                foreach ($row in $script:review) {
                    $c = New-Object Windows.Controls.CheckBox
                    $c.Content = ('{0}   ·   {1}   ·   {2:N2} MB' -f $row.Name,$row.Files.Count,($row.Bytes/1MB))
                    $c.Foreground = Brush '#DFE8FA'; $c.Margin = Thick 4 6 0 10
                    $c.IsEnabled = $row.Files.Count -gt 0; $c.Tag = $row
                    $script:cacheChecks += $c; [void]$ui.List.Children.Add($c)
                }
                Add-Actions @((New-OverviewButton (T 'Удалить выбранное' 'Delete selected') { Start-SelectedCleanup }))
            }
            'clean' {
                $row = $script:review[0]
                Add-Line ((T 'Удалено файлов · {0}     Размер · {1:N1} МБ     Пропущено · {2}' 'Deleted · {0}     Size · {1:N1} MB     Skipped · {2}') -f $row.Deleted,($row.Bytes/1MB),$row.Skipped)
            }
            'apps' {
                Add-Line (T 'Приложения с окном. Закрытие отправит обычный запрос, без принудительного завершения.' 'Windowed apps. Close sends a normal request without forcing termination.')
                foreach ($row in $script:review) {
                    $b = New-OverviewButton (T 'Закрыть' 'Close') { param($control) Request-CloseApp $control.Tag }
                    $b.Tag = $row
                    $grid = New-TwoColumns
                    [void]$grid.Children.Add((New-Text ("$($row.Name)  ·  PID $($row.Id)  ·  CPU $($row.Cpu)%  ·  $($row.Ram) MB") 14 '#D3DFED'))
                    [Windows.Controls.Grid]::SetColumn($b,1); [void]$grid.Children.Add($b); [void]$ui.List.Children.Add($grid)
                }
            }
            'services' {
                Add-Actions @((New-OverviewButton (T 'Управление службами Windows' 'Windows Services') { Start-Process services.msc }))
                Add-Line (T 'Показатели относятся ко всему процессу. Несколько служб могут делить один PID. Проверяй зависимости перед изменениями.' 'Numbers cover the entire host process. Multiple services can share a PID. Check dependencies before changes.')
                foreach ($row in $script:review) {
                    $label = switch ($row.Level) { 'optional' { T 'По необходимости' 'Optional' } 'review' { T 'Проверить' 'Review' } default { T 'Сохранить' 'Keep' } }
                    $color = @{ optional='#70E8CC'; review='#F5BF69'; protected='#E2ABAB' }[$row.Level]
                    Add-Line ("$label   ·   $($row.Name)   ·   $($row.Id)   ·   $($row.Start)") $color
                    $details = @($row.Purpose,("PID $($row.Process)   ·   CPU " + (Format-Reading $row.Cpu '%' 1) + '   ·   ' + (Format-Reading $row.Ram ' MB')))
                    if ($row.Needs) { $details += (T 'Зависит от ' 'Requires ') + $row.Needs }
                    if ($row.UsedBy) { $details += (T 'Используют ' 'Required by ') + $row.UsedBy }
                    Add-Line ($details -join '   /   ')
                    if ($row.Level -eq 'optional') {
                        $manual = $Options | Where-Object Name -eq ("Manual" + $row.Id)
                        if ($manual -and $row.Start -eq 'Auto' -and -not $row.UsedBy) { [void]$ui.List.Children.Add((New-OptionCard $manual)) }
                        $option = $Options | Where-Object Name -eq ("Pause" + $row.Id)
                        if ($option) { [void]$ui.List.Children.Add((New-OptionCard $option)) }
                    }
                }
            }
            'tasks' {
                Add-Actions @((New-OverviewButton (T 'Открыть планировщик' 'Open Task Scheduler') { Start-Process taskschd.msc }))
                foreach ($row in $script:review) { Add-Line "$($row.Folder)$($row.Name)   ·   $($row.State)   ·   $($row.Triggers)" }
            }
            'sizes' {
                Add-Line (T 'До 15 крупнейших папок и файлов. Логические размеры без ссылок и недоступных файлов. Эта проверка ничего не удаляет.' 'Up to 15 largest folders and files. Logical sizes exclude links and inaccessible files. This scan does not delete anything.')
                foreach ($row in $script:review) { Add-Line ('{0:N2} GB    ·    {1}' -f ($row.Bytes/1GB),$row.Name) }
            }
            'storage' {
                foreach ($row in $script:review) { Add-Line ("$($row.Name)   ·   $($row.Type)   ·   $($row.Health)   ·   " + (Format-Reading $row.Temp ' °C') + (T '   Износ ' '   Wear ') + (Format-Reading $row.Wear '%')) }
            }
        }
    }
    [void]$ui.List.Children.Add((New-GroupHeader (T 'Настройки Windows' 'Windows settings')))
    Add-Actions @(
        (New-OverviewButton (T 'Системная очистка' 'Windows cleanup') { Start-Process 'ms-settings:storagesense' })
        (New-OverviewButton (T 'Индексация' 'Indexing') { Start-Process 'ms-settings:search-windows' })
        (New-OverviewButton (T 'Уведомления' 'Notifications') { Start-Process 'ms-settings:notifications' })
        (New-OverviewButton (T 'Захват игр' 'Game capture') { Start-Process 'ms-settings:gaming-gamedvr' })
        (New-OverviewButton (T 'Диспетчер задач' 'Task Manager') { Start-Process taskmgr.exe })
    )
    Add-Line (T 'Проверь обновления лаунчеров и оверлеи перед игрой. Синхронизацию OneDrive можно приостановить через значок в области уведомлений.' 'Review launcher downloads and overlays before playing. Pause OneDrive sync from its notification area icon.')
}
