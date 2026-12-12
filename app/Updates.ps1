function Get-ReleaseAsset($release,[string]$version) {
    if ($release.prerelease -or $release.draft -or $release.tag_name -notmatch '^v\d+\.\d+\.\d+$') { return }
    $tag = $release.tag_name
    # The final release of the same version supersedes a release candidate.
    if ($version -notmatch '^(\d+\.\d+\.\d+)(-rc\.\d+)?$') { return }
    $baseVersion = [version]$Matches[1]
    $candidate = [bool]$Matches[2]
    $published = [version]$tag.Substring(1)
    if ($published -lt $baseVersion -or ($published -eq $baseVersion -and -not $candidate)) { return }
    $expected = "https://github.com/ma1teno/OptimizerPC/releases/download/$tag/OptimizerPC.exe"
    $asset = @($release.assets | Where-Object { $_.name -ceq 'OptimizerPC.exe' -and $_.browser_download_url -ceq $expected })
    if ($asset.Count -ne 1 -or $asset[0].digest -notmatch '^sha256:[a-f0-9]{64}$') { return }
    [pscustomobject]@{ Tag=$tag; Url=$expected; Hash=$asset[0].digest.Substring(7); Size=[long]$asset[0].size }
}

function Save-ReleaseAsset($asset) {
    $dir = Join-Path $env:LOCALAPPDATA 'OptimizerPC\Updates'
    [void][IO.Directory]::CreateDirectory($dir)
    $dest = Join-Path $dir ("OptimizerPC-$($asset.Tag).exe")
    if ([IO.File]::Exists($dest) -and (Get-FileHash -LiteralPath $dest).Hash -eq $asset.Hash) { return $dest }
    $temp = Join-Path $dir ("$([guid]::NewGuid()).download")
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $asset.Url -OutFile $temp -TimeoutSec 60 -ErrorAction Stop
        if ((Get-Item -LiteralPath $temp).Length -ne $asset.Size -or (Get-FileHash -LiteralPath $temp).Hash -ne $asset.Hash) { throw 'SHA-256' }
        Move-Item -LiteralPath $temp -Destination $dest -Force -ErrorAction Stop
        return $dest
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Start-UpdateCheck([switch]$Download) {
    if ($script:checkingUpdate) { return }
    $script:checkingUpdate = $true
    $script:updateNote = T 'Проверяю GitHub…' 'Checking GitHub…'
    Start-Background {
        param($root,$lang,$arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Updates.ps1')
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$OptRepo/releases/latest" -Headers @{ 'User-Agent'='OptimizerPC' } -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
            $asset = Get-ReleaseAsset $release $OptVersion
            $path = if ($arg -and $asset) { Save-ReleaseAsset $asset }
            [pscustomobject]@{ Asset=$asset; Path=$path; Valid=$true }
        } catch { [pscustomobject]@{ Valid=$false; Message=$_.Exception.Message } }
    } {
        param($res)
        $script:checkingUpdate = $false
        $result = $res | Select-Object -Last 1
        $script:asset = $result.Asset
        $script:newFile = $result.Path
        $ui.BtnUpdate.Visibility = 'Collapsed'
        if (-not $result.Valid) { $script:updateNote = (T 'Ошибка проверки обновления. ' 'Update check failed. ') + $result.Message }
        elseif (-not $result.Asset) { $script:updateNote = T 'Новых выпусков с проверяемым EXE не найдено.' 'No newer releases with a verifiable EXE found.' }
        else {
            $ui.BtnUpdate.Visibility = 'Visible'
            $ui.BtnUpdate.Content = if ($result.Path) { (T 'Открыть папку · ' 'Show file · ') + $result.Asset.Tag } else { (T 'Скачать · ' 'Download · ') + $result.Asset.Tag }
            $script:updateNote = if ($result.Path) { (T 'Проверено по SHA-256. Закрой текущую версию перед запуском файла ' 'SHA-256 verified. Close this version before opening ') + $result.Path } else { (T 'Доступно обновление · ' 'Update available · ') + $result.Asset.Tag }
        }
        if (Test-Page 'history') { Show-History }
    } ([bool]($Download -or $script:autoFetch))
}

function Show-History {
    if ($script:resultId) { Show-RunResults; return }
    $ui.List.Children.Clear()
    $ui.CatTitle.Text = T 'История изменений' 'Change history'
    Add-Actions @(
        (New-OverviewButton (T 'Откат по пунктам' 'Undo by item') { Show-Undo })
        (New-OverviewButton (T 'Проверить результат' 'Verify settings') $ToolVerify)
        (New-OverviewButton (T 'Отчёты' 'Reports') $ToolReports)
    )
    Add-Line (T 'Откат запуска восстанавливает записанные значения. Если параметр менялся повторно, сначала отмени более поздний запуск. Установки, очистка и ручные действия в Windows сюда не входят.' 'Run undo restores journalled values. Undo overlapping changes newest first. Installs, cleanup and manual changes in Windows are excluded.')
    [void]$ui.List.Children.Add((New-GroupHeader (T 'Обновление приложения' 'App updates')))
    $check = New-Object Windows.Controls.CheckBox
    $check.Content = T 'Загружать новые версии автоматически при запуске' 'Download new versions automatically on startup'
    $check.Foreground = Brush '#DFE8FA'; $check.IsChecked = $script:autoFetch
    $check.Margin = Thick 0 0 0 10
    $check.Add_Click({ param($control) $script:autoFetch = [bool]$control.IsChecked; Save-Pref; if ($script:autoFetch) { Start-UpdateCheck } })
    [void]$ui.List.Children.Add($check)
    if (-not $script:autoFetch -and -not $script:updateNote) {
        Add-Line (T 'Без автозагрузки проверка GitHub запускается только по кнопке.' 'With automatic downloads off, GitHub is checked only on request.')
    }
    Add-Line $script:updateNote
    Add-Actions @((New-OverviewButton (T 'Проверить' 'Check now') { Start-UpdateCheck; Show-History }),(New-OverviewButton 'GitHub Releases' { Start-Process 'https://github.com/ma1teno/OptimizerPC/releases' }))
    $j = Read-JsonFile $OptJournalFile
    if (-not $j.History.Count) { Add-Line (T 'История запусков появится после настройки в версии 2.0. Для прежних записей доступен откат по пунктам.' 'Run history begins with 2.0. Older entries remain available in Undo by item.') }
    foreach ($record in $j.History) {
        if ($record.Id -notmatch '^[a-f0-9]{32}$') { continue }
        $active = @($j.Entries | Where-Object RunId -eq $record.Id | ForEach-Object Opt | Sort-Object -Unique)
        $status = switch ($record.Status) {
            'done' { T 'Завершено' 'Completed' }
            'partial' { T 'Есть замечания' 'Partial' }
            'stopped' { T 'Остановлено' 'Stopped' }
            default { T 'Запущено или прервано' 'Started or interrupted' }
        }
        [void]$ui.List.Children.Add((New-GroupHeader ("$($record.Time -replace 'T',' ')   /   $status   /   v$($record.Version)")))
        $names = @($Options | Where-Object { $record.Options -contains $_.Name } | ForEach-Object { Get-OptTitle $_ })
        Add-Line ((T 'План · ' 'Plan · ') + ($names -join ', '))
        $details = New-OverviewButton (T 'Результаты' 'Results') { param($control) Open-RunResults $control.Tag }
        $details.Tag = $record.Id
        if ($active.Count) {
            $undo = New-OverviewButton ((T 'Откатить запуск · ' 'Undo run · ') + $active.Count) {
                param($control)
                $key = $control.Tag.Id
                if ($key -notmatch '^[a-f0-9]{32}$') { return }
                $msg = (T 'Восстановить записанные значения этого запуска?' 'Restore recorded values from this run?') + [Environment]::NewLine + $control.Tag.Text
                if ([Windows.MessageBox]::Show($window,$msg,'OptimizerPC','YesNo','Question') -eq 'Yes') {
                    Start-Run 'Undo-Setup.ps1' "-OnlyRun $key" (T 'Откат запуска' 'Undo run')
                }
            }
            $undo.Tag = @{ Id=$record.Id; Text=(($Options | Where-Object { $active -contains $_.Name } | ForEach-Object { Get-OptTitle $_ }) -join ', ') }
            Add-Actions @($details,$undo)
        } else { Add-Actions @($details); Add-Line (T 'Нет оставшихся записей для отката.' 'No remaining undo entries.') }
    }
}
