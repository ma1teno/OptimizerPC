# Review a single run without elevation. Do not replay saved commands or package IDs.
function Open-RunResults([string]$id) {
    if ($id -notmatch '^[a-f0-9]{32}$') { return }
    $script:resultId = $id
    Show-History
    $ui.Scroll.ScrollToTop()
}

function New-RetryReview($names) {
    # Give the existing card renderer a local selection. Cancel leaves the live plan intact.
    $state = @{}
    foreach ($key in Get-RetrySettings) {
        if ($key -in $names -and -not $problem[$key]) { $state[$key] = $true }
    }
    if (-not $state.Count) { return }
    $state.CreateRestorePoint = -not $problem.CreateRestorePoint
    New-PlanReview -Retry
}

function Show-RetryReview($names) {
    $review = New-RetryReview $names
    if (-not $review) { return }
    $w = New-SubWindow (T 'Повторная настройка' 'Retry settings') 700 660
    $w.Content = $review.Grid
    if ($w.ShowDialog() -eq $true) {
        $picked = @($review.Checks | Where-Object IsChecked | ForEach-Object Tag)
        Set-QuickSelection $picked
    }
}

function Show-RunResults {
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'Результаты настройки' 'Setup results'
    $ui.ShellPath.Text = 'OPTIMIZERPC  //  ~/history/results'
    $back = New-OverviewButton (T '‹ Все запуски' '‹ All runs') {
        $script:resultId = $null
        Show-Current
        $ui.Scroll.ScrollToTop()
    }
    $record = (Read-JsonFile $OptJournalFile).History | Where-Object Id -eq $script:resultId | Select-Object -First 1
    if (-not $record) {
        Add-Actions @($back)
        Add-Line (T 'Запись недоступна. Проверь текстовый отчёт.' 'Run unavailable. Check the text report.')
        return
    }
    $refresh = New-OverviewButton (T 'Проверить заново' 'Check again') { Start-StateCheck; Show-History }
    $refresh.IsEnabled = -not $script:checkingState
    Add-Actions @($back,$refresh,(New-OverviewButton (T 'Отчёты' 'Reports') $ToolReports))
    $stamp = [string]$record.Time -replace 'T',' '
    if ($script:checkingState) {
        Add-Line (T 'Читаю текущие настройки Windows…' 'Reading current Windows settings…')
        return
    }
    $values = @{}
    if ($script:lastCheck) {
        $values = $script:observed
        Add-Line ((T 'Запуск {0}   /   Проверка {1}' 'Run {0}   /   Checked {1}') -f $stamp,$script:lastCheck)
    } else {
        Add-Line ("$stamp   /   " + (T 'Проверка недоступна. Показаны записи журнала.' 'Scan unavailable. Showing recorded outcomes.')) '#F2C14E'
    }
    $items = @(Get-RunResults $record $values $problem)
    $groups = [ordered]@{
        match = T 'Совпадают' 'Matching'
        different = T 'Отличаются' 'Different'
        attention = T 'Внимание' 'Attention'
        record = T 'По журналу' 'Recorded'
    }
    $totals = @(foreach ($key in $groups.Keys) { @($items | Where-Object Group -eq $key).Count })
    Add-MetricStrip @($groups.Values) $totals
    $retry = @($items | Where-Object Retry | ForEach-Object Name)
    if ($retry.Count) {
        $button = New-OverviewButton ((T 'План повтора · ' 'Review retry · ') + $retry.Count) { param($control) Show-RetryReview $control.Tag } $true
        $button.Tag = $retry
        Add-Actions @($button)
    }
    Add-Line (T 'Сравнение учитывает текущие значения и приложения Store в твоём профиле. После перезагрузки проверь ещё раз. «По журналу» показывает только итог шага.' 'Checks use current settings and Store apps in your account. Check again after restarting. Recorded items show only the step outcome.')
    foreach ($key in 'attention','different','match','record') {
        $rows = @($items | Where-Object Group -eq $key)
        if (-not $rows.Count) { continue }
        [void]$ui.List.Children.Add((New-GroupHeader ($groups[$key] + '  /  ' + $rows.Count)))
        $color = switch ($key) {
            'match' { '#64E5C6' }
            'record' { '#ACBED2' }
            default { '#F2C14E' }
        }
        foreach ($item in $rows) {
            $grid = New-TwoColumns
            $grid.Margin = Thick 4 3 4 6
            $title = New-Text $item.Title 14 '#E8EAF0'
            $title.Margin = Thick 0 0 10 0
            $label = New-Text $item.Label 13 $color 'SemiBold'
            [Windows.Controls.Grid]::SetColumn($label,1)
            [void]$grid.Children.Add($title)
            [void]$grid.Children.Add($label)
            [void]$ui.List.Children.Add($grid)
        }
    }
}
