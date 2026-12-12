function Add-Line($message, $color = '#ACBED2') {
    $label = New-Text $message 13 $color
    $label.Margin = Thick 2 3 2 10
    [void]$ui.List.Children.Add($label)
}
function Add-Actions($buttons) {
    $bar = New-Object Windows.Controls.WrapPanel
    foreach ($b in $buttons) { [void]$bar.Children.Add($b) }
    [void]$ui.List.Children.Add($bar)
}
function Format-Reading($number, $unit, $digits = 0) {
    if ($null -eq $number) { return '—' }
    return (('{0:N' + $digits + '}{1}') -f $number,$unit)
}
function Test-Page($key) { return ($navKeys[$ui.Nav.SelectedIndex] -eq $key -and -not $ui.Search.Text) }

function New-Trend($points,$key,$color) {
    $graph = New-Object Windows.Shapes.Path
    $graph.Stroke = Brush $color
    $graph.StrokeThickness = 2
    $graph.StrokeLineJoin = 'Round'
    $geometry = New-Object Windows.Media.PathGeometry
    $figure = $null
    for ($i=0; $i -lt $points.Count; $i++) {
        $v = $points[$i].$key
        if ($null -eq $v) { $figure = $null; continue }
        $y = 140 - 1.4 * [math]::Min(100.0,[math]::Max(0.0,[double]$v))
        $point = [Windows.Point]::new(700 * $i / 59,$y)
        if (-not $figure) {
            $figure = New-Object Windows.Media.PathFigure
            $figure.StartPoint = $point
            $geometry.Figures.Add($figure)
        } else {
            $figure.Segments.Add([Windows.Media.LineSegment]::new($point,$true))
        }
        # Mark the most recent reading and any isolated samples.
        if ($i -eq $points.Count - 1 -or ($figure.Segments.Count -eq 0 -and $null -eq $points[$i+1].$key)) {
            $geometry.AddGeometry([Windows.Media.EllipseGeometry]::new($point,2,2))
        }
    }
    $graph.Data = $geometry
    return $graph
}

function New-LoadPlot($points, $colors) {
    $plot = New-Object Windows.Controls.Grid
    $plot.Margin = Thick 0 14 6 8
    $drawing = New-Object Windows.Controls.Canvas
    $drawing.Width = 700; $drawing.Height = 140
    foreach ($percent in 100,75,50,25,0) {
        $y = (100 - $percent) * 1.4
        $line = New-Object Windows.Shapes.Line
        $line.X1 = 0; $line.X2 = 700; $line.Y1 = $y; $line.Y2 = $y
        $line.Stroke = Brush '#2B394F'
        [void]$drawing.Children.Add($line)
        $tick = New-Text "$percent%" 11 '#98ABC6'
        $tick.VerticalAlignment = 'Top'
        $tick.Margin = Thick 0 ($y - 8) 0 0
        [void]$plot.Children.Add($tick)
    }
    foreach ($key in $colors.Keys) {
        [void]$drawing.Children.Add((New-Trend $points $key $colors[$key]))
    }
    $view = New-Object Windows.Controls.Viewbox
    $view.Child = $drawing; $view.Stretch = 'Fill'; $view.Height = 140
    $view.Margin = Thick 44 0 0 0
    [void]$plot.Children.Add($view)
    if (-not $points.Count) {
        $message = if ($script:live -and -not $script:live.Done) { T 'Ждём первых показаний…' 'Waiting for readings…' }
            else { T 'Начни замер и переключись в игру' 'Start sampling and switch to your game' }
        $note = New-Badge $message '#243044' '#D4E1F7'
        $note.Padding = Thick 14 7 14 7
        $note.HorizontalAlignment = 'Center'
        [void]$plot.Children.Add($note)
    }
    return $plot
}

function Update-LiveChart {
    if (-not (Test-Page 'monitor') -or -not $script:chart) { return }
    $points = @($script:live.Series | Where-Object { $_ })
    $last = $points | Select-Object -Last 1
    $box = $script:chart
    $box.Children.Clear()
    $colors = [ordered]@{ Cpu='#65ECD3'; Gpu='#7EB4FF'; Commit='#F5BF69' }
    $legend = New-Object Windows.Controls.Primitives.UniformGrid
    $legend.Columns = 3
    $legend.Margin = Thick -4 0 -4 4
    foreach ($key in $colors.Keys) {
        $color = $colors[$key]
        $caption = @{ Cpu='CPU'; Gpu='GPU'; Commit=(T 'Выделение памяти' 'Commit') }[$key]
        $peak = ($points | Where-Object { $null -ne $_.$key } | Measure-Object -Property $key -Maximum).Maximum
        $tile = New-Card
        $tile.Margin = Thick 4 0 4 2
        $tile.Padding = Thick 12 8 12 8
        $tile.Background = Brush '#1B2535'
        $col = New-Object Windows.Controls.StackPanel
        [void]$col.Children.Add((New-Text ("●  " + $caption) 13 $color 'SemiBold'))
        $line = New-Object Windows.Controls.WrapPanel
        [void]$line.Children.Add((New-Text (Format-Reading $last.$key '%') 22 '#F2F6FF' 'SemiBold'))
        $peakLabel = New-Text ((T 'пик ' 'peak ') + (Format-Reading $peak '%')) 13 '#A8BAD4'
        $peakLabel.Margin = Thick 10 8 0 0
        [void]$line.Children.Add($peakLabel)
        [void]$col.Children.Add($line)
        $tile.Child = $col
        [void]$legend.Children.Add($tile)
    }
    [void]$box.Children.Add($legend)
    [void]$box.Children.Add((New-LoadPlot $points $colors))
    $axis = New-Object Windows.Controls.Grid
    $axis.Margin = Thick 44 2 0 12
    foreach ($alignment in 'Left','Center','Right') {
        $tick = New-Text (@{Left='1'; Center='30'; Right='60'}[$alignment]) 11 '#98ABC6'
        $tick.HorizontalAlignment = $alignment
        [void]$axis.Children.Add($tick)
    }
    [void]$box.Children.Add($axis)
    $unit = T ' МБ/с' ' MB/s'
    $values = @(
        ('CPU  ' + (Format-Reading $last.Mhz ' MHz') + '   ' + (Format-Reading $last.Sensors.CpuTemp ' °C')),
        ('GPU  ' + (Format-Reading $last.Sensors.GpuClock ' MHz') + '   ' + (Format-Reading $last.Sensors.GpuTemp ' °C')),
        ('VRAM  ' + (Format-Reading $last.Video ' MB')),
        ((T 'Диск  ' 'Disk  ') + (Format-Reading $last.Disk $unit 1)),
        ((T 'Сеть  ' 'Network  ') + (Format-Reading $last.Net $unit 1)),
        ((T 'Доступно ОЗУ  ' 'Available RAM  ') + (Format-Reading $last.Ram ' GB' 1))
    )
    $sensors = New-Object Windows.Controls.Primitives.UniformGrid
    $sensors.Columns = 3
    foreach ($value in $values) {
        $reading = New-Text $value 13 '#C6D6ED'
        $reading.Margin = Thick 0 2 6 3
        [void]$sensors.Children.Add($reading)
    }
    [void]$box.Children.Add($sensors)
    if ($last.Cores.Count) {
        [void]$box.Children.Add((New-GroupHeader (T 'Логические процессоры · загрузка' 'Logical processors · utilization')))
        $tiles = New-Object Windows.Controls.Primitives.UniformGrid
        $tiles.Columns = 6
        foreach ($k in $last.Cores.Keys) {
            $v = $last.Cores[$k]
            $core = $k -replace '^0,', 'CPU ' -replace '^(\d+),', '$1 / '
            $tile = New-Badge ("$core   " + (Format-Reading $v '%')) $(if ($v -ge 90) { '#714526' } elseif ($v -ge 60) { '#214F54' } else { '#233548' }) '#E0F7FE'
            $tile.Padding = Thick 8 4 8 4
            $tile.Child.FontSize = 12
            $tile.Child.HorizontalAlignment = 'Center'
            $tile.Margin = Thick 0 0 5 5; [void]$tiles.Children.Add($tile)
        }
        [void]$box.Children.Add($tiles)
    }
    $hint = @()
    if ($points | Where-Object { $_.Sensors.Throttle }) { $hint += T 'Датчик зафиксировал троттлинг. Проверь охлаждение.' 'Sensor reports throttling. Check cooling.' }
    if ($points | Where-Object { $_.Commit -ge 90 -or ($null -ne $_.Ram -and $_.Ram -lt 1) }) { $hint += T 'Мало памяти. Проверь процессы и файл подкачки.' 'Low memory. Review processes and paging.' }
    if (@($points | Where-Object { $_.Gpu -ge 95 }).Count -ge 10) { $hint += T 'GPU часто занят. Для сравнения снизь разрешение в игре.' 'GPU frequently busy. Compare with lower resolution.' }
    if ($script:live.Failed) { $hint += T 'Не удалось прочитать счётчики.' 'Counters unavailable.' }
    if ($hint.Count) { [void]$box.Children.Add((New-Text ($hint -join ' ') 14 '#F5BF69')) }
    $script:countLabel.Text = (T 'Отсчёты · ' 'Samples · ') + $points.Count + ' / 60'
}
function Start-LiveChart {
    if ($script:live -and -not $script:live.Done) { return }
    $script:loadFailed = $false
    $script:loadResult = $null
    $script:live = [hashtable]::Synchronized(@{ Series=@(); Stop=$false; Done=$false; Failed=$false })
    Show-Monitor
    if (-not $script:liveTimer) {
        $script:liveTimer = New-Object Windows.Threading.DispatcherTimer
        $script:liveTimer.Interval = [TimeSpan]::FromSeconds(1)
        $script:liveTimer.Add_Tick({ Update-LiveChart })
    }
    $script:liveTimer.Start()
    Start-Background {
        param($root,$lang,$arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Options.ps1')
        . (Join-Path $root 'Diagnostics.ps1')
        . (Join-Path $root 'Measure.ps1')
        Start-Sampling $arg
    } {
        param($res)
        $script:liveTimer.Stop()
        $script:live.Done = $true
        $series = @($script:live.Series | Where-Object { $null -ne $_.Cpu -and $null -ne $_.Ram })
        if ($series.Count) {
            $cpuStats = $series | Measure-Object Cpu -Average -Maximum
            $script:loadResult = [pscustomobject]@{
                Time = Get-Date -Format 'HH:mm:ss'
                Cpu = [math]::Round($cpuStats.Average)
                PeakCpu = $cpuStats.Maximum
                MinRam = ($series | Measure-Object Ram -Minimum).Minimum
                MaxCommit = [math]::Round(($series | Measure-Object Commit -Maximum).Maximum)
            }
        } else { $script:loadFailed = $script:live.Failed }
        if (Test-Page 'monitor') { Show-Monitor }
        if (Test-Page 'overview') { Show-Overview }
    } $script:live
}
function Show-Monitor {
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'Мониторинг системы' 'System monitor'
    $active = $script:live -and -not $script:live.Done
    $button = if ($active) { New-OverviewButton (T 'Остановить' 'Stop') { $script:live.Stop = $true } }
        else { New-OverviewButton (T 'Начать замер · 60 с' 'Start · 60 s') { Start-LiveChart } $true }
    Add-Actions @($button,(New-OverviewButton (T 'Процессы' 'Processes') { Show-ResourceUsage }),(New-OverviewButton (T 'Автозагрузка' 'Startup') { Show-Startup }))
    $card = New-Card; $panel = New-Object Windows.Controls.StackPanel
    $card.Margin = Thick 0 6 0 8
    $script:countLabel = New-Text '' 13 '#B8C6D9'; $script:countLabel.Margin = Thick 0 0 0 10
    [void]$panel.Children.Add($script:countLabel)
    $script:chart = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add($script:chart)
    $card.Child = $panel; [void]$ui.List.Children.Add($card)
    Update-LiveChart
    Add-Line (T 'По горизонтали — номер отсчёта. GPU — самый загруженный движок, VRAM — суммарное использование выделенной памяти. Прочерк означает, что данных нет. Для дополнительных датчиков заранее запусти Libre Hardware Monitor.' 'The horizontal axis shows sample numbers. GPU is the busiest engine, VRAM is total dedicated usage. A dash means no data. For additional sensors start Libre Hardware Monitor first.')
}

function Start-FrameJob($target) {
    if ($script:capturing) { return }
    $script:capturing = $true
    $script:frameNote = if ($target) { T 'Подтверди запрос Windows. Через 5 секунд начнётся замер на 60 секунд. Вернись в игру.' 'Approve the Windows prompt. Return to the game for a 60-second run after a 5-second delay.' } else { T 'Загрузка и проверка SHA-256…' 'Downloading and checking SHA-256…' }
    Show-Frames
    Start-Background {
        param($root,$lang,$arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Performance.ps1')
        . (Join-Path $root 'Measure.ps1')
        try {
            if ($arg) { Invoke-FrameCapture $arg }
            else { Install-CaptureTool; [pscustomobject]@{ Installed=$true } }
        } catch { [pscustomobject]@{ Error=$_.Exception.Message } }
    } {
        param($res)
        $script:capturing = $false
        $result = $res | Select-Object -Last 1
        if ($result.Csv) {
            $script:runs = @($result) + @($script:runs | Where-Object { $_ } | Select-Object -First 9)
            $script:frameNote = T 'Запись сохранена. Повтори ту же сцену после настройки.' 'Saved. Repeat the same scene after tuning.'
        } elseif ($result.Installed) { $script:frameNote = T 'PresentMon готов.' 'PresentMon ready.' }
        else { $script:frameNote = (T 'Ошибка · ' 'Error · ') + $result.Error }
        if (Test-Page 'frames') { Show-Frames }
    } $target
}
function Show-Frames {
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'Плавность и FPS' 'Frame pacing & FPS'
    Add-Line (T 'Запусти игру и выбери её окно. Подтверди запрос Windows, вернись в игру за 5 секунд и повторяй одну сцену минуту. Запись хранится локально в %LocalAppData%\OptimizerPC\Captures.' 'Start the game and select its window. Approve UAC, return within 5 seconds and play one scene for a minute. CSVs stay in %LocalAppData%\OptimizerPC\Captures.')
    if ($script:frameNote) { Add-Line $script:frameNote '#80E4D1' }
    if (-not $script:capturing) {
        if (Test-CaptureTool (Get-CaptureTool)) {
            $script:gameList = New-Object Windows.Controls.ComboBox
            $script:gameList.DisplayMemberPath = 'Label'; $script:gameList.Margin = Thick 0 0 0 12
            $script:gameList.Padding = Thick 10 7 10 7
            foreach ($proc in Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.Id -ne $PID } | Sort-Object ProcessName) {
                try { [void]$script:gameList.Items.Add([pscustomobject]@{ Name=$proc.ProcessName; Id=$proc.Id; Started=$proc.StartTime.Ticks; Label="$($proc.ProcessName)   ·   PID $($proc.Id)" }) } catch { Skip-LastError }
            }
            [void]$ui.List.Children.Add($script:gameList)
            $go = New-OverviewButton (T 'Записать 60 с' 'Capture 60 s') {
                if ($script:gameList.SelectedItem) { Start-FrameJob $script:gameList.SelectedItem }
            } $true
            $go.IsEnabled = $false
            $script:gameList.Tag = $go
            $script:gameList.Add_SelectionChanged({ param($control) $control.Tag.IsEnabled = $control.SelectedIndex -ge 0 })
            Add-Actions @($go,(New-OverviewButton (T 'Обновить окна' 'Refresh windows') { Show-Frames }))
        } else {
            Add-OverviewRow 'PresentMon 2.6.1 · x64' (T 'Загрузка с GitHub GameTechDev и проверка SHA-256. Установка драйвера не требуется.' 'Download from GameTechDev on GitHub with SHA-256 verification. No driver installation required.') (T 'Скачать' 'Download') { Start-FrameJob $null }
        }
    }
    $buttons = @((New-OverviewButton (T 'Сравнить CSV' 'Compare CSV') { Show-FrameComparison }))
    if ($script:runs.Count -ge 2) { $buttons += New-OverviewButton (T 'Сравнить последние два' 'Compare last two') { Show-FrameComparison @($script:runs[1].Csv,$script:runs[0].Csv) } $true }
    if (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'OptimizerPC\Captures')) {
        $buttons += New-OverviewButton (T 'Открыть записи' 'Open captures') { Invoke-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'OptimizerPC\Captures') }
    }
    Add-Actions $buttons
    foreach ($run in $script:runs) {
        $s = $run.Stats
        [void]$ui.List.Children.Add((New-GroupHeader ("$($s.Application)   ·   $([IO.Path]::GetFileName($run.Csv).Substring(0,15))")))
        Add-MetricStrip @('FPS','1% low','0.1% low','P99') @((Format-Reading $s.AverageFps '' 1),(Format-Reading $s.Low1Fps '' 1),(Format-Reading $s.Low01Fps '' 1),(Format-Reading $s.P99Ms ' ms' 2))
    }
}
