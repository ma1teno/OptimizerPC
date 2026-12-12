# ==================================================================
#  ОБЩИЕ ФУНКЦИИ: язык, версия, железо, пользователь, чтение реестра.
#  Подключается во все скрипты комплекта через dot-source.
# ==================================================================

$OptVersion = '2.0.0-rc.1'
$OptRepo    = 'ma1teno/OptimizerPC'
$OptAppDir  = $PSScriptRoot
$OptData    = Join-Path $env:ProgramData 'OptimizerPC'   # журнал отката и список применённого

# --- Язык: русский для ru/uk/be/kk и т.п., иначе английский ---
if (-not $global:OptLang) {
    $uiLang = 'en'
    try { $uiLang = (Get-UICulture).TwoLetterISOLanguageName } catch { $null = $_ }
    $global:OptLang = if ($uiLang -in 'ru', 'uk', 'be', 'kk', 'ky', 'uz', 'tg', 'hy', 'az') { 'ru' } else { 'en' }
}

function T([string]$ru, [string]$en) {
    if ($global:OptLang -eq 'en') { return $en }
    return $ru
}

# Ошибку, которую мы сами обработали, убираем из $Error — иначе шаг настройки посчитает её своей.
# -Since N: убрать всё, что добавилось после того, как ошибок было N.
function Skip-LastError([int]$Since = -1) {
    if ($Since -ge 0) { while ($global:Error.Count -gt $Since) { $global:Error.RemoveAt(0) } }
    elseif ($global:Error.Count -gt 0) { $global:Error.RemoveAt(0) }
}

function Test-IsAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Перезапуск скрипта с правами администратора с теми же параметрами
function Restart-Elevated([string]$scriptPath, [System.Collections.IDictionary]$params, [switch]$Hidden) {
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Lang $global:OptLang"
    foreach ($k in $params.Keys) {
        $v = "$($params[$k])"
        if ($k -eq 'Lang' -or $v -eq '') { continue }
        if ($v.EndsWith('\')) { $v += '\' }   # иначе \" в конце съест кавычку
        $argLine += " -$k `"$v`""
    }
    if ($Hidden) { Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $argLine }
    else { Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine }
}

# Открыть ссылку или файл от имени пользователя, а не администратора (через уже запущенный проводник)
function Open-AsUser([string]$target) {
    try { Start-Process explorer.exe -ArgumentList "`"$target`"" } catch { Skip-LastError }
}

function Read-JsonFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { Skip-LastError; return $null }
}
function Write-JsonFile([string]$path, $obj, [int]$depth = 6) {
    $dir = Split-Path $path
    if ($dir) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth $depth), (New-Object System.Text.UTF8Encoding($false)))
}

# ------------------------------------------------------------------
#  Пользователь за компьютером
# ------------------------------------------------------------------
# Если окно UAC подтвердили паролем ДРУГОЙ учётной записи, у процесса чужие HKCU и рабочий стол.
# Тогда настройки пользователя пишем в раздел того, кто сидит за компьютером (владелец explorer.exe).
function Get-SessionUser {
    if ($script:OptSessionUser) { return $script:OptSessionUser }
    $me = [Security.Principal.WindowsIdentity]::GetCurrent()
    $u = [pscustomobject]@{ Name = $me.Name; Sid = $me.User.Value; IsOther = $false; Profile = $env:USERPROFILE }
    $errs = $global:Error.Count
    try {
        $sid = (Get-Process -Id $PID).SessionId
        $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object SessionId -eq $sid | Select-Object -First 1
        if ($ex) {
            $os = (Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid -ErrorAction Stop).Sid
            if ($os -and $os -ne $u.Sid -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$os")) {
                $own = Invoke-CimMethod -InputObject $ex -MethodName GetOwner -ErrorAction Stop
                $prof = (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$os" -ErrorAction Stop).ProfileImagePath
                $u = [pscustomobject]@{ Name = "$($own.Domain)\$($own.User)"; Sid = $os; IsOther = $true; Profile = $prof }
            }
        }
    } catch { Skip-LastError -Since $errs }
    $script:OptSessionUser = $u
    return $u
}

function Get-UserDesktop {
    $u = Get-SessionUser
    if (-not $u.IsOther) { return [Environment]::GetFolderPath('Desktop') }
    $d = Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders' 'Desktop'
    if ($d -and (Test-Path -LiteralPath $d)) { return $d }
    return (Join-Path $u.Profile 'Desktop')
}
function Get-UserLocalAppData {
    $u = Get-SessionUser
    if (-not $u.IsOther) { return $env:LOCALAPPDATA }
    return (Join-Path $u.Profile 'AppData\Local')
}

# Все отчёты и логи — в одной папке на рабочем столе
function Get-ReportDir([switch]$Create) {
    $d = Join-Path (Get-UserDesktop) 'OptimizerPC'
    if ($Create) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

# ------------------------------------------------------------------
#  Реестр (через .NET: работает и с разделом другого пользователя, и с ключами вида "*")
# ------------------------------------------------------------------
# HKCU всегда означает раздел пользователя за компьютером: HKEY_USERS\<SID>
function Split-RegPath([string]$path) {
    if ($path -match '^(HKLM|HKEY_LOCAL_MACHINE):?\\(.*)$') {
        return @{ Root = [Microsoft.Win32.Registry]::LocalMachine; Sub = $Matches[2]; Id = 'HKLM\' + $Matches[2] }
    }
    if ($path -match '^(HKCU|HKEY_CURRENT_USER):?\\(.*)$') {
        $rest = $Matches[2]; $sid = (Get-SessionUser).Sid
        return @{ Root = [Microsoft.Win32.Registry]::Users; Sub = "$sid\$rest"; Id = "HKU\$sid\$rest" }
    }
    if ($path -match '^(HKU|HKEY_USERS):?\\(.*)$') {
        return @{ Root = [Microsoft.Win32.Registry]::Users; Sub = $Matches[2]; Id = 'HKU\' + $Matches[2] }
    }
    throw "Unsupported registry path: $path"
}

function Get-RegValue([string]$path, [string]$name) {
    try {
        $p = Split-RegPath $path
        $k = $p.Root.OpenSubKey($p.Sub, $false)
        if (-not $k) { return $null }
        try { return $k.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $k.Close() }
    } catch { Skip-LastError; return $null }
}

function Test-RegKey([string]$path) {
    try {
        $p = Split-RegPath $path
        $k = $p.Root.OpenSubKey($p.Sub, $false)
        if ($k) { $k.Close(); return $true }
    } catch { Skip-LastError }
    return $false
}

# Установлена ли программа (по списку «Программы и компоненты»)
function Test-Installed([string]$namePattern) {
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        try {
            $p = Split-RegPath $root
            $k = $p.Root.OpenSubKey($p.Sub, $false)
            if (-not $k) { continue }
            try {
                foreach ($n in $k.GetSubKeyNames()) {
                    $s = $k.OpenSubKey($n, $false)
                    if (-not $s) { continue }
                    $dn = $s.GetValue('DisplayName'); $s.Close()
                    if ($dn -and $dn -like $namePattern) { return $true }
                }
            } finally { $k.Close() }
        } catch { Skip-LastError }
    }
    return $false
}

# ------------------------------------------------------------------
#  Подкачка и электропитание
# ------------------------------------------------------------------
function Test-PagefileDisabled {
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        if ($cs.AutomaticManagedPagefile -ne $false) { return $false }
        if (Get-CimInstance Win32_PageFileSetting -ErrorAction Stop) { return $false }
        if (Get-CimInstance Win32_PageFileUsage -ErrorAction Stop) { return $false }
        return $true
    } catch { Skip-LastError; return $false }
}

function Get-ActiveScheme {
    if ((powercfg /getactivescheme | Out-String) -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { return $Matches[1] }
    return $null
}
# Текущие значения настройки (от сети и от батареи). Последние два числа 0x........ в выводе — AC и DC, на любом языке.
function Get-PowerIndex([string]$sub, [string]$setting, [string]$scheme = 'SCHEME_CURRENT') {
    $m = [regex]::Matches((powercfg /query $scheme $sub $setting | Out-String), '0x([0-9a-fA-F]{8})')
    if ($m.Count -ge 2) {
        return [pscustomobject]@{ Ac = [Convert]::ToInt64($m[$m.Count - 2].Groups[1].Value, 16); Dc = [Convert]::ToInt64($m[$m.Count - 1].Groups[1].Value, 16) }
    }
    return $null
}

# ------------------------------------------------------------------
#  Железо и система
# ------------------------------------------------------------------
# Проводные сетевые карты. У Wi-Fi MediaType тоже '802.3' — отличает их только PhysicalMediaType.
function Get-WiredAdapters {
    @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object {
        $_.MediaType -eq '802.3' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless|Bluetooth|WiMax|WWAN'
    })
}

function Get-HwInfo {
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
              Where-Object { $_.PNPDeviceID -match 'VEN_(10DE|1002|8086)' })
    $vendors = @()
    foreach ($g in $gpus) {
        if ($g.PNPDeviceID -match 'VEN_10DE') { $vendors += 'nvidia' }
        elseif ($g.PNPDeviceID -match 'VEN_1002') { $vendors += 'amd' }
        elseif ($g.PNPDeviceID -match 'VEN_8086') { $vendors += 'intel' }
    }
    # Видеокарта без драйвера видна только как PnP-устройство
    $display = @(Get-PnpDevice -PresentOnly -Class Display -ErrorAction Ignore)
    if ($vendors -notcontains 'nvidia' -and ($display | Where-Object { $_.InstanceId -match 'VEN_10DE' })) { $vendors += 'nvidia' }
    if ($vendors -notcontains 'amd' -and ($display | Where-Object { $_.InstanceId -match 'VEN_1002' })) { $vendors += 'amd' }

    # Ноутбук: по типу корпуса; батарея считается, только если корпус не настольный (ИБП тоже бывает "батареей")
    $chassis = @((Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue).ChassisTypes)
    $mobileChassis  = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $desktopChassis = @(3, 4, 5, 6, 7, 13, 15, 16, 24, 35, 36)
    $battery = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $isLaptop = [bool]($chassis | Where-Object { $mobileChassis -contains $_ })
    if (-not $isLaptop -and $battery -and -not ($chassis | Where-Object { $desktopChassis -contains $_ })) { $isLaptop = $true }

    $eth = Get-WiredAdapters
    $gpuAudio = [bool](Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^HDAUDIO\\.*VEN_(10DE|1002)' })
    $ram = 0
    try { $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) } catch { Skip-LastError }
    $build = 0
    try { $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild } catch { Skip-LastError }

    [pscustomobject]@{
        Vendors     = @($vendors | Select-Object -Unique)
        Gpus        = $gpus
        IsLaptop    = $isLaptop
        RamGB       = $ram
        HasEthernet = ($eth.Count -gt 0)
        HasGpuAudio = $gpuAudio
        Build       = $build
        Services    = @(Get-Service -Name 'Fax','MapsBroker','WMPNetworkSvc' -ErrorAction Ignore | ForEach-Object Name)
        Edition     = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID'
    }
}

# Подходит ли пункт для этого компьютера. Возвращает $null, если подходит, иначе причину.
function Get-RequirementProblem([string]$req, $hw) {
    switch ($req) {
        'nvidia'   { if ($hw.Vendors -notcontains 'nvidia') { return (T 'Нужна видеокарта NVIDIA' 'Needs an NVIDIA graphics card') } }
        'gpu'      { if (-not ($hw.Vendors | Where-Object { $_ -in 'nvidia', 'amd' })) { return (T 'Нет видеокарты NVIDIA или AMD' 'No NVIDIA or AMD graphics card') } }
        'ethernet' { if (-not $hw.HasEthernet) { return (T 'Нет проводной сетевой карты' 'No wired network adapter') } }
        'gpuaudio' { if (-not $hw.HasGpuAudio) { return (T 'Звук через видеокарту не найден' 'No GPU audio device found') } }
        'desktop'  { if ($hw.IsLaptop) { return (T 'Не для ноутбуков' 'Not for laptops') } }
        'startupbatch' { if (-not $script:startupChanges.Count) { return (T 'Сначала выбери записи в автозагрузке' 'Select startup entries first') } }
        'faxsvc' { if ($hw.Services -notcontains 'Fax') { return (T 'Служба отсутствует' 'Service unavailable') } }
        'mapsvc' { if ($hw.Services -notcontains 'MapsBroker') { return (T 'Служба отсутствует' 'Service unavailable') } }
        'mediasvc' { if ($hw.Services -notcontains 'WMPNetworkSvc') { return (T 'Служба отсутствует' 'Service unavailable') } }
        'windowed' { if ($hw.Build -lt 22621) { return (T 'Нужна Windows 11 22H2 или новее' 'Requires Windows 11 22H2 or later') } }
        'winpolicy' {
            if ($hw.Build -lt 22621 -or $hw.Edition -notmatch '^(Professional|Enterprise|Education|IoTEnterprise)') {
                return (T 'Нужна Windows 11 Pro, Enterprise или Education 22H2+' 'Requires Windows 11 Pro, Enterprise or Education 22H2+')
            }
        }
        'gameexe'  { if (-not (Test-GameExecutable $script:OptGameExecutable)) { return (T 'Сначала выбери .exe игры' 'Choose the game .exe first') } }
    }
    return $null
}

# Пакеты Microsoft Store у пользователя за компьютером (для пунктов «Удаление приложений»)
function Get-AppxNames {
    if ($null -eq $script:OptAppxNames) {
        $u = Get-SessionUser
        $pk = if ($u.IsOther -and (Test-IsAdmin)) { Get-AppxPackage -User $u.Sid -ErrorAction Stop } else { Get-AppxPackage -ErrorAction Stop }
        $script:OptAppxNames = @($pk | ForEach-Object Name)
    }
    return $script:OptAppxNames
}
function Test-AppxPresent([string[]]$names) {
    $have = Get-AppxNames
    return [bool]($names | Where-Object { $have -contains $_ })
}

# ------------------------------------------------------------------
#  Steam
# ------------------------------------------------------------------
function Get-SteamPath {
    $p = Get-RegValue 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' 'InstallPath'
    if (-not $p) { $p = (Get-RegValue 'HKCU:\Software\Valve\Steam' 'SteamPath') -replace '/', '\' }
    if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    return $null
}
# Все папки steamapps (основная и дополнительные библиотеки)
function Get-SteamLibraries {
    $steam = Get-SteamPath
    if (-not $steam) { return @() }
    $libs = @(Join-Path $steam 'steamapps')
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        Select-String -LiteralPath $vdf -Pattern '"path"\s+"(.+)"' | ForEach-Object {
            $libs += (Join-Path ($_.Matches[0].Groups[1].Value -replace '\\\\', '\') 'steamapps')
        }
    }
    return @($libs | Select-Object -Unique)
}

# ------------------------------------------------------------------
#  Журнал отката (только чтение; запись — в Engine.ps1)
# ------------------------------------------------------------------
$OptJournalFile = Join-Path $OptData 'undo.json'
$OptAppliedFile = Join-Path $OptData 'applied.json'

function Read-UndoJournal($j = (Read-JsonFile $OptJournalFile)) {
    if ($j -and $j.Entries) {
        $entries = @($j.Entries | Where-Object { $_ })
        # В 1.1 GamingTweaks объединял несколько независимых настроек.
        # Переносим только владельца записи: исходные значения для отката сохраняются.
        foreach ($e in $entries) {
            if ($e.Opt -eq 'CleanTaskbar' -and $e.Type -eq 'reg' -and $e.Name -eq 'AllowNewsAndInterests' -and $e.Path -like '*\Microsoft\Dsh') { $e.Opt = 'DisableWidgets' }
            if ($e.Opt -ne 'GamingTweaks' -or $e.Type -ne 'reg') { continue }
            if ($e.Path -like '*\Control\GraphicsDrivers' -and $e.Name -eq 'HwSchMode') { $e.Opt = 'HardwareGpuScheduling' }
            elseif ($e.Path -like '*\DirectX\UserGpuPreferences' -and $e.Name -eq 'DirectXUserGlobalSettings') { $e.Opt = 'WindowedOptimizations' }
            elseif (($e.Path -like '*\System\GameConfigStore' -and $e.Name -eq 'GameDVR_Enabled') -or
                    ($e.Path -like '*\CurrentVersion\GameDVR' -and $e.Name -eq 'AppCaptureEnabled')) { $e.Opt = 'DisableGameRecording' }
            elseif ($e.Path -like '*\Control Panel\Mouse' -and $e.Name -in 'MouseSpeed', 'MouseThreshold1', 'MouseThreshold2') { $e.Opt = 'DisableMouseAcceleration' }
            elseif ($e.Path -like '*\Control Panel\Accessibility\*' -and $e.Name -eq 'Flags') { $e.Opt = 'DisableAccessibilityHotkeys' }
        }
        return $entries
    }
    return @()
}
