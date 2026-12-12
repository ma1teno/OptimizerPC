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
. (Join-Path $root 'Appearance.ps1')
. (Join-Path $root 'Overview.ps1')
. (Join-Path $root 'Advisor.ps1')
. (Join-Path $root 'Studio.ps1')
. (Join-Path $root 'Utilities.ps1')
. (Join-Path $root 'Updates.ps1')
. (Join-Path $root 'Results.ps1')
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
    <Style x:Key="Swatch" TargetType="RadioButton">
      <Setter Property="Margin" Value="4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Frame" BorderThickness="1" BorderBrush="{DynamicResource Edge}" Background="{TemplateBinding Background}" Padding="14,12">
              <StackPanel Orientation="Horizontal">
                <TextBlock x:Name="Mark" Text="[ ]" FontFamily="Consolas" Margin="0,0,9,0"/>
                <ContentPresenter/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Frame" Property="BorderBrush" Value="{DynamicResource Subtle}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Mark" Property="Text" Value="[x]"/>
                <Setter TargetName="Frame" Property="BorderBrush" Value="{Binding Foreground, RelativeSource={RelativeSource TemplatedParent}}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Width="46" Height="26">
              <Border x:Name="Track" CornerRadius="13" Background="{DynamicResource Dim}"/>
              <Ellipse x:Name="Knob" Width="20" Height="20" Fill="#C9CEDA" HorizontalAlignment="Left" Margin="3,0,0,0"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource Highlight}"/>
                <Setter TargetName="Knob" Property="Fill" Value="{DynamicResource Negative}"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource Dim}"/>
                <Setter TargetName="Knob" Property="Fill" Value="#3A3F4B"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource TextMain}"/>
      <Setter Property="Background" Value="{DynamicResource ControlFill}"/>
      <Setter Property="Padding" Value="18,10"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="{DynamicResource ControlRadius}" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.83"/></Trigger>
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
            <StackPanel Margin="0,0,2,2">
              <TextBlock x:Name="Heading" Visibility="Collapsed"
                         Foreground="{DynamicResource Subtle}" FontSize="11" FontWeight="SemiBold" Margin="13,8,0,8"/>
              <Border x:Name="B" CornerRadius="{DynamicResource ControlRadius}" Background="Transparent">
                <Grid>
                  <Border x:Name="Accent" Background="{DynamicResource Highlight}" Width="3" Height="18" CornerRadius="2" HorizontalAlignment="Left" Visibility="Hidden"/>
                  <ContentPresenter Margin="10,7,9,7"/>
                </Grid>
              </Border>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource Hover}"/></Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="B" Property="Background" Value="{DynamicResource Pressed}"/>
                <Setter TargetName="Accent" Property="Visibility" Value="Visible"/>
              </Trigger>
              <DataTrigger Binding="{Binding Content.Tag, RelativeSource={RelativeSource Self}}" Value="workspace">
                <Setter TargetName="Heading" Property="Visibility" Value="Visible"/>
                <Setter TargetName="Heading" Property="Text" Value="{Binding Tag[0], RelativeSource={RelativeSource AncestorType=ListBox}}"/>
              </DataTrigger>
              <DataTrigger Binding="{Binding Content.Tag, RelativeSource={RelativeSource Self}}" Value="settings">
                <Setter TargetName="Heading" Property="Visibility" Value="Visible"/>
                <Setter TargetName="Heading" Property="Text" Value="{Binding Tag[1], RelativeSource={RelativeSource AncestorType=ListBox}}"/>
              </DataTrigger>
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
              <Border x:Name="PART_Track" CornerRadius="4" Background="{DynamicResource ControlFill}"/>
              <Border x:Name="PART_Indicator" CornerRadius="4" Background="{DynamicResource Pressed}" HorizontalAlignment="Left"/>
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
                      <Border CornerRadius="4" Background="{DynamicResource Dim}"/>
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
        WindowStartupLocation="CenterScreen" Background="{DynamicResource Ink}" Foreground="{DynamicResource TextMain}"
        FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
$styles
    <DataTemplate x:Key="TerminalArt">
      <Viewbox Width="126" Height="98" IsHitTestVisible="False">
        <Grid Width="180" Height="140" ClipToBounds="True">
          <TextBlock FontFamily="Consolas" FontSize="13" FontWeight="Bold" LineHeight="12" LineStackingStrategy="BlockLineHeight" Foreground="{DynamicResource Highlight}" HorizontalAlignment="Center" VerticalAlignment="Center" xml:space="preserve">                .:++#&#10;          .:+###@@@@@&#10;   .:++#  #@@@@@@@@@@&#10; +#@@@@@  #@@@@@@@@@@&#10; #@@@@@@  #@@@@@@@@@@&#10; .......  ...........&#10; #@@@@@@  #@@@@@@@@@@&#10; +#@@@@@  #@@@@@@@@@@&#10;   ·:++#  #@@@@@@@@@@&#10;          ·:+###@@@@@&#10;                ·:++#</TextBlock>
        </Grid>
      </Viewbox>
    </DataTemplate>
    <DataTemplate x:Key="Chip">
      <Viewbox Width="206" Height="140" IsHitTestVisible="False">
        <Canvas Width="240" Height="164">
          <Ellipse Width="230" Height="155" Canvas.Left="5" Canvas.Top="5">
            <Ellipse.Fill>
              <RadialGradientBrush>
                <GradientStop Color="#7055DAD4" Offset="0"/>
                <GradientStop Color="#0055DAD4" Offset="1"/>
              </RadialGradientBrush>
            </Ellipse.Fill>
          </Ellipse>
          <Path Stroke="#38737D" StrokeThickness="1.2" Data="M 75,84 L 29,60 H 4 M 57,84 H 16 M 83,94 L 27,124 H 0 M 96,107 L 27,145 M 132,117 L 188,148 H 222 M 150,103 L 215,139 M 173,92 L 208,111 H 238 M 162,88 L 211,61 H 239 M 153,73 L 220,36 M 137,66 L 210,25 M 103,98 L 45,67 V 44 L 17,29 M 94,64 L 55,42 V 22"/>
          <Path Fill="#60DDCF" Data="M 14,84 a 2.5,2.5 0 1,0 5,0 a 2.5,2.5 0 1,0 -5,0 M 53,22 a 2.5,2.5 0 1,0 5,0 a 2.5,2.5 0 1,0 -5,0 M 218,36 a 2.5,2.5 0 1,0 5,0 a 2.5,2.5 0 1,0 -5,0 M 206,111 a 2.5,2.5 0 1,0 5,0 a 2.5,2.5 0 1,0 -5,0 M 25,124 a 2.5,2.5 0 1,0 5,0 a 2.5,2.5 0 1,0 -5,0"/>
          <Path Fill="#132633" Stroke="#4B95AD" StrokeLineJoin="Round" Data="M 42,95 L 120,53 L 198,95 V 102 L 120,144 L 42,102 Z"/>
          <Path Fill="#20535F" Stroke="#67BFCC" Data="M 42,95 L 120,53 L 198,95 L 120,137 Z"/>
          <Path Stroke="#7EEBD3" Opacity=".8" StrokeDashArray="1,3" StrokeThickness="2" Data="M 51,98 L 120,135 L 189,98"/>
          <Path Fill="#102836" Stroke="#65EED4" StrokeThickness="1.5" Data="M 48,80 L 120,41 L 192,80 V 87 L 120,126 L 48,87 Z"/>
          <Path Fill="#43D6BF" Stroke="#9FFFE7" Data="M 48,80 L 120,41 L 192,80 L 120,119 Z"/>
          <Path Fill="#173348" Stroke="#78D2DA" Data="M 57,60 L 120,26 L 183,60 V 75 L 120,109 L 57,75 Z"/>
          <Path Fill="#1F5461" Data="M 58,62 L 120,95 V 108 L 58,74 Z"/>
          <Path Stroke="#B8FFED" StrokeThickness="1.5" Data="M 57,60 L 120,26 L 183,60 L 120,94 Z">
            <Path.Fill>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                <GradientStop Color="#48ACA5" Offset="0"/>
                <GradientStop Color="#224459" Offset=".85"/>
              </LinearGradientBrush>
            </Path.Fill>
          </Path>
          <Path Stroke="#78CCCA" Data="M 68,60 L 120,32 L 172,60 L 120,88 Z"/>
          <Path Fill="#A0FFE2" Data="M 1,17 L 10,3 L 29,3 L 24,10 L 14,10 L 9,17 L 13,23 L 8,30 Z" RenderTransform="1,0.54,-1,0.54,120,42"/>
          <Path Fill="#8DC2FF" Data="M 12,29 L 22,14 L 31,14 L 21,29 Z" RenderTransform="1,0.54,-1,0.54,120,42"/>
        </Canvas>
      </Viewbox>
    </DataTemplate>
  </Window.Resources>

  <Grid Background="{DynamicResource Ink}">
    <Grid x:Name="Texture" IsHitTestVisible="False" Opacity=".42">
      <Grid.Background>
        <DrawingBrush TileMode="Tile" Viewport="0,0,20,20" ViewportUnits="Absolute" Viewbox="0,0,20,20" ViewboxUnits="Absolute">
          <DrawingBrush.Drawing>
            <GeometryDrawing Brush="#427661" Geometry="M 0,0 H 1 V 1 H 0 Z"/>
          </DrawingBrush.Drawing>
        </DrawingBrush>
      </Grid.Background>
    </Grid>
    <Grid x:Name="MainPanel">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="232"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <UniformGrid x:Name="RainLayer" Grid.Column="1" Grid.RowSpan="2" Rows="1"
                   ClipToBounds="True" IsHitTestVisible="False" Visibility="Collapsed">
        <UniformGrid.OpacityMask>
          <LinearGradientBrush StartPoint="0,0" EndPoint="0,80" MappingMode="Absolute" SpreadMethod="Pad">
            <GradientStop Offset="0" Color="#CCFFFFFF"/>
            <GradientStop Offset="0.62" Color="#A8FFFFFF"/>
            <GradientStop Offset="1" Color="#36FFFFFF"/>
          </LinearGradientBrush>
        </UniformGrid.OpacityMask>
      </UniformGrid>
      <Border Grid.RowSpan="3" Background="{DynamicResource Rail}" BorderBrush="{DynamicResource Edge}" BorderThickness="0,0,1,0"/>
      <StackPanel Orientation="Horizontal" Margin="22,0,0,0" VerticalAlignment="Center">
        <Border x:Name="TerminalMark" BorderThickness="1" BorderBrush="{DynamicResource Highlight}" Width="39" Height="33">
          <TextBlock Text="&gt;_" VerticalAlignment="Center" FontFamily="Consolas" Foreground="{DynamicResource Highlight}" FontSize="20" FontWeight="Bold" HorizontalAlignment="Center"/>
        </Border>
        <Viewbox x:Name="ClassicMark" Width="32" Height="32">
          <Canvas Width="32" Height="32">
            <Path Fill="#60E5C5" Data="M 1,17 L 10,3 L 29,3 L 24,10 L 14,10 L 9,17 L 13,23 L 8,30 Z"/>
            <Path Fill="#7BA9FF" Data="M 12,29 L 22,14 L 31,14 L 21,29 Z"/>
          </Canvas>
        </Viewbox>
        <StackPanel Margin="9,0,0,0" VerticalAlignment="Center">
          <TextBlock Foreground="{DynamicResource TextMain}" x:Name="AppTitle" FontSize="20" FontWeight="SemiBold" Margin="0,0,0,1" VerticalAlignment="Center"/>
          <TextBlock x:Name="AppVer" FontSize="11" Foreground="{DynamicResource Subtle}" Margin="0,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
      </StackPanel>
      <DockPanel Grid.Row="1">
        <Border x:Name="ClockPanel" DockPanel.Dock="Top" BorderThickness="0,1" BorderBrush="{DynamicResource Edge}" Margin="16,0,16,6" Padding="0,6,0,7">
          <StackPanel>
            <Grid>
              <TextBlock Text="LOCAL TIME" FontSize="11" Foreground="{DynamicResource Subtle}"/>
              <TextBlock x:Name="Calendar" HorizontalAlignment="Right" FontSize="11" Foreground="{DynamicResource Subtle}"/>
            </Grid>
            <TextBlock x:Name="Clock" FontSize="38" Foreground="{DynamicResource Highlight}" HorizontalAlignment="Center"/>
          </StackPanel>
        </Border>
      <ListBox x:Name="Nav" Margin="12,0,10,6" Padding="0" Background="Transparent" BorderThickness="0"
               ItemContainerStyle="{StaticResource Nav}" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
      </DockPanel>

      <Grid Grid.Column="1" Margin="24,16,24,17">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="TitleShade" Margin="-12,-6,0,-6" Width="350" HorizontalAlignment="Left" IsHitTestVisible="False">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
              <GradientStop Color="#00050706" Offset="0"/>
              <GradientStop Color="#D8050706" Offset="0.05"/>
              <GradientStop Color="#D8050706" Offset="0.70"/>
              <GradientStop Color="#00050706" Offset="1"/>
            </LinearGradientBrush>
          </Border.Background>
        </Border>
        <StackPanel Margin="0,0,12,0">
          <TextBlock x:Name="ShellPath" FontSize="11" Margin="0,0,0,3" Foreground="{DynamicResource Highlight}"/>
          <TextBlock x:Name="CatTitle" FontSize="24" FontWeight="SemiBold" TextWrapping="Wrap"/>
          <TextBlock x:Name="SysLine" Foreground="{DynamicResource Subtle}" FontSize="13" Margin="0,4,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Height="36">
          <Button x:Name="BtnTheme" Style="{StaticResource Btn}" FontFamily="Segoe MDL2 Assets" FontSize="16" Content="&#xE790;" Foreground="{DynamicResource Highlight}" Padding="10,6" Margin="0,0,8,0"/>
          <Button x:Name="BtnUpdate" Style="{StaticResource Btn}" Padding="10,4" Margin="0,0,8,0" Background="#3A2F12" Foreground="#F2C14E" Visibility="Collapsed"/>
          <Border Background="{DynamicResource Input}" BorderBrush="{DynamicResource Edge}" BorderThickness="1" CornerRadius="{DynamicResource ControlRadius}" Padding="11,0,4,0" Margin="0,0,10,0">
            <Grid Width="145">
              <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" VerticalAlignment="Center" Foreground="{DynamicResource Subtle}"/>
              <TextBlock x:Name="Placeholder" Foreground="{DynamicResource Subtle}" VerticalAlignment="Center" Margin="23,0,0,0" IsHitTestVisible="False" FontSize="13"/>
              <TextBox x:Name="Search" Margin="21,0,27,0" VerticalContentAlignment="Center" Foreground="White" Background="Transparent" BorderThickness="0" CaretBrush="White" MaxLength="80"/>
              <Button x:Name="ClearSearch" Style="{StaticResource Btn}" Background="Transparent" FontFamily="Segoe MDL2 Assets" Content="&#xE711;" FontSize="12" HorizontalAlignment="Right" Padding="7,6" Visibility="Collapsed"/>
            </Grid>
          </Border>
          <Border Background="{DynamicResource Input}" CornerRadius="{DynamicResource ControlRadius}" Padding="3">
            <StackPanel Orientation="Horizontal">
              <Button x:Name="BtnRu" Style="{StaticResource Btn}" FontSize="12" Content="RU" Padding="10,5"/>
              <Button x:Name="BtnEn" Style="{StaticResource Btn}" FontSize="12" Content="EN" Padding="10,5"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </Grid>
      <ScrollViewer Grid.Row="1" Grid.Column="1" x:Name="Scroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="24,0,18,14">
        <StackPanel x:Name="List"/>
      </ScrollViewer>

      <Border Grid.Row="2" Grid.ColumnSpan="2" Background="{DynamicResource Rail}" BorderBrush="{DynamicResource Edge}" BorderThickness="0,1,0,0"/>
      <Grid Grid.Row="2" Margin="16,12">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Button x:Name="BtnPlan" Style="{StaticResource Btn}" Padding="8,9">
          <StackPanel Orientation="Horizontal">
            <TextBlock FontFamily="Segoe MDL2 Assets" Foreground="{DynamicResource Highlight}" Text="&#xE9D5;" VerticalAlignment="Center" Margin="0,0,9,0"/>
            <TextBlock x:Name="Summary" FontWeight="SemiBold" FontSize="13"/>
          </StackPanel>
        </Button>
        <Button x:Name="BtnClear" Grid.Column="1" Margin="6,0,0,0" Style="{StaticResource Btn}" Padding="8,9" FontSize="12"/>
      </Grid>
      <Grid x:Name="BottomBar" Grid.Row="2" Grid.Column="1" Margin="24,12">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <WrapPanel VerticalAlignment="Center">
          <TextBlock x:Name="PresetLabel" FontSize="13" Foreground="{DynamicResource Subtle}" VerticalAlignment="Center" Margin="0,0,10,0"/>
          <Button x:Name="BtnMin" Style="{StaticResource Btn}" FontSize="13" Padding="12,9" Margin="0,0,5,0"/>
          <Button x:Name="BtnDefaults" Style="{StaticResource Btn}" FontSize="13" Padding="12,9" Margin="0,0,5,0"/>
          <Button x:Name="BtnMax" Style="{StaticResource Btn}" FontSize="13" Padding="12,9" Margin="0,0,5,0"/>
        </WrapPanel>
        <Button x:Name="BtnRun" Grid.Column="1" VerticalAlignment="Center" Style="{StaticResource Btn}" Background="{DynamicResource Highlight}" Foreground="{DynamicResource Negative}" FontWeight="SemiBold"/>
      </Grid>
    </Grid>
      <Border x:Name="RunPanel" Margin="24" CornerRadius="{DynamicResource ControlRadius}" Background="{DynamicResource Surface}" Visibility="Collapsed">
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
          <TextBlock x:Name="RunStep" Grid.Row="1" Foreground="{DynamicResource Subtle}" Margin="0,6,0,12" TextWrapping="Wrap"/>
          <ProgressBar x:Name="RunBar" Grid.Row="2" Style="{StaticResource Bar}" Minimum="0" Maximum="1" Value="0"/>
          <TextBlock x:Name="RunSub" Grid.Row="3" Foreground="{DynamicResource Subtle}" FontSize="12" Margin="0,6,0,10"/>
          <Border Grid.Row="4" CornerRadius="{DynamicResource ControlRadius}" Background="{DynamicResource Ink}" Padding="14,10">
            <ScrollViewer x:Name="RunScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <StackPanel x:Name="RunLog"/>
            </ScrollViewer>
          </Border>
          <WrapPanel Grid.Row="5" HorizontalAlignment="Right" Margin="0,14,0,0">
            <Button x:Name="BtnResults" Style="{StaticResource Btn}" Margin="0,0,10,0" Visibility="Collapsed"/>
            <Button x:Name="BtnReport" Style="{StaticResource Btn}" Margin="0,0,10,0" Visibility="Collapsed"/>
            <Button x:Name="BtnBack" Style="{StaticResource Btn}" Margin="0,0,10,0" Visibility="Collapsed"/>
            <Button x:Name="BtnRestart" Style="{StaticResource Btn}" Background="{DynamicResource Pressed}" Foreground="White" FontWeight="SemiBold" Visibility="Collapsed"/>
          </WrapPanel>
        </Grid>
      </Border>
  </Grid>
</Window>
"@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$area = [Windows.SystemParameters]::WorkArea
$window.MinWidth = [math]::Min($window.MinWidth,$area.Width)
$window.MinHeight = [math]::Min($window.MinHeight,$area.Height)
$window.Width = [math]::Min($window.Width,$area.Width)
$window.Height = [math]::Min($window.Height,$area.Height)
$ui = @{}
foreach ($n in 'AppTitle','RainLayer','TitleShade','ClockPanel','Clock','Calendar','Texture','ShellPath','ClassicMark','TerminalMark','BtnTheme','ClearSearch','BtnPlan','BtnClear','Search','Placeholder', 'AppVer', 'SysLine', 'BtnUpdate', 'BtnRu', 'BtnEn', 'MainPanel', 'Nav', 'CatTitle', 'Scroll', 'List',
               'RunPanel', 'RunTitle', 'RunStep', 'RunBar', 'RunSub', 'RunScroll', 'RunLog', 'BtnResults', 'BtnReport', 'BtnBack', 'BtnRestart',
               'Summary', 'BottomBar', 'PresetLabel', 'BtnMin', 'BtnDefaults', 'BtnMax', 'BtnRun') { $ui[$n] = $window.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri](Join-Path $root 'app.ico')) } catch { $null = $_ }

function Brush([string]$c) {
    if ($script:colorMap -and $script:colorMap[$c]) { $c = $script:colorMap[$c] }
    $bc.ConvertFromString($c)
}
function Thick([double]$l, [double]$t, [double]$r, [double]$b) { [System.Windows.Thickness]::new($l, $t, $r, $b) }

# Отдельное окно в том же стиле (диагностика, автозагрузка, откат)
function New-SubWindow([string]$title, [int]$w, [int]$h) {
    $sw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="$w" Height="$h" Background="{DynamicResource Ink}" Foreground="{DynamicResource TextMain}" FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
$styles
  </Window.Resources>
</Window>
"@)))
    $sw.Width = [math]::Min($sw.Width,[Windows.SystemParameters]::WorkArea.Width)
    $sw.Height = [math]::Min($sw.Height,[Windows.SystemParameters]::WorkArea.Height)
    Set-ThemeResources $sw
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
$script:appxProblems = @{}
$script:removeAllUsers = $false
function Update-Problems {
    foreach ($o in $Options) {
        $problem[$o.Name] = if ($o.Requires) { Get-RequirementProblem $o.Requires $hw } else { $null }
        if ($o.Kind -eq 'Remove' -and $script:appxProblems) { $problem[$o.Name] = $script:appxProblems[$o.Name] }
    }
}
Update-Problems
foreach ($o in $Options) { $state[$o.Name] = Get-OptDefault $o $hw }
$saved = Read-JsonFile $choiceFile
if ($saved) { foreach ($prop in $saved.PSObject.Properties) { if ($prop.Name -notlike 'App_*' -and $prop.Name -ne 'StartupBatch' -and $prop.Name -notlike 'Pause*' -and $prop.Value -is [bool] -and $state.ContainsKey($prop.Name) -and -not $problem[$prop.Name]) { $state[$prop.Name] = [bool]$prop.Value } } }

function Save-Choice { try { Write-JsonFile $choiceFile $state } catch { $null = $_ } }
function Save-Pref { try { Write-JsonFile $prefFile @{ Lang = $global:OptLang; AutoFetch = $script:autoFetch; GameExecutable = $script:OptGameExecutable; Theme = $script:themeName; Rain = $script:rainEnabled } } catch { $null = $_ } }

function Get-SystemLine {
    try {
        $script:systemParts = @()
        $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name -replace '\(R\)|\(TM\)|CPU|Processor|\d+-Core', '' -replace '\s+', ' '
        $gpu = ($hw.Gpus | ForEach-Object { $_.Name -replace 'NVIDIA GeForce |AMD Radeon\(TM\) |\(R\)' }) -join ' + '
        $os  = (Get-CimInstance Win32_OperatingSystem).Caption -replace 'Майкрософт |Microsoft ', ''
        $kind = if ($hw.IsLaptop) { T 'Ноутбук' 'Laptop' } else { T 'ПК' 'Desktop' }
        $script:systemParts = @($kind,$cpu.Trim(),$gpu,("$($hw.RamGB) " + (T 'ГБ ОЗУ' 'GB RAM')),$os)
        return ($script:systemParts -join ' · ')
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
    if ($script:terminal) { $b.CornerRadius = [Windows.CornerRadius]::new(1) }
    $b.Background = Brush $bg; $b.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $b.Child = (New-Text $text 11 $fg)
    return $b
}
function New-Card {
    $card = New-Object System.Windows.Controls.Border
    $card.CornerRadius = [System.Windows.CornerRadius]::new(12); $card.Padding = Thick 16 12 16 12; $card.Margin = Thick 0 0 0 8
    if ($script:terminal) { $card.CornerRadius = [Windows.CornerRadius]::new(1) }
    $card.Background = Brush '#151C29'
    $card.BorderBrush = Brush '#243044'
    $card.BorderThickness = Thick 1 1 1 1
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
    $h = New-Text $text 14 '#C8D6EC' 'SemiBold'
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

$navKeys = @('overview','advisor','monitor','frames','internet','maintenance','history') + @($Categories | ForEach-Object Key) + 'tools'
$navNames = @{
    advisor = @('Подбор настроек','Setup advisor')
    overview = @('Обзор','Overview'); monitor = @('Мониторинг','Monitor'); frames = @('Замер FPS','Frame capture')
    internet = @('Проверка сети','Network tests'); maintenance = @('Фон и очистка','Apps & cleanup')
    history = @('История и откат','History & undo'); tools = @('Инструменты','Tools')
}
$navIcons = @(0xE80F,0xE713,0xE9D9,0xE7FC,0xE968,0xE74D,0xE81C,0xECAA,0xE7F8,0xE7FC,0xE767,0xE77B,0xE74D,0xE770,0xE90F)

function Update-Summary {
    $avail = @($Options | Where-Object { -not $problem[$_.Name] })
    $on = @($avail | Where-Object { $state[$_.Name] }).Count
    $ui.Summary.Text = (T 'План · {0}' 'Plan · {0}') -f $on
    $ui.BtnPlan.ToolTip = (T 'Посмотреть план · выбрано {0} из {1}' 'Review plan · {0} of {1} selected') -f $on, $avail.Count
    $ui.BtnClear.IsEnabled = $on -gt 0
    for ($i = 0; $i -lt $navKeys.Count; $i++) {
        $key = $navKeys[$i]
        $item = $ui.Nav.Items[$i]
        if ($navNames[$key]) {
            $item.Children[1].Text = T $navNames[$key][0] $navNames[$key][1]
        } else {
            $item.Children[1].Text = if ($key -eq 'games') { T 'Игры и графика' 'Games & graphics' } elseif ($key -eq 'apps') { T 'Удаление ПО' 'Remove apps' } else { Get-CatTitle $key }
            $count = @($avail | Where-Object { $_.Cat -eq $key -and $state[$_.Name] }).Count
            $item.Children[2].Text = if ($count) { "$count" } else { '' }
        }
    }
    $ui.BtnRun.IsEnabled = $on -gt 0
}

function New-OptionCard($o, [switch]$Review) {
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
    [Windows.Automation.AutomationProperties]::SetName($cb,(Get-OptTitle $o))
    $cb.IsChecked = [bool]$state[$o.Name]; $cb.Tag = $o.Name
    if (-not $Review) {
        $cb.Add_Click({ param($s) $state[$s.Tag] = [bool]$s.IsChecked; Update-Summary })
    }
    [System.Windows.Controls.Grid]::SetColumn($cb, 1)

    [void]$grid.Children.Add($text); [void]$grid.Children.Add($cb)
    $card.Child = $grid
    if ($why) {
        $cb.IsEnabled = $false; $card.Opacity = 0.55
    } else {
        $card.Cursor = [System.Windows.Input.Cursors]::Hand
        $card.Add_MouseLeftButtonUp({ param($s)
            $t = $s.Child.Children[1]
            if (-not $t.IsMouseOver) {
                $t.IsChecked = -not $t.IsChecked
                $t.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
            }
        })
    }
    return $card
}

function Show-Category([string]$key) {
    $ui.CatTitle.Text = Get-CatTitle $key
    $ui.List.Children.Clear()
    if ($key -eq 'games') { [void]$ui.List.Children.Add((New-PerformanceControls)) }
    $hintText = switch ($key) {
        'programs' { T 'Отметь, что поставить. Всё скачивается с официальных источников через winget (встроен в Windows 11).' 'Pick what to install. Everything comes from official sources via winget (built into Windows 11).' }
        'apps'     { T 'Удаление может стереть данные. Сохрани их заранее. Откат даёт ссылки на Store, данные и подготовку для новых учётных записей не возвращает.' 'Back up app data first. Undo provides Store links only. It cannot restore data or provisioning for new accounts.' }
        default    { $null }
    }
    if ($hintText) { $hint = New-Text $hintText 13 '#A2B0C7'; $hint.Margin = Thick 0 0 0 10; [void]$ui.List.Children.Add($hint) }
    if ($key -eq 'apps') {
        $scope = New-Object Windows.Controls.CheckBox
        $scope.Content = T 'Также удалить для остальных и будущих пользователей' 'Also remove for other and future users'
        $scope.Foreground = Brush '#F2C14E'
        $scope.IsChecked = $script:removeAllUsers
        $scope.Add_Click({ param($c) $script:removeAllUsers = [bool]$c.IsChecked })
        [void]$ui.List.Children.Add($scope)
        $items = @($Options | Where-Object Kind -eq 'Remove')
        $available = @($items | Where-Object { -not $problem[$_.Name] })
        foreach ($group in $available | Group-Object { Get-AppGroup $_.Name }) {
            [void]$ui.List.Children.Add((New-GroupHeader ($group.Name + ' / ' + $group.Count)))
            foreach ($o in $group.Group) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
        }
        [void]$ui.List.Children.Add((New-GroupHeader (T 'Не установлено или заблокировано' 'Absent or blocked')))
        foreach ($o in $items | Where-Object { $problem[$_.Name] }) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
    } elseif ($key -eq 'programs') {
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
function New-PlanReview([switch]$Retry) {
    $intro = T 'Сними лишние пункты и нажми «Готово». Изменится только выбор в плане. Настройки Windows применяются отдельно.' 'Uncheck items and click Done to update your selection. Applying Windows changes is a separate step.'
    if ($Retry) {
        $intro = T 'Оставь нужные пункты. «Готово» заменит текущий план этим списком. Изменения в Windows нужно подтвердить отдельно.' 'Keep the items you want. Done replaces the current plan with this list. Applying it requires separate confirmation.'
    }
    $d = New-DialogGrid $intro -WithButtons
    $checks = @()
    foreach ($category in $Categories) {
        $items = @($Options | Where-Object { $_.Cat -eq $category.Key -and $state[$_.Name] -and -not $problem[$_.Name] })
        if (-not $items.Count) { continue }
        [void]$d.Panel.Children.Add((New-GroupHeader (Get-CatTitle $category.Key)))
        foreach ($o in $items) {
            if ($o.Name -eq 'StartupBatch') {
                foreach ($entry in $script:startupChanges) { [void]$d.Panel.Children.Add((New-Text $entry.Label 13 '#A8B1C4')) }
            }
            if ($o.Name -eq 'GameGpuPreference') { [void]$d.Panel.Children.Add((New-Text $script:OptGameExecutable 13 '#9BC1F4')) }
            $card = New-OptionCard $o -Review
            $checks += $card.Child.Children[1]
            [void]$d.Panel.Children.Add($card)
        }
    }
    if (-not $checks.Count) {
        [void]$d.Panel.Children.Add((New-GroupHeader (T 'План пуст. Выбери настройки или готовый набор.' 'Plan is empty. Choose settings or a preset.')))
    }
    $off = @($Options | Where-Object { $_.Kind -eq 'Toggle' -and -not $state[$_.Name] -and -not $problem[$_.Name] })
    if ($off.Count) {
        $more = New-Object Windows.Controls.Expander
        $more.Foreground = Brush '#AABBD4'
        $more.Header = (T 'Другие доступные настройки · ' 'Other available settings · ') + $off.Count
        $lines = @($off | ForEach-Object { '– ' + (Get-OptTitle $_) })
        $more.Content = New-Text ($lines -join [Environment]::NewLine) 13 '#AABBD4'
        [void]$d.Panel.Children.Add($more)
    }
    $buttons = New-Object Windows.Controls.WrapPanel
    $buttons.HorizontalAlignment = 'Right'
    $buttons.Margin = Thick 0 14 0 0
    [Windows.Controls.Grid]::SetRow($buttons,2)
    $cancel = New-OverviewButton (T 'Отмена' 'Cancel') { }
    $cancel.IsCancel = $true
    $done = New-OverviewButton (T 'Готово' 'Done') { param($sourceControl) [Windows.Window]::GetWindow($sourceControl).DialogResult = $true } $true
    [void]$buttons.Children.Add($cancel)
    [void]$buttons.Children.Add($done)
    [void]$d.Grid.Children.Add($buttons)
    return @{ Grid = $d.Grid; Checks = $checks }
}

function Show-Plan {
    $w = New-SubWindow (T 'План оптимизации' 'Optimization plan') 700 660
    $review = New-PlanReview
    $w.Content = $review.Grid
    if ($w.ShowDialog() -eq $true) {
        foreach ($check in $review.Checks) { $state[$check.Tag] = $check.IsChecked -and -not $problem[$check.Tag] }
        Update-Summary
        Show-Current
    }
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
    foreach ($b in 'BtnResults', 'BtnReport', 'BtnBack', 'BtnRestart') { $ui[$b].Visibility = 'Collapsed' }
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
    $script:removeAllUsers = $false
    $script:startupChanges = @()
    $state.StartupBatch = $false
    Update-Problems
    if ($ev) {
        if ($ev.runId -match '^[a-f0-9]{32}$') {
            $r.ResultId = $ev.runId
            $ui.BtnResults.Visibility = 'Visible'
        }
        $r.Report = [string]$ev.report; $r.ReportDir = [string]$ev.dir; $r.Restart = [bool]$ev.restart
        $manual = @($ev.manual | Where-Object { $_ }).Count
        if ($ev.aborted) {
            $ui.RunTitle.Text = T 'Настройка остановлена' 'Setup stopped'
            $ui.RunStep.Text = T 'Проверь сообщения ниже перед повторным запуском.' 'Check the messages below before retrying.'
        } elseif ($ev.problems -or $manual) {
            $ui.RunTitle.Text = T 'Готово, но не всё получилось' 'Done, but not everything worked'
            $ui.RunStep.Text = (T 'Шагов с ошибками: {0}. Действий вручную: {1}. Подробности — в отчёте.' 'Steps with errors: {0}. Manual actions: {1}. See the report for details.') -f $ev.problems, $manual
        } else {
            $ui.RunTitle.Text = T 'Всё готово' 'All done'
            $ui.RunStep.Text = T 'Шаги завершены без ошибок.' 'Steps completed without errors.'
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

$ui.BtnResults.Add_Click({
    Set-Busy $false
    Open-WorkspacePage 'history'
    Open-RunResults $script:run.ResultId
    Update-Summary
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
    # Never publish an older snapshot after a run finishes.
    if ($script:checkingState) { $script:repeatStateCheck = $true; return }
    $script:checkingState = $true
    $script:lastCheck = $null
    Start-Background {
        param($root, $lang, $arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'Options.ps1')
        $applied = @{}; $blocked = @{}; $removed = @{}
        $packages = @()
        try { $packages = @(Get-AppxPackage -ErrorAction Stop) } catch { $packages = $null }
        foreach ($o in $Options) {
            if ($o.Kind -eq 'Remove') {
                if ($null -ne $packages) {
                    $removed[$o.Name] = -not ($packages | Where-Object { $o.Packages -contains $_.Name })
                }
                $blocked[$o.Name] = if ($null -eq $packages) { T 'Проверка недоступна' 'Scan unavailable' } else { Get-RemovalBlock $o $packages }
                continue
            }
            if ($o.Kind -eq 'Program' -or $o.TestNeedsAdmin) { continue }
            $v = Test-OptApplied $o
            if ($null -ne $v) { $applied[$o.Name] = $v }
        }
        [pscustomobject]@{ Applied = $applied; Blocked = $blocked; Removed = $removed }
    } {
        param($res)
        $r = $res | Select-Object -First 1
        $script:checkingState = $false
        if ($script:repeatStateCheck) { $script:repeatStateCheck = $false; Start-StateCheck; return }
        if (-not $r.Applied) {
            if ($script:resultId -and (Test-Page 'history')) { Show-History }
            return
        }
        $script:observed = $r.Applied + $r.Removed
        $script:lastCheck = Get-Date -Format 'dd.MM.yyyy HH:mm:ss'
        $script:applied = $r.Applied
        $script:applied.GameGpuPreference = [bool]$script:OptGameExecutable -and (Test-GameGpuPreference $script:OptGameExecutable)
        $script:appxProblems = $r.Blocked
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

function New-StartupCheck($label,$detail,$tag,$selected,$allowed) {
    $check = New-Object Windows.Controls.CheckBox
    $check.Tag = $tag
    $check.Margin = Thick 0 4 0 10
    $check.IsEnabled = [bool]$allowed
    $check.IsChecked = $allowed -and $selected
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $label 14 '#E8EAF0' 'SemiBold'))
    $text = New-Text $detail 12 '#A8B1C4'
    $text.TextTrimming = 'CharacterEllipsis'; $text.TextWrapping = 'NoWrap'
    $text.ToolTip = $detail
    [void]$sp.Children.Add($text)
    $check.Content = $sp
    return $check
}

function Show-Startup {
    $w = New-SubWindow (T 'Автозагрузка' 'Startup') 790 675
    $d = New-DialogGrid (T 'Отметь нужные изменения. Они попадут в план и выполнятся только после подтверждения. Системные задачи и службы защиты сюда не входят.' 'Select changes to stage in the plan. Confirm the plan separately to apply. System tasks and security services are excluded.') -WithButtons
    $w.Content = $d.Grid
    [void]$d.Panel.Children.Add((New-Text (T 'Читаю записи…' 'Loading entries…') 14 '#A8B1C4'))
    $button = New-OverviewButton (T 'Обновить план' 'Update plan') { param($control) [Windows.Window]::GetWindow($control).DialogResult = $true } $true
    $button.IsEnabled = $false
    $button.HorizontalAlignment = 'Right'
    [Windows.Controls.Grid]::SetRow($button,2)
    [void]$d.Grid.Children.Add($button)
    $session = @{ Token=[guid]::NewGuid().ToString(); Panel=$d.Panel; Button=$button; Checks=@() }
    $script:startupSession = $session
    Start-Background {
        param($root,$lang,$arg)
        $global:OptLang = $lang
        . (Join-Path $root 'Common.ps1')
        . (Join-Path $root 'StartupApps.ps1')
        . (Join-Path $root 'Options.ps1')
        [pscustomobject]@{ Data=(Get-StartupReview); Token=$arg }
    } {
        param($res)
        $result = $res | Select-Object -Last 1
        $view = $script:startupSession
        if (-not $view -or $view.Token -ne $result.Token) { return }
        $view.Panel.Children.Clear()
        foreach ($kind in 'run','task') {
            $title = if ($kind -eq 'run') { T 'Программы и папки запуска' 'Programs and startup folders' } else { T 'Задания при входе · игровые клиенты и чат' 'Logon tasks · game clients and chat' }
            [void]$view.Panel.Children.Add((New-GroupHeader $title))
            $rows = @($result.Data.Rows | Where-Object Kind -eq $kind)
            if (-not $rows.Count) { [void]$view.Panel.Children.Add((New-Text (T 'Нет подходящих записей.' 'No eligible entries.') 13 '#A8B1C4')) }
            foreach ($row in $rows) {
                $action = if ($row.Enabled) { T 'Отключить' 'Disable' } elseif ($kind -eq 'task') { T 'Отключено · возврат через историю' 'Disabled · restore via history' } else { T 'Включить' 'Enable' }
                $tag = [pscustomobject]@{ Kind=$kind; Id=$row.Id; Enabled=(-not $row.Enabled); Label="$action  /  $($row.Label)" }
                $checked = $state.StartupBatch -and $script:startupChanges.Id -contains $row.Id
                $c = New-StartupCheck $tag.Label $row.Detail $tag $checked ($row.Enabled -or $kind -eq 'run')
                $view.Checks += $c; [void]$view.Panel.Children.Add($c)
            }
        }
        if ($result.Data.Note) { [void]$view.Panel.Children.Add((New-Text $result.Data.Note 13 '#F2C14E')) }
        [void]$view.Panel.Children.Add((New-GroupHeader (T 'Службы · только если не пользуешься функцией' 'Services · only if you do not use the feature')))
        foreach ($row in $result.Data.Services) {
            $key = 'Manual' + $row.Name
            $opt = $Options | Where-Object Name -eq $key
            $detail = "$($row.Name) / $($row.Mode)  $($row.Clients)"
            $c = New-StartupCheck (Get-OptTitle $opt) $detail @{ Kind='service'; Key=$key } $state[$key] $row.Eligible
            $view.Checks += $c; [void]$view.Panel.Children.Add($c)
        }
        $view.Button.IsEnabled = $true
    } $session.Token
    if ($w.ShowDialog() -eq $true) {
        $script:startupChanges = @($session.Checks | Where-Object { $_.IsChecked -and $_.Tag.Kind -ne 'service' } | ForEach-Object Tag)
        foreach ($c in $session.Checks | Where-Object { $_.Tag.Kind -eq 'service' }) { $state[$c.Tag.Key] = [bool]$c.IsChecked }
        $state.StartupBatch = $script:startupChanges.Count -gt 0
        Update-Problems
        Update-Summary
        Show-Current
    }
    $script:startupSession = $null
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
        try {
            $portable = New-PortablePlan $state $problem
            if (-not $portable.Choice.Count) { throw (T 'Нет переносимых пунктов.' 'No portable items selected.') }
            Write-JsonFile $dlg.FileName $portable
            [void][Windows.MessageBox]::Show($window,((T 'Сохранено пунктов · ' 'Items saved · ') + $portable.Choice.Count),'OptimizerPC')
        }
        catch { [System.Windows.MessageBox]::Show($window, $_.Exception.Message, 'OptimizerPC') | Out-Null }
    }
}
$ToolLoad = {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'OptimizerPC (*.json)|*.json'
    if ($dlg.ShowDialog($window)) {
        try {
            if ((Get-Item -LiteralPath $dlg.FileName -ErrorAction Stop).Length -gt 262144) { throw 'JSON > 256 KB' }
            $plan = Read-PortablePlan (Read-JsonFile $dlg.FileName) $problem
            $lines = @((T 'Заменить текущий план? Windows не изменится.' 'Replace current plan? Windows will not be changed.'))
            $lines += @(($Options | Where-Object { $plan.Values[$_.Name] }) | ForEach-Object { Get-OptTitle $_ })
            if ($plan.Skipped.Count) { $lines += (T 'Пропущено · ' 'Skipped · ') + ($plan.Skipped -join ', ') }
            if ($plan.Summary.Remove) { $lines += T 'Включено удаление приложений для текущего пользователя.' 'Includes app removals for the current user.' }
            if (-not $plan.Summary.Total) { throw ((T 'Нет совместимых пунктов. ' 'No compatible items. ') + ($plan.Skipped -join ', ')) }
            $preview = New-SubWindow (T 'Импорт плана' 'Import plan') 660 570
            $d = New-DialogGrid $lines[0] -WithButtons
            [void]$d.Panel.Children.Add((New-Text (($lines | Select-Object -Skip 1) -join [Environment]::NewLine) 14 '#E8EAF0'))
            $accept = New-OverviewButton (T 'Заменить план' 'Replace plan') { param($c) [Windows.Window]::GetWindow($c).DialogResult = $true } $true
            [Windows.Controls.Grid]::SetRow($accept,2)
            [void]$d.Grid.Children.Add($accept)
            $preview.Content = $d.Grid
            if ($preview.ShowDialog() -eq $true) {
                $script:removeAllUsers = $false
                Set-QuickSelection @($plan.Values.Keys)
            }
        } catch { [void][Windows.MessageBox]::Show($window,$_.Exception.Message,'OptimizerPC') }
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
    $location = if ($query) { 'search' } else { $navKeys[$i] }
    if ($location -ne 'history') { $script:resultId = $null }
    $ui.ShellPath.Text = "OPTIMIZERPC  //  ~/$location"
    if ($query) {
        $ui.List.Children.Clear()
        $hits = @($Options | Where-Object { ($_.Name,$_.Ru,$_.En,$_.DescRu,$_.DescEn -join ' ').IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0 })
        $ui.CatTitle.Text = (T 'Найдено настроек · ' 'Matching options · ') + $hits.Count
        if (-not $hits.Count) {
            Add-Line (T 'Попробуй другое название или нажми Esc, чтобы вернуться в раздел.' 'Try a different name or press Esc to return to the current page.')
        }
        foreach ($o in $hits) { [void]$ui.List.Children.Add((New-OptionCard $o)) }
        $ui.Scroll.ScrollToTop()
        return
    }
    $ui.Scroll.ScrollToTop()
    switch ($navKeys[$i]) {
        'advisor' { Show-Advisor; return }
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
    $ui.AppTitle.Text = if ($script:terminal) { 'OPTIMIZERPC' } else { 'OptimizerPC' }
    $ui.BtnTheme.Content = if ($script:terminal) { T '[ ТЕМА ]' '[ THEME ]' } else { [string][char]0xE790 }
    $ui.BtnTheme.ToolTip = T 'Оформление' 'Appearance'
    [Windows.Automation.AutomationProperties]::SetName($ui.BtnTheme,$ui.BtnTheme.ToolTip)
    $ui.Placeholder.Text = T 'Поиск  ·  Ctrl+F' 'Search  ·  Ctrl+F'
    $ui.AppVer.Text = $OptVersion
    $ui.SysLine.Text = Get-SystemLine
    $ui.Nav.Tag = if ($global:OptLang -eq 'en') { @('WORKSPACE','SETTINGS') } else { @('ОБЗОР И АНАЛИЗ','НАСТРОЙКИ') }
    $ui.PresetLabel.Text = T 'Набор' 'Preset'
    $ui.BtnClear.Content = T 'Снять всё' 'Clear all'
    $ui.ClearSearch.ToolTip = T 'Очистить поиск (Esc)' 'Clear search (Esc)'
    $ui.BtnMin.Content = T 'Минимум' 'Minimal'
    $ui.BtnDefaults.Content = T 'Рекомендуемые' 'Recommended'
    $ui.BtnMax.Content = T 'Расширенный' 'Extended'
    $ui.BtnMin.ToolTip = T 'Точка восстановления, игровой режим, оконная оптимизация и выход из экономии энергии. Выбор программ сохранится.' 'Restore point, Game Mode, windowed optimizations and Power saver correction. Keeps program selections.'
    $ui.BtnDefaults.ToolTip = T 'Базовые настройки, звук, фон Edge и раздача обновлений при поддержке. Выбор программ сохранится.' 'Basic settings, audio, Edge background activity and update sharing where supported. Keeps program selections.'
    $ui.BtnMax.ToolTip = T 'Рекомендуемые настройки и отключение захвата Xbox Game Bar. Программы выбираются отдельно.' 'Recommended settings plus disabling Xbox Game Bar capture. Program choices are separate.'
    $ui.BtnRun.Content = T 'Применить план' 'Apply plan'
    $ui.BtnResults.Content = T 'Результаты' 'Results'
    $ui.BtnReport.Content = T 'Открыть отчёт' 'Open report'
    $ui.BtnBack.Content = T 'К настройкам' 'Back to settings'
    $ui.BtnRestart.Content = T 'Перезагрузить сейчас' 'Restart now'
    $active = '#173D40'; $idle = '#161E2C'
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
    if ($k -eq 'overview') { $sp.Tag = 'workspace' }
    if ($k -eq 'programs') { $sp.Tag = 'settings' }
    $icon = New-Text ([string][char]$navIcons[$ui.Nav.Items.Count]) 16 '#77DCC9'
    $icon.FontFamily = 'Segoe MDL2 Assets'; $icon.VerticalAlignment = 'Center'
    $label = New-Text '' 13 '#DBE5F5'; $label.Margin = Thick 28 0 15 0
    $badge = New-Text '' 12 '#7ADFCC'; $badge.HorizontalAlignment = 'Right'
    foreach ($child in $icon,$label,$badge) { [void]$sp.Children.Add($child) }
    [void]$ui.Nav.Items.Add($sp)
}
$ui.Nav.Add_SelectionChanged({ if ($ui.Search.Text) { $ui.Search.Clear() } else { Show-Current } })
$ui.Nav.Add_PreviewMouseLeftButtonDown({ param($sourceControl,$mouseEvent)
    if ($ui.Search.Text) {
        $item = [Windows.Controls.ItemsControl]::ContainerFromElement($sourceControl,$mouseEvent.OriginalSource)
        if ($item -and $item.IsSelected) { $ui.Search.Clear() }
    }
})
$ui.ClearSearch.Add_Click({ $ui.Search.Clear(); [void]$ui.Search.Focus() })
$script:clockTimer = New-Object Windows.Threading.DispatcherTimer
$script:clockTimer.Interval = [timespan]::FromSeconds(1)
$script:clockTimer.Add_Tick({ Update-ConsoleClock })
$window.Add_Closed({ $script:clockTimer.Stop(); Set-RainMotion $ui.RainLayer $false })
$ui.RainLayer.Add_IsVisibleChanged({ Update-DigitalRain })
$ui.BtnTheme.Add_Click({ Show-Appearance })
$window.Add_Activated({ Update-DigitalRain; Update-ConsoleClock })
$window.Add_Deactivated({ Update-DigitalRain; Update-ConsoleClock })
$window.Add_StateChanged({ Update-DigitalRain; Update-ConsoleClock })
$ui.BtnPlan.Add_Click({ Show-Plan })
$ui.BtnClear.Add_Click({ $script:removeAllUsers = $false; Set-QuickSelection @() })
$ui.Search.Add_TextChanged({
    $ui.ClearSearch.Visibility = if ($ui.Search.Text.Length) { 'Visible' } else { 'Collapsed' }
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

function New-SetupRequest {
    $toggles = [ordered]@{}; $programs = [ordered]@{}; $remove = [ordered]@{}
    foreach ($o in $Options) {
        $v = [bool]$state[$o.Name] -and -not $problem[$o.Name]
        switch ($o.Kind) { 'Program' { $programs[$o.Name] = $v } 'Remove' { $remove[$o.Name] = $v } default { $toggles[$o.Name] = $v } }
    }
    $startup = @()
    if ($toggles.StartupBatch) {
        $startup = @($script:startupChanges | ForEach-Object { [ordered]@{ Kind=$_.Kind; Id=$_.Id; Enabled=$_.Enabled } })
    }
    return [ordered]@{
        Toggles=$toggles; Programs=$programs; Remove=$remove; RemoveAllUsers=$script:removeAllUsers
        Startup=$startup; GameExecutable=$script:OptGameExecutable
    }
}

function Invoke-SelectedPlan {
    $conflicts = @(Get-PlanConflict $state)
    if ($conflicts.Count) { [void][Windows.MessageBox]::Show($window, ($conflicts -join [Environment]::NewLine),'OptimizerPC'); return }
    $avail = @($Options | Where-Object { -not $problem[$_.Name] })
    $on = @($avail | Where-Object { $state[$_.Name] }).Count
    $plan = Get-SelectionSummary $state $problem
    if (-not $plan.Total) { return }
    $lines = @(((T 'Пунктов {0}  ·  Драйверы {1}  ·  Программы {2}  ·  Удаление приложений {3}' 'Items {0}  ·  Drivers {1}  ·  Programs {2}  ·  App removals {3}') -f $on,$plan.Drivers,$plan.Install,$plan.Remove))
    $request = New-SetupRequest
    foreach ($item in $avail | Where-Object { $state[$_.Name] -and $_.Kind -ne 'Remove' }) {
        $lines += '• ' + (Get-OptTitle $item)
        if ($item.Name -eq 'StartupBatch') {
            $lines += @($script:startupChanges | ForEach-Object { '   · ' + $_.Label })
        }
    }
    if ($plan.Remove) {
        $lines += Get-RemovalScopeText $script:removeAllUsers
        $lines += T 'Данные приложений могут быть потеряны. Возврат через Store.' 'App data may be lost. Reinstall via Store.'
        $lines += @($Options | Where-Object { $_.Kind -eq 'Remove' -and $state[$_.Name] } | ForEach-Object { '− ' + (Get-OptTitle $_) })
    }
    if ($state.GameGpuPreference -and -not $problem.GameGpuPreference) { $lines += $script:OptGameExecutable }
    if ($state.StartupBatch) { $lines += (T 'Изменений автозагрузки · ' 'Startup changes · ') + $script:startupChanges.Count }
    if ($state.CreateRestorePoint) { $lines += T 'Сначала программа попытается создать точку восстановления.' 'Setup will first try to create a restore point.' }
    else { $lines += T 'Создание точки восстановления отключено.' 'Restore point creation is off.' }
    $confirm = New-SubWindow (T 'Подтверждение плана' 'Confirm plan') 680 570
    $dialog = New-DialogGrid $lines[0] -WithButtons
    [void]$dialog.Panel.Children.Add((New-Text (($lines | Select-Object -Skip 1) -join [Environment]::NewLine) 14 '#E8EAF0'))
    $buttons = New-Object Windows.Controls.WrapPanel
    $buttons.Margin = Thick 0 14 0 0
    $buttons.HorizontalAlignment = 'Right'
    $cancel = New-OverviewButton (T 'Отмена' 'Cancel') { }
    $cancel.IsCancel = $true
    [void]$buttons.Children.Add($cancel)
    $yes = New-OverviewButton (T 'Подтвердить и применить' 'Confirm and apply') { param($control) [Windows.Window]::GetWindow($control).DialogResult = $true } $true
    [void]$buttons.Children.Add($yes)
    [Windows.Controls.Grid]::SetRow($buttons,2)
    [void]$dialog.Grid.Children.Add($buttons)
    $confirm.Content = $dialog.Grid
    if ($confirm.ShowDialog() -ne $true) { return }
    if ((ConvertTo-Json $request -Depth 6 -Compress) -ne (ConvertTo-Json (New-SetupRequest) -Depth 6 -Compress)) {
        [void][Windows.MessageBox]::Show($window,(T 'Изменился список доступных настроек. Сверь план ещё раз.' 'Availability changed. Review the plan again.'),'OptimizerPC')
        return
    }

    Save-Choice
    $settings = Join-Path $env:TEMP ("optimizerpc-$([guid]::NewGuid()).json")
    try { Write-JsonFile $settings $request }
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
$window.Add_ContentRendered({ Start-StateCheck; Start-OverviewScan; if ($script:autoFetch) { Start-UpdateCheck } })

Set-Appearance
$ui.Nav.SelectedIndex = 0
Apply-Lang
[void]$window.ShowDialog()

} catch {
    Show-Fatal $_
}
