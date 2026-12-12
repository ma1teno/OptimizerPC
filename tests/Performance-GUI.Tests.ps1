# WPF smoke tests. Loads controls without launching setup or changing Windows.
param([string]$App = (Join-Path (Join-Path $PSScriptRoot '..') 'app'))
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$global:OptLang = 'en'
. (Join-Path $App 'Common.ps1')
. (Join-Path $App 'Options.ps1')
. (Join-Path $App 'Performance-GUI.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$root = [IO.Path]::GetFullPath($App)
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $App 'Setup-GUI.ps1'), [ref]$null, [ref]$null)
$assigns = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)
$styles = Invoke-Expression ($assigns | Where-Object { $_.Left.Extent.Text -eq '$styles' } | Select-Object -First 1).Right.Extent.Text
[xml]$xaml = Invoke-Expression ($assigns | Where-Object { $_.Left.Extent.Text -eq '[xml]$xaml' } | Select-Object -First 1).Right.Extent.Text
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$bc = New-Object System.Windows.Media.BrushConverter
$ui = @{ List = $window.FindName('List'); Scroll = $window.FindName('Scroll'); CatTitle = $window.FindName('CatTitle') }
$helpers = 'Brush', 'Thick', 'New-Text', 'New-Card', 'New-TwoColumns', 'New-Badge', 'New-OptionCard', 'New-GroupHeader', 'New-ScrollList', 'New-DialogGrid', 'New-SubWindow', 'Show-Category'
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    if ($fn.Name -in $helpers) { Invoke-Expression $fn.Extent.Text }
}
$script:applied = @{}; $state = @{}; $problem = @{}
foreach ($o in $Options) { $state[$o.Name] = $false }
foreach ($lang in 'ru', 'en') {
    $global:OptLang = $lang
    Show-Category 'games'
    Check "${lang}: gaming category renders all options plus GPU selector" ($ui.List.Children.Count -eq @($Options | Where-Object Cat -eq 'games').Count + 1)
    $gpuCard = $ui.List.Children[0]
    Check "${lang}: game selector button renders" ($gpuCard.Child.Children[2] -is [Windows.Controls.Button])
    Check "${lang}: each card has an independent toggle" (@($ui.List.Children | Select-Object -Skip 1 | Where-Object { $_.Child.Children[1] -is [Windows.Controls.CheckBox] }).Count -eq @($Options | Where-Object Cat -eq 'games').Count)
}
Check 'resource and frame comparison functions available' ([bool](Get-Command Show-ResourceUsage) -and [bool](Get-Command Show-FrameComparison))

# Exercise dialog callbacks synchronously, without showing modal windows or pickers.
function New-SubWindow {
    $fake = [pscustomobject]@{ Content = $null }
    $fake | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value { $script:capturedPanel = $this.Content.Children[1].Content }
    return $fake
}
function Start-Background { param($work, $done, $arg)
    if ($work.ToString() -match 'Get-ResourceSnapshot') {
        & $done @([pscustomobject]@{ Name = 'test-process'; Id = 123; Cpu = 12.5; RamMB = 400 })
    } else {
        $v = [pscustomobject]@{ AverageFps = 100.0; Low1Fps = 80.0; P99Ms = 12.5; Frames = 6000; Seconds = 60.0; Skipped = 0 }
        & $done @([pscustomobject]@{ Before = $v; After = $v; Error = $script:frameError })
    }
}
function New-Object { param([Parameter(Position = 0)][string]$TypeName)
    if ($TypeName -eq 'Microsoft.Win32.OpenFileDialog') {
        $fake = [pscustomobject]@{ Title = ''; Filter = ''; FileName = 'fixture.csv' }
        $fake | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value { return $true }
        return $fake
    }
    Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName
}
Show-ResourceUsage
Check 'resource callback renders CPU and RAM samples' ($script:capturedPanel.Children.Count -eq 4 -and $script:capturedPanel.Children[1].Text -match 'test-process')
$script:frameError = ''
Show-FrameComparison
Check 'frame comparison callback renders computed changes' ([bool]($script:capturedPanel.Children | Where-Object { $_.Text -match 'FPS: 0.0%' }))
$script:frameError = 'invalid capture fixture'
Show-FrameComparison
Check 'frame comparison errors are visible' ($script:capturedPanel.Children[0].Text -eq 'invalid capture fixture')
$window.Close()
[Console]::WriteLine("passed: $global:TestPasses, failed: $global:TestFails")
exit ([int]($global:TestFails -gt 0))
