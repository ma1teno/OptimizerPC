# ==================================================================
#  АВТОЗАГРУЗКА — то же, что вкладка «Автозагрузка» в диспетчере задач.
#  Включение/выключение пишется туда же, где его хранит Windows
#  (Explorer\StartupApproved), поэтому диспетчер задач видит те же галочки.
#  Без параметров — только объявляет функции (подключается в окно).
#  С параметрами — меняет одну запись (так запускается с правами
#  администратора для записей «для всех пользователей»).
# ==================================================================

param([string]$Location = '', [string]$NameB64 = '', [int]$Enable = 1)

$StartupLocations = @(
    @{ Id = 'HKCU';   Kind = 'reg';    Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';                  Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run';           Admin = $false }
    @{ Id = 'HKLM';   Kind = 'reg';    Run = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run';                  Approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run';           Admin = $true }
    @{ Id = 'HKLM32'; Kind = 'reg';    Run = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run';      Approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32';         Admin = $true }
    @{ Id = 'User';   Kind = 'folder'; Run = [Environment]::GetFolderPath('Startup');                                Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Admin = $false }
    @{ Id = 'Common'; Kind = 'folder'; Run = [Environment]::GetFolderPath('CommonStartup');                          Approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Admin = $true }
)

# Запись в StartupApproved: 12 байт, первый байт чётный — включено, нечётный — выключено
function Test-StartupEnabled([string]$approvedKey, [string]$name) {
    $v = Get-RegValue $approvedKey $name
    if ($null -eq $v) { return $true }
    $bytes = [byte[]]@($v)
    return (($bytes[0] -band 1) -eq 0)
}

function Get-StartupApps {
    $list = New-Object System.Collections.ArrayList
    foreach ($loc in $StartupLocations) {
        if ($loc.Kind -eq 'reg') {
            try {
                $p = Split-RegPath $loc.Run
                $k = $p.Root.OpenSubKey($p.Sub, $false)
                if (-not $k) { continue }
                try {
                    foreach ($n in $k.GetValueNames()) {
                        if (-not $n) { continue }
                        [void]$list.Add([pscustomobject]@{ Name = $n; Command = [string]$k.GetValue($n); Location = $loc.Id; Admin = $loc.Admin; Enabled = (Test-StartupEnabled $loc.Approved $n) })
                    }
                } finally { $k.Close() }
            } catch { Skip-LastError }
        } elseif ($loc.Run -and (Test-Path -LiteralPath $loc.Run)) {
            foreach ($f in Get-ChildItem -LiteralPath $loc.Run -File -ErrorAction Ignore | Where-Object { $_.Name -ne 'desktop.ini' }) {
                [void]$list.Add([pscustomobject]@{ Name = $f.Name; Command = $f.FullName; Location = $loc.Id; Admin = $loc.Admin; Enabled = (Test-StartupEnabled $loc.Approved $f.Name) })
            }
        }
    }
    return @($list | Sort-Object Name)
}

function Set-StartupApp([string]$locationId, [string]$name, [bool]$enable) {
    $loc = $StartupLocations | Where-Object { $_.Id -eq $locationId } | Select-Object -First 1
    if (-not $loc) { throw "Unknown location: $locationId" }
    $bytes = New-Object byte[] 12
    if ($enable) { $bytes[0] = 2 }
    else {
        $bytes[0] = 3
        [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($bytes, 4)   # когда выключено — как в диспетчере задач
    }
    $p = Split-RegPath $loc.Approved
    $k = $p.Root.CreateSubKey($p.Sub)
    try { $k.SetValue($name, $bytes, [Microsoft.Win32.RegistryValueKind]::Binary) } finally { $k.Close() }
}

# Вызов с параметрами (из окна, с правами администратора)
if ($Location) {
    . (Join-Path $PSScriptRoot 'Common.ps1')
    try {
        $name = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($NameB64))
        Set-StartupApp $Location $name ([bool]$Enable)
        exit 0
    } catch { exit 1 }
}
