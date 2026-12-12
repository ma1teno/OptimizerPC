# ==================================================================
#  ОПТИМИЗАЦИЯ ПК — графический интерфейс
#  Запускается из OptimizerPC.exe или OptimizerPC.bat. Список настроек — в Options.ps1.
#  Настройка и откат идут в отдельном процессе с правами администратора,
#  а ход работы и вопросы показываются здесь, в окне.
# ==================================================================

param([string]$AppHome = '')

$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$root = $PSScriptRoot
if (-not $AppHome) { $AppHome = $env:OPTPC_HOME }
if (-not $AppHome) { $AppHome = $root }
try { $AppHome = [System.IO.Path]::GetFullPath($AppHome).TrimEnd('\') } catch { $null = $_ }
$cfgDir = Join-Path $env:APPDATA 'OptimizerPC'
$prefFile = Join-Path $cfgDir 'prefs.json'
$choiceFile = Join-Path $cfgDir 'choice.json'

# Сохранённый язык
try {
    if (Test-Path -LiteralPath $prefFile) {
        $pref = Get-Content -LiteralPath $prefFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($pref.Lang -in 'ru', 'en') { $global:OptLang = $pref.Lang }
    }
} catch { $null = $_ }

. (Join-Path $root 'Common.ps1')
. (Join-Path $root 'Options.ps1')
. (Join-Path $root 'StartupApps.ps1')
. (Join-Path $root 'Performance-GUI.ps1')
. (Join-Path $root 'Overview.ps1')
. (Join-Path $root 'Studio.ps1')
. (Join-Path $root 'Utilities.ps1')
. (Join-Path $root 'Updates.ps1')
. (Join-Path $root 'Measure.ps1')
$script:OptGameExecutable = [string]$pref.GameExecutable
$script:autoFetch = $pref.AutoFetch -is [bool] -and $pref.AutoFetch

function Show-Fatal($err) {
    try {
        New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
        "$(Get-Date -Format s)`r`n$($err | Out-String)`r`n$($err.ScriptStackTrace)" | Set-Content -LiteralPath (Join-Path $cfgDir 'error.txt') -Encoding UTF8
    } catch { $null = $_ }
    [System.Windows.MessageBox]::Show((T "Ошибка запуска приложения:`n`n$($err.Exception.Message)`n`nПодробности: $cfgDir\error.txt" "The app failed to start:`n`n$($err.Exception.Message)`n`nDetails: $cfgDir\error.txt"), 'OptimizerPC', 'OK', 'Error') | Out-Null
}

try {

$hw = Get-HwInfo

# ------------------------------------------------------------------
#  Внешний вид
# ------------------------------------------------------------------
$styles = @'
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Width="46" Height="26">
              <Border x:Name="Track" CornerRadius="13" Background="#2A2F3B"/>
              <Ellipse x:Name="Knob" Width="20" Height="20" Fill="#C9CEDA" HorizontalAlignment="Left" Margin="3,0,0,0"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="#3982D6"/>
                <Setter TargetName="Knob" Property="Fill" Value="#FFFFFF"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Track" Property="Background" Value="#1E222B"/>
                <Setter TargetName="Knob" Property="Fill" Value="#3A3F4B"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#E8EAF0"/>
      <Setter Property="Background" Value="#20242E"/>
      <Setter Property="Padding" Value="18,10"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Nav" TargetType="ListBoxItem">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="B" CornerRadius="10" Padding="12,7" Margin="0,0,0,2" Background="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#1A1E27"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="#173D40"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Bar" TargetType="ProgressBar">
      <Setter Property="Height" Value="8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" CornerRadius="4" Background="#20242E"/>
              <Border x:Name="PART_Indicator" CornerRadius="4" Background="#3982D6" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True" Orientation="{TemplateBinding Orientation}">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border CornerRadius="4" Background="#343947"/>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
'@

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OptimizerPC" Width="1180" Height="810" MinWidth="900" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#0E1015" Foreground="#E8EAF0"
        FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
$styles
  </Window.Resources>

  <Grid Margin="20,16,20,16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <Grid Grid.Row="0" Margin="0,0,0,20">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0">
        <StackPanel Orientation="Horizontal">
          <TextBlock Text="&#xE9D9;" FontFamily="Segoe MDL2 Assets" Foreground="#55DFBE" FontSize="26" Margin="0,6,10,0"/>
          <TextBlock x:Name="AppTitle" FontSize="26" FontWeight="SemiBold"/>
          <TextBlock x:Name="AppVer" FontSize="13" Foreground="#5D6375" Margin="10,0,0,4" VerticalAlignment="Bottom"/>
        </StackPanel>
        <TextBlock x:Name="SysLine" Foreground="#A2B0C7" Margin="0,4,0,0" TextWrapping="Wrap"/>
      </StackPanel>
      <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Top">
        <Border Background="#1B2230" CornerRadius="9" Padding="12,7" Margin="0,0,12,0">
          <Grid Width="180">
            <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" VerticalAlignment="Center" Foreground="#A1B2CC"/>
            <TextBlock x:Name="Placeholder" Foreground="#A1B2CC" Margin="23,0,0,0" IsHitTestVisible="False"/>
            <TextBox x:Name="Search" Margin="21,0,0,0" Foreground="White" Background="Transparent" BorderThickness="0" CaretBrush="White" MaxLength="80"/>
          </Grid>
        </Border>
        <Button x:Name="BtnUpdate" Style="{StaticResource Btn}" Padding="12,6" Margin="0,0,10,0" Background="#3A2F12" Foreground="#F2C14E" Visibility="Collapsed"/>
        <Button x:Name="BtnRu" Style="{StaticResource Btn}" Content="RU" Padding="12,6" Margin="0,0,6,0"/>
        <Button x:Name="BtnEn" Style="{StaticResource Btn}" Content="EN" Padding="12,6"/>
      </StackPanel>
    </Grid>

    <Grid Grid.Row="1">
      <Grid x:Name="MainPanel">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="240"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <ListBox x:Name="Nav" Grid.Column="0" Background="Transparent" BorderThickness="0"
                 ItemContainerStyle="{StaticResource Nav}" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
        <Border Grid.Column="1" Margin="18,0,0,0" CornerRadius="14" Background="#171A22">
          <Grid>
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
            </Grid.RowDefinitions>
            <TextBlock x:Name="CatTitle" Grid.Row="0" FontSize="18" FontWeight="SemiBold" Margin="22,18,22,8"/>
            <ScrollViewer x:Name="Scroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="22,0,14,18">
              <StackPanel x:Name="List"/>
            </ScrollViewer>
          </Grid>
        </Border>
      </Grid>

      <Border x:Name="RunPanel" CornerRadius="14" Background="#171A22" Visibility="Collapsed">
        <Grid Margin="24,20,24,20">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <TextBlock x:Name="RunTitle" Grid.Row="0" FontSize="20" FontWeight="SemiBold"/>
          <TextBlock x:Name="RunStep" Grid.Row="1" Foreground="#A2B0C7" Margin="0,6,0,12" TextWrapping="Wrap"/>
          <ProgressBar x:Name="RunBar" Grid.Row="2" Style="{StaticResource Bar}" Minimum="0" Maximum="1" Value="0"/>
          <TextBlock x:Name="RunSub" Grid.Row="3" Foreground="#5D6375" FontSize="12" Margin="0,6,0,10"/>
          <Border Grid.Row="4" CornerRadius="10" Background="#12151C" Padding="14,10">
            <ScrollViewer x:Name="RunScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <StackPanel x:Name="RunLog"/>
            </ScrollViewer>
          </Border>
          <StackPanel Grid.Row="5" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
            <Button x:Name="BtnReport" Style="{StaticResource Btn}" Margin="0,0,10,0" Visibility="Collapsed"/>
            <Button x:Name="BtnBack" Style="{StaticResource Btn}" Margin="0,0,10,0" Visibility="Collapsed"/>
            <Button x:Name="BtnRestart" Style="{StaticResource Btn}" Background="#3982D6" Foreground="White" FontWeight="SemiBold" Visibility="Collapsed"/>
          </StackPanel>
        </Grid>
      </Border>
    </Grid>

    <Grid Grid.Row="2" Margin="0,18,0,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <TextBlock x:Name="Summary" Grid.Column="0" VerticalAlignment="Center" Foreground="#A2B0C7"/>
      <StackPanel x:Name="BottomBar" Grid.Column="1" Orientation="Horizontal">
        <TextBlock x:Name="PresetLabel" Foreground="#A2B0C7" VerticalAlignment="Center" Margin="0,0,10,0"/>
        <Button x:Name="BtnMin" Style="{StaticResource Btn}" Padding="14,10" Margin="0,0,4,0"/>
        <Button x:Name="BtnDefaults" Style="{StaticResource Btn}" Padding="14,10" Margin="0,0,4,0"/>
        <Button x:Name="BtnMax" Style="{StaticResource Btn}" Padding="14,10" Margin="0,0,16,0"/>
        <Button x:Name="BtnRun" Style="{StaticResource Btn}" Background="#3982D6" Foreground="White" FontWeight="SemiBold"/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
"@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'Search','Placeholder','AppTitle', 'AppVer', 'SysLine', 'BtnUpdate', 'BtnRu', 'BtnEn', 'MainPanel', 'Nav', 'CatTitle', 'Scroll', 'List',
               'RunPanel', 'RunTitle', 'RunStep', 'RunBar', 'RunSub', 'RunScroll', 'RunLog', 'BtnReport', 'BtnBack', 'BtnRestart',
               'Summary', 'BottomBar', 'PresetLabel', 'BtnMin', 'BtnDefaults', 'BtnMax', 'BtnRun') { $ui[$n] = $window.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri](Join-Path $root 'app.ico')) } catch { $null = $_ }

function Brush([string]$c) { $bc.ConvertFromString($c) }
function Thick([double]$l, [double]$t, [double]$r, [double]$b) { [System.Windows.Thickness]::new($l, $t, $r, $b) }

# Отдельное окно в том же стиле (диагностика, автозагрузка, откат)
function New-SubWindow([string]$title, [int]$w, [int]$h) {
    $sw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="$w" Height="$h" Background="#0E1015" Foreground="#E8EAF0" FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
$styles
  </Window.Resources>
</Window>
"@)))
    $sw.Title = $title; $sw.Owner = $window
    $sw.WindowStartupLocation = [System.Windows.WindowStartupLocation]::CenterOwner
    if ($window.Icon) { $sw.Icon = $window.Icon }
    return $sw
}

# ------------------------------------------------------------------
#  Фоновые задачи (проверки, диагностика, обновления) — окно не зависает
# ------------------------------------------------------------------
$script:bgJobs = New-Object System.Collections.ArrayList
$bgTimer = New-Object System.Windows.Threading.DispatcherTimer
$bgTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$bgTimer.Add_Tick({
    foreach ($job in @($script:bgJobs)) {
        if (-not $job.Handle.IsCompleted) { continue }
        [void]$script:bgJobs.Remove($job)
        $res = $null
        try { $res = @($job.Ps.EndInvoke($job.Handle)) } catch { $null = $_ }
        try { $job.Ps.Runspace.Close(); $job.Ps.Dispose() } catch { $null = $_ }
        try { & $job.Done $res } catch { $null = $_ }
    }
    if (-not $script:bgJobs.Count) { $bgTimer.Stop() }
})
# $work получает ($root, $lang, $arg) и работает в отдельном потоке; то, что он вернул, попадает в $done
function Start-Background([scriptblock]$work, [scriptblock]$done, $arg = $null) {
    $ps = [powershell]::Create()
    $ps.Runspace = [runspacefactory]::CreateRunspace()
    $ps.Runspace.Open()
    [void]$ps.AddScript($work.ToString()).AddArgument($root).AddArgument($global:OptLang).AddArgument($arg)
    [void]$script:bgJobs.Add(@{ Ps = $ps; Handle = $ps.BeginInvoke(); Done = $done })
    $bgTimer.Start()
}

# ------------------------------------------------------------------
#  Состояние переключателей
# ------------------------------------------------------------------
$state = @{}
$problem = @{}
$script:applied = @{}       # пункт -> уже применён (бейдж «уже так»)
$script:appxPresent = $null # приложение Store -> установлено ли
function Update-Problems {
    foreach ($o in $Options) {
        $problem[$o.Name] = if ($o.Requires) { Get-RequirementProblem $o.Requires $hw } else { $null }
        if ($o.Kind -eq 'Remove' -and $script:appxPresent -and -not $script:appxPresent[$o.Name]) { $problem[$o.Name] = T 'Не установлено' 'Not installed' }
    }
}
Update-Problems
foreach ($o in $Options) { $state[$o.Name] = Get-OptDefault $o $hw }
$saved = Read-JsonFile $choiceFile
if ($saved) { foreach ($prop in $saved.PSObject.Properties) { if ($prop.Name -notlike 'Pause*' -and $prop.Value -is [bool] -and $state.ContainsKey($prop.Name) -and -not $problem[$prop.Name]) { $state[$prop.Name] = [bool]$prop.Value } } }

function Save-Choice { try { Write-JsonFile $choiceFile $state } catch { $null = $_ } }
function Save-Pref { try { Write-JsonFile $prefFile @{ Lang = $global:OptLang; AutoFetch = $script:autoFetch; GameExecutable = $script:OptGameExecutable } } catch { $null = $_ } }

function Get-SystemLine {
    try {
        $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name -replace '\(R\)|\(TM\)|CPU|Processor|\d+-Core', '' -replace '\s+', ' '
        $gpu = ($hw.Gpus | ForEach-Object { $_.Name -replace 'NVIDIA GeForce |AMD Radeon\(TM\) |\(R\)' }) -join ' + '
        $os  = (Get-CimInstance Win32_OperatingSystem).Caption -replace 'Майкрософт |Microsoft ', ''
        $kind = if ($hw.IsLaptop) { T 'Ноутбук' 'Laptop' } else { T 'ПК' 'Desktop' }
        return ("{0} · {1} · {2} · {3} {4} · {5}" -f $kind, $cpu.Trim(), $gpu, $hw.RamGB, (T 'ГБ ОЗУ' 'GB RAM'), $os)
    } catch { return 'Windows' }
}

function New-Text([string]$text, [double]$size, [string]$color, [string]$weight = 'Normal') {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $text; $tb.FontSize = $size; $tb.TextWrapping = [System.Windows.TextWrapping]::Wrap
    $tb.Foreground = Brush $color
    $tb.FontWeight = if ($weight -eq 'SemiBold') { [System.Windows.FontWeights]::SemiBold } else { [System.Windows.FontWeights]::Normal }
    return $tb
}
function New-Badge([string]$text, [string]$bg, [string]$fg) {
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = [System.Windows.CornerRadius]::new(6); $b.Padding = Thick 7 1 7 1; $b.Margin = Thick 10 0 0 0
    $b.Background = Brush $bg; $b.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $b.Child = (New-Text $text 11 $fg)
    return $b
}
function New-Card {
    $card = New-Object System.Windows.Controls.Border
    $card.CornerRadius = [System.Windows.CornerRadius]::new(12); $card.Padding = Thick 16 12 16 12; $card.Margin = Thick 0 0 0 8
    $card.Background = Brush '#1B1F28'
    return $card
}
function New-TwoColumns {
    $grid = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
    $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2)
    return $grid
}
function New-GroupHeader([string]$text) {
    $h = New-Text $text 13 '#3982D6' 'SemiBold'
    $h.Margin = Thick 2 10 0 8
    return $h
}
function New-ScrollList {
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    $sv.HorizontalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Disabled
    $sv.Content = New-Object System.Windows.Controls.StackPanel
    return $sv
}
# Сетка окна: пояснение сверху, список, (кнопки снизу)
function New-DialogGrid([string]$intro, [switch]$WithButtons) {
    $grid = New-Object System.Windows.Controls.Grid
    $grid.Margin = Thick 22 18 22 18
    $rows = @('Auto', 'Star'); if ($WithButtons) { $rows += 'Auto' }
    foreach ($h in $rows) {
        $rd = New-Object System.Windows.Controls.RowDefinition
        $rd.Height = if ($h -eq 'Star') { [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) } else { [System.Windows.GridLength]::Auto }
        $grid.RowDefinitions.Add($rd)
    }
    $t = New-Text $intro 13 '#A2B0C7'; $t.Margin = Thick 0 0 0 12
    [void]$grid.Children.Add($t)
    $sv = New-ScrollList
    [System.Windows.Controls.Grid]::SetRow($sv, 1)
    [void]$grid.Children.Add($sv)
    return @{ Grid = $grid; Panel = $sv.Content }
}

$navKeys = @('overview','monitor','frames','internet','maintenance','history') + @($Categories | ForEach-Object Key) + 'tools'
$navNames = @{
    overview = @('Обзор','Overview'); monitor = @('Мониторинг','Monitor'); frames = @('Замер FPS','Frame capture')
    internet = @('Проверка сети','Network tests'); maintenance = @('Фон и очистка','Apps & cleanup')
    history = @('История и откат','History & undo'); tools = @('Инструменты','Tools')
}
$navIcons = @(0xE80F,0xE9D9,0xE7FC,0xE968,0xE74D,0xE81C,0xECAA,0xE7F8,0xE7FC,0xE767,0xE77B,0xE74D,0xE770,0xE90F)

function Update-Summary {
    $avail = @($Options | Where-Object { -not $problem[$_.Name] })
    $on = @($avail | Where-Object { $state[$_.Name] }).Count
    $ui.Summary.Text = (T 'Включено: {0} из {1}' 'Enabled: {0} of {1}') -f $on, $avail.Count
    for ($i = 0; $i -lt $navKeys.Count; $i++) {
        $key = $navKeys[$i]
        $item = $ui.Nav.Items[$i]
        if ($navNames[$key]) {
            $item.Children[1].Text = T $navNames[$key][0] $navNames[$key][1]
        } else {
            $item.Children[1].Text = if ($key -eq 'games') { T 'Игры и графика' 'Games & graphics' } else { Get-CatTitle $key }
            $count = @($avail | Where-Object { $_.Cat -eq $key -and $state[$_.Name] }).Count
            $item.Children[2].Text = if ($count) { "$count" } else { '' }
        }
    }
    $ui.BtnRun.IsEnabled = $on -gt 0
}

function New-OptionCard($o) {
    $card = New-Card
    $why = $problem[$o.Name]
    $grid = New-TwoColumns

    $text = New-Object System.Windows.Controls.StackPanel
    $head = New-Object System.Windows.Controls.WrapPanel
    [void]$head.Children.Add((New-Text (Get-OptTitle $o) 15 '#E8EAF0' 'SemiBold'))
    if ($why) { [void]$head.Children.Add((New-Badge $why '#2A2F3B' '#A3A9B8')) }
    else {
        if ($o.Optional -and $o.Kind -eq 'Toggle') { [void]$head.Children.Add((New-Badge (T 'по желанию' 'optional') '#3A2F12' '#F2C14E')) }
        if ($script:applied[$o.Name]) { [void]$head.Children.Add((New-Badge (T '✓ уже так' '✓ already set') '#14301F' '#6FD49A')) }
    }
    [void]$text.Children.Add($head)
    $desc = Get-OptDesc $o
    if ($desc) { $d = New-Text $desc 13 '#A2B0C7'; $d.Margin = Thick 0 3 24 0; [void]$text.Children.Add($d) }
    [System.Windows.Controls.Grid]::SetColumn($text, 0)

    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle'); $cb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $cb.IsChecked = [bool]$state[$o.Name]; $cb.Tag = $o.Name
    $cb.Add_Click({ param($s) $state[$s.Tag] = [bool]$s.IsChecked; Update-Summary })
    [System.Windows.Controls.Grid]::SetColumn($cb, 1)

    [void]$grid.Children.Add($text); [void]$grid.Children.Add($cb)
    $card.Child = $grid
    if ($why) {
        $cb.IsEnabled = $false; $card.Opacity = 0.55
    } else {
        $card.Cursor = [System.Windows.Input.Cursors]::Hand
        $card.Add_MouseLeftButtonUp({ param($s)
            $t = $s.Child.Children[1]
            if (-not $t.IsMouseOver) { $t.IsChecked = -not $t.IsChecked; $state[$t.Tag] = [bool]$t.IsChecked; Update-Summary } })
    }
    return $card
}

function Show-Category([string]$key) {
    $ui.CatTitle.Text = Get-CatTitle $key
    $ui.List.Children.Clear()
    if ($key -eq 'games') { [void]$ui.List.Children.Add((New-PerformanceControls)) }
    $hintText = switch ($key) {
        'programs' { T 'Отметь, что поставить. Всё скачивается с официальных источников через winget (встроен в Windows 11).' 'Pick what to install. Everything comes from official sources via winget (built into Windows 11).' }
        'apps'     { T 'Приложения удаляются у всех пользователей и из образа Windows, чтобы не вернулись. Xbox и Microsoft Store не трогаются. Вернуть: Инструменты → «Откатить настройку» или из Store.' 'Apps are removed for all users and from the Windows image so they do not come back. Xbox and the Microsoft Store are kept. To restore: Tools → "Undo setup" or the Store.' }
        default    { $null }
    }
    if ($hintText) { $hint = New-Text $hintText 13 '#A2B0C7'; $hint.Margin = Thick 0 0 0 10; [void]$ui.List.Children.Add($hint) }
    if ($key -eq 'programs') {
        foreach ($g in $ProgramGroups) {
            [void]$ui.List.Children.Add((New-GroupHeader $(if ($global:OptLang -eq 'en') { $g.En } else { $g.Ru })))
            foreach ($o in @($Options | Where-Object { $_.Kind -eq 'Program' -and $_.Group -eq $g.Key })) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
        }
    } else {
        foreach ($o in @($Options | Where-Object Cat -eq $key)) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
    }
    $ui.Scroll.ScrollToTop()
}

# ------------------------------------------------------------------
#  Наборы: Минимум / Рекомендуемые / Максимум (программы не трогаются)
# ------------------------------------------------------------------
function Set-Preset([string]$preset) {
    foreach ($o in $Options) {
        if ($problem[$o.Name]) { $state[$o.Name] = $false; continue }
        $v = Get-OptPreset $o $preset $hw
        if ($null -ne $v) { $state[$o.Name] = [bool]$v }
    }
    Show-Current
    Update-Summary
}

# ------------------------------------------------------------------
#  План: что будет сделано
# ------------------------------------------------------------------
function Get-PlanText {
    $lines = New-Object System.Collections.ArrayList
    if ($state.GameGpuPreference -and -not $problem.GameGpuPreference) { [void]$lines.Add("GPU  ·  $script:OptGameExecutable") }
    $progOn = @($Options | Where-Object { $_.Kind -eq 'Program' -and $state[$_.Name] })
    [void]$lines.Add(((T 'ПРОГРАММЫ — будут установлены ({0}):' 'PROGRAMS - will be installed ({0}):') -f $progOn.Count))
    if ($progOn) { foreach ($p in $progOn) { [void]$lines.Add("   ✔ $(Get-OptTitle $p)") } } else { [void]$lines.Add('   ' + (T '— ничего' '- none')) }
    [void]$lines.Add('')
    foreach ($c in $Categories | Where-Object Key -ne 'programs') {
        $on = @($Options | Where-Object { $_.Cat -eq $c.Key -and $state[$_.Name] -and -not $problem[$_.Name] })
        if ($on) {
            [void]$lines.Add((Get-CatTitle $c.Key).ToUpper() + ':')
            foreach ($o in $on) { [void]$lines.Add("   ✔ $(Get-OptTitle $o)") }
            [void]$lines.Add('')
        }
    }
    $off = @($Options | Where-Object { $_.Kind -eq 'Toggle' -and -not $state[$_.Name] -and -not $problem[$_.Name] })
    if ($off) {
        [void]$lines.Add(((T 'НЕ БУДЕТ СДЕЛАНО ({0}):' 'WILL NOT BE DONE ({0}):') -f $off.Count))
        foreach ($o in $off) { [void]$lines.Add("   — $(Get-OptTitle $o)") }
    }
    return ($lines -join "`n")
}

function Show-Plan {
    $w = New-SubWindow (T 'Что будет сделано' 'What will be done') 620 660
    $sv = New-ScrollList
    $sv.Padding = Thick 22 18 22 18
    $sv.Content = (New-Text (Get-PlanText) 14 '#E8EAF0')
    $w.Content = $sv
    [void]$w.ShowDialog()
}

# ------------------------------------------------------------------
#  Настройка и откат в окне: процесс с правами администратора пишет
#  ход работы в progress.jsonl, окно читает его по таймеру.
# ------------------------------------------------------------------
$script:run = $null
$runTimer = New-Object System.Windows.Threading.DispatcherTimer
$runTimer.Interval = [TimeSpan]::FromMilliseconds(300)

function Add-RunLine([string]$text, [string]$color = '#C9CEDA', [string]$weight = 'Normal', [double]$top = 2) {
    $tb = New-Text $text 13 $color $weight
    $tb.Margin = Thick 0 $top 0 0
    [void]$ui.RunLog.Children.Add($tb)
    while ($ui.RunLog.Children.Count -gt 1500) { $ui.RunLog.Children.RemoveAt(0) }
    $ui.RunScroll.ScrollToEnd()
}

function Set-Busy([bool]$busy) {
    $ui.MainPanel.Visibility = if ($busy) { 'Collapsed' } else { 'Visible' }
    $ui.RunPanel.Visibility = if ($busy) { 'Visible' } else { 'Collapsed' }
    $ui.BottomBar.Visibility = if ($busy) { 'Collapsed' } else { 'Visible' }
    $ui.Summary.Visibility = if ($busy) { 'Collapsed' } else { 'Visible' }
    $ui.Search.IsEnabled = -not $busy
    $ui.BtnRu.IsEnabled = -not $busy; $ui.BtnEn.IsEnabled = -not $busy
}

function Start-Run([string]$scriptName, [string]$extraArgs, [string]$title) {
    $runDir = Join-Path $env:TEMP ('OptimizerPC-run-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $runDir -Force | Out-Null
    $progress = Join-Path $runDir 'progress.jsonl'
    [IO.File]::WriteAllText($progress, '')
    $argLine = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $root $scriptName)`" -Lang $global:OptLang -RunDir `"$runDir`" -GuiPid $PID $extraArgs"
    try { $proc = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $argLine -PassThru -ErrorAction Stop }
    catch {
        [System.Windows.MessageBox]::Show($window, (T 'Нужны права администратора — запуск отменён.' 'Administrator rights are required, cancelled.'), 'OptimizerPC') | Out-Null
        return
    }
    $script:run = @{ Dir = $runDir; File = $progress; Offset = [long]0; Proc = $proc; Done = $false; Exited = 0; Report = ''; ReportDir = ''; Restart = $false }
    $ui.RunLog.Children.Clear()
    $ui.RunTitle.Text = $title
    $ui.RunStep.Text = T 'Запускаю...' 'Starting...'
    $ui.RunSub.Text = ''
    $ui.RunBar.Maximum = 1; $ui.RunBar.Value = 0
    foreach ($b in 'BtnReport', 'BtnBack', 'BtnRestart') { $ui[$b].Visibility = 'Collapsed' }
    Set-Busy $true
    $runTimer.Start()
}

function Complete-Run($ev) {
    $r = $script:run
    if ($r.SettingsPath) { Remove-Item -LiteralPath $r.SettingsPath -ErrorAction Ignore }
    $r.Done = $true
    $runTimer.Stop()
    $ui.RunBar.Value = $ui.RunBar.Maximum
    $ui.RunSub.Text = ''
    foreach ($opt in $Options | Where-Object Name -like 'Pause*') { $state[$opt.Name] = $false }
    if ($ev) {
        $r.Report = [string]$ev.report; $r.ReportDir = [string]$ev.dir; $r.Restart = [bool]$ev.restart
        $manual = @($ev.manual | Where-Object { $_ }).Count
        if ($ev.aborted) {
            $ui.RunTitle.Text = T 'Настройка остановлена' 'Setup stopped'
            $ui.RunStep.Text = T 'Проверь сообщения ниже перед повторным запуском.' 'Check the messages below before retrying.'
        } elseif ($ev.problems -or $manual) {
            $ui.RunTitle.Text = T 'Готово, но не всё получилось' 'Done, but not everything worked'
            $ui.RunStep.Text = (T 'Шагов с ошибками: {0}. Поставить вручную: {1}. Подробности — в отчёте.' 'Steps with errors: {0}. Install by hand: {1}. See the report for details.') -f $ev.problems, $manual
        } else {
            $ui.RunTitle.Text = T 'Всё готово' 'All done'
            $ui.RunStep.Text = T 'Всё применилось.' 'Everything was applied.'
        }
        if ($r.Restart) { $ui.RunStep.Text += ' ' + (T 'Чтобы всё заработало, нужна перезагрузка.' 'A restart is needed for everything to take effect.') }
    } else {
        $ui.RunTitle.Text = T 'Работа прервалась' 'The run was interrupted'
        $ui.RunStep.Text = T 'Процесс завершился раньше времени. Лог — в папке OptimizerPC на рабочем столе.' 'The process ended early. The log is in the OptimizerPC folder on the desktop.'
        $r.ReportDir = Get-ReportDir
    }
    $ui.BtnReport.Visibility = 'Visible'
    $ui.BtnBack.Visibility = 'Visible'
    $ui.BtnRestart.Visibility = if ($r.Restart) { 'Visible' } else { 'Collapsed' }
    Start-StateCheck
    Start-OverviewScan
}

function Invoke-RunEvent($ev) {
    switch ($ev.t) {
        'start'    { $ui.RunBar.Maximum = [math]::Max(1, [int]$ev.n); $ui.RunStep.Text = [string]$ev.text }
        'step'     {
            $ui.RunBar.Maximum = [math]::Max(1, [int]$ev.n); $ui.RunBar.Value = [int]$ev.i - 1
            $ui.RunStep.Text = (T 'Шаг {0} из {1}: {2}' 'Step {0} of {1}: {2}') -f $ev.i, $ev.n, $ev.text
            $ui.RunSub.Text = ''
            Add-RunLine $ev.text '#7FB0FF' 'SemiBold' 10
        }
        'ok'       { Add-RunLine ('✓  ' + $ev.text) '#6FD49A' }
        'warn'     { Add-RunLine ('!  ' + $ev.text) '#F2C14E' }
        'fail'     { Add-RunLine ('✗  ' + $ev.text) '#FF8A80' }
        'info'     { Add-RunLine ('    ' + $ev.text) '#A2B0C7' }
        'progress' { $ui.RunSub.Text = [string]$ev.text }
        'ask' {
            # Пока открыт вопрос, таймер стоит — иначе он покажет его второй раз
            $runTimer.Stop()
            $a = [System.Windows.MessageBox]::Show($window, [string]$ev.text, 'OptimizerPC', 'YesNo', 'Question')
            $yes = ($a -eq 'Yes')
            [IO.File]::WriteAllText((Join-Path $script:run.Dir "answer-$($ev.id).txt"), $(if ($yes) { 'yes' } else { 'no' }))
            Add-RunLine ('?  ' + $ev.text + ' — ' + $(if ($yes) { T 'да' 'yes' } else { T 'нет' 'no' })) '#C9CEDA'
            $runTimer.Start()
        }
        'done'     { Complete-Run $ev }
    }
}

$runTimer.Add_Tick({
    $r = $script:run
    if (-not $r -or $r.Done) { $runTimer.Stop(); return }
    try {
        $fs = [IO.File]::Open($r.File, 'Open', 'Read', 'ReadWrite')
        try {
            $len = $fs.Length
            if ($len -gt $r.Offset) {
                [void]$fs.Seek($r.Offset, 'Begin')
                $buf = New-Object byte[] ($len - $r.Offset)
                $read = $fs.Read($buf, 0, $buf.Length)
                # Только целые строки: недописанный остаток прочитаем в следующий раз
                $last = if ($read -gt 0) { [Array]::LastIndexOf($buf, [byte]10, $read - 1) } else { -1 }
                if ($last -ge 0) {
                    $r.Offset += $last + 1
                    $text = [Text.Encoding]::UTF8.GetString($buf, 0, $last + 1)
                    foreach ($line in ($text -split "`n")) {
                        if (-not $line.Trim()) { continue }
                        try { Invoke-RunEvent ($line | ConvertFrom-Json) } catch { $null = $_ }
                        if ($r.Done) { break }
                    }
                }
            }
        } finally { $fs.Close() }
    } catch { $null = $_ }
    # Процесс завершился, а «done» так и не пришёл
    if (-not $r.Done) {
        $exited = $false
        try { $exited = $r.Proc.HasExited } catch { $null = $_ }
        if ($exited) { $r.Exited++; if ($r.Exited -gt 3) { Complete-Run $null } }
    }
})

$ui.BtnBack.Add_Click({ Set-Busy $false; Show-Current; Update-Summary })
$ui.BtnReport.Add_Click({
    $r = $script:run
    if ($r.Report -and (Test-Path -LiteralPath $r.Report)) { Start-Process -FilePath $r.Report }
    elseif ($r.ReportDir -and (Test-Path -LiteralPath $r.ReportDir)) { Start-Process explorer.exe "`"$($r.ReportDir)`"" }
})
$ui.BtnRestart.Add_Click({
    if ([System.Windows.MessageBox]::Show($window, (T 'Перезагрузить компьютер сейчас? Сохрани открытые файлы.' 'Restart the PC now? Save your open files first.'), 'OptimizerPC', 'YesNo', 'Question') -eq 'Yes') {
        Start-Process shutdown.exe -ArgumentList '/r', '/t', '0'
    }
})

# ------------------------------------------------------------------
#  Бейджи «уже так» и установленные приложения Store — в фоне
# ------------------------------------------------------------------
function Start-StateCheck {
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Options.ps1')
        $applied = @{}; $present = @{}
        foreach ($o in $Options) {
            if ($o.Kind -eq 'Remove') { $present[$o.Name] = Test-AppxPresent $o.Packages; continue }
            if ($o.Kind -eq 'Program' -or $o.TestNeedsAdmin) { continue }
            $v = Test-OptApplied $o
            if ($null -ne $v) { $applied[$o.Name] = $v }
        }
        [pscustomobject]@{ Applied = $applied; Present = $present }
    } {
        param($res)
        $r = $res | Select-Object -First 1
        if (-not $r) { return }
        $script:applied = $r.Applied
        $script:applied.GameGpuPreference = [bool]$script:OptGameExecutable -and (Test-GameGpuPreference $script:OptGameExecutable)
        $script:appxPresent = $r.Present
        Update-Problems
        foreach ($o in $Options) { if ($problem[$o.Name]) { $state[$o.Name] = $false } }
        if ($ui.MainPanel.Visibility -eq 'Visible') { Show-Current }
        Update-Summary
    }
}

# Новая версия на GitHub — кнопка в заголовке
$ui.BtnUpdate.Add_Click({
    if ($script:newFile) { Invoke-Item -LiteralPath (Split-Path $script:newFile) }
    else { Open-WorkspacePage 'history'; Start-UpdateCheck -Download; Show-History }
})

# ------------------------------------------------------------------
#  Инструменты
# ------------------------------------------------------------------
function Start-Tool([string]$file, [string]$extra = '', [switch]$Elevated) {
    $path = Join-Path $root $file
    if (-not (Test-Path -LiteralPath $path)) { [System.Windows.MessageBox]::Show("$file not found", 'OptimizerPC') | Out-Null; return }
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$path`" -Lang $global:OptLang $extra"
    try {
        if ($Elevated) { Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine }
        else { Start-Process powershell.exe -ArgumentList $argLine }
    } catch { $null = $_ }
}

function Show-Diagnostics {
    $w = New-SubWindow (T 'Диагностика ПК' 'PC diagnostics') 700 640
    $d = New-DialogGrid (T 'То, что сильнее всего влияет на FPS и не исправляется переключателями. Ничего не меняется.' 'What affects FPS the most and cannot be fixed with a toggle. Nothing is changed.')
    $w.Content = $d.Grid
    [void]$d.Panel.Children.Add((New-Text (T 'Проверяю монитор, память, диски...' 'Checking monitor, memory, drives...') 14 '#A2B0C7'))
    $script:diagPanel = $d.Panel
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Diagnostics.ps1')
        Get-Diagnostics $arg
    } {
        param($res)
        $p = $script:diagPanel
        if (-not $p) { return }
        $p.Children.Clear()
        $order = @{ bad = 0; warn = 1; info = 2; ok = 3 }
        foreach ($item in @($res | Where-Object { $_ } | Sort-Object { $order["$($_.Status)"] })) {
            $card = New-Card
            $sp = New-Object System.Windows.Controls.StackPanel
            $color = switch ($item.Status) { 'bad' { '#FF8A80' } 'warn' { '#F2C14E' } 'info' { '#7FB0FF' } default { '#6FD49A' } }
            $mark = switch ($item.Status) { 'bad' { '✗' } 'warn' { '!' } 'info' { 'i' } default { '✓' } }
            [void]$sp.Children.Add((New-Text "$mark  $($item.Title)" 15 $color 'SemiBold'))
            if ($item.Detail) { $t = New-Text $item.Detail 13 '#A2B0C7'; $t.Margin = Thick 0 3 0 0; [void]$sp.Children.Add($t) }
            $card.Child = $sp
            [void]$p.Children.Add($card)
        }
        if (-not $p.Children.Count) { [void]$p.Children.Add((New-Text (T 'Не удалось получить сведения.' 'Could not get the information.') 14 '#A2B0C7')) }
    } $hw
    [void]$w.ShowDialog()
    $script:diagPanel = $null
}

function Show-Startup {
    $w = New-SubWindow (T 'Автозагрузка' 'Startup apps') 760 640
    $d = New-DialogGrid (T 'Что запускается вместе с Windows. Выключенное не удаляется — просто не стартует само. То же, что в диспетчере задач.' 'What starts with Windows. Disabled items are not removed, they just do not start by themselves. Same as in Task Manager.')
    $w.Content = $d.Grid
    $apps = @(Get-StartupApps)
    if (-not $apps) { [void]$d.Panel.Children.Add((New-Text (T 'Вместе с Windows ничего не запускается.' 'Nothing starts with Windows.') 14 '#A2B0C7')) }
    foreach ($a in $apps) {
        $card = New-Card
        $g = New-TwoColumns
        $sp = New-Object System.Windows.Controls.StackPanel
        $head = New-Object System.Windows.Controls.WrapPanel
        [void]$head.Children.Add((New-Text ([IO.Path]::GetFileNameWithoutExtension($a.Name)) 15 '#E8EAF0' 'SemiBold'))
        if ($a.Admin) { [void]$head.Children.Add((New-Badge (T 'для всех пользователей' 'all users') '#2A2F3B' '#A3A9B8')) }
        [void]$sp.Children.Add($head)
        $cmd = New-Text $a.Command 12 '#5D6375'
        $cmd.TextWrapping = [System.Windows.TextWrapping]::NoWrap; $cmd.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
        $cmd.Margin = Thick 0 3 24 0; $cmd.ToolTip = $a.Command
        [void]$sp.Children.Add($cmd)
        [System.Windows.Controls.Grid]::SetColumn($sp, 0)
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Style = $window.FindResource('Toggle'); $cb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $cb.IsChecked = [bool]$a.Enabled; $cb.Tag = $a
        $cb.Add_Click({ param($s)
            $item = $s.Tag; $want = [bool]$s.IsChecked
            try {
                if ($item.Admin) {
                    # Запись «для всех пользователей» — через отдельный процесс с правами администратора
                    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($item.Name))
                    $argLine = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $root 'StartupApps.ps1')`" -Location $($item.Location) -NameB64 $b64 -Enable $([int]$want)"
                    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $argLine -Wait -ErrorAction Stop
                } else { Set-StartupApp $item.Location $item.Name $want }
            } catch { $null = $_ }
            # Показываем то, что реально записалось
            $loc = $StartupLocations | Where-Object { $_.Id -eq $item.Location } | Select-Object -First 1
            $s.IsChecked = Test-StartupEnabled $loc.Approved $item.Name
        })
        [System.Windows.Controls.Grid]::SetColumn($cb, 1)
        [void]$g.Children.Add($sp); [void]$g.Children.Add($cb)
        $card.Child = $g
        [void]$d.Panel.Children.Add($card)
    }
    [void]$w.ShowDialog()
}

function Show-Undo {
    $entries = @(Read-UndoJournal)
    $names = New-Object System.Collections.ArrayList
    for ($j = $entries.Count - 1; $j -ge 0; $j--) { $n = $entries[$j].Opt; if ($n -and $names -notcontains $n) { [void]$names.Add($n) } }

    $w = New-SubWindow (T 'Откатить настройку' 'Undo setup') 680 660
    $intro = if ($names.Count) {
        T 'Отметь, что вернуть как было до настройки. Драйверы и программы так не откатываются — их удаляют обычным способом. Удалённые приложения Store вернутся по ссылкам на их страницы.' 'Pick what to return to how it was before setup. Drivers and programs are not undone this way, remove them as usual. Removed Store apps come back via links to their Store pages.'
    } else {
        T 'Нет доступных записей отката. Проверь журнал или наличие точки восстановления «OptimizerPC».' 'No undo entries available. Check the journal or look for an OptimizerPC restore point.'
    }
    $d = New-DialogGrid $intro -WithButtons
    $w.Content = $d.Grid
    $checks = New-Object System.Collections.ArrayList
    foreach ($n in $names) {
        $o = $Options | Where-Object Name -eq $n | Select-Object -First 1
        $card = New-Card; $card.Padding = Thick 16 10 16 10
        $g = New-TwoColumns
        $tt = New-Text $(if ($o) { Get-OptTitle $o } else { $n }) 14 '#E8EAF0'
        $tt.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        [System.Windows.Controls.Grid]::SetColumn($tt, 0)
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Style = $window.FindResource('Toggle'); $cb.IsChecked = $true; $cb.Tag = $n
        [System.Windows.Controls.Grid]::SetColumn($cb, 1)
        [void]$g.Children.Add($tt); [void]$g.Children.Add($cb)
        $card.Child = $g
        [void]$d.Panel.Children.Add($card)
        [void]$checks.Add($cb)
    }

    $bar = New-Object System.Windows.Controls.StackPanel
    $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = Thick 0 14 0 0
    [System.Windows.Controls.Grid]::SetRow($bar, 2)
    $btnSr = New-Object System.Windows.Controls.Button
    $btnSr.Style = $window.FindResource('Btn'); $btnSr.Content = T 'Точка восстановления...' 'Restore point...'; $btnSr.Margin = Thick 0 0 10 0
    $btnSr.Tag = $w
    $btnSr.Add_Click({ param($s)
        $msg = T "Откроется «Восстановление системы».`n`nВыбери точку «OptimizerPC» и следуй шагам. Личные файлы не пострадают, но программы и драйверы, установленные после неё, удалятся. Компьютер перезагрузится.`n`nОткрыть?" "System Restore will open.`n`nPick the ""OptimizerPC"" restore point and follow the steps. Personal files are kept, but programs and drivers installed after it will be removed. The PC will restart.`n`nOpen it?"
        if ([System.Windows.MessageBox]::Show($s.Tag, $msg, (T 'Точка восстановления' 'Restore point'), 'YesNo', 'Warning') -eq 'Yes') {
            try { Start-Process "$env:SystemRoot\System32\rstrui.exe" -Verb RunAs } catch { $null = $_ }
        }
    })
    [void]$bar.Children.Add($btnSr)
    if ($names.Count) {
        $btnGo = New-Object System.Windows.Controls.Button
        $btnGo.Style = $window.FindResource('Btn'); $btnGo.Content = T 'Откатить выбранное' 'Undo selected'
        $btnGo.Background = Brush '#FF8A80'; $btnGo.Foreground = Brush '#0E1015'; $btnGo.FontWeight = [System.Windows.FontWeights]::SemiBold
        $btnGo.Tag = @{ Checks = $checks; Window = $w }
        $btnGo.Add_Click({ param($s)
            $sel = @($s.Tag.Checks | Where-Object { $_.IsChecked } | ForEach-Object Tag)
            if (-not $sel) { return }
            $s.Tag.Window.Tag = ($sel -join ',')
            $s.Tag.Window.Close()
        })
        [void]$bar.Children.Add($btnGo)
    }
    [void]$d.Grid.Children.Add($bar)
    [void]$w.ShowDialog()
    if ($w.Tag) { Start-Run 'Undo-Setup.ps1' "-Items `"$($w.Tag)`"" (T 'Откат настройки' 'Undoing setup') }
}

$ToolPlan    = { Show-Plan }
$ToolDiag    = { Show-Diagnostics }
$ToolCheck   = { Save-Choice; Start-Tool 'Check-Setup.ps1' }
$ToolVerify  = { Start-Tool 'Verify-Setup.ps1' -Elevated }
$ToolStartup = { Show-Startup }
$ToolClean   = { Open-WorkspacePage 'maintenance'; Start-Review 'cache' }
$ToolUpdate  = { Start-Tool 'Update-Programs.ps1' -Elevated }
$ToolRepair  = { Start-Tool 'Repair-Windows.ps1' -Elevated }
$ToolGuide   = { $g = Join-Path $root 'Guide.html'; if (Test-Path -LiteralPath $g) { Start-Process -FilePath $g } }
$ToolReports = { $dir = Get-ReportDir -Create; Start-Process explorer.exe "`"$dir`"" }
$ToolSave = {
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'OptimizerPC (*.json)|*.json'; $dlg.FileName = 'OptimizerPC-choice.json'
    if ($dlg.ShowDialog($window)) {
        try { Write-JsonFile $dlg.FileName ([ordered]@{ App = 'OptimizerPC'; Version = $OptVersion; Choice = $state; GameExecutable = $script:OptGameExecutable }) }
        catch { [System.Windows.MessageBox]::Show($window, $_.Exception.Message, 'OptimizerPC') | Out-Null }
    }
}
$ToolLoad = {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'OptimizerPC (*.json)|*.json'
    if ($dlg.ShowDialog($window)) {
        $j = Read-JsonFile $dlg.FileName
        if ($j -and $j.PSObject.Properties.Name -contains 'GameExecutable') {
            $script:OptGameExecutable = if (Test-GameExecutable ([string]$j.GameExecutable)) { [string]$j.GameExecutable } else { '' }
            $script:applied.GameGpuPreference = [bool]$script:OptGameExecutable -and (Test-GameGpuPreference $script:OptGameExecutable)
            Save-Pref; Update-Problems
        }
        $c = if ($j -and $j.Choice) { $j.Choice } else { $j }
        $n = 0
        if ($c) {
            $valid = @($c.PSObject.Properties | Where-Object { $state.ContainsKey($_.Name) -and $_.Value -is [bool] })
            if ($valid.Count) {
                foreach ($o in $Options) { $state[$o.Name] = $false }
                foreach ($prop in $valid) {
                    if ($problem[$prop.Name] -or ($prop.Name -eq 'GameGpuPreference' -and -not $j.GameExecutable)) { continue }
                    $state[$prop.Name] = $prop.Value
                    $n++
                }
            }
        }
        Show-Current; Update-Summary
        [System.Windows.MessageBox]::Show($window, ((T 'Загружено пунктов: {0}' 'Items loaded: {0}') -f $n), 'OptimizerPC') | Out-Null
    }
}
$ToolBackup = {
    $msg = T "Сохранить резервную копию в папку рядом с приложением?`n`n$AppHome`n`nДрайверы этой системы, сохранения и настройки игр Steam, список программ. Система не меняется.`n`nЕсли собираешься переустанавливать Windows — запусти приложение с флешки: диск C: сотрётся." "Save a backup next to the app?`n`n$AppHome`n`nThis system's drivers, Steam game configs, list of installed programs. Nothing is changed.`n`nIf you plan to reinstall Windows, run the app from a USB stick: drive C: will be wiped."
    if ([System.Windows.MessageBox]::Show($window, $msg, (T 'Резервная копия' 'Backup'), 'YesNo', 'Question') -eq 'Yes') {
        Start-Tool 'Backup-BeforeReinstall.ps1' "-Dest `"$AppHome`"" -Elevated
    }
}
$ToolUndo = { Show-Undo }

function Show-Tools {
    $ui.CatTitle.Text = T 'Инструменты' 'Tools'
    $ui.List.Children.Clear()
    $groups = @(
        @{ Title = (T 'Проверки — ничего не меняют' 'Checks: change nothing'); Items = @(
            @{ Title = (T 'Что нагружает компьютер' 'What is using your PC'); Button = (T 'Измерить' 'Measure'); Action = { Show-ResourceUsage }
               Desc = (T 'Текущая нагрузка процессов на CPU и ОЗУ. Найди ненужные фоновые приложения перед игрой.' 'Current process CPU and RAM use. Find unused background apps before gaming.') }
            @{ Title = (T 'Сравнить плавность до и после' 'Compare frame times before and after'); Button = (T 'Сравнить CSV' 'Compare CSV'); Action = { Show-FrameComparison }
               Desc = (T 'Две записи PresentMon: средний FPS, 1% low и P99 времени кадра. Помогает проверить эффект настройки.' 'Two PresentMon captures: average FPS, 1% low and P99 frame time. Check whether a setting actually helps.') }
            @{ Title = (T 'Диагностика ПК' 'PC diagnostics'); Button = (T 'Проверить' 'Check'); Action = $ToolDiag
               Desc = (T 'Частота монитора, скорость и количество модулей памяти, HDD под системой, файл подкачки, монитор в разъёме материнской платы.' 'Monitor refresh rate, memory speed and module count, HDD system drive, page file, monitor plugged into the motherboard.') }
            @{ Title = (T 'Что будет сделано' 'What will be done'); Button = (T 'Показать' 'Show'); Action = $ToolPlan
               Desc = (T 'Список всего, что включено сейчас.' 'A list of everything currently enabled.') }
            @{ Title = (T 'Проверка перед настройкой' 'Pre-setup check'); Button = (T 'Проверить' 'Check'); Action = $ToolCheck
               Desc = (T 'Подходит ли Windows, есть ли winget и доступны ли источники загрузки.' 'Is this Windows supported, is winget there, are download sources reachable.') }
            @{ Title = (T 'Проверить результат' 'Verify result'); Button = (T 'Проверить' 'Verify'); Action = $ToolVerify
               Desc = (T 'После настройки и перезагрузки: что реально применилось.' 'After setup and a restart: what actually got applied.') }
        ) }
        @{ Title = (T 'Обслуживание' 'Maintenance'); Items = @(
            @{ Title = (T 'Автозагрузка' 'Startup apps'); Button = (T 'Открыть' 'Open'); Action = $ToolStartup
               Desc = (T 'Что запускается вместе с Windows — выключи лишнее.' 'What starts with Windows: turn off what you do not need.') }
            @{ Title = (T 'Очистка диска' 'Disk cleanup'); Button = (T 'Анализ' 'Analyze'); Action = $ToolClean
               Desc = (T 'Оцени объём, затем отметь нужные категории. Папки шейдеров пропускаются.' 'Review sizes, then select categories. Shader folders are skipped.') }
            @{ Title = (T 'Обновить программы' 'Update programs'); Button = (T 'Обновить' 'Update'); Action = $ToolUpdate
               Desc = (T 'Все программы, которые знает winget, одной кнопкой. Сначала покажет список.' 'Every program winget knows about, in one go. Shows the list first.') }
            @{ Title = (T 'Восстановить файлы Windows' 'Repair Windows files'); Button = (T 'Запустить' 'Run'); Action = $ToolRepair
               Desc = (T 'DISM и sfc: при странных вылетах и ошибках обновления. 10–30 минут.' 'DISM and sfc: for odd crashes and update errors. 10-30 minutes.') }
        ) }
        @{ Title = (T 'Файлы' 'Files'); Items = @(
            @{ Title = (T 'Гайд' 'Guide'); Button = (T 'Открыть' 'Open'); Action = $ToolGuide
               Desc = (T 'Что настроить вручную: BIOS, частота монитора, панель видеокарты, настройки в играх.' 'What to set by hand: BIOS, monitor refresh rate, GPU control panel, in-game settings.') }
            @{ Title = (T 'Отчёты и логи' 'Reports and logs'); Button = (T 'Открыть' 'Open'); Action = $ToolReports
               Desc = (T 'Папка OptimizerPC на рабочем столе.' 'The OptimizerPC folder on the desktop.') }
            @{ Title = (T 'Сохранить выбор в файл' 'Save choice to a file'); Button = (T 'Сохранить' 'Save'); Action = $ToolSave
               Desc = (T 'Чтобы настроить другой компьютер так же.' 'To set up another PC the same way.') }
            @{ Title = (T 'Загрузить выбор из файла' 'Load choice from a file'); Button = (T 'Загрузить' 'Load'); Action = $ToolLoad
               Desc = (T 'Пункты, которые этому компьютеру не подходят, пропускаются.' 'Items that do not fit this PC are skipped.') }
            @{ Title = (T 'Резервная копия' 'Backup'); Button = (T 'Сохранить' 'Save'); Action = $ToolBackup
               Desc = (T 'Перед переустановкой Windows: драйверы, конфиги игр Steam, список программ.' 'Before reinstalling Windows: drivers, Steam game configs, program list.') }
        ) }
        @{ Title = (T 'Откат' 'Undo'); Items = @(
            @{ Title = (T 'Откатить настройку' 'Undo setup'); Button = (T 'Выбрать' 'Choose'); Action = $ToolUndo; Color = '#FF8A80'
               Desc = (T 'Вернуть отдельные пункты как было или всю Windows — к точке восстановления «OptimizerPC».' 'Return single items to how they were, or all of Windows to the "OptimizerPC" restore point.') }
        ) }
    )
    foreach ($grp in $groups) {
        [void]$ui.List.Children.Add((New-GroupHeader $grp.Title))
        foreach ($tool in $grp.Items) {
            $color = if ($tool.Color) { $tool.Color } else { '#E8EAF0' }
            $card = New-Card
            $grid = New-TwoColumns
            $text = New-Object System.Windows.Controls.StackPanel
            [void]$text.Children.Add((New-Text $tool.Title 15 $color 'SemiBold'))
            $d = New-Text $tool.Desc 13 '#A2B0C7'; $d.Margin = Thick 0 3 24 0; [void]$text.Children.Add($d)
            [System.Windows.Controls.Grid]::SetColumn($text, 0)
            $btn = New-Object System.Windows.Controls.Button
            $btn.Style = $window.FindResource('Btn'); $btn.Content = $tool.Button; $btn.MinWidth = 120
            $btn.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            $btn.Foreground = Brush $color
            $btn.Add_Click($tool.Action)
            [System.Windows.Controls.Grid]::SetColumn($btn, 1)
            [void]$grid.Children.Add($text); [void]$grid.Children.Add($btn)
            $card.Child = $grid
            [void]$ui.List.Children.Add($card)
        }
    }
    $ui.Scroll.ScrollToTop()
}

function Show-Current {
    $i = $ui.Nav.SelectedIndex
    if ($i -lt 0) { return }
    $query = $ui.Search.Text.Trim()
    if ($query) {
        $ui.List.Children.Clear()
        $hits = @($Options | Where-Object { ($_.Name,$_.Ru,$_.En,$_.DescRu,$_.DescEn -join ' ').IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0 })
        $ui.CatTitle.Text = (T 'Найдено настроек · ' 'Matching options · ') + $hits.Count
        foreach ($o in $hits) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
        $ui.Scroll.ScrollToTop()
        return
    }
    $ui.Scroll.ScrollToTop()
    switch ($navKeys[$i]) {
        'monitor' { Show-Monitor; return }
        'frames' { Show-Frames; return }
        'internet' { Show-Internet; return }
        'maintenance' { Show-Maintenance; return }
        'history' { Show-History; return }
    }
    if ($navKeys[$i] -eq 'overview') { Show-Overview; $ui.Scroll.ScrollToTop(); return }
    if ($navKeys[$i] -eq 'tools') { Show-Tools } else { Show-Category $navKeys[$i] }
}

# ------------------------------------------------------------------
#  Язык и тексты
# ------------------------------------------------------------------
function Apply-Lang {
    $window.Title = (T 'Оптимизация ПК' 'PC Optimizer') + " $OptVersion"
    $ui.AppTitle.Text = 'OptimizerPC'
    $ui.Placeholder.Text = T 'Поиск  ·  Ctrl+F' 'Search  ·  Ctrl+F'
    $ui.AppVer.Text = $OptVersion
    $ui.SysLine.Text = Get-SystemLine
    $ui.PresetLabel.Text = T 'Набор:' 'Preset:'
    $ui.BtnMin.Content = T 'Минимум' 'Minimal'
    $ui.BtnDefaults.Content = T 'Рекомендуемые' 'Recommended'
    $ui.BtnMax.Content = T 'Расширенный' 'Extended'
    $ui.BtnMin.ToolTip = T 'Точка восстановления, игровой режим, оконная оптимизация и выход из экономии энергии. Выбор программ сохранится.' 'Restore point, Game Mode, windowed optimizations and Power saver correction. Keeps program selections.'
    $ui.BtnDefaults.ToolTip = T 'Базовые настройки, звук, фон Edge и раздача обновлений при поддержке. Выбор программ сохранится.' 'Basic settings, audio, Edge background activity and update sharing where supported. Keeps program selections.'
    $ui.BtnMax.ToolTip = T 'Рекомендуемые настройки и отключение захвата Xbox Game Bar. Программы выбираются отдельно.' 'Recommended settings plus disabling Xbox Game Bar capture. Program choices are separate.'
    $ui.BtnRun.Content = T 'Применить план' 'Apply plan'
    $ui.BtnReport.Content = T 'Открыть отчёт' 'Open report'
    $ui.BtnBack.Content = T 'К настройкам' 'Back to settings'
    $ui.BtnRestart.Content = T 'Перезагрузить сейчас' 'Restart now'
    $active = '#173D40'; $idle = '#20242E'
    $ui.BtnRu.Background = Brush $(if ($global:OptLang -eq 'ru') { $active } else { $idle })
    $ui.BtnEn.Background = Brush $(if ($global:OptLang -eq 'en') { $active } else { $idle })
    Update-Summary
    Show-Current
}
function Set-Lang([string]$l) {
    if ($global:OptLang -eq $l) { return }
    $global:OptLang = $l
    Save-Pref
    Update-Problems
    Apply-Lang
}

# Слева: категории и «Инструменты»
foreach ($k in $navKeys) {
    $sp = New-Object Windows.Controls.Grid
    $sp.Width = 203
    if ($k -in 'tools','programs') { $sp.Margin = Thick 0 6 0 0 }
    $icon = New-Text ([string][char]$navIcons[$ui.Nav.Items.Count]) 15 '#7ADFCC'
    $icon.FontFamily = 'Segoe MDL2 Assets'; $icon.VerticalAlignment = 'Center'
    $label = New-Text '' 13 '#E4EAF6' 'SemiBold'; $label.Margin = Thick 26 0 17 0
    $badge = New-Text '' 12 '#7ADFCC'; $badge.HorizontalAlignment = 'Right'
    foreach ($child in $icon,$label,$badge) { [void]$sp.Children.Add($child) }
    [void]$ui.Nav.Items.Add($sp)
}
$ui.Nav.Add_SelectionChanged({ $ui.Search.Clear(); Show-Current })
$ui.Search.Add_TextChanged({
    $ui.Placeholder.Visibility = if ($ui.Search.Text.Length) { 'Collapsed' } else { 'Visible' }
    Show-Current
})
$window.Add_PreviewKeyDown({ param($control,$keyEvent)
    if ($ui.MainPanel.Visibility -ne 'Visible') { return }
    if ($keyEvent.Key -eq 'Escape') { $ui.Search.Clear() }
    if ($keyEvent.Key -eq 'F' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') { [void]$ui.Search.Focus(); $ui.Search.SelectAll() }
})
$ui.BtnRu.Add_Click({ Set-Lang 'ru' })
$ui.BtnEn.Add_Click({ Set-Lang 'en' })
$ui.BtnMin.Add_Click({ Set-Preset 'min' })
$ui.BtnDefaults.Add_Click({ Set-Preset 'recommended' })
$ui.BtnMax.Add_Click({ Set-Preset 'max' })

function Invoke-SelectedPlan {
    $conflicts = @(Get-PlanConflict $state)
    if ($conflicts.Count) { [void][Windows.MessageBox]::Show($window, ($conflicts -join [Environment]::NewLine),'OptimizerPC'); return }
    $avail = @($Options | Where-Object { -not $problem[$_.Name] })
    $on = @($avail | Where-Object { $state[$_.Name] }).Count
    $plan = Get-SelectionSummary $state $problem
    if (-not $plan.Total) { return }
    $lines = @((T 'Применить выбранные изменения?' 'Apply selected changes?'),
        ((T 'Пунктов {0}  ·  Драйверы {1}  ·  Программы {2}  ·  Удаление приложений {3}' 'Items {0}  ·  Drivers {1}  ·  Programs {2}  ·  App removals {3}') -f $on,$plan.Drivers,$plan.Install,$plan.Remove))
    if ($plan.Total -le 10) {
        $lines += @($avail | Where-Object { $state[$_.Name] } | ForEach-Object { '• ' + (Get-OptTitle $_) })
    } elseif ($plan.Sensitive.Count) { $lines += $plan.Sensitive }
    if ($plan.Remove) { $lines += T 'Удаление затронет всех пользователей. Возврат через Store.' 'App removal affects all users. Reinstall via Store.' }
    if ($state.GameGpuPreference -and -not $problem.GameGpuPreference) { $lines += $script:OptGameExecutable }
    if ($state.CreateRestorePoint) { $lines += T 'Сначала программа попытается создать точку восстановления.' 'Setup will first try to create a restore point.' }
    else { $lines += T 'Создание точки восстановления отключено.' 'Restore point creation is off.' }
    $lines += T 'Проверь список в разделе «Обзор» → «План».' 'Review the list under Overview → Plan.'
    $msg = $lines -join [Environment]::NewLine
    if ([System.Windows.MessageBox]::Show($window, $msg, (T 'Оптимизация ПК' 'PC Optimizer'), 'YesNo', 'Question') -ne 'Yes') { return }

    $toggles = [ordered]@{}; $programs = [ordered]@{}; $remove = [ordered]@{}
    foreach ($o in $Options) {
        $v = [bool]$state[$o.Name] -and -not $problem[$o.Name]
        switch ($o.Kind) { 'Program' { $programs[$o.Name] = $v } 'Remove' { $remove[$o.Name] = $v } default { $toggles[$o.Name] = $v } }
    }
    Save-Choice
    $settings = Join-Path $env:TEMP ("optimizerpc-$([guid]::NewGuid()).json")
    try { Write-JsonFile $settings ([ordered]@{ Toggles = $toggles; Programs = $programs; Remove = $remove; GameExecutable = $script:OptGameExecutable }) }
    catch { [void][System.Windows.MessageBox]::Show($window, $_.Exception.Message, 'OptimizerPC'); return }
    Start-Run 'Setup-Windows.ps1' "-SettingsFile `"$settings`"" (T 'Идёт настройка' 'Setting up')
    if ($script:run -and -not $script:run.Done) { $script:run.SettingsPath = $settings }
    else { Remove-Item -LiteralPath $settings -ErrorAction Ignore }
}
$ui.BtnRun.Add_Click({ Invoke-SelectedPlan })

$window.Add_Closing({ param($s, $e)
    $r = $script:run
    if ($r -and -not $r.Done) {
        $q = T 'Работа ещё идёт. Закрыть окно? Она продолжится без него, а на вопросы будет ответ «нет».' 'Work is still in progress. Close the window? It will continue without it and answer "no" to any questions.'
        if ([System.Windows.MessageBox]::Show($s, $q, 'OptimizerPC', 'YesNo', 'Warning') -ne 'Yes') { $e.Cancel = $true; return }
    }
    if ($script:reviewBusy -and $script:reviewTask -eq 'clean') {
        [void][Windows.MessageBox]::Show($s,(T 'Дождись завершения очистки.' 'Wait for cleanup to finish.'),'OptimizerPC')
        $e.Cancel = $true
        return
    }
    if ($script:live) { $script:live.Stop = $true }
    Save-Choice
})
$window.Add_ContentRendered({ Start-StateCheck; Start-OverviewScan; Start-UpdateCheck })

$ui.Nav.SelectedIndex = 0
Apply-Lang
[void]$window.ShowDialog()

} catch {
    Show-Fatal $_
}
