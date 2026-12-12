function Get-PingStats($samples) {
    $ok = @($samples | Where-Object { $_ -ge 0 })
    $delta = for ($i=1; $i -lt $ok.Count; $i++) { [math]::Abs($ok[$i] - $ok[$i-1]) }
    [pscustomobject]@{
        Count = $samples.Count
        Received = $ok.Count
        Loss = $(if ($samples.Count) { 100 * ($samples.Count - $ok.Count) / $samples.Count })
        Average = $(if ($ok.Count) { ($ok | Measure-Object -Average).Average })
        Jitter = $(if ($ok.Count -ge 2) { ($delta | Measure-Object -Average).Average })
    }
}
function Send-Probe($ping,$address) {
    try {
        $reply = $ping.Send($address,850)
        if ($reply.Status -eq 'Success') { return [double]$reply.RoundtripTime }
    } catch { Skip-LastError }
    return -1
}
function Test-ConnectionQuality([bool]$withLoad) {
    $ping = New-Object Net.NetworkInformation.Ping
    $address = [Net.IPAddress]::Parse('1.1.1.1')
    try {
        $base = @(1..12 | ForEach-Object { Send-Probe $ping $address; Start-Sleep -Milliseconds 180 })
        $idle = Get-PingStats $base
        $busy = $null; $downloaded = 0
        if ($withLoad -and $idle.Received -ge 6) {
            Add-Type -AssemblyName System.Net.Http
            $client = New-Object Net.Http.HttpClient
            $client.Timeout = [timespan]::FromSeconds(10)
            try {
                $values = New-Object Collections.ArrayList
                $clock = [Diagnostics.Stopwatch]::StartNew()
                for ($i=0; $i -lt 8 -and $clock.Elapsed.TotalSeconds -lt 8; $i++) {
                    $job = $client.GetByteArrayAsync('https://speed.cloudflare.com/__down?bytes=4000000')
                    while (-not $job.IsCompleted) {
                        $ms = Send-Probe $ping $address
                        if (-not $job.IsCompleted) { [void]$values.Add($ms) }
                        Start-Sleep -Milliseconds 75
                    }
                    $bytes = $job.GetAwaiter().GetResult()
                    if ($bytes.Length -ne 4000000) { break }
                    $downloaded += $bytes.Length
                }
                if ($downloaded -and $values.Count -ge 5) { $busy = Get-PingStats $values }
            } catch { Skip-LastError }
            finally { $client.Dispose() }
        }
        [pscustomobject]@{ Idle=$idle; Loaded=$busy; Requested=$withLoad; MB=($downloaded / 1000000) }
    } finally { $ping.Dispose() }
}

function Measure-DnsQueries {
    foreach ($server in 'System','1.1.1.1','8.8.8.8') {
        $times = foreach ($domain in 'www.microsoft.com','github.com','store.steampowered.com') {
            $params = @{ Name=$domain; Type='A'; DnsOnly=$true; QuickTimeout=$true; ErrorAction='Stop' }
            if ($server -ne 'System') { $params.Server = $server }
            try {
                $timer = [Diagnostics.Stopwatch]::StartNew()
                $answers = Resolve-DnsName @params
                if ($answers) { $timer.Elapsed.TotalMilliseconds }
            } catch { Skip-LastError }
        }
        [pscustomobject]@{ Server=$server; Time=($times | Measure-Object -Average).Average; Success=@($times).Count }
    }
}

function Get-LinkInfo {
    foreach ($adapter in Get-NetAdapter -Physical -ErrorAction Stop | Where-Object Status -eq 'Up') {
        $pm = Get-NetAdapterPowerManagement -InterfaceDescription $adapter.InterfaceDescription -ErrorAction Ignore
        [pscustomobject]@{ Name=$adapter.Name; Speed=$adapter.LinkSpeed; Sleep=$pm.AllowComputerToTurnOffDevice }
    }
    $signal = netsh wlan show interfaces 2>$null | Select-String '^\s*(Сигнал|Signal)\s*:\s*(\d+)%' | Select-Object -First 1
    if ($signal) { [pscustomobject]@{ Name='Wi-Fi'; Speed=($signal.Matches[0].Groups[2].Value + '%'); Sleep='' } }
}
