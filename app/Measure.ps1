function Get-SensorReadings {
    $out = @{}
    $sensors = Get-CimInstance -Namespace root\LibreHardwareMonitor -ClassName Sensor -ErrorAction Stop
    foreach ($s in $sensors) {
        if ($s.SensorType -eq 'Temperature' -and $s.Name -in 'CPU Package','CPU Core (Tctl/Tdie)','GPU Core') {
            if ($s.Name -eq 'GPU Core') { $out.GpuTemp = $s.Value } else { $out.CpuTemp = $s.Value }
        }
        if ($s.SensorType -eq 'Clock' -and $s.Name -eq 'GPU Core') { $out.GpuClock = $s.Value }
        if ($s.Name -match 'Thermal Throttling' -and $s.Value -gt 0) { $out.Throttle = $true }
    }
    return $out
}

function Start-Sampling($shared) {
    $counter = $null
    try {
        try {
            if (-not ('OptimizerCounters' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'Counters.cs') -ErrorAction Stop }
            $counter = New-Object OptimizerCounters
        } catch { Skip-LastError }
        $canRead = [bool](Get-Process LibreHardwareMonitor -ErrorAction Ignore)
        $before = $OptDisplayType::ReadLoad()
        $sensor = @{}
        for ($i = 1; $i -le 60 -and -not $shared.Stop; $i++) {
            Start-Sleep -Seconds 1
            if ($shared.Stop) { break }
            $after = $OptDisplayType::ReadLoad()
            $load = Get-LoadSummary @($before,$after)
            $before = $after
            $perf = if ($counter) { $counter.Next() }
            if ($canRead -and $i % 3 -eq 1) {
                try { $sensor = Get-SensorReadings } catch { $sensor = @{}; $canRead = $false }
            }
            $point = [pscustomobject]@{
                Cpu = $(if ($load) { $load.Cpu } else { $perf.Cpu })
                Ram = $(if ($after) { [math]::Round($after.AvailableMBytes / 1024, 1) })
                Commit = $(if ($after.CommitLimit -gt 0) { 100 * $after.CommittedBytes / $after.CommitLimit })
                Cores = $perf.Cores; Mhz = $perf.Mhz; Gpu = $perf.Gpu; Video = $perf.VramMB
                Disk = $perf.DiskMB; Net = $perf.NetMB; Sensors = $sensor
            }
            $shared.Series = @($shared.Series) + $point
        }
    } catch { $shared.Failed = $true }
    finally { if ($counter) { $counter.Dispose() }; $shared.Done = $true }
}

function Get-CaptureTool {
    Join-Path (Join-Path $env:LOCALAPPDATA 'OptimizerPC') 'PresentMon-2.6.1-x64.exe'
}

function Test-CaptureTool($path) {
    return ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash -eq '809C339627136CB618B1C702A330045614D90BED42A9A4C74F0D817D8142845A')
}

function Install-CaptureTool {
    $path = Get-CaptureTool
    if (Test-CaptureTool $path) { return }
    [void][IO.Directory]::CreateDirectory((Split-Path $path))
    $temp = "$path.$([guid]::NewGuid()).download"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/PresentMon-2.6.1-x64.exe' -UseBasicParsing -OutFile $temp -TimeoutSec 90 -ErrorAction Stop
        if (-not (Test-CaptureTool $temp)) { throw 'PresentMon SHA-256' }
        Move-Item -LiteralPath $temp -Destination $path -Force -ErrorAction Stop
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Invoke-FrameCapture($target) {
    $tool = Get-CaptureTool
    if (-not (Test-CaptureTool $tool)) { throw (T 'Сначала скачай проверенную версию PresentMon.' 'Download the verified PresentMon version first.') }
    $p = Get-Process -Id ([int]$target.Id) -ErrorAction Stop
    if ($p.ProcessName -ne $target.Name -or $p.StartTime.Ticks -ne $target.Started) { throw (T 'Процесс изменился. Обнови список.' 'Process changed. Refresh the list.') }
    $dir = Join-Path $env:LOCALAPPDATA 'OptimizerPC\Captures'
    [void][IO.Directory]::CreateDirectory($dir)
    $id = [guid]::NewGuid().ToString('N')
    $csv = Join-Path $dir ("$(Get-Date -Format yyyyMMdd-HHmmss)-$id.csv")
    $arguments = '--process_id {0} --session_name OptimizerPC{1} --delay 5 --timed 60 --terminate_after_timed --terminate_on_proc_exit --no_console_stats --v1_metrics --output_file "{2}"' -f $p.Id,$id,$csv
    $proc = Start-Process -FilePath $tool -ArgumentList $arguments -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop
    if (-not $proc.WaitForExit(100000)) { throw (T 'Захват не завершился вовремя.' 'Capture timed out.') }
    if (-not [IO.File]::Exists($csv)) { throw (T 'Нет CSV. Проверь доступ к ETW и запусти игру.' 'No CSV. Check ETW access and run the game.') }
    $stats = Get-FrameTimeSummary $csv
    [pscustomobject]@{ Csv = $csv; Stats = $stats }
}
