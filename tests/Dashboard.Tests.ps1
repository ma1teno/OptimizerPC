# Load the actual WPF shell off-screen, with no writes to the user profile or Windows.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$testApp = (Resolve-Path (Join-Path $PSScriptRoot '..\app')).Path
$testCfg = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$source = [IO.File]::ReadAllText((Join-Path $testApp 'Setup-GUI.ps1'))
$source = $source.Replace('$root = $PSScriptRoot','$root = $testApp').Replace('Join-Path $env:APPDATA ''OptimizerPC''','$testCfg')
$source = $source.Replace('$hw = Get-HwInfo','$hw = @{ Build = 26100; Edition = "Professional"; Vendors = @("nvidia"); HasEthernet = $true }')
$source = $source.Replace('function Get-SystemLine {','function Get-SystemLine { return "Test PC";')
$source = $source.Replace('$ErrorActionPreference = ''Continue''','$ErrorActionPreference = ''Stop''')
$source = $source.Replace('    Show-Fatal $_','    throw').Replace('[void]$window.ShowDialog()', '$null = $window.Title')
$global:OptLang = 'ru'
. ([scriptblock]::Create($source))
$OptJournalFile = Join-Path $testCfg 'undo.json'
$script:live = @{ Done=$true; Series=@(
    [pscustomobject]@{ Cpu=1; Gpu=20; Commit=40; Ram=8 }
    [pscustomobject]@{ Cpu=25; Gpu=40; Commit=55; Cores=@{ '0,1'=82 }; Sensors=@{}; Ram=5; Video=1050; Mhz=3400; Net=8; Disk=7 }
) }
$script:runs = @([pscustomobject]@{ Csv='20261212-120000-test.csv'; Stats=@{ Application='fixture.exe'; AverageFps=120; Low1Fps=72; Low01Fps=50; P99Ms=14 } })
function Test-CaptureTool { return $false }
$script:overview = [pscustomobject]@{ FreeGB=25; PageOff=$true; Time='10:00'; Displays=@(); Recorders=@(); Available=8; Commit=55; MaxCpu=100 }
foreach ($language in 'ru','en') {
    $global:OptLang = $language
    Apply-Lang
    foreach ($section in $navKeys) {
        Open-WorkspacePage $section
        Show-Current
        $window.Content.Measure([Windows.Size]::new(1084,720))
        $window.Content.Arrange([Windows.Rect]::new(0,0,1084,720))
        $window.Content.UpdateLayout()
        Check "$language loads $section" ($ui.List.Children.Count -gt 0 -and $ui.CatTitle.Text -and $ui.Nav.SelectedIndex -eq [array]::IndexOf($navKeys,$section))
    }
    $ui.Search.Text = 'PcieLinkPower'
    Check "$language searches by option id" ($ui.List.Children.Count -eq 1)
    $ui.Search.Text = 'no-matching-option-3990'
    Check "$language empty search has help" ($ui.ClearSearch.Visibility -eq 'Visible' -and $ui.List.Children[0] -is [Windows.Controls.TextBlock])
    $ui.ClearSearch.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Check "$language clear search returns to tools" (-not $ui.Search.Text -and (Test-Page 'tools') -and $ui.ClearSearch.Visibility -eq 'Collapsed')
    Set-QuickSelection @('GamingTweaks','CreateRestorePoint')
    $ui.BtnClear.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Check "$language footer clears selection" (-not $ui.BtnRun.IsEnabled -and -not $ui.BtnClear.IsEnabled -and -not (Get-SelectionSummary $state $problem).Total)
    Open-WorkspacePage 'overview'
    $window.Content.Measure([Windows.Size]::new(884,560))
    $window.Content.Arrange([Windows.Rect]::new(0,0,884,560))
    $window.Content.UpdateLayout()
    Check "$language compact layout" ($ui.BtnRun.ActualWidth -gt 100 -and $ui.Nav.ActualHeight -gt 250 -and $ui.Scroll.ActualWidth -gt 600)
    Set-Busy $true
    Check "$language run panel replaces settings" ($ui.MainPanel.Visibility -eq 'Collapsed' -and $ui.RunPanel.Visibility -eq 'Visible')
    Set-Busy $false
    Open-WorkspacePage 'internet'
    $script:reviewPage = 'internet'
    $script:review = @([pscustomobject]@{ Idle=@{Average=25;Loss=0;Received=12;Count=12;Jitter=3}; Requested=$true; Loaded=@{Average=35;Loss=0;Received=7;Count=7;Jitter=5} })
    Show-Current
    Check "$language load test" ($ui.List.Children.Count -ge 7)
    $script:review = @()
    Open-WorkspacePage 'maintenance'
    $script:reviewPage = 'maintenance'
    $script:reviewTask = 'cache'
    $script:review = @([pscustomobject]@{Files=@('file');Bytes=1200;Name='Temp'})
    Show-Current
    Check "$language cleanup unchecked" ($script:cacheChecks.Count -eq 1 -and -not $script:cacheChecks[0].IsChecked)
    $script:review = @()
}
Open-WorkspacePage 'monitor'
$script:live = $null
Start-LiveChart
$watch = [Diagnostics.Stopwatch]::StartNew()
while (-not $script:live.Done -and $watch.Elapsed.TotalSeconds -lt 15) {
    if ($script:live.Series.Count -ge 2) { $script:live.Stop = $true }
    Start-Sleep -Milliseconds 100
}
Check 'real asynchronous sampler can be stopped' ($script:live.Done -and -not $script:live.Failed -and $script:live.Series.Count -ge 2)
Update-LiveChart
$script:liveTimer.Stop()
$bgTimer.Stop()
$trend = New-Trend @(@{Cpu=50},@{Cpu=40},@{Cpu=$null},@{Cpu=10},@{Cpu=20}) 'Cpu' '#ffffff'
Check 'trend breaks at missing readings' ($trend.Data.Figures.Count -eq 3 -and $trend.Data.Figures[0].Segments.Count -eq 1)
$trend = New-Trend @(@{Cpu=$null}) 'Cpu' '#ffffff'
Check 'no data produces no lines' ($trend.Data.Figures.Count -eq 0)
function New-SubWindow {
    $fake = [pscustomobject]@{ Content = $null }
    $fake | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value {
        $card = $this.Content.Children[1].Content.Children | Where-Object { $_ -is [Windows.Controls.Border] -and $_.Child.Children[1].Tag -eq 'GamingTweaks' }
        $card.Child.Children[1].IsChecked = $false
        $card.Child.Children[1].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        return $script:confirmReview
    }
    return $fake
}
Set-QuickSelection @('GamingTweaks','CreateRestorePoint')
$script:confirmReview = $false
$ui.BtnPlan.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
Check 'cancel review keeps original selection' ($state.GamingTweaks -and $state.CreateRestorePoint)
$script:confirmReview = $true
Show-Plan
Check 'done changes only reviewed options' (-not $state.GamingTweaks -and $state.CreateRestorePoint -and $ui.Summary.Text -match '1$')
function Save-Choice { }
$window.Close()
[Console]::WriteLine("passed: $global:TestPasses, failed: $global:TestFails")
exit ([int]($global:TestFails -gt 0))
