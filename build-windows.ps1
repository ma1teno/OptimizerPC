# Build with the .NET Framework compiler included with Windows; no global installs.
param([string]$OutputDirectory = (Join-Path $PSScriptRoot 'dist'))
$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$outDir = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
$compiler = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe')
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $compiler) { throw '.NET Framework 4 compiler (csc.exe) not found.' }
$common = [IO.File]::ReadAllText((Join-Path $repo 'app\Common.ps1'))
if ($common -notmatch "(?m)^\`$OptVersion\s*=\s*'([0-9]+\.[0-9]+\.[0-9]+(?:-rc\.[0-9]+)?)'") { throw 'OptVersion not found' }
$version = $Matches[1]
$numericVersion = $version.Split('-')[0]
$stage = Join-Path $outDir ('pkg-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $versionSource = Join-Path $stage 'AssemblyVersion.cs'
    [IO.File]::WriteAllText($versionSource, @"
[assembly: System.Reflection.AssemblyVersion("$numericVersion.0")]
[assembly: System.Reflection.AssemblyFileVersion("$numericVersion.0")]
[assembly: System.Reflection.AssemblyInformationalVersion("$version")]
"@)
    $arguments = @('/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', '/reference:System.Windows.Forms.dll', '/reference:System.Core.dll',
        ('/win32icon:' + (Join-Path $repo 'app\app.ico')), ('/out:' + (Join-Path $outDir 'OptimizerPC.exe')))
    foreach ($file in Get-ChildItem (Join-Path $repo 'app') -File) { $arguments += '/resource:' + $file.FullName + ',app/' + $file.Name }
    $arguments += (Join-Path $repo 'launcher\Launcher.cs'), $versionSource
    & $compiler @arguments
    if ($LASTEXITCODE -ne 0) { throw "csc failed: $LASTEXITCODE" }
    $package = Join-Path $stage 'OptimizerPC'
    New-Item -ItemType Directory -Path $package | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'app') -Destination $package -Recurse
    foreach ($name in 'OptimizerPC.bat', 'README.md', 'PERFORMANCE.md', 'LICENSE') { Copy-Item -LiteralPath (Join-Path $repo $name) -Destination $package }
    Compress-Archive -LiteralPath $package -DestinationPath (Join-Path $outDir 'OptimizerPC.zip') -Force
    Write-Output "Built OptimizerPC $version in $outDir (unsigned executable)."
} finally {
    $resolvedStage = [IO.Path]::GetFullPath($stage)
    if ((Split-Path $resolvedStage -Parent) -eq $outDir.TrimEnd('\') -and (Split-Path $resolvedStage -Leaf) -like 'pkg-*') {
        Remove-Item -LiteralPath $resolvedStage -Recurse -Force
    }
}
