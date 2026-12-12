# ==================================================================
#  ПРОВЕРКА КОДА: синтаксис всех скриптов, кодировка и PSScriptAnalyzer.
#  Windows PowerShell 5.1 читает файл без BOM как ANSI — кириллица ломается,
#  поэтому BOM обязателен.
#  Запуск: pwsh ./tests/Lint.ps1  (нужен модуль PSScriptAnalyzer)
# ==================================================================

$ErrorActionPreference = 'Stop'
if (-not (Get-Command Invoke-ScriptAnalyzer -ErrorAction Ignore)) { throw 'PSScriptAnalyzer is required. Install or import the module before running lint.' }
$repo = Join-Path $PSScriptRoot '..'
$app = Join-Path $repo 'app'
$bad = 0

foreach ($f in Get-ChildItem $app -Filter *.ps1) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    foreach ($e in $errors) { Write-Host ("PARSE {0}:{1} {2}" -f $f.Name, $e.Extent.StartLineNumber, $e.Message); $bad++ }
    $head = [IO.File]::ReadAllBytes($f.FullName) | Select-Object -First 3
    if (($head -join ',') -ne '239,187,191') { Write-Host "NO BOM $($f.Name)"; $bad++ }
}

$results = @(Invoke-ScriptAnalyzer -Path $app -Settings (Join-Path $repo 'PSScriptAnalyzerSettings.psd1'))
foreach ($r in $results) { Write-Host ("{0}:{1} [{2}] {3}" -f (Split-Path $r.ScriptPath -Leaf), $r.Line, $r.RuleName, $r.Message) }
$bad += $results.Count

Write-Host "problems: $bad"
exit ([int]($bad -gt 0))
