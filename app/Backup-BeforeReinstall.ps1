# ==================================================================
#  РЕЗЕРВНАЯ КОПИЯ ПЕРЕД ПЕРЕУСТАНОВКОЙ — ничего не меняет, только копирует.
#  Что сохраняется (в папку рядом с приложением):
#   - драйверы этой системы (включая сетевой);
#   - настройки и конфиги игр Steam (userdata), папки cfg CS2 и Dota 2;
#   - список установленных программ.
# ==================================================================

param([string]$Lang = '', [string]$Dest = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Lang $global:OptLang -Dest `"$Dest`""
    exit
}
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — резервная копия' 'PC Optimizer - backup')

function Step($t) { Write-Host "`n>> $t" -ForegroundColor Cyan }
function Ok($t)   { Write-Host "   [OK] $t" -ForegroundColor Green }
function Warn($t) { Write-Host "   [!] $t" -ForegroundColor Yellow }

if (-not $Dest -or -not (Test-Path -LiteralPath $Dest)) { $Dest = [Environment]::GetFolderPath('Desktop') }
$dest = Join-Path $Dest ((T 'Резервная копия ' 'Backup ') + (Get-Date -Format 'yyyy-MM-dd HH-mm'))
New-Item -ItemType Directory -Path $dest -Force | Out-Null
Write-Host ((T "Резервная копия сохраняется в:`n{0}" "Backup is saved to:`n{0}") -f $dest) -ForegroundColor Green

$drive = Get-PSDrive -Name ($dest.Substring(0, 1))
if ($drive -and $drive.Free -lt 3GB) { Warn (T 'На диске меньше 3 ГБ свободного места — драйверы могут не поместиться' 'Less than 3 GB free on this drive, drivers may not fit') }
if ($dest.StartsWith($env:SystemDrive, [StringComparison]::OrdinalIgnoreCase)) {
    Warn ((T 'Копия сохраняется на диск {0}, который сотрётся при переустановке!' 'The backup is on drive {0}, which will be wiped on reinstall!') -f $env:SystemDrive)
    Warn (T 'Перенеси папку на флешку или запусти приложение с флешки.' 'Move the folder to a USB stick, or run the app from a USB stick.')
}

# ------------------------------------------------------------------
Step (T 'Драйверы (1–5 минут)' 'Drivers (1-5 minutes)')
$drvDir = Join-Path $dest (T 'Драйверы' 'Drivers')
New-Item -ItemType Directory -Path $drvDir -Force | Out-Null
$exported = @(Export-WindowsDriver -Online -Destination $drvDir)
if ($exported.Count) {
    $size = [math]::Round(((Get-ChildItem $drvDir -Recurse -File | Measure-Object Length -Sum).Sum) / 1MB)
    Ok ((T 'Сохранено драйверов: {0} ({1} МБ)' 'Drivers saved: {0} ({1} MB)') -f $exported.Count, $size)
    $net = @($exported | Where-Object { $_.ClassName -eq 'Net' })
    foreach ($n in $net) { Ok ((T 'Сетевой драйвер: {0}' 'Network driver: {0}') -f $n.ProviderName) }
    if (-not $net) { Warn (T 'Сетевой драйвер не найден среди сохранённых (возможно, он встроен в Windows)' 'No network driver among saved ones (it may be built into Windows)') }
} else { Warn (T 'Драйверы не сохранились' 'Drivers were not saved') }

# ------------------------------------------------------------------
Step (T 'Настройки игр Steam' 'Steam game settings')
$steam = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam').InstallPath
if (-not $steam) { $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam').SteamPath -replace '/', '\' }
$gameDir = Join-Path $dest (T 'Игры' 'Games')
if ($steam -and (Test-Path $steam)) {
    $copied = 0
    # userdata\<аккаунт>\<игра> — без скриншотов (760) и мастерской (ugc)
    $ud = Join-Path $steam 'userdata'
    foreach ($user in Get-ChildItem $ud -Directory) {
        $to = Join-Path $gameDir "Steam userdata\$($user.Name)"
        foreach ($app in Get-ChildItem $user.FullName -Directory | Where-Object { $_.Name -notin '760', 'ugc' }) {
            New-Item -ItemType Directory -Path (Join-Path $to $app.Name) -Force | Out-Null
            Copy-Item "$($app.FullName)\*" (Join-Path $to $app.Name) -Recurse -Force
            $copied++
        }
    }
    if ($copied) { Ok ((T 'Steam userdata: папок игр {0}' 'Steam userdata: {0} game folders') -f $copied) }

    $libs = @(Join-Path $steam 'steamapps')
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path $vdf) {
        Select-String -Path $vdf -Pattern '"path"\s+"(.+)"' | ForEach-Object { $libs += (Join-Path ($_.Matches[0].Groups[1].Value -replace '\\\\', '\') 'steamapps') }
    }
    foreach ($lib in ($libs | Select-Object -Unique)) {
        foreach ($g in @(
            @{ Name = 'CS2';    Path = 'common\Counter-Strike Global Offensive\game\csgo\cfg' },
            @{ Name = 'Dota 2'; Path = 'common\dota 2 beta\game\dota\cfg' })) {
            $src = Join-Path $lib $g.Path
            if (Test-Path $src) {
                $to = Join-Path $gameDir "$($g.Name) cfg"
                New-Item -ItemType Directory -Path $to -Force | Out-Null
                Copy-Item "$src\*" $to -Recurse -Force; $copied++
                Ok ("$($g.Name): cfg")
            }
        }
    }
    if (-not $copied) { Warn (T 'Настройки игр не найдены' 'No game settings found') }
} else { Warn (T 'Steam не найден — пропускаю' 'Steam not found, skipping') }

# ------------------------------------------------------------------
Step (T 'Список установленных программ' 'List of installed programs')
$keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
$apps = Get-ItemProperty $keys | Where-Object { $_.DisplayName -and -not $_.SystemComponent -and $_.DisplayName -notmatch '^(Microsoft Visual C\+\+|Update for|Security Update)' } |
        Sort-Object DisplayName -Unique | ForEach-Object { "{0}   {1}" -f $_.DisplayName, $_.DisplayVersion }
Set-Content -Path (Join-Path $dest (T 'Установленные программы.txt' 'Installed programs.txt')) -Value $apps -Encoding UTF8
Ok ((T 'Программ в списке: {0}' 'Programs listed: {0}') -f $apps.Count)

# ------------------------------------------------------------------
$howto = T @"
КАК ВЕРНУТЬ ПОСЛЕ ПЕРЕУСТАНОВКИ
================================

ДРАЙВЕРЫ (если Windows не видит сеть или устройство)
  Правой кнопкой по Пуску -> "Терминал (администратор)", затем:
    pnputil /add-driver "<путь к папке Драйверы>\*.inf" /subdirs /install
  Только сетевой: Диспетчер устройств -> сетевая карта -> Обновить драйвер ->
  Найти на этом компьютере -> указать папку Драйверы.

НАСТРОЙКИ ИГР STEAM
  1. Установи игру и запусти её один раз, затем закрой Steam полностью.
  2. Если настройки подтянулись из облака Steam — ничего делать не нужно.
  3. Иначе скопируй "Игры\Steam userdata\<номер>\<игра>" в <папка Steam>\userdata\<номер>\<игра>,
     а "CS2 cfg" / "Dota 2 cfg" — в папку cfg игры.

ПРОГРАММЫ
  Смотри "Установленные программы.txt".
"@ @"
HOW TO RESTORE AFTER REINSTALLING
=================================

DRIVERS (if Windows does not see the network or a device)
  Right-click Start -> "Terminal (Admin)", then:
    pnputil /add-driver "<path to Drivers folder>\*.inf" /subdirs /install
  Network only: Device Manager -> network adapter -> Update driver ->
  Browse my computer -> pick the Drivers folder.

STEAM GAME SETTINGS
  1. Install the game, run it once, then fully close Steam.
  2. If settings came back from Steam Cloud, nothing else is needed.
  3. Otherwise copy "Games\Steam userdata\<id>\<game>" to <Steam folder>\userdata\<id>\<game>,
     and "CS2 cfg" / "Dota 2 cfg" into the game's cfg folder.

PROGRAMS
  See "Installed programs.txt".
"@
Set-Content -Path (Join-Path $dest (T 'Как вернуть.txt' 'How to restore.txt')) -Value $howto -Encoding UTF8

Write-Host "`n==============================================" -ForegroundColor Green
Write-Host ("   " + ((T 'Готово. Папка: {0}' 'Done. Folder: {0}') -f $dest)) -ForegroundColor Green
Write-Host "==============================================" -ForegroundColor Green
Start-Process explorer.exe $dest
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
