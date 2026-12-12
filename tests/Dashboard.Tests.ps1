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
# The off-screen host never owns a native window.
$source = $source.Replace('$sw.Owner = $window','$sw.Owner = $null')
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
Check 'default follows Windows until an explicit choice' ($script:themeName -eq 'Matrix' -and $script:rainEnabled -eq [Windows.SystemParameters]::ClientAreaAnimation)
Check 'explicit rain overrides disabled Windows animations' (Get-RainPreference $true $false)
Check 'explicit off overrides enabled Windows animations' (-not (Get-RainPreference $false $true))
Check 'missing rain preference respects reduced motion' (-not (Get-RainPreference $null $false))
$script:rainEnabled = $true
$picker = New-AppearancePanel
$picker.Tiles.Children[3].IsChecked = $true
Check 'classic disables digital rain' (-not $picker.Rain.IsEnabled)
$picker.Tiles.Children[2].IsChecked = $true
Check 'terminal restores rain control' $picker.Rain.IsEnabled
$script:systemParts = @('PC','CPU model','GPU model','16 GB','Windows 11')
foreach ($theme in 'Classic','Ice','Amber','Matrix') {
    $script:themeName = $theme
    Set-Appearance
    Apply-Lang
    Open-WorkspacePage 'overview'
    $window.Content.Measure([Windows.Size]::new(884,560))
    $window.Content.Arrange([Windows.Rect]::new(0,0,884,560))
    $window.Content.UpdateLayout()
    Check "background follows $theme" (($ui.RainLayer.Children.Count -gt 0) -eq ($theme -ne 'Classic'))
    Check "accent follows $theme" ($ui.BtnRun.Background.Color -eq [Windows.Media.ColorConverter]::ConvertFromString($script:palettes[$theme][0]))
    Check "layout follows $theme" (($ui.ClockPanel.Visibility -eq 'Visible') -eq ($theme -ne 'Classic'))
    $dialog = New-SubWindow 'test' 410 360
    Check "dialogs follow $theme" ($dialog.FontFamily.Source -eq $window.FontFamily.Source)
    $dialog.Close()
}
function Wait-UiTicks([int]$milliseconds) {
    $frame = New-Object Windows.Threading.DispatcherFrame
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [timespan]::FromMilliseconds($milliseconds)
    $timer.Add_Tick({ $frame.Continue = $false })
    $timer.Start()
    try { [Windows.Threading.Dispatcher]::PushFrame($frame) } finally { $timer.Stop() }
}
Set-RainMotion $ui.RainLayer $true
Wait-UiTicks 160
$firstY = $ui.RainLayer.Children[0].RenderTransform.Y
Wait-UiTicks 360
Check 'animated rain changes position over time' ([math]::Abs($ui.RainLayer.Children[0].RenderTransform.Y - $firstY) -gt 1)
Check 'animation starts on the decorative layer' $ui.RainLayer.Children[0].RenderTransform.HasAnimatedProperties
Update-DigitalRain
Check 'inactive dashboard stops animation and clock' (-not $ui.RainLayer.Children[0].RenderTransform.HasAnimatedProperties -and -not $script:clockTimer.IsEnabled)
$firstColumn = $ui.RainLayer.Children[0]
Open-WorkspacePage 'advisor'
Check 'rain layer survives navigation' ($ui.RainLayer.Children[0] -eq $firstColumn -and -not $ui.RainLayer.IsHitTestVisible)
$script:rainEnabled = $false
Set-Appearance
Show-Overview
Check 'rain can be removed entirely' ($ui.RainLayer.Children.Count -eq 0)
function Write-JsonFile($path,$obj) { if ($path -eq $prefFile) { $script:testPreferences = $obj } }
Save-Pref
Check 'saves appearance with user preferences' ($script:testPreferences.Theme -eq 'Matrix' -and $script:testPreferences.Rain -eq $false -and $script:testPreferences.Lang -eq $global:OptLang -and $script:testPreferences.ContainsKey('AutoFetch'))
$script:rainEnabled = $true
Set-Appearance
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
    & {
        $fakeRun = [pscustomobject]@{ Id=('a'*32); Time='2026-12-12T10:00:00'; Options=@('GamingTweaks','Steam','StartupBatch','App_Clipchamp')
            Results=@{GamingTweaks='done';Steam='manual';StartupBatch='done';App_Clipchamp='done'} }
        function Read-JsonFile { @{History=@($fakeRun)} }
        $script:lastCheck = '10:01:00'
        $script:observed = @{GamingTweaks=$false;StartupBatch=$false;App_Clipchamp=$false}
        Open-WorkspacePage 'history'
        $script:run = @{ResultId=$fakeRun.Id;Done=$true}
        $ui.BtnResults.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        $retryButton = $ui.List.Children[3].Children[0]
        Check "$language opens results of the completed run" ($ui.ShellPath.Text -like '*/history/results' -and $retryButton.Tag.Count -eq 1 -and $retryButton.Tag[0] -eq 'GamingTweaks')
        Set-QuickSelection @('Steam')
        $preview = New-RetryReview @('GamingTweaks','App_Clipchamp','Steam')
        Check "$language preview leaves current plan intact" ($state.Steam -and -not $state.GamingTweaks -and $preview.Checks.Count -eq 2 -and $preview.Checks.Tag -contains 'GamingTweaks' -and $preview.Checks.Tag -contains 'CreateRestorePoint')
        function New-SubWindow {
            $fake = [pscustomobject]@{ Content = $null }
            $fake | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value { return $script:retryChoice }
            return $fake
        }
        $script:retryChoice = $false
        $retryButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        Check "$language cancel retry preserves plan" ($state.Steam -and -not $state.GamingTweaks)
        $script:retryChoice = $true
        $retryButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        Check "$language accept retry stages only proposed settings" ($state.GamingTweaks -and $state.CreateRestorePoint -and -not $state.Steam -and -not $state.App_Clipchamp -and -not $state.StartupBatch)
        $ui.List.Children[0].Children[0].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        Check "$language returns to history" (-not $script:resultId -and $ui.ShellPath.Text -like '*/history')
        $script:run = $null
    }
    Open-WorkspacePage 'advisor'
    foreach ($tab in 'portable','compare','hardware','plan') {
        $script:advisorTab = $tab
        Show-Current
        Check "$language loads advisor $tab" ($ui.List.Children.Count -gt 2)
    }
    Open-WorkspacePage 'tools'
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
# Run real progress timer and split a multibyte event across two reads.
& {
    function Start-StateCheck { }
    function Start-OverviewScan { }
    $streamFile = [IO.Path]::GetTempFileName()
    try {
        $script:run = @{File=$streamFile;Offset=[long]0;Done=$false;Proc=@{HasExited=$false}}
        Set-Busy $true
        $events = @('{"t":"start","n":2}', '{"t":"step","i":1,"n":2,"text":"Проверка"}', '{"t":"done","runId":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","restart":false}')
        $utf = [Text.UTF8Encoding]::new($false)
        [IO.File]::WriteAllText($streamFile, ($events[0] + [char]10 + $events[1].Substring(0,$events[1].Length-2)), $utf)
        $runTimer.Start()
        Wait-UiTicks 675
        Check 'progress timer preserves incomplete event' ($script:run.Offset -eq ($events[0].Length+1) -and -not $script:run.Done)
        [IO.File]::AppendAllText($streamFile, ($events[1].Substring($events[1].Length-2) + [char]10 + $events[2] + [char]10), $utf)
        Wait-UiTicks 675
        Check 'progress completion opens correct result link' ($script:run.Done -and -not $runTimer.IsEnabled -and $ui.BtnResults.Visibility -eq 'Visible' -and $script:run.ResultId -eq ('a'*32) -and $ui.RunLog.Children.Count -eq 1)
    } finally {
        $runTimer.Stop()
        $script:run = $null
        [IO.File]::Delete($streamFile)
        Set-Busy $false
    }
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
# Run the modal startup callbacks without an interactive desktop.
function Start-Background($work,$done,$arg) {
    $row = [pscustomobject]@{ Id=('a'*64); Kind='run'; Label='Sample'; Detail='HKCU'; Enabled=$true }
    & $done @([pscustomobject]@{ Token=$arg; Data=@{Rows=@($row);Services=@()} })
}
function New-SubWindow {
    $fake = [pscustomobject]@{ Content = $null }
    $fake | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value {
        $script:startupSession.Checks[0].IsChecked = $true
        return $true
    }
    return $fake
}
Set-QuickSelection @()
Show-Startup
$request = New-SetupRequest | ConvertTo-Json -Depth 6 | ConvertFrom-Json
Check 'staged startup changes reach setup JSON' ($request.Toggles.StartupBatch -and (Test-SetupSelection $request) -and $request.Startup.Count -eq 1 -and $request.Startup[0].Id -eq ('a'*64) -and $request.Startup[0].Enabled -eq $false)
# Exercise the exact request and the confirmation boundary. Never launch an admin process.
function New-SubWindow {
    $fake = [pscustomobject]@{ Content = $null }
    $fake | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value {
        $script:reviewText = $this.Content.Children[1].Content.Children[0].Text
        return $script:confirmRequest
    }
    return $fake
}
function Save-Choice { }
function Start-Run { $script:run = @{ Done=$false } }
function Write-JsonFile($path,$obj) { $script:submitted = $obj }
$script:confirmRequest = $false
Invoke-SelectedPlan
Check 'cancel confirmation blocks handoff' (-not $script:submitted -and $script:reviewText -match 'Sample')
$script:confirmRequest = $true
Invoke-SelectedPlan
Check 'confirmed request hands off only the reviewed startup item' ($script:submitted.Startup.Count -eq 1 -and $script:submitted.Toggles.StartupBatch -and $script:run.SettingsPath)
$script:run = $null
Set-QuickSelection @()
Check 'cleared batch sends no startup IDs' ((New-SetupRequest).Startup.Count -eq 0)
function Save-Choice { }
$window.Close()
[Console]::WriteLine("passed: $global:TestPasses, failed: $global:TestFails")
exit ([int]($global:TestFails -gt 0))
