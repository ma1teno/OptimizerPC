# ==================================================================
#  ДИАГНОСТИКА ПК — то, что сильнее всего влияет на FPS, но не
#  настраивается из Windows: частота монитора, память (XMP, каналы),
#  диск с системой, файл подкачки, куда подключён монитор.
#  Ничего не меняет. Get-Diagnostics возвращает список результатов
#  (Status: ok / warn / bad / info), окно приложения их показывает.
# ==================================================================

# Тип мог уже скомпилироваться в другом потоке окна — ищем его среди загруженных сборок
$OptDisplayType = $null
foreach ($asm in [AppDomain]::CurrentDomain.GetAssemblies()) {
    try { $t = $asm.GetType('OptDisplay', $false); if ($t) { $OptDisplayType = $t; break } } catch { $null = $_ }
}
if (-not $OptDisplayType) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class OptDisplay {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

    [StructLayout(LayoutKind.Sequential)]
    struct PerfInfo {
        public uint Size;
        public UIntPtr CommitTotal, CommitLimit, CommitPeak, PhysicalTotal, PhysicalAvailable;
        public UIntPtr SystemCache, KernelTotal, KernelPaged, KernelNonpaged, PageSize;
        public uint HandleCount, ProcessCount, ThreadCount;
    }
    [DllImport("psapi.dll")]
    static extern bool GetPerformanceInfo(out PerfInfo info, uint size);
    [DllImport("kernel32.dll")]
    static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    public class Sample {
        public double AvailableMBytes, CommittedBytes, CommitLimit;
        public long Idle, Total;
    }
    public static Sample ReadLoad() {
        PerfInfo p;
        if (!GetPerformanceInfo(out p, (uint)Marshal.SizeOf(typeof(PerfInfo)))) return null;
        long idle, kernel, user;
        if (!GetSystemTimes(out idle, out kernel, out user)) return null;
        double page = p.PageSize.ToUInt64();
        return new Sample {
            AvailableMBytes = p.PhysicalAvailable.ToUInt64() * page / 1048576,
            CommittedBytes = p.CommitTotal.ToUInt64() * page,
            CommitLimit = p.CommitLimit.ToUInt64() * page,
            Idle = idle, Total = kernel + user
        };
    }

    public class Info { public string Adapter; public string Monitor; public int Width; public int Height; public int Hz; public int MaxHz; }

    // Для каждого подключённого экрана: текущая частота и максимальная при том же разрешении
    public static List<Info> Get() {
        var list = new List<Info>();
        for (uint i = 0; i < 32; i++) {
            var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(dd);
            if (!EnumDisplayDevices(null, i, ref dd, 0)) break;
            if ((dd.StateFlags & 1) == 0) continue;          // DISPLAY_DEVICE_ATTACHED_TO_DESKTOP
            var cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(cur);
            if (!EnumDisplaySettings(dd.DeviceName, -1, ref cur)) continue;   // ENUM_CURRENT_SETTINGS
            int max = cur.dmDisplayFrequency;
            var m = new DEVMODE(); m.dmSize = (short)Marshal.SizeOf(m);
            for (int k = 0; k < 4096 && EnumDisplaySettings(dd.DeviceName, k, ref m); k++) {
                if (m.dmPelsWidth == cur.dmPelsWidth && m.dmPelsHeight == cur.dmPelsHeight && m.dmDisplayFrequency > max) max = m.dmDisplayFrequency;
            }
            var mon = new DISPLAY_DEVICE(); mon.cb = Marshal.SizeOf(mon);
            string monName = EnumDisplayDevices(dd.DeviceName, 0, ref mon, 0) ? mon.DeviceString : "";
            list.Add(new Info { Adapter = dd.DeviceString, Monitor = monName, Width = cur.dmPelsWidth, Height = cur.dmPelsHeight, Hz = cur.dmDisplayFrequency, MaxHz = max });
        }
        return list;
    }
}
'@
    $OptDisplayType = [OptDisplay]
}

function Get-Diagnostics($hw) {
    $out = New-Object System.Collections.ArrayList
    function Add-D([string]$status, [string]$title, [string]$detail = '') {
        [void]$out.Add([pscustomobject]@{ Status = $status; Title = $title; Detail = $detail })
    }

    # --- Монитор: частота и куда подключён ---
    $displays = @()
    try { $displays = @($OptDisplayType::Get()) } catch { Skip-LastError }
    # Есть ли отдельная видеокарта (тогда монитор должен быть подключён к ней)
    $dgpu = $hw.Gpus | Where-Object {
        $_.PNPDeviceID -match 'VEN_10DE' -or
        ($_.PNPDeviceID -match 'VEN_1002' -and $_.Name -match 'RX\s?\d|R[579]\s|Pro W') -or
        ($_.PNPDeviceID -match 'VEN_8086' -and $_.Name -match 'Arc\(TM\) [AB]\d{3}')
    } | Select-Object -First 1
    $n = 0
    foreach ($d in $displays) {
        $n++
        $name = if ($d.Monitor -and $d.Monitor -notmatch '^(Generic|Универсальный)') { $d.Monitor } else { (T 'Монитор {0}' 'Monitor {0}') -f $n }
        if ($d.MaxHz -gt $d.Hz + 5) {
            Add-D 'bad' ((T '{0}: {1} Гц, а умеет {2} Гц' '{0}: {1} Hz, but it can do {2} Hz') -f $name, $d.Hz, $d.MaxHz) `
                (T 'Параметры → Система → Дисплей → Расширенные параметры дисплея → «Частота обновления» — выбери максимальную.' 'Settings → System → Display → Advanced display → "Refresh rate": pick the highest.')
        } elseif ($d.Hz -le 60 -and -not $hw.IsLaptop) {
            Add-D 'info' ((T '{0}: {1} Гц' '{0}: {1} Hz') -f $name, $d.Hz) (T 'Больше Windows не предлагает. Если монитор игровой (144 Гц и выше) — проверь кабель: нужен DisplayPort или HDMI 2.0+.' 'Windows offers nothing higher. If it is a gaming monitor (144 Hz+), check the cable: use DisplayPort or HDMI 2.0+.')
        } else {
            Add-D 'ok' ((T '{0}: {1} Гц ({2}×{3})' '{0}: {1} Hz ({2}x{3})') -f $name, $d.Hz, $d.Width, $d.Height)
        }
        if ($dgpu -and -not $hw.IsLaptop -and $d.Adapter -and $d.Adapter -ne $dgpu.Name -and
            ($d.Adapter -match 'Intel' -or $d.Adapter -match 'Radeon\(TM\) Graphics|Radeon Graphics')) {
            Add-D 'bad' ((T '{0} подключён к материнской плате' '{0} is plugged into the motherboard') -f $name) `
                ((T 'Картинку выводит встроенная графика ({0}), а не {1}. Переключи кабель в разъём видеокарты.' 'The picture comes from integrated graphics ({0}), not the {1}. Move the cable to the graphics card port.') -f $d.Adapter, $dgpu.Name)
        }
    }

    # --- Видеокарта ---
    foreach ($g in $hw.Gpus) {
        if ($g.Name -match 'Microsoft Basic|Базовый') { Add-D 'bad' (T 'Видеокарта без драйвера' 'Graphics card has no driver') (T 'Включи «Драйвер видеокарты» в настройке или поставь драйвер с сайта производителя.' 'Turn on "Graphics driver" in setup or install the driver from the vendor site.') }
    }

    # --- Память ---
    try {
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
        $total = [math]::Round(($mods | Measure-Object Capacity -Sum).Sum / 1GB)
        $speed = ($mods | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
        $type = ($mods | Select-Object -First 1).SMBIOSMemoryType
        $ddr = switch ($type) { 26 { 'DDR4' } 34 { 'DDR5' } 24 { 'DDR3' } default { '' } }
        $line = (T '{0} ГБ {1}, {2} МГц, планок: {3}' '{0} GB {1}, {2} MHz, modules: {3}') -f $total, $ddr, $speed, $mods.Count
        if ($mods.Count -gt 1) {
            $slots = @($mods | ForEach-Object { "$($_.DeviceLocator) · $([math]::Round($_.Capacity/1GB)) GB" })
            Add-D 'info' (T 'Расположение модулей памяти' 'Memory slot layout') (($slots -join ', ') + (T '. Сверь слоты с инструкцией к плате. Число модулей не подтверждает активный режим каналов.' '. Check the board manual. Module count alone cannot confirm active channel mode.'))
        }
        if ($mods.Count -eq 1 -and -not $hw.IsLaptop) {
            Add-D 'info' (T 'Обнаружен один модуль памяти' 'One memory module detected') ($line + '. ' + (T 'Проверь конфигурацию каналов и слотов по инструкции к плате.' 'Check channel and slot configuration in the motherboard manual.'))
        }
        $lowXmp = $speed -gt 0 -and (-not $hw.IsLaptop) -and (($ddr -eq 'DDR4' -and $speed -le 2400) -or ($ddr -eq 'DDR5' -and $speed -le 4800))
        if ($lowXmp) {
            Add-D 'info' ((T 'Проверь скорость памяти · {0}' 'Check memory speed · {0}') -f $speed) ($line + '. ' + (T 'Сравни с характеристиками модулей и процессора. По одной частоте нельзя определить состояние XMP/EXPO.' 'Compare against the memory and CPU specifications. Speed alone cannot reveal XMP/EXPO status.'))
        } elseif ($mods.Count -ne 1 -or $hw.IsLaptop) {
            Add-D $(if ($total -lt 16) { 'info' } else { 'ok' }) ((T 'Память: {0}' 'Memory: {0}') -f $line) $(if ($total -lt 16) { T 'Для современных игр лучше 16 ГБ и больше.' '16 GB or more is better for modern games.' } else { '' })
        }
    } catch { Skip-LastError }

    # --- Файл подкачки ---
    try {
        if (Test-PagefileDisabled) {
            Add-D 'bad' (T 'Файл подкачки выключен' 'Page file is turned off') (T 'Игры могут вылетать при нехватке памяти. Включи: Win+R → sysdm.cpl → Дополнительно → Быстродействие → Параметры → Дополнительно → Виртуальная память → «Автоматически выбирать объём».' 'Games may crash when memory runs out. Turn it on: Win+R → sysdm.cpl → Advanced → Performance Settings → Advanced → Virtual memory → "Automatically manage".')
        }
    } catch { Skip-LastError }

    # --- Текущее давление на память: помогает отличить нехватку ресурсов от настроек ---
    try {
        $mem = $OptDisplayType::ReadLoad()
        if ($mem.CommitLimit -gt 0) {
            $commit = [math]::Round(100 * $mem.CommittedBytes / $mem.CommitLimit)
            $available = [math]::Round($mem.AvailableMBytes / 1024, 1)
            $status = if ($commit -ge 90 -or $mem.AvailableMBytes -lt 1024) { 'warn' } else { 'ok' }
            Add-D $status ((T 'Доступно ОЗУ: {0} ГБ; лимит выделения памяти занят на {1}%' 'Available RAM: {0} GB; commit limit used: {1}%') -f $available, $commit) `
                (T 'Если предупреждение появляется во время игры: закрой лишние приложения, проверь файл подкачки и свободное место. Инструменты → «Что нагружает компьютер». Снимок в простое не показывает пиковую нагрузку в игре.' 'If this warning appears while gaming, close unused apps and check the page file and free space. Tools → "What is using your PC". An idle sample does not show peak in-game use.')
        }
    } catch { Skip-LastError }

    # --- Диск с системой ---
    try {
        $part = Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$($part.DiskNumber)" } | Select-Object -First 1
        if ($pd) {
            if ("$($pd.MediaType)" -eq 'HDD') {
                Add-D 'bad' (T 'Windows стоит на жёстком диске (HDD)' 'Windows is on a hard disk drive (HDD)') (T 'Это главная причина подвисаний и долгих загрузок. Перенос системы на SSD даст больше любых настроек.' 'This is the main cause of stutter and long loading. Moving Windows to an SSD helps more than any tweak.')
            } else {
                Add-D 'ok' ((T 'Диск с системой: {0} ({1})' 'System drive: {0} ({1})') -f $pd.FriendlyName, $(if ("$($pd.BusType)" -eq 'NVMe') { 'NVMe SSD' } else { "$($pd.MediaType) $($pd.BusType)" }))
            }
            if ("$($pd.HealthStatus)" -ne 'Healthy') { Add-D 'bad' ((T 'Диск с системой: состояние «{0}»' 'System drive health: "{0}"') -f $pd.HealthStatus) (T 'Скопируй важные файлы и проверь диск в CrystalDiskInfo.' 'Back up important files and check the drive in CrystalDiskInfo.') }
        }
    } catch { Skip-LastError }
    try {
        $c = Get-PSDrive ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop
        $freeGb = [math]::Round($c.Free / 1GB); $totalGb = [math]::Round(($c.Free + $c.Used) / 1GB)
        if ($freeGb -lt 20 -or ($totalGb -and $freeGb / $totalGb -lt 0.1)) {
            Add-D 'warn' ((T 'На диске C: свободно {0} ГБ из {1}' 'Drive C: has {0} GB free of {1}') -f $freeGb, $totalGb) (T 'Меньше 10% свободного места замедляет систему и обновления игр. Инструменты → «Очистка диска».' 'Less than 10% free space slows the system and game updates. Tools → "Disk cleanup".')
        } else { Add-D 'ok' ((T 'На диске C: свободно {0} ГБ' 'Drive C: has {0} GB free') -f $freeGb) }
    } catch { Skip-LastError }

    # --- Электропитание ---
    $scheme = Get-ActiveScheme
    if ($scheme -eq 'a1841308-3541-4fab-bc81-f71556f20b4a') {
        Add-D 'warn' (T 'Включена схема «Экономия энергии»' 'Power saver plan is active') (T 'Процессор работает медленнее. Поставь «Сбалансированная» или «Высокая производительность» в панели управления → Электропитание.' 'The CPU runs slower. Pick "Balanced" or "High performance" in Control Panel → Power Options.')
    }

    # --- Устройства и система ---
    $bad = @(Get-PnpDevice -PresentOnly -ErrorAction Ignore | Where-Object { $_.Status -eq 'Error' })
    if ($bad.Count) { Add-D 'warn' ((T 'Устройств с ошибкой или без драйвера: {0}' 'Devices with errors or no driver: {0}') -f $bad.Count) (($bad | Select-Object -First 4 | ForEach-Object FriendlyName) -join '; ') }
    if ((Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled') -eq 0) {
        Add-D 'info' (T 'Игровой режим выключен' 'Game Mode is off') (T 'Проверь переключатель игрового режима в разделе «Игры и графика».' 'Check Game Mode under Games & graphics.')
    }
    try {
        $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop
        if (@($dg.SecurityServicesRunning) -contains 2) { Add-D 'info' (T 'Целостность памяти включена' 'Memory Integrity is on') (T 'Защищает от вредоносных драйверов. Влияние на игры зависит от системы; отключение выбирается вручную и требует сравнения после перезагрузки.' 'Protects against malicious drivers. Gaming impact varies by system; disabling is a manual choice that needs benchmarking after a restart.') }
    } catch { Skip-LastError }
    if ($hw.Build -lt 22000) { Add-D 'warn' (T 'Windows 10 больше не получает обновлений безопасности' 'Windows 10 no longer gets security updates') (T 'Поддержка закончилась в октябре 2025. Лучше перейти на Windows 11.' 'Support ended in October 2025. Moving to Windows 11 is recommended.') }

    return $out
}
