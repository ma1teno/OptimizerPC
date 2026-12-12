function Get-CacheFolders {
    $base = [Environment]::GetFolderPath('LocalApplicationData')
    if (-not $base) { return }
    foreach ($key in 'Temp','CrashDumps','Microsoft\Windows\WER\ReportArchive','Microsoft\Windows\WER\ReportQueue') {
        [pscustomobject]@{ Key=$key; Path=(Join-Path $base $key) }
    }
}

function Get-StaleFiles([string]$folder,[datetime]$cutoff) {
    if (-not [IO.Directory]::Exists($folder)) { return }
    $base = [IO.Path]::GetFullPath($folder).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    $pending = New-Object Collections.Stack
    $pending.Push($folder)
    while ($pending.Count) {
        $path = $pending.Pop()
        $dir = Get-Item -LiteralPath $path -Force -ErrorAction Ignore
        if (-not $dir -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        foreach ($entry in Get-ChildItem -LiteralPath $path -Force -ErrorAction Ignore) {
            if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -or -not $entry.FullName.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($entry.Name -match '(?i)shader|DXCache|GLCache|^OptimizerPC') { continue }
            if ($entry.PSIsContainer) { $pending.Push($entry.FullName) }
            elseif ($entry.LastWriteTimeUtc -lt $cutoff -and $entry.CreationTimeUtc -lt $cutoff) { $entry }
        }
    }
}

function Get-CachePreview {
    $cutoff = [datetime]::UtcNow.AddDays(-7)
    foreach ($dir in Get-CacheFolders) {
        $files = @(Get-StaleFiles $dir.Path $cutoff)
        [pscustomobject]@{ Name=$dir.Key; Files=$files; Bytes=($files | Measure-Object -Property Length -Sum).Sum; Cutoff=$cutoff }
    }
}

function Clear-CacheSelection($selection) {
    $count = 0; $bytes = 0; $total = 0
    foreach ($item in $selection) {
        $total += $item.Files.Count
        $dir = Get-CacheFolders | Where-Object Key -eq $item.Name
        if (-not $dir) { continue }
        $map = @{}
        foreach ($old in $item.Files) { $map[$old.FullName] = $old }
        foreach ($f in Get-StaleFiles $dir.Path $item.Cutoff) {
            $old = $map[$f.FullName]
            if (-not $old -or $old.LastWriteTimeUtc -ne $f.LastWriteTimeUtc -or $old.Length -ne $f.Length) { continue }
            try {
                $size = $f.Length
                [IO.File]::Delete($f.FullName)
                $count++; $bytes += $size
            } catch { Skip-LastError }
        }
    }
    [pscustomobject]@{ Deleted=$count; Bytes=$bytes; Skipped=($total - $count) }
}

function Get-BackgroundReview {
    $processes = @(Get-ResourceSnapshot)
    $windows = @{}
    foreach ($p in Get-Process -ErrorAction Ignore | Where-Object { $_.MainWindowHandle -ne 0 -and $_.SessionId -eq (Get-Process -Id $PID).SessionId }) {
        try { if ($p.Id -ne $PID -and $p.ProcessName -notin 'explorer','System','ApplicationFrameHost','ShellExperienceHost','StartMenuExperienceHost','dwm','winlogon','WindowsTerminal','conhost') { $windows[$p.Id] = $p.StartTime.Ticks } } catch { Skip-LastError }
    }
    foreach ($record in $processes | Where-Object { $windows[$_.Id] } | Sort-Object Cpu,RamMB -Descending) {
        [pscustomobject]@{ Id=$record.Id; Name=$record.Name; Cpu=$record.Cpu; Ram=$record.RamMB; Started=$windows[$record.Id] }
    }
}

function Get-ServicesReview {
    $workers = @(Get-CimInstance Win32_Service -Filter "State='Running'" -ErrorAction Stop)
    $procs = @{}
    foreach ($p in Get-ResourceSnapshot) { $procs[[int]$p.Id] = $p }
    foreach ($worker in $workers) {
        $svc = Get-Service -Name $worker.Name -ErrorAction Ignore
        $proc = $procs[[int]$worker.ProcessId]
        $level = 'protected'
        $purpose = T 'Системная или неизвестная служба. Оставь включённой.' 'System or unknown service. Keep running.'
        switch ($worker.Name) {
            'Spooler' { $level='review'; $purpose=T 'Печать на принтер и в PDF.' 'Printing to a printer or PDF.' }
            'WSearch' { $level='review'; $purpose=T 'Индексирование файлов и почты. Лучше сократить список папок.' 'File and mail indexing. Consider reducing indexed locations.' }
            'Fax' { $level='optional'; $purpose=T 'Отправка факсов.' 'Fax transmission.' }
            'MapsBroker' { $level='optional'; $purpose=T 'Загруженные карты.' 'Offline maps.' }
            'WMPNetworkSvc' { $level='optional'; $purpose=T 'Общий доступ к медиатеке.' 'Media library sharing.' }
            'bthserv' { $level='review'; $purpose=T 'Bluetooth и беспроводные устройства.' 'Bluetooth and wireless devices.' }
        }
        $deps = @($svc.ServicesDependedOn | ForEach-Object Name)
        $clients = @($svc.DependentServices | ForEach-Object Name)
        [pscustomobject]@{
            Name=$worker.DisplayName; Id=$worker.Name; Purpose=$purpose; Level=$level; Cpu=$proc.Cpu; Ram=$proc.RamMB
            Start=$worker.StartMode; Process=$worker.ProcessId; Shared=(@($workers | Where-Object ProcessId -eq $worker.ProcessId).Count -gt 1)
            Needs=($deps -join ', '); UsedBy=($clients -join ', ')
        }
    }
}

function Get-ExtraTasks {
    Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.State -ne 'Disabled' -and $_.TaskPath -notlike '\Microsoft\*' } |
        ForEach-Object { [pscustomobject]@{ Name=$_.TaskName; Folder=$_.TaskPath; State=[string]$_.State; Triggers=($_.Triggers | ForEach-Object { $_.CimClass.CimClassName -replace '^MSFT_Task','' }) -join ', ' } }
}

function Get-StorageReview {
    foreach ($disk in Get-PhysicalDisk -ErrorAction Stop) {
        $rc = $disk | Get-StorageReliabilityCounter -ErrorAction Ignore
        [pscustomobject]@{ Name=$disk.FriendlyName; Health=[string]$disk.HealthStatus; Type=[string]$disk.MediaType; Wear=$rc.Wear; Temp=$rc.Temperature }
    }
}

# Read sizes only. Do not follow junctions or open file contents.
function Get-DirectorySizes($folder) {
    $base = Get-Item -LiteralPath $folder -ErrorAction Stop
    if (-not $base.PSIsContainer -or ($base.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return }
    $sizes = @{}
    $queue = New-Object Collections.Stack
    $queue.Push(@{ Path=$base.FullName; Label='' })
    while ($queue.Count) {
        $current = $queue.Pop()
        foreach ($child in Get-ChildItem -LiteralPath $current.Path -Force -ErrorAction Ignore) {
            if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            $label = if ($current.Label) { $current.Label } else { $child.Name }
            if ($child.PSIsContainer) { $queue.Push(@{ Path=$child.FullName; Label=$label }) }
            else { $sizes[$label] = [long]$sizes[$label] + $child.Length }
        }
    }
    $sizes.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 15 |
        ForEach-Object { [pscustomobject]@{ Name=$_.Key; Bytes=$_.Value } }
}
