# Palette names are the only theme identifiers accepted from prefs.json.
$script:palettes = [ordered]@{
    Matrix = @('#64FF92','#0A120E','#0C1A12','#193B28','#153723','#A3BDAD','#DAF7E2')
    Amber  = @('#FFC05D','#16110B','#1E170E','#49331D','#3E2D17','#C4AF92','#FFF0D5')
    Ice    = @('#ACE0E5','#0D1216','#10191D','#31454A','#203438','#94B1B6','#D3E5E8')
    Classic = @('#64E5C6')
}
$script:themeName = 'Matrix'
if ($pref.Theme -is [string] -and $script:palettes.Contains($pref.Theme)) { $script:themeName = $pref.Theme }
# The Windows preference supplies a first-run default only. The explicit switch wins.
function Get-RainPreference($saved,[bool]$systemDefault) {
    if ($saved -is [bool]) { return $saved }
    return $systemDefault
}
$script:rainEnabled = Get-RainPreference $pref.Rain ([Windows.SystemParameters]::ClientAreaAnimation)

function Set-ThemeResources($target) {
    $target.FontFamily = if ($script:terminal) { 'Consolas' } else { 'Segoe UI' }
    foreach ($name in $script:themeColors.Keys) {
        $target.Resources[$name] = $bc.ConvertFromString($script:themeColors[$name])
    }
    $target.Resources['ControlRadius'] = [Windows.CornerRadius]::new([double]$(if ($script:terminal) { 1 } else { 8 }))
}

function Set-Appearance {
    $script:terminal = $script:themeName -ne 'Classic'
    $script:colorMap = @{}
    if ($script:terminal) {
        $a,$rail,$surface,$edge,$pressed,$muted,$fg = $script:palettes[$script:themeName]
        $script:themeColors = @{
            Ink='#050706'; Rail=$rail; Edge=$edge; TextMain=$fg; Subtle=$muted; Highlight=$a
            Negative='#030905'; Pressed=$pressed; Input=$surface; ControlFill=$pressed
            Hover=$edge; Dim=$edge; Surface=$surface
        }
        foreach ($c in '#64E5C6','#77DCC9','#7ADFCC','#86F1D8','#C8D6EC','#65ECD3','#65E7C8','#8BB7FF','#B9A6FF','#F6C27B') { $script:colorMap[$c] = $a }
        foreach ($c in '#E8EAF0','#DBE5F5','#E4EAF6','#F2F6FF','#F1F8FF','#CDDBEA','#E0F7FE') { $script:colorMap[$c] = $fg }
        foreach ($c in '#A2B0C7','#A8B1C4','#A8BAD4','#98ABC6','#C6D6ED','#B8C6D9','#ACBED2','#B9C9E0','#8A90A2') { $script:colorMap[$c] = $muted }
        foreach ($c in '#151C29','#161E2C','#233548') { $script:colorMap[$c] = $rail }
        foreach ($c in '#1B2535','#2C4155') { $script:colorMap[$c] = $surface }
        foreach ($c in '#243044','#2B394F','#265156') { $script:colorMap[$c] = $edge }
        foreach ($c in '#214D4E','#214F54','#173D40') { $script:colorMap[$c] = $pressed }
        $script:colorMap['#092422'] = '#030905'
        # Keep the three chart traces distinct, including on the amber palette.
        if ($script:themeName -eq 'Amber') { $script:colorMap['#65ECD3'] = '#71E1C0' }
        if ($script:themeName -eq 'Ice') { $script:colorMap['#7EB4FF'] = '#B495FF' }
    } else {
        $script:themeColors = @{
            Ink='#0C1018'; Rail='#111722'; Edge='#222C3B'; TextMain='#E8EAF0'; Subtle='#A1B1C9'
            Highlight='#64E5C6'; Negative='#092422'; Pressed='#163639'; Input='#161E2C'
            ControlFill='#243044'; Hover='#1C2637'; Dim='#343947'; Surface='#171A22'
        }
    }
    Set-ThemeResources $window
    Initialize-RainLayer
    $ui.TerminalMark.Visibility = if ($script:terminal) { 'Visible' } else { 'Collapsed' }
    $ui.ClassicMark.Visibility = if ($script:terminal) { 'Collapsed' } else { 'Visible' }
    $ui.CatTitle.FontSize = if ($script:terminal) { 19 } else { 24 }
    $ui.ClockPanel.Visibility = $ui.TerminalMark.Visibility
    $ui.SysLine.Visibility = $ui.ClassicMark.Visibility
    $ui.ShellPath.Visibility = $ui.TerminalMark.Visibility
    $ui.Texture.Visibility = $ui.TerminalMark.Visibility
    $ui.BtnTheme.FontFamily = if ($script:terminal) { 'Consolas' } else { 'Segoe MDL2 Assets' }
    $ui.BtnTheme.FontSize = if ($script:terminal) { 13 } else { 16 }
    $ui.AppTitle.FontSize = if ($script:terminal) { 17 } else { 20 }
    Update-ConsoleClock
    $index = 0
    foreach ($item in $ui.Nav.Items) {
        $icon = $item.Children[0]
        $icon.Foreground = Brush '#77DCC9'
        if ($script:terminal) {
            $icon.Text = '[{0:00}]' -f ($index + 1)
            $icon.FontFamily = 'Consolas'
            $icon.FontSize = 12
            $item.Children[1].Margin = Thick 35 0 15 0
        } else {
            $icon.Text = [string][char]$navIcons[$index]
            $icon.FontFamily = 'Segoe MDL2 Assets'
            $icon.FontSize = 16
            $item.Children[1].Margin = Thick 28 0 15 0
        }
        $index++
        $item.Children[1].Foreground = Brush '#DBE5F5'
        $item.Children[2].Foreground = Brush '#7ADFCC'
    }
}

function New-AppearancePanel {
    $panel = New-Object Windows.Controls.StackPanel
    $panel.Margin = Thick 20 18 20 18
    [void]$panel.Children.Add((New-Text (T 'Оформление' 'Appearance') 20 '#E8EAF0' 'SemiBold'))
    $names = @{ Matrix='Matrix'; Amber=(T 'Янтарь' 'Amber'); Ice=(T 'Лёд' 'Ice'); Classic=(T 'Классика' 'Classic') }
    $tiles = New-Object Windows.Controls.Primitives.UniformGrid
    $tiles.Columns = 2
    $tiles.Margin = Thick -4 12 -4 12
    foreach ($key in $script:palettes.Keys) {
        $choice = New-Object Windows.Controls.RadioButton
        $choice.Tag = $key
        $choice.GroupName = 'Appearance'
        $choice.Cursor = 'Hand'
        $choice.Style = $window.FindResource('Swatch')
        $choice.Foreground = $bc.ConvertFromString($script:palettes[$key][0])
        $choice.Background = $bc.ConvertFromString($(if ($key -eq 'Classic') { '#1B2535' } else { $script:palettes[$key][1] }))
        $choice.FontFamily = if ($key -eq 'Classic') { 'Segoe UI' } else { 'Consolas' }
        $choice.Content = $names[$key]
        $choice.IsChecked = $key -eq $script:themeName
        [void]$tiles.Children.Add($choice)
    }
    [void]$panel.Children.Add($tiles)
    $row = New-TwoColumns
    $label = T 'Цифровой дождь' 'Digital rain'
    [void]$row.Children.Add((New-Text $label 15 '#E8EAF0' 'SemiBold'))
    $toggle = New-Object Windows.Controls.CheckBox
    $toggle.Style = $window.FindResource('Toggle')
    [Windows.Automation.AutomationProperties]::SetName($toggle,$label)
    $toggle.IsChecked = $script:rainEnabled
    [Windows.Controls.Grid]::SetColumn($toggle,1)
    [void]$row.Children.Add($toggle)
    $classic = $tiles.Children[3]
    $toggle.IsEnabled = -not $classic.IsChecked
    $classic.Add_Checked({ $toggle.IsEnabled = $false }.GetNewClosure())
    $classic.Add_Unchecked({ $toggle.IsEnabled = $true }.GetNewClosure())
    [void]$panel.Children.Add($row)
    $info = New-Text (T 'Во всех разделах терминальных тем. Работает даже при отключённых анимациях Windows. На паузе, когда окно неактивно.' 'All pages in terminal themes. Works even with Windows animations off. Pauses when the window is inactive.') 13 '#A8B1C4'
    $info.Margin = Thick 0 6 0 16
    [void]$panel.Children.Add($info)
    $buttons = New-Object Windows.Controls.StackPanel
    $buttons.Orientation = 'Horizontal'; $buttons.HorizontalAlignment = 'Right'
    $cancel = New-OverviewButton (T 'Отмена' 'Cancel') { }
    $cancel.IsCancel = $true
    $save = New-OverviewButton (T 'Сохранить' 'Save') { param($control) [Windows.Window]::GetWindow($control).DialogResult = $true } $true
    [void]$buttons.Children.Add($cancel)
    [void]$buttons.Children.Add($save)
    [void]$panel.Children.Add($buttons)
    return @{ Panel=$panel; Tiles=$tiles; Rain=$toggle }
}

function Show-Appearance {
    $w = New-SubWindow (T 'Оформление' 'Appearance') 430 405
    $view = New-AppearancePanel
    $w.Content = $view.Panel
    $w.SizeToContent = 'Height'
    $w.ResizeMode = 'NoResize'
    if ($w.ShowDialog() -eq $true) {
        foreach ($choice in $view.Tiles.Children) {
            if ($choice.IsChecked) { $script:themeName = $choice.Tag }
        }
        $script:rainEnabled = [bool]$view.Rain.IsChecked
        Set-Appearance
        Save-Pref
        Apply-Lang
    }
}

# WPF moves pre-rendered columns. No per-frame script callbacks or layout work.
function Update-DigitalRain {
    $animate = $script:terminal -and $script:rainEnabled -and $window.IsActive -and
        $ui.RainLayer.IsVisible -and $window.WindowState -ne 'Minimized'
    Set-RainMotion $ui.RainLayer $animate
}

function Set-RainMotion($canvas, [bool]$animate) {
    foreach ($column in $canvas.Children) {
        $transform = $column.RenderTransform
        if ($transform.HasAnimatedProperties -eq $animate) { continue }
        $motion = $null
        if ($animate) {
            $motion = New-Object Windows.Media.Animation.DoubleAnimation
            $motion.From = -$column.Tag.Period
            $motion.To = 0
            $motion.Duration = [Windows.Duration]::new([timespan]::FromSeconds($column.Tag.Seconds))
            $motion.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($motion,12)
        }
        $transform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty,$motion)
    }
}

function Initialize-RainLayer {
    $ui.TitleShade.Visibility = if ($script:terminal -and $script:rainEnabled) { 'Visible' } else { 'Collapsed' }
    $layer = $ui.RainLayer
    Set-RainMotion $layer $false
    $layer.Children.Clear()
    if (-not ($script:terminal -and $script:rainEnabled)) {
        $layer.Visibility = 'Collapsed'
        return
    }

    $random = [Random]::new(73)
    $alphabet = '01ABCDEF:+=[]/{}$#;<>?!^X9'
    $ink = Brush '#64E5C6'
    for ($i=0; $i -lt 56; $i++) {
        $count = $random.Next(8,15)
        $chars = for ($j=0; $j -lt $count; $j++) { $alphabet[$random.Next($alphabet.Length)] }
        $line = New-Object Windows.Controls.TextBlock
        $line.FontFamily = 'Consolas'
        $line.FontSize = 13
        $line.LineHeight = 14
        $line.LineStackingStrategy = 'BlockLineHeight'
        $line.TextAlignment = 'Center'
        $line.Text = $chars -join [Environment]::NewLine
        $line.Foreground = $ink
        $line.OpacityMask = [Windows.Media.LinearGradientBrush]::new([Windows.Media.Colors]::Transparent,[Windows.Media.Colors]::White,90.0)
        $size = [Windows.Size]::new(14,14*$count)
        $line.Measure($size)
        $line.Arrange([Windows.Rect]::new($size))
        $bitmap = [Windows.Media.Imaging.RenderTargetBitmap]::new(14,14*$count,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $bitmap.Render($line)
        $bitmap.Freeze()
        $period = 14 * ($count + $random.Next(3,8))
        $fill = [Windows.Media.ImageBrush]::new($bitmap)
        $fill.TileMode = 'Tile'
        $fill.ViewportUnits = 'Absolute'
        $fill.Viewport = [Windows.Rect]::new(0,-$random.Next($period),14,$period)
        $fill.Stretch = 'None'
        $fill.AlignmentY = 'Top'
        $fill.Freeze()
        $column = New-Object Windows.Shapes.Rectangle
        $column.Width = 14
        $column.Margin = Thick 0 0 0 (-$period)
        $column.Fill = $fill
        $column.Opacity = 0.55 + $random.NextDouble() * 0.45
        $column.RenderTransform = New-Object Windows.Media.TranslateTransform
        $column.Tag = @{ Period=[double]$period; Seconds=($period / $random.Next(36,80)) }
        [void]$layer.Children.Add($column)
    }
    $layer.Visibility = 'Visible'
    Update-DigitalRain
}

function New-ConsoleSummary($scan) {
    $panel = New-Card
    $panel.Padding = Thick 14 8 14 8
    $panel.Background = Brush '#161E2C'
    $panel.BorderBrush = Brush '#77DCC9'
    $grid = New-TwoColumns
    $left = New-Object Windows.Controls.DockPanel
    $art = $window.FindResource('TerminalArt').LoadContent()
    $art.Margin = Thick 0 0 14 0
    [void]$left.Children.Add($art)
    $info = New-Object Windows.Controls.StackPanel
    $info.VerticalAlignment = 'Center'
    $parts = $script:systemParts
    $prompt = New-Text '> system.info' 14 '#64E5C6' 'SemiBold'
    $prompt.Margin = Thick 0 0 0 6
    [void]$info.Children.Add($prompt)
    if ($parts.Count -eq 5) {
        $labels = 'CPU','GPU','RAM','OS '
        for ($i=0; $i -lt 4; $i++) {
            $line = New-Text ($labels[$i] + '  ') 13 '#A8B1C4'
            $value = [Windows.Documents.Run]::new($parts[$i+1])
            $value.Foreground = Brush '#E8EAF0'
            $line.Inlines.Add($value)
            $line.TextWrapping = 'NoWrap'
            $line.TextTrimming = 'CharacterEllipsis'
            $line.ToolTip = $parts[$i+1]
            [void]$info.Children.Add($line)
        }
    } else {
        [void]$info.Children.Add((New-Text $ui.SysLine.Text 13 '#E8EAF0'))
    }
    [void]$left.Children.Add($info)
    [void]$grid.Children.Add($left)

    $stats = New-Object Windows.Controls.StackPanel
    $stats.VerticalAlignment = 'Center'
    $stats.Margin = Thick 12 0 0 0
    $stamp = if ($scan.Time) { $scan.Time } else { '—' }
    $heading = New-Text ((T 'СОСТОЯНИЕ  //  ' 'PC STATUS  //  ') + $stamp) 13 '#64E5C6' 'SemiBold'
    $heading.Margin = Thick 0 0 0 6
    [void]$stats.Children.Add($heading)
    $gb = T ' ГБ' ' GB'
    $hz = if ($scan.Displays.Count) { ($scan.Displays.Hz -join '/') + (T ' Гц' ' Hz') } else { '—' }
    $values = @((Format-Reading $scan.Available $gb 1),(Format-Reading $scan.MaxCpu '%'),$hz,(Format-Reading $scan.FreeGB $gb 1))
    $titles = @((T 'Доступно ОЗУ' 'Free RAM'),(T 'Предел CPU' 'CPU limit'),(T 'Дисплей' 'Display'),(T 'Свободно' 'Disk free'))
    for ($i=0; $i -lt 4; $i++) {
        $row = New-TwoColumns
        $row.Width = 204
        [void]$row.Children.Add((New-Text $titles[$i] 13 '#A8B1C4'))
        $value = New-Text $values[$i] 13 '#E8EAF0' 'SemiBold'
        $value.MaxWidth = 105
        [Windows.Controls.Grid]::SetColumn($value,1)
        [void]$row.Children.Add($value)
        [void]$stats.Children.Add($row)
    }
    $divider = New-Object Windows.Controls.Border
    $divider.BorderThickness = Thick 1 0 0 0
    $divider.BorderBrush = Brush '#243044'
    $divider.Child = $stats
    [Windows.Controls.Grid]::SetColumn($divider,1)
    [void]$grid.Children.Add($divider)
    $panel.Child = $grid
    return $panel
}

function Update-ConsoleClock {
    $now = Get-Date
    $ui.Clock.Text = $now.ToString('HH:mm:ss')
    $ui.Calendar.Text = $now.ToString('dd.MM.yyyy')
    if ($script:terminal -and $window.IsActive -and $window.WindowState -ne 'Minimized') {
        $script:clockTimer.Start()
    } else { $script:clockTimer.Stop() }
}
