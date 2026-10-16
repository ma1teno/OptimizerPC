# ==================================================================
#  ОПТИМИЗАЦИЯ ПК — графический интерфейс (универсальная версия)
#  Запускается из OptimizerPC.exe. Список настроек — в Options.ps1.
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
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OptimizerPC" Width="1080" Height="740" MinWidth="880" MinHeight="580"
        WindowStartupLocation="CenterScreen" Background="#0E1015" Foreground="#E8EAF0"
        FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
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
                <Setter TargetName="Track" Property="Background" Value="#4F8CFF"/>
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
            <Border x:Name="B" CornerRadius="10" Padding="14,10" Margin="0,0,0,4" Background="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#1A1E27"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="#1F2A44"/></Trigger>
            </ControlTemplate.Triggers>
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
  </Window.Resources>

  <Grid Margin="24">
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
        <TextBlock x:Name="AppTitle" FontSize="26" FontWeight="SemiBold"/>
        <TextBlock x:Name="SysLine" Foreground="#8A90A2" Margin="0,4,0,0" TextWrapping="Wrap"/>
      </StackPanel>
      <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Top">
        <Button x:Name="BtnRu" Style="{StaticResource Btn}" Content="RU" Padding="12,6" Margin="0,0,6,0"/>
        <Button x:Name="BtnEn" Style="{StaticResource Btn}" Content="EN" Padding="12,6"/>
      </StackPanel>
    </Grid>

    <Grid Grid.Row="1">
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

    <Grid Grid.Row="2" Margin="0,18,0,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <TextBlock x:Name="Summary" Grid.Column="0" VerticalAlignment="Center" Foreground="#8A90A2"/>
      <StackPanel Grid.Column="1" Orientation="Horizontal">
        <Button x:Name="BtnDefaults" Style="{StaticResource Btn}" Margin="0,0,10,0"/>
        <Button x:Name="BtnRun" Style="{StaticResource Btn}" Background="#4F8CFF" Foreground="White" FontWeight="SemiBold"/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'AppTitle', 'SysLine', 'BtnRu', 'BtnEn', 'Nav', 'CatTitle', 'Scroll', 'List', 'Summary', 'BtnDefaults', 'BtnRun') { $ui[$n] = $window.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri](Join-Path $root 'app.ico')) } catch { $null = $_ }

# ------------------------------------------------------------------
#  Состояние переключателей
# ------------------------------------------------------------------
$state = @{}
$problem = @{}
foreach ($o in $Options) {
    $state[$o.Name] = Get-OptDefault $o $hw
    $problem[$o.Name] = if ($o.Requires) { Get-RequirementProblem $o.Requires $hw } else { $null }
}
if (Test-Path -LiteralPath $choiceFile) {
    try {
        $saved = Get-Content -LiteralPath $choiceFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $saved.PSObject.Properties) {
            if ($state.ContainsKey($prop.Name) -and -not $problem[$prop.Name]) { $state[$prop.Name] = [bool]$prop.Value }
        }
    } catch { $null = $_ }
}
function Save-Choice {
    try {
        New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
        $state | ConvertTo-Json | Set-Content -LiteralPath $choiceFile -Encoding UTF8
    } catch { $null = $_ }
}
function Save-Pref {
    try {
        New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
        @{ Lang = $global:OptLang } | ConvertTo-Json | Set-Content -LiteralPath $prefFile -Encoding UTF8
    } catch { $null = $_ }
}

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
    $tb.Foreground = $bc.ConvertFromString($color)
    $tb.FontWeight = if ($weight -eq 'SemiBold') { [System.Windows.FontWeights]::SemiBold } else { [System.Windows.FontWeights]::Normal }
    return $tb
}
function New-Badge([string]$text, [string]$bg, [string]$fg) {
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = [System.Windows.CornerRadius]::new(6); $b.Padding = [System.Windows.Thickness]::new(7, 1, 7, 1); $b.Margin = [System.Windows.Thickness]::new(10, 0, 0, 0)
    $b.Background = $bc.ConvertFromString($bg); $b.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $b.Child = (New-Text $text 11 $fg)
    return $b
}

$navKeys = @($Categories | ForEach-Object Key) + 'tools'

function Update-Summary {
    $avail = @($Options | Where-Object { -not $problem[$_.Name] })
    $on = @($avail | Where-Object { $state[$_.Name] }).Count
    $ui.Summary.Text = (T 'Включено: {0} из {1}' 'Enabled: {0} of {1}') -f $on, $avail.Count
    for ($i = 0; $i -lt $Categories.Count; $i++) {
        $key = $Categories[$i].Key
        $all = @($Options | Where-Object { $_.Cat -eq $key -and -not $problem[$_.Name] })
        $onc = @($all | Where-Object { $state[$_.Name] }).Count
        $item = $ui.Nav.Items[$i]
        if ($item) { $item.Children[0].Text = Get-CatTitle $key; $item.Children[1].Text = (T '{0} из {1}' '{0} of {1}') -f $onc, $all.Count }
    }
    $t = $ui.Nav.Items[$Categories.Count]
    if ($t) { $t.Children[0].Text = T 'Инструменты' 'Tools'; $t.Children[1].Text = T 'проверки, копия, откат' 'checks, backup, undo' }
}

function New-OptionCard($o) {
    $card = New-Object System.Windows.Controls.Border
    $card.CornerRadius = [System.Windows.CornerRadius]::new(12); $card.Padding = [System.Windows.Thickness]::new(16, 12, 16, 12); $card.Margin = [System.Windows.Thickness]::new(0, 0, 0, 8)
    $card.Background = $bc.ConvertFromString('#1B1F28')
    $why = $problem[$o.Name]

    $grid = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
    $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2)

    $text = New-Object System.Windows.Controls.StackPanel
    $head = New-Object System.Windows.Controls.WrapPanel
    [void]$head.Children.Add((New-Text (Get-OptTitle $o) 15 '#E8EAF0' 'SemiBold'))
    if ($why) { [void]$head.Children.Add((New-Badge $why '#2A2F3B' '#A3A9B8')) }
    elseif ($o.Optional) { [void]$head.Children.Add((New-Badge (T 'по желанию' 'optional') '#3A2F12' '#F2C14E')) }
    [void]$text.Children.Add($head)
    $desc = Get-OptDesc $o
    if ($desc) { $d = New-Text $desc 13 '#8A90A2'; $d.Margin = [System.Windows.Thickness]::new(0, 3, 24, 0); [void]$text.Children.Add($d) }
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
    if ($key -eq 'programs') {
        $hint = New-Text (T 'Отметь, что поставить. Всё скачивается с официальных источников через winget (встроен в Windows 11).' 'Pick what to install. Everything comes from official sources via winget (built into Windows 11).') 13 '#8A90A2'
        $hint.Margin = [System.Windows.Thickness]::new(0, 0, 0, 10)
        [void]$ui.List.Children.Add($hint)
        foreach ($g in $ProgramGroups) {
            $h = New-Text $(if ($global:OptLang -eq 'en') { $g.En } else { $g.Ru }) 13 '#4F8CFF' 'SemiBold'
            $h.Margin = [System.Windows.Thickness]::new(2, 10, 0, 8)
            [void]$ui.List.Children.Add($h)
            foreach ($o in @($Options | Where-Object { $_.Kind -eq 'Program' -and $_.Group -eq $g.Key })) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
        }
    } else {
        foreach ($o in @($Options | Where-Object Cat -eq $key)) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
    }
    $ui.Scroll.ScrollToTop()
}

# ------------------------------------------------------------------
#  План: что будет сделано
# ------------------------------------------------------------------
function Get-PlanText {
    $lines = New-Object System.Collections.ArrayList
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
    $w = New-Object System.Windows.Window
    $w.Title = T 'Что будет сделано' 'What will be done'; $w.Width = 620; $w.Height = 660
    $w.Owner = $window; $w.WindowStartupLocation = [System.Windows.WindowStartupLocation]::CenterOwner
    $w.Background = $bc.ConvertFromString('#0E1015')
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    $sv.Padding = [System.Windows.Thickness]::new(22, 18, 22, 18)
    $sv.Content = (New-Text (Get-PlanText) 14 '#E8EAF0')
    $w.Content = $sv
    [void]$w.ShowDialog()
}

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

$ToolPlan   = { Show-Plan }
$ToolCheck  = { Save-Choice; Start-Tool 'Check-Setup.ps1' }
$ToolVerify = { Start-Tool 'Verify-Setup.ps1' -Elevated }
$ToolGuide  = {
    $g = Join-Path $root 'Guide.html'
    if (Test-Path -LiteralPath $g) { Start-Process -FilePath $g }
}
$ToolBackup = {
    $msg = T "Сохранить резервную копию в папку рядом с приложением?`n`n$AppHome`n`nДрайверы этой системы, сохранения и настройки игр Steam, список программ. Система не меняется.`n`nЕсли собираешься переустанавливать Windows — запусти приложение с флешки: диск C: сотрётся." "Save a backup next to the app?`n`n$AppHome`n`nThis system's drivers, Steam game configs, list of installed programs. Nothing is changed.`n`nIf you plan to reinstall Windows, run the app from a USB stick: drive C: will be wiped."
    if ([System.Windows.MessageBox]::Show($msg, (T 'Резервная копия' 'Backup'), 'YesNo', 'Question') -eq 'Yes') {
        Start-Tool 'Backup-BeforeReinstall.ps1' "-Dest `"$AppHome`"" -Elevated
    }
}
$ToolUndo = {
    $msg = T "Откроется «Восстановление системы».`n`nВыбери точку «OptimizerPC» и следуй шагам. Личные файлы не пострадают, но программы, установленные после неё, удалятся. Компьютер перезагрузится.`n`nОткрыть?" "System Restore will open.`n`nPick the ""OptimizerPC"" restore point and follow the steps. Personal files are kept, but programs installed after it will be removed. The PC will restart.`n`nOpen it?"
    if ([System.Windows.MessageBox]::Show($msg, (T 'Откат настройки' 'Undo setup'), 'YesNo', 'Warning') -eq 'Yes') {
        try { Start-Process "$env:SystemRoot\System32\rstrui.exe" -Verb RunAs } catch { $null = $_ }
    }
}

function Show-Tools {
    $ui.CatTitle.Text = T 'Инструменты' 'Tools'
    $ui.List.Children.Clear()
    $tools = @(
        @{ Title = (T 'Что будет сделано' 'What will be done'); Button = (T 'Показать' 'Show'); Action = $ToolPlan; Color = '#E8EAF0'
           Desc  = (T 'Список всего, что включено сейчас. Ничего не меняет.' 'A list of everything currently enabled. Changes nothing.') }
        @{ Title = (T 'Проверка перед настройкой' 'Pre-setup check'); Button = (T 'Проверить' 'Check'); Action = $ToolCheck; Color = '#E8EAF0'
           Desc  = (T 'Подходит ли Windows, есть ли winget и интернет-источники. Ничего не меняет.' 'Is this Windows supported, is winget there, are download sources reachable. Changes nothing.') }
        @{ Title = (T 'Проверить результат' 'Verify result'); Button = (T 'Проверить' 'Verify'); Action = $ToolVerify; Color = '#E8EAF0'
           Desc  = (T 'После настройки и перезагрузки: что реально применилось. Отчёт — на рабочем столе.' 'After setup and a restart: what actually got applied. Report goes to the desktop.') }
        @{ Title = (T 'Гайд' 'Guide'); Button = (T 'Открыть' 'Open'); Action = $ToolGuide; Color = '#E8EAF0'
           Desc  = (T 'Что настроить вручную: BIOS, частота монитора, панель видеокарты, настройки в играх.' 'What to set by hand: BIOS, monitor refresh rate, GPU control panel, in-game settings.') }
        @{ Title = (T 'Резервная копия' 'Backup'); Button = (T 'Сохранить' 'Save'); Action = $ToolBackup; Color = '#E8EAF0'
           Desc  = (T 'Перед переустановкой Windows: драйверы, конфиги игр Steam, список программ. Только копирует.' 'Before reinstalling Windows: drivers, Steam game configs, program list. Copy only.') }
        @{ Title = (T 'Откатить настройку' 'Undo setup'); Button = (T 'Откатить' 'Undo'); Action = $ToolUndo; Color = '#FF8A80'
           Desc  = (T 'Вернуть Windows к точке восстановления «OptimizerPC». Личные файлы не пострадают.' 'Return Windows to the "OptimizerPC" restore point. Personal files are kept.') }
    )
    foreach ($tool in $tools) {
        $card = New-Object System.Windows.Controls.Border
        $card.CornerRadius = [System.Windows.CornerRadius]::new(12); $card.Padding = [System.Windows.Thickness]::new(16, 12, 16, 12); $card.Margin = [System.Windows.Thickness]::new(0, 0, 0, 8)
        $card.Background = $bc.ConvertFromString('#1B1F28')
        $grid = New-Object System.Windows.Controls.Grid
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
        $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
        $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2)
        $text = New-Object System.Windows.Controls.StackPanel
        [void]$text.Children.Add((New-Text $tool.Title 15 $tool.Color 'SemiBold'))
        $d = New-Text $tool.Desc 13 '#8A90A2'; $d.Margin = [System.Windows.Thickness]::new(0, 3, 24, 0); [void]$text.Children.Add($d)
        [System.Windows.Controls.Grid]::SetColumn($text, 0)
        $btn = New-Object System.Windows.Controls.Button
        $btn.Style = $window.FindResource('Btn'); $btn.Content = $tool.Button; $btn.MinWidth = 120
        $btn.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $btn.Foreground = $bc.ConvertFromString($tool.Color)
        $btn.Add_Click($tool.Action)
        [System.Windows.Controls.Grid]::SetColumn($btn, 1)
        [void]$grid.Children.Add($text); [void]$grid.Children.Add($btn)
        $card.Child = $grid
        [void]$ui.List.Children.Add($card)
    }
    $ui.Scroll.ScrollToTop()
}

function Show-Current {
    $i = $ui.Nav.SelectedIndex
    if ($i -lt 0) { return }
    if ($navKeys[$i] -eq 'tools') { Show-Tools } else { Show-Category $navKeys[$i] }
}

# ------------------------------------------------------------------
#  Язык и тексты
# ------------------------------------------------------------------
function Apply-Lang {
    $window.Title = T 'Оптимизация ПК' 'PC Optimizer'
    $ui.AppTitle.Text = T 'Оптимизация ПК' 'PC Optimizer'
    $ui.SysLine.Text = Get-SystemLine
    $ui.BtnDefaults.Content = T 'Рекомендуемые' 'Recommended'
    $ui.BtnRun.Content = T 'Запустить настройку' 'Start setup'
    $active = '#1F2A44'; $idle = '#20242E'
    $ui.BtnRu.Background = $bc.ConvertFromString($(if ($global:OptLang -eq 'ru') { $active } else { $idle }))
    $ui.BtnEn.Background = $bc.ConvertFromString($(if ($global:OptLang -eq 'en') { $active } else { $idle }))
    Update-Summary
    Show-Current
}
function Set-Lang([string]$l) {
    if ($global:OptLang -eq $l) { return }
    $global:OptLang = $l
    Save-Pref
    foreach ($o in $Options) { $problem[$o.Name] = if ($o.Requires) { Get-RequirementProblem $o.Requires $hw } else { $null } }
    Apply-Lang
}

# Слева: категории и «Инструменты»
foreach ($k in $navKeys) {
    $sp = New-Object System.Windows.Controls.StackPanel
    if ($k -eq 'tools') { $sp.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0) }
    [void]$sp.Children.Add((New-Text '' 14 '#E8EAF0' 'SemiBold'))
    [void]$sp.Children.Add((New-Text '' 12 '#8A90A2'))
    [void]$ui.Nav.Items.Add($sp)
}
$ui.Nav.Add_SelectionChanged({ Show-Current })
$ui.BtnRu.Add_Click({ Set-Lang 'ru' })
$ui.BtnEn.Add_Click({ Set-Lang 'en' })

$ui.BtnDefaults.Add_Click({
    foreach ($o in $Options) { $state[$o.Name] = Get-OptDefault $o $hw }
    if (Test-Path -LiteralPath $choiceFile) { Remove-Item -LiteralPath $choiceFile -Force }
    Show-Current
    Update-Summary
})

$ui.BtnRun.Add_Click({
    $avail = @($Options | Where-Object { -not $problem[$_.Name] })
    $on = @($avail | Where-Object { $state[$_.Name] }).Count
    $restore = if ($state['CreateRestorePoint']) { T 'Перед изменениями создаётся точка восстановления.' 'A restore point is created before any change.' } else { T 'ВНИМАНИЕ: точка восстановления выключена — откатить изменения будет нельзя.' 'WARNING: the restore point is off, changes cannot be undone.' }
    $msg = (T "Запустить настройку Windows?`n`nВключено пунктов: {0} из {1}.`n{2}`n`nОткроется окно с ходом работы — не закрывай его до конца. Нужен интернет. В конце будет предложена перезагрузка.`n`nСписок всего, что будет сделано: Инструменты -> «Что будет сделано»." "Start Windows setup?`n`nEnabled items: {0} of {1}.`n{2}`n`nA progress window will open, keep it open until it finishes. Internet is required. You will be offered a restart at the end.`n`nFull list: Tools -> ""What will be done"".") -f $on, $avail.Count, $restore
    if ([System.Windows.MessageBox]::Show($msg, (T 'Оптимизация ПК' 'PC Optimizer'), 'YesNo', 'Question') -ne 'Yes') { return }

    $toggles = [ordered]@{}; $programs = [ordered]@{}
    foreach ($o in $Options) {
        if ($o.Kind -eq 'Program') { $programs[$o.Name] = [bool]$state[$o.Name] } else { $toggles[$o.Name] = [bool]$state[$o.Name] }
    }
    Save-Choice
    $settings = Join-Path $env:TEMP 'optimizerpc-settings.json'
    [pscustomobject]@{ Toggles = $toggles; Programs = $programs } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $settings -Encoding UTF8
    $setup = Join-Path $root 'Setup-Windows.ps1'
    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$setup`" -SettingsFile `"$settings`" -Lang $global:OptLang"
        $window.Close()
    } catch {
        [System.Windows.MessageBox]::Show((T 'Нужны права администратора — запуск отменён.' 'Administrator rights are required, setup cancelled.'), 'OptimizerPC') | Out-Null
    }
})

$ui.Nav.SelectedIndex = 0
Apply-Lang
$window.Add_Closing({ Save-Choice })
[void]$window.ShowDialog()

} catch {
    Show-Fatal $_
}
