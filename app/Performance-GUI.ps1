# Элементы интерфейса для общих инструментов производительности.

function New-PerformanceControls {
    $card = New-Card
    $sp = New-Object System.Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text (T 'Видеокарта для игры' 'Game GPU preference') 15 '#E8EAF0' 'SemiBold'))
    $path = if ($script:OptGameExecutable) { $script:OptGameExecutable } else { T 'Выбери саму игру, а не Steam или другой лаунчер.' 'Choose the game itself, rather than Steam or another launcher.' }
    $text = New-Text $path 13 '#8A90A2'; $text.Margin = Thick 0 4 0 10
    [void]$sp.Children.Add($text)
    $btn = New-Object System.Windows.Controls.Button
    $btn.Style = $window.FindResource('Btn'); $btn.Content = T 'Выбрать .exe игры' 'Choose game .exe'
    $btn.HorizontalAlignment = 'Left'
    $btn.Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Filter = (T 'Приложение игры (*.exe)|*.exe' 'Game executable (*.exe)|*.exe')
        if ($dlg.ShowDialog($window) -and (Test-GameExecutable $dlg.FileName)) {
            $script:OptGameExecutable = $dlg.FileName
            $script:applied.GameGpuPreference = Test-GameGpuPreference $script:OptGameExecutable
            Update-Problems
            $state.GameGpuPreference = $true
            Save-Pref; Save-Choice; Show-Current; Update-Summary
        }
    })
    [void]$sp.Children.Add($btn)
    $note = New-Text (T 'Настройка применится после «Применить план». Для следующей игры выбери другой .exe и повтори. Все изменённые игры можно вернуть через откат этого пункта.' 'Applied when you click Apply plan. To add another game, choose its .exe and repeat. Undo this item to restore every game changed through it.') 12 '#8A90A2'
    $note.Margin = Thick 0 8 0 0; [void]$sp.Children.Add($note)
    $card.Child = $sp
    return $card
}

function Show-ResourceUsage {
    $w = New-SubWindow (T 'Что нагружает компьютер' 'What is using your PC') 720 640
    $d = New-DialogGrid (T 'Снимок нагрузки за 1 секунду. CPU — доля всей мощности процессора, ОЗУ — рабочий набор (не сумма занятой памяти системы). Закрой ненужные приложения перед игрой; системные процессы не завершай.' 'A 1-second sample. CPU is a share of total CPU capacity; RAM is working set (not total system memory). Close unused apps before gaming; leave system processes running.') -WithButtons
    $w.Content = $d.Grid
    [void]$d.Panel.Children.Add((New-Text (T 'Измеряю нагрузку...' 'Sampling resource use...') 14 '#8A90A2'))
    $script:resourcePanel = $d.Panel
    $btn = New-Object System.Windows.Controls.Button
    $btn.Style = $window.FindResource('Btn'); $btn.Content = T 'Диспетчер задач' 'Task Manager'; $btn.Margin = Thick 0 12 0 0
    $btn.HorizontalAlignment = 'Right'; [System.Windows.Controls.Grid]::SetRow($btn, 2)
    $btn.Add_Click({ Start-Process taskmgr.exe })
    [void]$d.Grid.Children.Add($btn)
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Performance.ps1')
        Get-ResourceSnapshot
    } {
        param($res)
        $p = $script:resourcePanel
        if (-not $p) { return }
        $p.Children.Clear()
        foreach ($kind in 'Cpu', 'RamMB') {
            [void]$p.Children.Add((New-GroupHeader $(if ($kind -eq 'Cpu') { T 'Больше всего CPU' 'Highest CPU use' } else { T 'Больше всего ОЗУ' 'Highest RAM use' })))
            foreach ($item in @($res | Sort-Object -Property $kind -Descending | Select-Object -First 8)) {
                [void]$p.Children.Add((New-Text ('{0} (PID {1}) — CPU {2:N1}%, {3:N0} MB' -f $item.Name, $item.Id, $item.Cpu, $item.RamMB) 14 '#E8EAF0'))
            }
        }
        if (-not $res) { [void]$p.Children.Add((New-Text (T 'Нет доступных данных.' 'No data available.') 14 '#F2C14E')) }
    }
    [void]$w.ShowDialog()
    $script:resourcePanel = $null
}

function Show-FrameComparison([string[]]$captures) {
    $paths = @($captures | Where-Object { $_ })
    if ($paths.Count -ne 2) {
        $paths = @()
        foreach ($title in @((T 'CSV до настройки' 'CSV before setup'), (T 'CSV после настройки' 'CSV after setup'))) {
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Title = $title; $dlg.Filter = 'PresentMon (*.csv)|*.csv'
            if (-not $dlg.ShowDialog($window)) { return }
            $paths += $dlg.FileName
        }
    }
    $w = New-SubWindow (T 'Сравнить плавность до и после' 'Compare frame times before and after') 720 640
    $d = New-DialogGrid (T 'Запиши CSV в PresentMon: одна игра, один поток кадров, одинаковая сцена и настройки, 60 секунд без меню и загрузок. Прогрей кэш шейдеров. Повтори 3 раза. Это анализ времени кадров, а не измерение задержки ввода.' 'Capture CSV in PresentMon: one game and frame stream, identical scene/settings, 60 seconds without menus or loading. Warm up shader caches. Repeat 3 times. This analyzes frame times, not input latency.')
    $w.Content = $d.Grid
    [void]$d.Panel.Children.Add((New-Text (T 'Читаю записи...' 'Reading captures...') 14 '#8A90A2'))
    $script:framePanel = $d.Panel
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Performance.ps1')
        try {
            $before = Get-FrameTimeSummary $arg[0]; $after = Get-FrameTimeSummary $arg[1]
            if ($before.Application -and $after.Application -and $before.Application -ne $after.Application) { throw (T 'Выбраны записи разных приложений.' 'The captures belong to different applications.') }
            [pscustomobject]@{ Before = $before; After = $after; Error = '' }
        } catch { [pscustomobject]@{ Error = $_.Exception.Message } }
    } {
        param($res)
        $p = $script:framePanel
        if (-not $p) { return }
        $p.Children.Clear()
        $r = $res | Select-Object -First 1
        if (-not $r -or $r.Error) {
            $msg = if ($r) { $r.Error } else { T 'Не удалось прочитать CSV.' 'Could not read the CSV.' }
            [void]$p.Children.Add((New-Text $msg 14 '#FF8A80')); return
        }
        foreach ($entry in @(@{ Title = (T 'До' 'Before'); Value = $r.Before }, @{ Title = (T 'После' 'After'); Value = $r.After })) {
            $v = $entry.Value
            [void]$p.Children.Add((New-GroupHeader $entry.Title))
            [void]$p.Children.Add((New-Text ((T 'Средний FPS: {0:N1}; 1% low: {1:N1}; P99: {2:N2} мс' 'Average FPS: {0:N1}; 1% low: {1:N1}; P99: {2:N2} ms') -f $v.AverageFps, $v.Low1Fps, $v.P99Ms) 16 '#E8EAF0'))
            if ($v.Low01Fps) { [void]$p.Children.Add((New-Text ('0.1% low · {0:N1} FPS' -f $v.Low01Fps) 14 '#70E8CC')) }
            [void]$p.Children.Add((New-Text ((T 'Кадров: {0}; длительность: {1:N1} с; некорректных строк пропущено: {2}' 'Frames: {0}; duration: {1:N1} s; invalid rows skipped: {2}') -f $v.Frames, $v.Seconds, $v.Skipped) 13 '#8A90A2'))
        }
        $fps = 100 * ($r.After.AverageFps / $r.Before.AverageFps - 1)
        $low = 100 * ($r.After.Low1Fps / $r.Before.Low1Fps - 1)
        [void]$p.Children.Add((New-GroupHeader (T 'Изменение' 'Change')))
        [void]$p.Children.Add((New-Text ('FPS: {0:+0.0;-0.0;0.0}%; 1% low: {1:+0.0;-0.0;0.0}%' -f $fps, $low) 16 '#E8EAF0'))
        [void]$p.Children.Add((New-Text (T '1% low = 1000 / среднее время самого медленного 1% кадров. P99 — 99-й перцентиль времени кадра: меньше — лучше. Сравни несколько прогонов: одна запись не доказывает прирост от настройки.' '1% low = 1000 / mean time of the slowest 1% of frames. P99 is the 99th percentile frame time: lower is better. Compare several runs; one capture does not prove a setting caused a gain.') 13 '#8A90A2'))
        if ($low -lt -5 -or $fps -lt -5 -or $r.After.P99Ms -gt 1.05 * $r.Before.P99Ms) {
            [void]$p.Children.Add((New-Text (T 'Один из показателей ухудшился более чем на 5%. Повтори замер. Если ухудшение повторяется, проверь «История и откат».' 'One metric regressed by over 5%. Repeat the run. If it persists, review History & undo.') 14 '#F2C14E'))
        }
        if ($r.Before.Seconds -lt 30 -or $r.After.Seconds -lt 30) { [void]$p.Children.Add((New-Text (T 'Запись короче 30 секунд: результат может быть нерепрезентативным.' 'A capture is under 30 seconds; it may not be representative.') 13 '#F2C14E')) }
    } $paths
    [void]$w.ShowDialog()
    $script:framePanel = $null
}
