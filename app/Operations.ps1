# Local-only startup edits. Saved choices and portable plans never replay these IDs.
function Get-StartupId([string[]]$parts) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($parts -join [char]0)))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Get-AppStartupRows {
    foreach ($app in Get-StartupApps) {
        $id = Get-StartupId @('run',$app.Location,$app.Name,$app.Command)
        [pscustomobject]@{ Id=$id; Kind='run'; Label=$app.Name; Detail=($app.Location + '  /  ' + $app.Command); Enabled=$app.Enabled; Item=$app }
    }
}

# Only a direct launch of a known desktop app, at logon of this user, at limited rights.
function Test-LauncherTask($task,$sid) {
    if (-not $sid -or -not $task.Actions -or -not $task.Triggers -or $task.TaskPath -like '\Microsoft\*' -or $task.Settings.Hidden -or
        $task.Principal.RunLevel -ne 'Limited' -or $task.Principal.UserId -ne $sid -or
        $task.Principal.LogonType -ne 'Interactive' -or @($task.Actions).Count -ne 1 -or
        @($task.Triggers).Count -ne 1 -or $task.Triggers[0].CimClass.CimClassName -ne 'MSFT_TaskLogonTrigger') { return $false }
    $action = $task.Actions[0]
    return ($action.Execute -and $action.CimClass.CimClassName -eq 'MSFT_TaskExecAction' -and
        $action.Execute.Trim('"') -match '(?i)^[A-Z]:\\.+\\(steam|discord|telegram|epicgameslauncher|gog galaxy|galaxyclient|spotify|obs64|teams|ms-teams|overwolf|medal|ubisoftconnect)\.exe$' -and
        $action.Arguments -notmatch 'update|repair|install')
}

function Get-LauncherTasks {
    $sid = (Get-SessionUser).Sid
    foreach ($task in Get-ScheduledTask -ErrorAction Stop) {
        if (-not (Test-LauncherTask $task $sid)) { continue }
        [xml]$definition = Export-ScheduledTask -InputObject $task -ErrorAction Stop
        $flag = $definition.SelectSingleNode("/*[local-name()='Task']/*[local-name()='Settings']/*[local-name()='Enabled']")
        if ($flag) { [void]$flag.ParentNode.RemoveChild($flag) }
        # The enabled flag changes on disable. All other fields must still match at undo.
        $id = Get-StartupId @('task',$sid,$task.TaskPath,$task.TaskName,$definition.OuterXml)
        [pscustomobject]@{ Id=$id; Kind='task'; Label=$task.TaskName; Detail=($task.TaskPath + '  /  ' + $task.Actions[0].Execute); Enabled=($task.State -ne 'Disabled'); Item=$task }
    }
}

function Test-StartupBatch($changes) {
    if ($changes -isnot [array] -or $changes.Count -lt 1 -or $changes.Count -gt 256) { return $false }
    $seen = @{}
    foreach ($entry in $changes) {
        if ($entry.Id -isnot [string] -or $entry.Id -notmatch '^[a-f0-9]{64}$' -or $seen[$entry.Id] -or
            $entry.Kind -isnot [string] -or $entry.Kind -notin 'run','task' -or $entry.Enabled -isnot [bool] -or ($entry.Kind -eq 'task' -and $entry.Enabled)) { return $false }
        $seen[$entry.Id] = $true
    }
    return $true
}

function Invoke-StartupBatch($changes) {
    if (-not (Test-StartupBatch $changes) -or (Get-SessionUser).IsOther) {
        throw (T 'Для автозагрузки подтверди UAC своей учётной записью.' 'Use your own account for startup changes.')
    }
    $rows = @{}
    if ($changes.Kind -contains 'run') { foreach ($row in Get-AppStartupRows) { $rows[$row.Id] = $row } }
    if ($changes.Kind -contains 'task') { foreach ($row in Get-LauncherTasks) { $rows[$row.Id] = $row } }
    foreach ($change in $changes) {
        $row = $rows[$change.Id]
        if (-not $row -or $row.Kind -ne $change.Kind -or $row.Enabled -eq $change.Enabled) {
            throw (T 'Автозагрузка изменилась. Повтори проверку.' 'Startup entries changed. Review them again.')
        }
    }
    foreach ($change in $changes) {
        $row = $rows[$change.Id]
        if ($row.Kind -eq 'run') {
            Set-StartupApp $row.Item.Location $row.Item.Name $change.Enabled -Record
        } else {
            Add-UndoEntry @{ Type='logontask'; Key="logontask|$($row.Id)"; Id=$row.Id; Name=$row.Label }
            Disable-ScheduledTask -InputObject $row.Item -ErrorAction Stop | Out-Null
        }
        Info $row.Label
    }
    Ok (T 'Выбранные записи автозагрузки изменены.' 'Selected startup entries updated.')
}

function Restore-LauncherTask($id) {
    $match = @(Get-LauncherTasks | Where-Object Id -eq $id)
    if ($match.Count -ne 1) { throw (T 'Задание изменено или недоступно.' 'Task changed or unavailable.') }
    if (-not $match[0].Enabled) { Enable-ScheduledTask -InputObject $match[0].Item -ErrorAction Stop | Out-Null }
}

function Set-OptionalManual([string]$name) {
    if ($name -notin 'Fax','MapsBroker','WMPNetworkSvc') { throw 'Unsupported service' }
    $svc = Get-Service -Name $name -ErrorAction Stop
    if ($svc.StartType -eq 'Manual') { Info (T 'Уже вручную.' 'Already manual.'); return }
    if ($svc.StartType -ne 'Automatic' -or $svc.DependentServices.Count) {
        throw (T 'Не автоматическая служба или найдены зависимости.' 'Not automatic or has dependent services.')
    }
    $delay = Get-RegValue "HKLM:\SYSTEM\CurrentControlSet\Services\$name" 'DelayedAutoStart'
    Add-UndoEntry @{ Type='svcmode'; Key="svcmode|$name"; Name=$name; Delayed=($delay -eq 1) }
    Set-Service -Name $name -StartupType Manual -ErrorAction Stop
    if ((Get-Service -Name $name -ErrorAction Stop).StartType -ne 'Manual') { throw 'Startup type did not change' }
    Ok (T 'Запуск вручную. Работающая служба не остановлена.' 'Manual startup. A running service is left running.')
}
function Restore-OptionalMode($entry) {
    if ($entry.Name -notin 'Fax','MapsBroker','WMPNetworkSvc') { throw 'Unsupported service' }
    $mode = (Get-Service -Name $entry.Name -ErrorAction Stop).StartType
    if ($mode -notin 'Automatic','Manual') { throw (T 'Режим службы изменён вручную.' 'Service configuration changed externally.') }
    Set-AutomaticMode $entry.Name $entry.Delayed
}

function Set-AutomaticMode($serviceName,$delayed) {
    $start = if ($delayed) { 'delayed-auto' } else { 'auto' }
    & "$env:SystemRoot\System32\sc.exe" config $serviceName 'start=' $start | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "sc.exe $LASTEXITCODE" }
}

Add-Opt StartupBatch system $false 'Выбранные записи автозагрузки' 'Selected startup entries' 'Выбор действует один раз. Проверь список в плане.' 'One-time selection. Review entries in the plan.' -Optional -Requires startupbatch -Apply { Invoke-StartupBatch $script:startupChanges } -Test { $false }
$modeRu = 'Только если не используешь функцию. Служба сможет запускаться по запросу. Существующие зависимости блокируют изменение.'
$modeEn = 'Only if unused. The service can still start on demand. Dependent services block this change.'
Add-Opt ManualFax system $false 'Запуск факса вручную' 'Start fax on demand' $modeRu $modeEn -Optional -Requires faxsvc -Apply { Set-OptionalManual Fax } -Test { (Get-Service Fax -ErrorAction Ignore).StartType -eq 'Manual' }
Add-Opt ManualMapsBroker system $false 'Загруженные карты по запросу' 'Offline maps on demand' $modeRu $modeEn -Optional -Requires mapsvc -Apply { Set-OptionalManual MapsBroker } -Test { (Get-Service MapsBroker -ErrorAction Ignore).StartType -eq 'Manual' }
Add-Opt ManualWMPNetworkSvc system $false 'Общий доступ к медиатеке по запросу' 'Media sharing on demand' $modeRu $modeEn -Optional -Requires mediasvc -Apply { Set-OptionalManual WMPNetworkSvc } -Test { (Get-Service WMPNetworkSvc -ErrorAction Ignore).StartType -eq 'Manual' }

function Get-StartupReview {
    $rows = @(Get-AppStartupRows)
    $note = ''
    try { $rows += @(Get-LauncherTasks) } catch { $note = T 'Планировщик недоступен.' 'Task Scheduler unavailable.' }
    $services = foreach ($name in 'Fax','MapsBroker','WMPNetworkSvc') {
        $svc = Get-Service -Name $name -ErrorAction Ignore
        if (-not $svc) { continue }
        $usedBy = @($svc.DependentServices | ForEach-Object Name)
        [pscustomobject]@{ Name=$name; Mode=[string]$svc.StartType; Clients=($usedBy -join ', '); Eligible=($svc.StartType -eq 'Automatic' -and -not $usedBy.Count) }
    }
    [pscustomobject]@{ Rows=$rows; Services=@($services); Note=$note }
}
