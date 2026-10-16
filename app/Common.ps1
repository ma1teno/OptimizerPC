# ==================================================================
#  ОБЩИЕ ФУНКЦИИ: язык интерфейса и определение железа.
#  Подключается во все скрипты комплекта через dot-source.
# ==================================================================

# --- Язык: русский для ru/uk/be/kk и т.п., иначе английский ---
if (-not $global:OptLang) {
    $ui = 'en'
    try { $ui = (Get-UICulture).TwoLetterISOLanguageName } catch { $null = $_ }
    $global:OptLang = if ($ui -in 'ru', 'uk', 'be', 'kk', 'ky', 'uz', 'tg', 'hy', 'az') { 'ru' } else { 'en' }
}

function T([string]$ru, [string]$en) {
    if ($global:OptLang -eq 'en') { return $en }
    return $ru
}

# --- Железо и система ---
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
    # Видеокарта NVIDIA без драйвера видна только как PnP-устройство
    if (-not ($vendors -contains 'nvidia')) {
        if (Get-PnpDevice -PresentOnly -Class Display -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match 'VEN_10DE' }) { $vendors += 'nvidia' }
    }
    if (-not ($vendors -contains 'amd')) {
        if (Get-PnpDevice -PresentOnly -Class Display -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match 'VEN_1002' }) { $vendors += 'amd' }
    }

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
    try { $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) } catch { $null = $_ }
    $build = 0
    try { $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild } catch { $null = $_ }

    [pscustomobject]@{
        Vendors     = @($vendors | Select-Object -Unique)
        Gpus        = $gpus
        IsLaptop    = $isLaptop
        RamGB       = $ram
        HasEthernet = ($eth.Count -gt 0)
        HasGpuAudio = $gpuAudio
        Build       = $build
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
    }
    return $null
}
