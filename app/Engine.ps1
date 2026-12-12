# ==================================================================
#  ДВИЖОК: ход работы, вопросы, журнал отката.
#  Подключается в Setup-Windows.ps1 и Undo-Setup.ps1 после Common.ps1.
#
#  Всё, что меняется через функции отсюда (Set-Reg, Set-PowerIndex,
#  Set-NicProp и т.д.), записывается в журнал вместе со старым значением.
#  По журналу работает откат по отдельным пунктам.
# ==================================================================

# С префиксом Opt: у скриптов есть параметры -RunDir/-GuiPid, а регистр в именах переменных не различается
$script:OptRunDir = ''      # папка обмена с окном приложения; пусто — обычная консоль
$script:OptGuiPid = 0
$script:CurOpt    = $null   # пункт, к которому относятся изменения (для журнала)
$script:StepTitle = ''
$script:Problems  = [ordered]@{}   # шаг -> что не получилось
$script:Utf8      = New-Object System.Text.UTF8Encoding($false)
$script:RestartNics     = @{}                                     # откат: какие сетевые карты перезапустить
$script:AppsToReinstall = New-Object System.Collections.ArrayList # откат: удалённые приложения Store

# ------------------------------------------------------------------
#  Вывод: в консоль и (если запущено из окна) в файл хода работы
# ------------------------------------------------------------------
function Send-Event([string]$type, [hashtable]$data = @{}) {
    if (-not $script:OptRunDir) { return }
    $data['t'] = $type
    try { [IO.File]::AppendAllText((Join-Path $script:OptRunDir 'progress.jsonl'), (ConvertTo-Json $data -Compress -Depth 4) + "`n", $script:Utf8) }
    catch { Skip-LastError }
}

function Start-Step([string]$opt, [string]$title, [int]$i, [int]$n) {
    $Error.Clear()
    $script:CurOpt = $opt; $script:StepTitle = $title
    Write-Host "`n>> $title" -ForegroundColor Cyan
    Send-Event 'step' @{ i = $i; n = $n; text = $title }
}

function Add-Problem([string]$text) {
    $key = if ($script:StepTitle) { $script:StepTitle } else { '-' }
    if (-not $script:Problems.Contains($key)) { $script:Problems[$key] = New-Object System.Collections.ArrayList }
    [void]$script:Problems[$key].Add($text)
}

# Ошибки, накопившиеся с начала шага (или с прошлого Ok)
function Get-NewErrors {
    $msgs = @($Error | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -Unique -First 2)
    $Error.Clear()
    return $msgs
}

# [OK] — только если с прошлого сообщения не было ошибок; иначе честно пишем, что не получилось
function Ok([string]$text) {
    $errs = Get-NewErrors
    if ($errs) {
        $msg = "$text — " + (T 'не всё применилось: ' 'not everything applied: ') + ($errs -join '; ')
        Write-Host "   [!] $msg" -ForegroundColor Yellow
        Add-Problem $msg
        Send-Event 'fail' @{ text = $msg }
    } else {
        Write-Host "   [OK] $text" -ForegroundColor Green
        Send-Event 'ok' @{ text = $text }
    }
}
function Warn([string]$text) { Write-Host "   [!] $text" -ForegroundColor Yellow; Send-Event 'warn' @{ text = $text } }
function Fail([string]$text) { $null = Get-NewErrors; Write-Host "   [X] $text" -ForegroundColor Red; Add-Problem $text; Send-Event 'fail' @{ text = $text } }
function Info([string]$text) { Write-Host "   $text"; Send-Event 'info' @{ text = $text } }
function Send-Progress([string]$text, [int]$pct) { Send-Event 'progress' @{ text = $text; pct = $pct } }

# Вопрос да/нет: в окне приложения (если запущено из него) или в консоли
function Ask([string]$text) {
    if ($script:OptRunDir) {
        $id = [guid]::NewGuid().ToString('N')
        Send-Event 'ask' @{ id = $id; text = $text }
        $ans = Join-Path $script:OptRunDir "answer-$id.txt"
        while ($true) {
            if (Test-Path -LiteralPath $ans) { return ((Get-Content -LiteralPath $ans -Raw) -match 'yes') }
            # Окно закрыли — отвечаем «нет»
            if ($script:OptGuiPid -and -not (Get-Process -Id $script:OptGuiPid -ErrorAction Ignore)) { return $false }
            Start-Sleep -Milliseconds 300
        }
    }
    $r = Read-Host ("   $text (Y/N)")
    return ($r -match '^[YyДд]')
}

# ------------------------------------------------------------------
#  Журнал отката
# ------------------------------------------------------------------
$script:Journal     = New-Object System.Collections.ArrayList
$script:JournalKeys = @{}
$script:PersistBeforeChange = $false
$script:JournalFailed = $false
$script:History = @()
$script:RunKey = ''
$script:RunKeys = @{}

function Enter-ChangeLock {
    [void][IO.Directory]::CreateDirectory((Split-Path $OptJournalFile))
    try { return [IO.File]::Open("$OptJournalFile.lock",'OpenOrCreate','ReadWrite','None') }
    catch { throw (T 'Журнал занят. Дождись завершения другого запуска.' 'Journal busy. Wait for the other run to finish.') }
}

function New-ChangeRun($names) {
    $script:RunKey = [guid]::NewGuid().ToString('N')
    $script:RunKeys = @{}
    $results = [ordered]@{}
    foreach ($name in $names) { $results[$name] = 'pending' }
    $record = [pscustomobject]@{
        Results = [pscustomobject]$results
        Id = $script:RunKey; Time = (Get-Date -Format 's'); Version = $OptVersion
        Options = @($names); Status = 'started'; Problems = 0
    }
    $script:History = @($record) + @($script:History | Select-Object -First 99)
}

function Open-Journal {
    $savedJournal = $null
    if ([IO.File]::Exists($OptJournalFile)) {
        $savedJournal = Read-JsonFile $OptJournalFile
        if ($null -eq $savedJournal -or $savedJournal.Version -ne 1 -or $savedJournal.Entries -isnot [array] -or
            @($savedJournal.Entries | Where-Object { -not $_.Opt -or -not $_.Type }).Count) {
            throw (T 'Журнал отката повреждён. Файл сохранён без изменений.' 'Invalid undo journal. The file has been left intact.')
        }
    }
    $script:History = @($savedJournal.History | Where-Object { $_.Id -match '^[0-9a-f]{32}$' })
    $script:Journal.Clear(); $script:JournalKeys.Clear()
    foreach ($e in (Read-UndoJournal $savedJournal)) {
        [void]$script:Journal.Add($e)
        if ($e.Key) { $script:JournalKeys[$e.Key] = $true }
    }
}
function Save-Journal {
    $tempJournal = "$OptJournalFile.$([guid]::NewGuid()).tmp"
    try {
        Write-JsonFile $tempJournal ([ordered]@{ Version = 1; Entries = @($script:Journal); History = $script:History }) 8
        if ([IO.File]::Exists($OptJournalFile)) {
            [IO.File]::Replace($tempJournal, $OptJournalFile, "$OptJournalFile.bak")
        } else { [IO.File]::Move($tempJournal, $OptJournalFile) }
    } finally { if ([IO.File]::Exists($tempJournal)) { [IO.File]::Delete($tempJournal) } }
}

# Запись в журнал. Для обратимых значений сохраняем снимок перед каждым запуском.
function Add-UndoEntry([hashtable]$e) {
    if (-not $script:CurOpt) { return }
    if ($script:JournalFailed) { throw (T 'Запись журнала остановлена' 'Journal writes stopped') }
    if ($e.Key) {
        $e.Key = $e.Key.ToLower()
        # Keep one pre-change value per run for reversible settings.
        if ($script:RunKey -and $e.Type -in 'reg','power','scheme','pagefile','dns','nic','nicpm','svc','svcmode','logontask','appx','file') {
            if ($script:RunKeys.ContainsKey($e.Key)) { return }
            $script:RunKeys[$e.Key] = $true
        } elseif ($script:JournalKeys.ContainsKey($e.Key)) { return }
        $script:JournalKeys[$e.Key] = $true
    }
    if ($script:RunKey) { $e['RunId'] = $script:RunKey }
    $e['Opt'] = $script:CurOpt
    $e['Time'] = (Get-Date -Format s)
    [void]$script:Journal.Add([pscustomobject]$e)
    if ($script:PersistBeforeChange) {
        try { Save-Journal }
        catch {
            $script:JournalFailed = $true
            $script:Journal.RemoveAt($script:Journal.Count - 1)
            if ($e.Key) { $script:JournalKeys.Remove($e.Key) }
            throw
        }
    }
}

function Remove-JournalOpt([string]$opt, [string]$onlyRun = '', [bool]$manual = $false, [switch]$ExactRun) {
    foreach ($e in @($script:Journal | Where-Object { $_.Opt -eq $opt })) {
        if (($onlyRun -or $ExactRun) -and [string]$e.RunId -ne $onlyRun) { continue }
        $record = $script:History | Where-Object Id -eq $e.RunId | Select-Object -First 1
        if ($record.Results -and $record.Results.PSObject.Properties[$opt]) {
            $record.Results.$opt = if ($manual -or $e.Type -eq 'appx') { 'manualUndo' } else { 'undone' }
        }
        $script:Journal.Remove($e)
        if ($e.Key) { $script:JournalKeys.Remove($e.Key) }
    }
}

# ------------------------------------------------------------------
#  Реестр с запоминанием старого значения
# ------------------------------------------------------------------
function ConvertTo-RegData($value, [string]$kind) {
    switch ($kind) {
        'DWord'       { $v = [int64]$value; if ($v -gt [int32]::MaxValue) { $v -= 4294967296 }; return [int32]$v }
        'QWord'       { return [int64]$value }
        'Binary'      { if ($value -is [string]) { return , [Convert]::FromBase64String($value) }; return , [byte[]]@($value) }
        'MultiString' { return , [string[]]@($value) }
        default       { return [string]$value }
    }
}

# Первый несуществующий раздел на пути — при откате его можно удалить, если он останется пустым
function Get-MissingKeyRoot($root, [string]$sub) {
    $cur = ''
    foreach ($part in ($sub -split '\\')) {
        $cur = if ($cur) { "$cur\$part" } else { $part }
        $k = $root.OpenSubKey($cur, $false)
        if (-not $k) { return $cur }
        $k.Close()
    }
    return $null
}

# Запомнить значение до изменения (без записи) — для того, что меняют сторонние утилиты (fsutil, Set-Service)
function Save-RegState([string]$path, [string]$name) {
    if (-not $script:CurOpt) { return }
    try {
        $p = Split-RegPath $path
        $e = @{ Type = 'reg'; Key = "reg|$($p.Id)|$name"; Path = $p.Id; Name = $name; Existed = $false; Kind = $null; Value = $null; NewKey = $null }
        $k = $p.Root.OpenSubKey($p.Sub, $false)
        if ($k) {
            try {
                if ($k.GetValueNames() -contains $name) {
                    $kind = $k.GetValueKind($name).ToString()
                    $val = $k.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    if ($kind -eq 'Binary') { $val = [Convert]::ToBase64String([byte[]]$val) }
                    elseif ($kind -eq 'MultiString') { $val = [string[]]$val }
                    $e.Existed = $true; $e.Kind = $kind; $e.Value = $val
                }
            } finally { $k.Close() }
        } else {
            $missing = Get-MissingKeyRoot $p.Root $p.Sub
            if ($missing) { $e.NewKey = $p.Id.Substring(0, $p.Id.Length - $p.Sub.Length) + $missing }
        }
        Add-UndoEntry $e
    } catch { throw }
}

function Set-Reg {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord')
    try {
        Save-RegState $Path $Name
        $p = Split-RegPath $Path
        $k = $p.Root.CreateSubKey($p.Sub)
        try { $k.SetValue($Name, (ConvertTo-RegData $Value $Type), [Microsoft.Win32.RegistryValueKind]$Type) } finally { $k.Close() }
    } catch {
        $m = $_.Exception.Message; Skip-LastError
        Write-Error -Message ('{0}\{1}: {2}' -f $Path, $Name, $m) -ErrorAction SilentlyContinue
    }
}

function Remove-RegValue([string]$Path, [string]$Name) {
    try {
        $p = Split-RegPath $Path
        $k = $p.Root.OpenSubKey($p.Sub, $true)
        if (-not $k) { return }
        try {
            if ($k.GetValueNames() -contains $Name) { Save-RegState $Path $Name; $k.DeleteValue($Name, $false) }
        } finally { $k.Close() }
    } catch {
        $m = $_.Exception.Message; Skip-LastError
        Write-Error -Message ('{0}\{1}: {2}' -f $Path, $Name, $m) -ErrorAction SilentlyContinue
    }
}

# ------------------------------------------------------------------
#  Остальное, что запоминается для отката
# ------------------------------------------------------------------
function Set-PowerIndex([string]$sub, [string]$setting, [int64]$value, [switch]$AcOnly) {
    $scheme = Get-ActiveScheme
    if (-not $scheme) { throw 'Cannot read active power scheme' }
    $old = Get-PowerIndex $sub $setting $scheme
    if (-not $old) { throw "Cannot read powercfg $sub $setting" }
    if ($old) { Add-UndoEntry @{ Type = 'power'; Key = "power|$scheme|$sub|$setting"; Scheme = $scheme; Sub = $sub; Setting = $setting; Ac = $old.Ac; Dc = $old.Dc; AcOnly = [bool]$AcOnly } }
    powercfg /setacvalueindex $scheme $sub $setting $value | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Error "powercfg $sub $setting (AC): $LASTEXITCODE" -ErrorAction SilentlyContinue }
    if (-not $AcOnly) {
        powercfg /setdcvalueindex $scheme $sub $setting $value | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Error "powercfg $sub $setting (DC): $LASTEXITCODE" -ErrorAction SilentlyContinue }
    }
    powercfg /setactive $scheme | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive: $LASTEXITCODE" }
}

function Disable-ServiceKeepState([string]$name) {
    $svc = Get-Service -Name $name -ErrorAction Ignore
    if (-not $svc) { return }
    # Порядок важен: откат идёт с конца — сначала вернётся тип запуска, потом служба запустится
    Add-UndoEntry @{ Type = 'svc'; Key = "svc|$name"; Name = $name; WasRunning = ($svc.Status -eq 'Running') }
    Save-RegState "HKLM:\SYSTEM\CurrentControlSet\Services\$name" 'Start'
    Stop-Service -Name $name -Force
    Set-Service -Name $name -StartupType Disabled
}

function Set-DnsServers($adapter, [string[]]$servers) {
    $g = $adapter.InterfaceGuid
    $v4 = Get-RegValue "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$g" 'NameServer'
    $v6 = Get-RegValue "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\$g" 'NameServer'
    Add-UndoEntry @{ Type = 'dns'; Key = "dns|$g"; Guid = $g; V4 = [string]$v4; V6 = [string]$v6 }
    Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses $servers
}

# Дополнительное свойство сетевой карты. $false — у карты нет такого свойства.
function Set-NicProp($adapter, [string]$keyword, [string]$value) {
    $cur = Get-NetAdapterAdvancedProperty -Name $adapter.Name -AllProperties -ErrorAction Ignore | Where-Object RegistryKeyword -eq $keyword | Select-Object -First 1
    if (-not $cur) { return $false }
    Add-UndoEntry @{ Type = 'nic'; Key = "nic|$($adapter.InterfaceGuid)|$keyword"; Guid = $adapter.InterfaceGuid; Keyword = $keyword; Value = [string](@($cur.RegistryValue) | Select-Object -First 1) }
    Set-NetAdapterAdvancedProperty -Name $adapter.Name -RegistryKeyword $keyword -RegistryValue $value -NoRestart
    return $true
}

function Disable-NicPower($adapter) {
    $pm = Get-NetAdapterPowerManagement -Name $adapter.Name -ErrorAction Ignore
    if ($pm) {
        $old = @{}
        foreach ($prop in 'AllowComputerToTurnOffDevice', 'DeviceSleepOnDisconnect', 'SelectiveSuspend', 'WakeOnMagicPacket', 'WakeOnPattern', 'ArpOffload', 'NSOffload', 'D0PacketCoalescing', 'RsnRekeyOffload') {
            $v = "$($pm.$prop)"
            if ($v -in 'Enabled', 'Disabled') { $old[$prop] = $v }
        }
        if ($old.Count) { Add-UndoEntry @{ Type = 'nicpm'; Key = "nicpm|$($adapter.InterfaceGuid)"; Guid = $adapter.InterfaceGuid; Settings = $old } }
    }
    Disable-NetAdapterPowerManagement -Name $adapter.Name -NoRestart
}

# ------------------------------------------------------------------
#  Откат одной записи журнала
# ------------------------------------------------------------------
function Get-AdapterByGuid([string]$guid) {
    Get-NetAdapter -ErrorAction Ignore | Where-Object { $_.InterfaceGuid -eq $guid } | Select-Object -First 1
}

# Удалить пустые разделы снизу вверх, но не выше раздела, который создала настройка
function Remove-EmptyKeys([string]$path, [string]$top) {
    $p = Split-RegPath $path
    $stop = (Split-RegPath $top).Sub
    $cur = $p.Sub
    while ($cur.Length -ge $stop.Length) {
        $k = $p.Root.OpenSubKey($cur, $false)
        if ($k) {
            $empty = ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0); $k.Close()
            if (-not $empty) { break }
            $p.Root.DeleteSubKey($cur, $false)
        }
        $i = $cur.LastIndexOf('\'); if ($i -lt 0) { break }
        $cur = $cur.Substring(0, $i)
    }
}

function Restore-Reg($e) {
    $p = Split-RegPath $e.Path
    if ($e.Existed) {
        $k = $p.Root.CreateSubKey($p.Sub)
        try { $k.SetValue($e.Name, (ConvertTo-RegData $e.Value $e.Kind), [Microsoft.Win32.RegistryValueKind]$e.Kind) } finally { $k.Close() }
    } else {
        $k = $p.Root.OpenSubKey($p.Sub, $true)
        if ($k) { try { $k.DeleteValue($e.Name, $false) } finally { $k.Close() } }
        if ($e.NewKey) { Remove-EmptyKeys $e.Path $e.NewKey }
    }
}

# Record ownership before writing, then fingerprint the completed file. Incomplete
# or legacy records without a fingerprint never authorize deletion of user data.
function New-TrackedFile([string]$path, [scriptblock]$create) {
    if (Test-Path -LiteralPath $path -ErrorAction Stop) {
        throw ((T 'Файл уже существует и сохранён без изменений: ' 'Existing file left unchanged: ') + $path)
    }
    $index = $script:Journal.Count
    Add-UndoEntry @{ Type='file'; Key="file|$path"; Path=$path; Hash='' }
    if ($script:Journal.Count -ne ($index + 1)) { throw (T 'Нет записи для отката.' 'Missing undo entry.') }
    & $create
    $script:Journal[$index].Hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash
}

function Undo-TrackedFile($entry) {
    if (-not (Test-Path -LiteralPath $entry.Path -ErrorAction Stop)) { return }
    $item = Get-Item -LiteralPath $entry.Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        -not $entry.Hash -or (Get-FileHash -LiteralPath $entry.Path -Algorithm SHA256 -ErrorAction Stop).Hash -ne $entry.Hash) {
        return ((T 'Сохранено для ручной проверки: ' 'Kept for manual review: ') + $entry.Path)
    }
    [IO.File]::Delete($item.FullName)
}

# Возвращает текст для пользователя, если что-то надо сделать вручную
function Undo-Entry($e) {
    switch ($e.Type) {
        'reg' { Restore-Reg $e }
        'power' {
            powercfg /setacvalueindex $e.Scheme $e.Sub $e.Setting $e.Ac | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "powercfg /setacvalueindex: $LASTEXITCODE" }
            if (-not $e.AcOnly) {
                powercfg /setdcvalueindex $e.Scheme $e.Sub $e.Setting $e.Dc | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "powercfg /setdcvalueindex: $LASTEXITCODE" }
            }
            powercfg /setactive SCHEME_CURRENT | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive: $LASTEXITCODE" }
        }
        'pagefile' {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
            Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = [bool]$e.Automatic } -ErrorAction Stop | Out-Null
        }
        'scheme' {
            if ($e.Old) {
                powercfg /setactive $e.Old | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive: $LASTEXITCODE" }
            }
            if ($e.Created -and $e.Created -ne $e.Old) {
                powercfg /delete $e.Created | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "powercfg /delete: $LASTEXITCODE" }
            }
        }
        'logontask' { Restore-LauncherTask $e.Id }
        'svcmode' { Restore-OptionalMode $e }
        'svc' { if ($e.WasRunning -and (Get-Service -Name $e.Name -ErrorAction Stop).Status -ne 'Running') { Start-Service -Name $e.Name -ErrorAction Stop } }
        'dns' {
            $a = Get-AdapterByGuid $e.Guid
            if (-not $a) { throw (T 'Сетевой адаптер недоступен' 'Network adapter unavailable') }
            $old = @("$($e.V4) $($e.V6)" -split '[,\s]+' | Where-Object { $_ })
            if ($old.Count) { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $old }
            else { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses }
            Clear-DnsClientCache
        }
        'nic' {
            $a = Get-AdapterByGuid $e.Guid
            if (-not $a) { throw (T 'Сетевой адаптер недоступен' 'Network adapter unavailable') }
            if ("$($e.Value)" -ne '') { Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $e.Keyword -RegistryValue $e.Value -NoRestart }
            else { Reset-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $e.Keyword -NoRestart }
            $script:RestartNics[$a.Name] = $true
        }
        'nicpm' {
            $a = Get-AdapterByGuid $e.Guid
            if (-not $a) { throw (T 'Сетевой адаптер недоступен' 'Network adapter unavailable') }
            $params = @{ Name = $a.Name; NoRestart = $true }
            foreach ($pp in $e.Settings.PSObject.Properties) { $params[$pp.Name] = $pp.Value }
            Set-NetAdapterPowerManagement @params
            $script:RestartNics[$a.Name] = $true
        }
        'devpower' {
            $device = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction Stop |
                Where-Object { $_.InstanceName -eq $e.Instance }
            if (-not $device) { throw (T 'Устройство недоступно' 'Device unavailable') }
            $device | Set-CimInstance -Property @{ Enable = $true } -ErrorAction Stop
        }
        'pnp'      { Enable-PnpDevice -InstanceId $e.Id -Confirm:$false }
        'defender' { Remove-MpPreference -ExclusionPath $e.Path }
        'task'     { Unregister-ScheduledTask -TaskName $e.Name -Confirm:$false -ErrorAction Ignore }
        'file'     { return (Undo-TrackedFile $e) }
        'appx'     { [void]$script:AppsToReinstall.Add($e) }
        'action' {
            switch ($e.Action) {
                'hibernate' {
                    if ("$($e.Data)" -eq '1') {
                        powercfg /hibernate on | Out-Null
                        if ($LASTEXITCODE -ne 0) { throw "powercfg /hibernate on: $LASTEXITCODE" }
                    }
                }
                'reservedstorage' { Set-WindowsReservedStorageState -State Enabled }
                'bitlocker'       { return (T 'Шифрование диска включи заново вручную: Параметры → Конфиденциальность и защита → Шифрование устройства.' 'Turn drive encryption back on by hand: Settings → Privacy & security → Device encryption.') }
                'onedrive' {
                    $od = @("$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
                    if ($od) { Open-AsUser $od } else { Open-AsUser 'https://www.microsoft.com/microsoft-365/onedrive/download' }
                    return (T 'Установка OneDrive открыта — пройди её.' 'OneDrive setup was opened, click through it.')
                }
                default { throw (T 'Неизвестное действие отката' 'Unknown undo action') }
            }
        }
        default { throw (T 'Неизвестная запись отката' 'Unknown undo entry') }
    }
    return $null
}
