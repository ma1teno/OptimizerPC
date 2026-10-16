# ==================================================================
#  ТЕСТЫ НА НАСТОЯЩЕЙ WINDOWS (CI: windows-latest, Windows PowerShell 5.1).
#  - разметка окна загружается в WPF, все элементы и стили на месте;
#  - Set-Reg и откат на настоящем реестре (в песочнице HKCU\Software\OptimizerPC-CI);
#  - несколько «реестровых» пунктов: применить -> проверить -> откатить;
#  - проверки пунктов, диагностика и автозагрузка отрабатывают без исключений.
#  Меняет только реестр текущего пользователя и тут же возвращает как было.
# ==================================================================

param([string]$App = (Join-Path (Join-Path $PSScriptRoot '..') 'app'))
$ErrorActionPreference = 'Continue'
$script:fails = 0; $script:passes = 0
function Check([string]$name, [bool]$cond) {
    if ($cond) { $script:passes++ } else { $script:fails++; [Console]::WriteLine("FAIL: $name") }
}

$global:OptLang = 'ru'
. (Join-Path $App 'Common.ps1')
. (Join-Path $App 'Engine.ps1')
. (Join-Path $App 'Options.ps1')
. (Join-Path $App 'StartupApps.ps1')
. (Join-Path $App 'Diagnostics.ps1')
$tmp = Join-Path $env:TEMP ('opt-ci-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
$OptJournalFile = Join-Path $tmp 'undo.json'
function Write-Host { }

# ---------------- Разметка окна ----------------
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$guiPath = Join-Path $App 'Setup-GUI.ps1'
$ast = [System.Management.Automation.Language.Parser]::ParseFile($guiPath, [ref]$null, [ref]$null)
$assigns = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)
$styles = Invoke-Expression ($assigns | Where-Object { $_.Left.Extent.Text -eq '$styles' } | Select-Object -First 1).Right.Extent.Text
[xml]$xaml = Invoke-Expression ($assigns | Where-Object { $_.Left.Extent.Text -eq '[xml]$xaml' } | Select-Object -First 1).Right.Extent.Text
$window = $null
try { $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml)) } catch { [Console]::WriteLine("XAML: $($_.Exception.Message)") }
Check 'main window XAML loads' ($null -ne $window)
if ($window) {
    $src = Get-Content $guiPath -Raw
    if ($src -match "foreach \(\`$n in ('AppTitle'[\s\S]*?)\) \{ \`$ui\[\`$n\]") {
        foreach ($m in [regex]::Matches($Matches[1], "'(\w+)'")) { Check "element $($m.Groups[1].Value)" ($null -ne $window.FindName($m.Groups[1].Value)) }
    }
    foreach ($k in 'Toggle', 'Btn', 'Nav', 'Bar') { Check "style $k" ($null -ne $window.TryFindResource($k)) }
    $tplOk = $true
    try {
        $pb = New-Object System.Windows.Controls.ProgressBar
        $pb.Style = $window.FindResource('Bar')
        [void]$pb.ApplyTemplate()
    } catch { $tplOk = $false; [Console]::WriteLine("BAR: $($_.Exception.Message)") }
    Check 'progress bar template applies' $tplOk
}
$w = 600; $h = 400
$subAst = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and $n.Extent.Text -match 'Width="\$w"' }, $true) | Select-Object -First 1
$sub = $null
try { $sub = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Invoke-Expression $subAst.Extent.Text)))) } catch { [Console]::WriteLine("SUB XAML: $($_.Exception.Message)") }
Check 'sub window XAML loads' ($null -ne $sub -and $null -ne $sub.TryFindResource('Btn'))

# ---------------- Реестр: песочница ----------------
$base = 'HKCU:\Software\OptimizerPC-CI'
Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction Ignore
$user = Get-SessionUser
Check 'session user has a SID' ([bool]$user.Sid)
Check 'HKCU maps to HKU\SID' ((Split-RegPath "$base\X").Id -like "HKU\$($user.Sid)\Software\OptimizerPC-CI\X")
$Error.Clear()
$script:CurOpt = 'CI1'
Set-Reg "$base\A\B" 'D' 1
Set-Reg "$base\A\B" 'S' 'x' 'String'
Set-Reg "$base\A\B" 'E' '%TEMP%\x' 'ExpandString'
Set-Reg "$base\A\B" 'Q' 5 'QWord'
Set-Reg "$base\A\B" 'M' @('a', 'b') 'MultiString'
Set-Reg "$base\A\B" 'Bin' ([byte[]](1, 2)) 'Binary'
Set-Reg "$base\A\B" 'Big' 4294967295
Set-Reg "$base\P\*" 'UserCost' 2
Set-Reg "$base\C\InprocServer32" '' '' 'String'
Check 'no errors writing real registry' ($Error.Count -eq 0)
if ($Error.Count) { $Error | Select-Object -First 5 | ForEach-Object { [Console]::WriteLine("  err: $_") } }
$v = Get-ItemProperty -LiteralPath "$base\A\B"
Check 'dword via provider' ($v.D -eq 1)
# Get-ItemProperty и .NET отдают DWORD 0xFFFFFFFF по-разному; что лежит в реестре на самом деле — смотрим через reg.exe
[Console]::WriteLine("note: 0xFFFFFFFF reads as provider=$($v.Big) [$($v.Big.GetType().Name)], .NET=$(Get-RegValue "$base\A\B" 'Big')")
Check 'big dword stored as 0xFFFFFFFF' ((reg.exe query 'HKCU\Software\OptimizerPC-CI\A\B' /v Big | Out-String) -match 'REG_DWORD\s+0xffffffff')
Check 'big dword reads back as Int32 -1 via .NET' ((Get-RegValue "$base\A\B" 'Big') -eq -1)
Check 'qword' ($v.Q -eq 5)
Check 'multistring' (($v.M -join ',') -eq 'a,b')
Check 'binary' (($v.Bin -join ',') -eq '1,2')
Check 'expandstring kept unexpanded' ((Get-Item -LiteralPath "$base\A\B").GetValue('E', $null, 'DoNotExpandEnvironmentNames') -eq '%TEMP%\x')
Check 'key named *' (Test-Path -LiteralPath "$base\P\*")
Check 'default value' ((Get-Item -LiteralPath "$base\C\InprocServer32").GetValue('') -eq '')

# Значение, которое было до настройки
New-Item -Path "$base\Keep" -Force | Out-Null
New-ItemProperty -LiteralPath "$base\Keep" -Name 'V' -Value 7 -PropertyType DWord -Force | Out-Null
$script:CurOpt = 'CI2'
Set-Reg "$base\Keep" 'V' 9
Save-Journal; Open-Journal
foreach ($opt in 'CI2', 'CI1') {
    $entries = @($script:Journal | Where-Object Opt -eq $opt); [array]::Reverse($entries)
    foreach ($e in $entries) { $null = Undo-Entry $e }
}
Check 'old value restored' ((Get-ItemProperty -LiteralPath "$base\Keep").V -eq 7)
Check 'created keys removed' (-not (Test-Path -LiteralPath "$base\A") -and -not (Test-Path -LiteralPath "$base\P") -and -not (Test-Path -LiteralPath "$base\C"))
Check 'no errors on real undo' ($Error.Count -eq 0)
if ($Error.Count) { $Error | Select-Object -First 5 | ForEach-Object { [Console]::WriteLine("  err: $_") } }
Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction Ignore

# ---------------- Пункты: применить -> проверить -> откатить ----------------
$hw = Get-HwInfo; $S = @{}
$script:Journal.Clear(); $script:JournalKeys.Clear()
foreach ($name in 'DarkTheme', 'ExplorerTweaks', 'ClipboardHistory', 'NoAudioDucking', 'StorageSense', 'ClassicContextMenu') {
    $o = $Options | Where-Object Name -eq $name
    $before = [bool](Test-OptApplied $o)
    $script:CurOpt = $name; $script:StepTitle = $name; $script:Problems.Clear(); $Error.Clear()
    & $o.Apply
    Check "$name applied" ($script:Problems.Count -eq 0 -and [bool](Test-OptApplied $o))
    $entries = @($script:Journal | Where-Object Opt -eq $name); [array]::Reverse($entries)
    foreach ($e in $entries) { $null = Undo-Entry $e }
    Remove-JournalOpt $name
    Check "$name back to original" ([bool](Test-OptApplied $o) -eq $before)
}
$script:CurOpt = $null

# ---------------- Без исключений ----------------
$bad = @()
foreach ($o in $Options | Where-Object Kind -ne 'Program') {
    try { $r = Test-OptApplied $o; if ($null -ne $r -and $r -isnot [bool]) { $bad += "$($o.Name): $($r.GetType().Name)" } } catch { $bad += "$($o.Name): $_" }
}
Check "all Test blocks return bool ($($bad -join '; '))" ($bad.Count -eq 0)
$diag = $null
try { $diag = @(Get-Diagnostics $hw) } catch { [Console]::WriteLine("DIAG: $_") }
Check 'diagnostics run' ($null -ne $diag -and -not ($diag | Where-Object { $_.Status -notin 'ok', 'warn', 'bad', 'info' }))
$apps = $null
try { $apps = @(Get-StartupApps) } catch { [Console]::WriteLine("STARTUP: $_") }
Check 'startup list' ($null -ne $apps)
$pi = Get-PowerIndex 'SUB_DISK' 'DISKIDLE'
if (-not $pi) { [Console]::WriteLine('note: powercfg has no disk settings on this runner') }

Remove-Item -Recurse -Force $tmp -ErrorAction Ignore
[Console]::WriteLine("passed: $script:passes, failed: $script:fails")
exit ([int]($script:fails -gt 0))
