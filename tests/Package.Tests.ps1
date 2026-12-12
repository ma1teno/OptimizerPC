# Run only on a disposable Windows runner. Exercise the real packaged launchers.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:PACKAGE_TEST_HOST -ne 'github-hosted') {
    throw 'Package launch tests require a GitHub-hosted Windows runner.'
}
$repo = Split-Path $PSScriptRoot
$dist = Join-Path $env:RUNNER_TEMP ('OptimizerPC тест ' + [guid]::NewGuid())
& (Join-Path $repo 'build-windows.ps1') -OutputDirectory $dist
$exe = Join-Path $dist 'OptimizerPC.exe'
$assembly = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
$version = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe).ProductVersion
if (-not $version -or $version.Split('-')[0] -ne $assembly.GetName().Version.ToString(3)) { throw 'Incorrect product version' }
$unpacked = Join-Path $env:LOCALAPPDATA ('OptimizerPC\builds\' + $assembly.ManifestModule.ModuleVersionId.ToString('N'))
Expand-Archive -LiteralPath (Join-Path $dist 'OptimizerPC.zip') -DestinationPath $dist
$portable = Join-Path $dist 'OptimizerPC'
$errorLog = Join-Path $env:APPDATA 'OptimizerPC\error.txt'

function Test-PackageLaunch($launcher,$directory) {
    $scriptPath = Join-Path $directory 'Setup-GUI.ps1'
    $start = Start-Process -FilePath $launcher -WindowStyle Hidden -PassThru
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $gui = $null
    while ($watch.Elapsed.TotalSeconds -lt 65) {
        Start-Sleep -Milliseconds 500
        if (Test-Path -LiteralPath $errorLog) { throw (Get-Content -LiteralPath $errorLog -Raw) }
        if (-not $gui) {
            $child = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
                Where-Object { $_.CommandLine -and $_.CommandLine.Contains($scriptPath) } | Select-Object -First 1
            if ($child) { $gui = Get-Process -Id $child.ProcessId }
        }
        if ($gui) {
            $gui.Refresh()
            if ($gui.HasExited) { throw "GUI exited early: $($gui.ExitCode)" }
            if ($gui.MainWindowTitle -like "* $version" -and $gui.Responding) { break }
        }
    }
    if (-not $gui -or $gui.MainWindowTitle -notlike "* $version") { throw "No WPF window: $launcher" }
    Start-Sleep -Seconds 5
    $gui.Refresh()
    if ($gui.HasExited -or -not $gui.Responding) { throw 'Window not responding after initialization' }
    foreach ($file in Get-ChildItem (Join-Path $repo 'app') -File) {
        if ((Get-FileHash -LiteralPath $file.FullName).Hash -ne (Get-FileHash -LiteralPath (Join-Path $directory $file.Name)).Hash) {
            throw "Payload mismatch: $($file.Name)"
        }
    }
    # Get-Process attached to an existing child. Keep an OS handle open before
    # closing the window so .NET Framework can still read its exit code.
    [void]$gui.Handle
    if (-not $gui.CloseMainWindow()) { throw "Window rejected close: $launcher" }
    if (-not $gui.WaitForExit(20000)) { throw "Window close timeout: $launcher" }
    if ($null -eq $gui.ExitCode) { throw "Process exit code unavailable: $launcher" }
    if ($gui.ExitCode -ne 0) { throw "GUI exit code $($gui.ExitCode): $launcher" }
    if (-not $start.WaitForExit(5000) -or $start.ExitCode -ne 0) { throw 'Launcher failed' }
    Write-Output "Launch, responsive window, payload and close OK: $launcher"
}
Test-PackageLaunch $exe $unpacked
Test-PackageLaunch (Join-Path $portable 'OptimizerPC.bat') (Join-Path $portable 'app')

# Preserve the exact artifacts exercised by this run, without rebuilding.
$verified = Join-Path $env:RUNNER_TEMP 'OptimizerPC-verified'
[void][IO.Directory]::CreateDirectory($verified)
$digests = foreach ($name in 'OptimizerPC.exe','OptimizerPC.zip') {
    $file = Join-Path $dist $name
    Copy-Item -LiteralPath $file -Destination $verified
    "$((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant())  $name"
}
Set-Content -LiteralPath (Join-Path $verified 'SHA256SUMS.txt') -Value $digests -Encoding Ascii
