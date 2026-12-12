# ==================================================================
#  ОТКАТ ПО ПУНКТАМ — возвращает значения, которые были до настройки.
#  Берёт их из журнала (%ProgramData%\OptimizerPC\undo.json).
#  -Items "A,B" — только эти пункты; без параметра — всё из журнала.
#  Не откатываются: драйверы и программы (их удаляют обычным способом),
#  шифрование диска (включается вручную). Удалённые приложения Store
#  ставятся заново по ссылкам, которые откроются в конце.
# ==================================================================

param([string]$Lang = '', [string]$OnlyRun = '', [string]$Items = '', [string]$RunDir = '', [int]$GuiPid = 0)

if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Engine.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')

if (-not (Test-IsAdmin)) { Restart-Elevated $PSCommandPath $PSBoundParameters -Hidden:([bool]$RunDir); exit }

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — откат' 'PC Optimizer - undo')
$script:OptRunDir = $RunDir
$script:OptGuiPid = $GuiPid
$ReportDir = Get-ReportDir -Create
$script:Abort = $false
$manualNotes = New-Object System.Collections.ArrayList

$changeLock = $null
try {
try {
    $changeLock = Enter-ChangeLock
    Open-Journal
    $wanted = @($Items -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($PSBoundParameters.ContainsKey('Items') -and -not $wanted.Count) {
        throw (T 'Нет выбранных пунктов отката.' 'No undo items selected.')
    }
    if ($PSBoundParameters.ContainsKey('OnlyRun') -and ($OnlyRun -notmatch '^[0-9a-f]{32}$' -or -not ($script:Journal | Where-Object RunId -eq $OnlyRun))) {
        throw (T 'Нет записей этого запуска.' 'No entries for this run.')
    }

    # Check every selected key, including those shared by a bundle and a standalone option.
    $seen = @{}
    $selected = foreach ($entry in $script:Journal) {
        if ((-not $OnlyRun -or $entry.RunId -eq $OnlyRun) -and (-not $wanted.Count -or $entry.Opt -in $wanted)) {
            if ($entry.Key) { $seen[$entry.Key] = $true }
            $entry
        } elseif ($entry.Key -and $seen[$entry.Key]) {
            throw (T 'Сначала отмени более поздние изменения тех же параметров.' 'Undo newer changes to the same settings first.')
        }
    }
}
catch {
    Fail $_.Exception.Message
    Send-Event 'done' @{ aborted = $true; problems = 1; restart = $false; dir = $ReportDir }
    return
}
# Preserve the order of writes across runs. A, B, A must be undone as A, B, A.
$opts = New-Object System.Collections.ArrayList
$groups = @{}
$failedKeys = @{}
foreach ($entry in @($selected | Where-Object { $_ })) {
    $id = "$($entry.RunId)|$($entry.Opt)"
    if (-not $groups.ContainsKey($id)) {
        $groups[$id] = New-Object System.Collections.ArrayList
        [void]$opts.Add($id)
    }
    [void]$groups[$id].Add($entry)
}
$opts.Reverse()
Send-Event 'start' @{ n = $opts.Count; text = (T 'Откат настройки' 'Undoing setup') }
if (-not $opts.Count) {
    Info (T 'Откатывать нечего: журнал пуст.' 'Nothing to undo: the journal is empty.')
}

$i = 0
$undone = New-Object System.Collections.ArrayList
foreach ($id in $opts) {
    $entries = $groups[$id].ToArray()
    $name = $entries[0].Opt
    $runId = [string]$entries[0].RunId
    $i++
    $o = $Options | Where-Object Name -eq $name | Select-Object -First 1
    $title = if ($o) { Get-OptTitle $o } else { $name }
    Start-Step $name $title $i $opts.Count
    if ($entries | Where-Object { $_.Key -and $failedKeys[$_.Key] }) {
        foreach ($entry in $entries) { if ($entry.Key) { $failedKeys[$entry.Key] = $true } }
        Fail (T 'Сначала повтори неудавшийся откат более позднего изменения.' 'Retry the failed newer undo first.')
        continue
    }
    $beforeNotes = $manualNotes.Count
    [array]::Reverse($entries)
    foreach ($e in $entries) {
        try {
            foreach ($note in @(Undo-Entry $e | Where-Object { $_ -is [string] })) { [void]$manualNotes.Add($note); Warn $note }
        } catch { Write-Error -Message $_.Exception.Message -ErrorAction SilentlyContinue }
    }
    if ($Error.Count) {
        foreach ($entry in $entries) { if ($entry.Key) { $failedKeys[$entry.Key] = $true } }
        Fail ((T 'Не удалось вернуть все значения. Повтори откат этого пункта. ' 'Some values could not be restored. Retry this item. ') + ((Get-NewErrors) -join ', '))
        continue
    }
    $needsManual = $manualNotes.Count -gt $beforeNotes -or $entries.Type -contains 'appx'
    if (-not $needsManual) { Ok (T 'Возвращено как было' 'Restored') }
    Remove-JournalOpt $name $runId $needsManual -ExactRun
    try { Save-Journal } catch {
        Fail ((T 'Не удалось сохранить журнал отката. Работа остановлена. ' 'Could not save undo journal. Stopping. ') + $_.Exception.Message)
        $script:Abort = $true
        break
    }
    if ($undone -notcontains $name) { [void]$undone.Add($name) }
}

# ------------------------------------------------------------------
#  После отката
# ------------------------------------------------------------------
if ($undone.Count) {
    Start-Step '' (T 'Завершение' 'Finishing') ($opts.Count) ($opts.Count)
    foreach ($nic in $script:RestartNics.Keys) { Restart-NetAdapter -Name $nic }
    if ($undone -contains 'MeteredConnection') { Restart-Service DusmSvc -Force }
    if (Test-ExplorerRestart $undone) {
        $sid = (Get-Process -Id $PID).SessionId
        Get-Process -Name explorer -ErrorAction Ignore | Where-Object { $_.SessionId -eq $sid } | Stop-Process -Force
    }

    # Удалённые приложения: страница со ссылками на Microsoft Store
    if ($script:AppsToReinstall.Count) {
        $html = Join-Path $ReportDir (T 'Вернуть приложения.html' 'Reinstall apps.html')
        $rows = ($script:AppsToReinstall | ForEach-Object {
            "<li><a href=`"ms-windows-store://pdp/?PFN=$([uri]::EscapeDataString($_.Family))`">$([System.Net.WebUtility]::HtmlEncode($_.Title))</a></li>"
        }) -join "`n"
        $page = "<!doctype html><meta charset=`"utf-8`"><title>OptimizerPC</title><body style=`"font:16px Segoe UI;background:#0E1015;color:#E8EAF0;padding:24px`"><h2>$(T 'Вернуть приложения' 'Reinstall apps')</h2><p>$(T 'Нажми на приложение — откроется его страница в Microsoft Store, там кнопка «Установить».' 'Click an app to open its Microsoft Store page, then press Install.')</p><ul style=`"line-height:2`">$rows</ul></body>"
        [IO.File]::WriteAllText($html, $page, (New-Object System.Text.UTF8Encoding($false)))
        [void]$manualNotes.Add((T 'Установи нужные приложения Store по ссылкам из файла ' 'Reinstall the Store apps you need using the links in ') + $html)
        Open-AsUser $html
        Info ((T 'Список приложений для установки открыт: {0}' 'App list to reinstall opened: {0}') -f $html)
    }
    Ok (T 'Откат завершён' 'Undo completed')

    # Отмечаем в списке применённого, что этих пунктов больше нет
    $applied = Read-JsonFile $OptAppliedFile
    if ($applied -and $applied.Toggles) {
        foreach ($n in $undone) { if ($applied.Toggles.PSObject.Properties[$n]) { $applied.Toggles.$n = [bool]($script:Journal | Where-Object Opt -eq $n) } }
        Write-JsonFile $OptAppliedFile $applied
    }
}

$report = Join-Path $ReportDir (T 'Итог отката.txt' 'Undo summary.txt')
$lines = @("OptimizerPC $OptVersion — $(Get-Date -Format 'yyyy-MM-dd HH:mm')", '')
$lines += (T 'Откачено:' 'Undone:')
$lines += @($undone | ForEach-Object { $n = $_; $o = $Options | Where-Object Name -eq $n | Select-Object -First 1; '- ' + $(if ($o) { Get-OptTitle $o } else { $n }) })
if ($script:Problems.Count) {
    $lines += ''; $lines += (T 'С ошибками:' 'With errors:')
    foreach ($k in $script:Problems.Keys) { foreach ($m in $script:Problems[$k]) { $lines += "- $k`: $m" } }
}
if ($manualNotes.Count) { $lines += ''; $lines += (T 'Сделай вручную:' 'Do by hand:'); $lines += @($manualNotes | ForEach-Object { "- $_" }) }
$lines += ''; $lines += (T 'Драйверы и программы не откатываются — их удаляют как обычно (Параметры -> Приложения).' 'Drivers and programs are not undone; remove them as usual (Settings -> Apps).')
Set-Content -Path $report -Value $lines -Encoding UTF8

Send-Event 'done' @{ aborted = $script:Abort; problems = $script:Problems.Count; manual = @($manualNotes); report = $report; dir = $ReportDir; restart = [bool]$undone.Count }

if (-not $script:OptRunDir) {
    Write-Host "`n$(T 'Готово. Чтобы всё вернулось полностью, перезагрузи компьютер.' 'Done. Restart the PC for everything to take effect.')" -ForegroundColor Green
    Read-Host (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close')
}
} finally { if ($changeLock) { $changeLock.Dispose() } }
