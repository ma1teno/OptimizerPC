# Общие функции производительности. Подключается после Common.ps1.
# Эти функции не применяют настройки при подключении файла.

function Test-GameExecutable([string]$path) {
    return ($path -and [IO.Path]::IsPathRooted($path) -and
        [IO.Path]::GetExtension($path) -ieq '.exe' -and (Test-Path -LiteralPath $path -PathType Leaf))
}

# Сохраняем AutoHDR, оконные оптимизации и другие предпочтения приложения.
function Merge-GpuPreference([string]$current) {
    $parts = @($current -split ';' | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and $_ -notmatch '^GpuPreference\s*=' })
    return (($parts + 'GpuPreference=2') -join ';') + ';'
}

function Set-GameGpuPreference([string]$path) {
    if (-not (Test-GameExecutable $path)) { throw (T 'Выбери существующий .exe игры.' 'Select an existing game .exe.') }
    $exe = (Get-Item -LiteralPath $path -ErrorAction Stop).FullName
    $key = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    Set-Reg $key $exe (Merge-GpuPreference ([string](Get-RegValue $key $exe))) 'String'
}

function Test-GameGpuPreference([string]$path) {
    if (-not $path) { return $false }
    return ([string](Get-RegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $path) -match '(^|;)\s*GpuPreference=2\s*(;|$)')
}

# CPU измеряется по разнице счётчиков за интервал, а не по времени с запуска.
# Процессы не завершаются; защищённые процессы могут не отдать счётчики.
function Get-ResourceSnapshot {
    $first = @{}
    foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
        try { $first[$p.Id] = @{ Cpu = $p.TotalProcessorTime.TotalSeconds; Start = $p.StartTime.Ticks } } catch { Skip-LastError }
    }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds 1000
    $elapsed = $timer.Elapsed.TotalSeconds
    $cores = [math]::Max(1, [Environment]::ProcessorCount)
    foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
        try {
            $old = $first[$p.Id]
            if (-not $old -or $p.Id -eq 0 -or $old.Start -ne $p.StartTime.Ticks) { continue }
            $cpu = [math]::Max(0, [math]::Min(100, 100 * ($p.TotalProcessorTime.TotalSeconds - $old.Cpu) / $elapsed / $cores))
            [pscustomobject]@{ Name = $p.ProcessName; Id = $p.Id; Cpu = [math]::Round($cpu, 1); RamMB = [math]::Round($p.WorkingSet64 / 1MB) }
        } catch { Skip-LastError }
    }
}

# CSV PresentMon: только интервалы между Present(), НЕ задержка ввода.
# Разные процессы и swap chain нельзя смешивать в один поток кадров.
function Get-FrameTimeSummary([string]$path) {
    $rows = @(Import-Csv -LiteralPath $path -ErrorAction Stop)
    if (-not $rows.Count) { throw (T 'CSV пуст.' 'The CSV is empty.') }
    $columns = @($rows[0].PSObject.Properties.Name)
    $field = @('MsBetweenPresents', 'Presented Frame Time') | Where-Object { $columns -contains $_ } | Select-Object -First 1
    if (-not $field) { throw (T 'Нужен CSV PresentMon со столбцом MsBetweenPresents или Presented Frame Time (мс).' 'Use a PresentMon CSV with MsBetweenPresents or Presented Frame Time (ms).') }
    $appField = @('Application', 'Application Name') | Where-Object { $columns -contains $_ } | Select-Object -First 1
    $processField = @('ProcessID', 'Process ID') | Where-Object { $columns -contains $_ } | Select-Object -First 1
    $swapField = @('SwapChainAddress', 'Swap Chain Address') | Where-Object { $columns -contains $_ } | Select-Object -First 1
    if (-not $appField -or -not $processField -or -not $swapField) { throw (T 'В CSV нужны Application, ProcessID и SwapChainAddress для проверки единственного потока кадров.' 'The CSV needs Application, ProcessID and SwapChainAddress to verify a single frame stream.') }
    $streams = @($rows | ForEach-Object { "$($_.$appField)|$($_.$processField)|$($_.$swapField)" } | Select-Object -Unique)
    if (-not ([string]$rows[0].$appField).Trim() -or -not ([string]$rows[0].$processField).Trim() -or -not ([string]$rows[0].$swapField).Trim()) { throw (T 'Нет идентификатора потока кадров.' 'Missing frame stream identity.') }
    if ($streams.Count -gt 1) { throw (T 'В CSV несколько процессов или потоков кадров. Запиши только игру и один swap chain.' 'The CSV contains multiple processes or frame streams. Capture only the game and one swap chain.') }
    $values = New-Object 'System.Collections.Generic.List[double]'
    $skipped = 0
    foreach ($row in $rows) {
        $v = 0.0
        if ([double]::TryParse([string]$row.$field, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v) -and
            -not [double]::IsNaN($v) -and -not [double]::IsInfinity($v) -and $v -gt 0) { $values.Add($v) }
        else { $skipped++ }
    }
    if ($values.Count -lt 120) { throw (T 'Слишком мало кадров: нужно хотя бы 120 корректных интервалов.' 'Too few frames: at least 120 valid intervals are required.') }
    $sorted = @($values | Sort-Object)
    $sum = ($values | Measure-Object -Sum).Sum
    $tailCount = [int][math]::Ceiling($values.Count * 0.01)
    $tailMean = ($sorted | Select-Object -Last $tailCount | Measure-Object -Average).Average
    [pscustomobject]@{
        Frames = $values.Count; Seconds = $sum / 1000; Skipped = $skipped
        AverageFps = 1000 * $values.Count / $sum
        Low1Fps = 1000 / $tailMean
        Low01Fps = $(if ($values.Count -ge 1000) { 1000 / ($sorted | Select-Object -Last ([int][math]::Ceiling($values.Count * 0.001)) | Measure-Object -Average).Average })
        P99Ms = $sorted[[int][math]::Ceiling($values.Count * 0.99) - 1]
        Application = [string]$rows[0].$appField; Metric = $field
    }
}
