# ==================================================================
#  НАСТРОЙКА WINDOWS 11 ДЛЯ ИГР
#  Запускается из приложения (выбор передаётся файлом, ход работы
#  показывается в окне приложения) или сам по себе — тогда применяет
#  рекомендуемые настройки и пишет всё в консоль.
#  Что делает каждый пункт — в Options.ps1. Изменения записываются
#  в журнал отката (Engine.ps1), поэтому любой пункт можно откатить.
# ==================================================================

param([string]$SettingsFile = '', [string]$Lang = '', [string]$RunDir = '', [int]$GuiPid = 0)

if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Engine.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')

if (-not (Test-IsAdmin)) {
    Restart-Elevated $PSCommandPath $PSBoundParameters -Hidden:([bool]$RunDir)
    exit
}

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — настройка' 'PC Optimizer - setup')
$script:OptRunDir = $RunDir
$script:OptGuiPid = $GuiPid
$script:Abort  = $false
$script:Manual = New-Object System.Collections.ArrayList   # что поставить вручную

$user = Get-SessionUser
$ReportDir = Get-ReportDir -Create
$logFile = Join-Path $ReportDir 'optimizer-log.txt'
Start-Transcript -Path $logFile -Force | Out-Null

# ------------------------------------------------------------------
#  Что делать: рекомендуемое для этого железа + выбор из приложения
# ------------------------------------------------------------------
Write-Host (T 'Определяю железо...' 'Detecting hardware...')
$hw = Get-HwInfo
$S = @{}                   # переключатели и удаление приложений: имя -> вкл/выкл
$P = [ordered]@{}          # программы: имя -> Id в winget
foreach ($o in $Options) { if ($o.Kind -ne 'Program') { $S[$o.Name] = Get-OptDefault $o $hw } }

if ($SettingsFile -or $RunDir) {
    $cfg = if ($SettingsFile) { Read-JsonFile $SettingsFile } else { $null }
    if (-not (Test-SetupSelection $cfg)) {
        Fail (T 'Файл выбора отсутствует или повреждён. Изменения не применены.' 'Selection file missing or invalid. No changes applied.')
        Send-Event 'done' @{ aborted = $true; problems = 1; restart = $false; dir = $ReportDir }
        Stop-Transcript | Out-Null
        return
    }
    foreach ($key in @($S.Keys)) { $S[$key] = $false }
    $script:OptGameExecutable = [string]$cfg.GameExecutable
    foreach ($section in $cfg.Toggles, $cfg.Remove) {
        if (-not $section) { continue }
        foreach ($prop in $section.PSObject.Properties) { if ($S.ContainsKey($prop.Name)) { $S[$prop.Name] = [bool]$prop.Value } }
    }
    if ($cfg.Programs) {
        foreach ($prop in $cfg.Programs.PSObject.Properties) {
            $o = $Options | Where-Object { $_.Kind -eq 'Program' -and $_.Name -eq $prop.Name }
            if ($o -and [bool]$prop.Value) { $P[$o.Name] = $o.Id }
        }
    }
}
# Пункты, которым нужно отсутствующее железо, не выполняются в любом случае
foreach ($o in $Options) {
    if ($o.Kind -eq 'Toggle' -and $o.Requires -and (Get-RequirementProblem $o.Requires $hw)) { $S[$o.Name] = $false }
}
$conflicts = @(Get-PlanConflict $S)
if ($conflicts.Count) {
    Fail ($conflicts -join ' ')
    Send-Event 'done' @{ aborted = $true; problems = 1; restart = $false; dir = $ReportDir }
    Stop-Transcript | Out-Null
    return
}
$R = @($Options | Where-Object { $_.Kind -eq 'Remove' -and $S[$_.Name] })   # какие приложения удалить

# ------------------------------------------------------------------
#  Драйверы и программы (нужен интернет)
# ------------------------------------------------------------------
function Add-Manual([string]$what) { [void]$script:Manual.Add($what) }

function Ask-Retry([string]$what) {
    return (Ask ((T 'Не получилось: {0}. Попробовать ещё раз? Если в твоей стране загрузка заблокирована — сначала включи VPN.' 'Failed: {0}. Try again? If downloads are blocked in your country, turn on a VPN first.') -f $what))
}

# Файл подписан, подпись действительна, издатель — указанная организация
function Test-Publisher([string]$file, [string]$org) {
    $sig = Get-AuthenticodeSignature -FilePath $file
    return ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match ('(^|,\s*)O="?' + [regex]::Escape($org)))
}

# Загрузка через BITS: продолжает после обрыва связи и показывает прогресс. Если BITS недоступен — обычная загрузка.
function Get-File([string]$url, [string]$file, [string]$label) {
    $job = $null; $errs = $Error.Count
    try { $job = Start-BitsTransfer -Source $url -Destination $file -Asynchronous -Priority Foreground -DisplayName 'OptimizerPC' -ErrorAction Stop } catch { Skip-LastError -Since $errs }
    if ($job) {
        $lastPct = -1; $lastBytes = [uint64]0; $idle = 0
        while ($true) {
            $state = "$($job.JobState)"
            if ($state -eq 'Transferred') { Complete-BitsTransfer -BitsJob $job; Write-Host ''; return }
            if ($state -in 'Error', 'Cancelled', 'Acknowledged') { break }
            $total = $job.BytesTotal
            if ($total -gt 0 -and $total -ne [uint64]::MaxValue) {
                $pct = [int](100 * $job.BytesTransferred / $total)
                if ($pct -ne $lastPct) {
                    $lastPct = $pct
                    Write-Host -NoNewline ("`r   {0}: {1}%   " -f $label, $pct)
                    Send-Progress ('{0}: {1}%' -f $label, $pct) $pct
                }
            }
            if ($job.BytesTransferred -eq $lastBytes) { $idle++ } else { $idle = 0; $lastBytes = $job.BytesTransferred }
            if ($idle -gt 240) { break }   # 2 минуты без движения
            Start-Sleep -Milliseconds 500
        }
        Write-Host ''
        $job | Remove-BitsTransfer -ErrorAction Ignore
        $Error.Clear()
        Info (T 'Фоновая загрузка не удалась, пробую обычную...' 'Background download failed, trying a regular one...')
    }
    Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -ErrorAction Stop
}

$script:NvidiaHandled = $false

function Install-NvidiaDriver {
    $pnp = Get-PnpDevice -PresentOnly -Class Display -ErrorAction Ignore | Where-Object { $_.InstanceId -match 'VEN_10DE&DEV_[0-9A-Fa-f]{4}' } | Select-Object -First 1
    if (-not $pnp) { Warn (T 'Видеокарта NVIDIA не найдена' 'NVIDIA graphics card not found'); return $true }
    $name = $pnp.FriendlyName
    $null = $pnp.InstanceId -match 'DEV_([0-9A-Fa-f]{4})'
    $devId = [Convert]::ToInt32($Matches[1], 16)
    # Последние драйверы выходят для GTX 16 и RTX (код устройства от 0x1E00, начиная с Turing).
    # Для GTX 10 и старше — драйвер из Центра обновления.
    if ($devId -lt 0x1E00) {
        Warn ((T '{0}: свежие драйверы NVIDIA для неё больше не выходят — ставлю через Центр обновления' '{0}: new NVIDIA drivers no longer support it, using Windows Update') -f $name)
        return $true
    }
    try {
        # Игровой драйвер GeForce один для всех настольных RTX/GTX 16; для ноутбуков — версия notebook
        $api = 'https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=107&pfid=887&osID=57&languageCode=1033&isWHQL=1&dch=1&sort1=0&numberOfResults=1'
        $info = (Invoke-RestMethod -Uri $api -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).IDS[0].downloadInfo
        $latest = [version]$info.Version
        $url = [string]$info.DownloadURL
        if (-not $url) { throw (T 'сайт NVIDIA не вернул ссылку' 'NVIDIA site returned no link') }
        if ($hw.IsLaptop) {
            $url = $url -replace '-desktop-', '-notebook-'
            Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop | Out-Null
        }

        $cur = (Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -match 'VEN_10DE' } | Select-Object -First 1).DriverVersion
        if ($cur -and $cur -match '^\d+\.\d+\.\d+\.\d+$' -and $name -notmatch 'Microsoft Basic|Базовый') {
            $d = ($cur -replace '\.', ''); $d = $d.Substring($d.Length - 5)
            $curVer = [version]("{0}.{1}" -f $d.Substring(0, 3).TrimStart('0'), $d.Substring(3))
            if ($curVer -ge $latest) {
                Ok ((T 'Драйвер NVIDIA уже последний ({0})' 'NVIDIA driver is already the latest ({0})') -f $curVer)
                $script:NvidiaHandled = $true   # иначе Центр обновления может поставить поверх более старый
                return $true
            }
            Info ((T 'Установлен {0}, доступен {1}' 'Installed {0}, available {1}') -f $curVer, $latest)
        }

        $file = Join-Path $env:TEMP "nvidia-$($info.Version).exe"
        Info ((T 'Скачиваю драйвер NVIDIA {0} (~700 МБ, это займёт время)...' 'Downloading NVIDIA driver {0} (~700 MB, this takes a while)...') -f $info.Version)
        Get-File $url $file (T 'Драйвер NVIDIA' 'NVIDIA driver')
        if (-not (Test-Publisher $file 'NVIDIA Corporation')) {
            Remove-Item $file -Force
            throw (T 'у скачанного файла нет действительной подписи NVIDIA — он удалён' 'the downloaded file has no valid NVIDIA signature, it was deleted')
        }
        Info (T 'Устанавливаю (экран может мигнуть — это нормально)...' 'Installing (the screen may flicker, that is normal)...')
        $proc = Start-Process -FilePath $file -ArgumentList '-passive', '-noreboot', '-noeula', 'Display.Driver' -Wait -PassThru
        Remove-Item $file -Force
        if ($proc.ExitCode -in 0, 1) { Ok ((T 'Драйвер NVIDIA {0} установлен' 'NVIDIA driver {0} installed') -f $info.Version); $script:NvidiaHandled = $true; return $true }
        Warn ((T 'Установщик NVIDIA завершился с кодом {0}' 'NVIDIA installer exited with code {0}') -f $proc.ExitCode)
        return $false
    } catch {
        Warn ((T 'Не удалось скачать драйвер NVIDIA: {0}' 'Could not download NVIDIA driver: {0}') -f $_.Exception.Message)
        $Error.Clear()
        return $false
    }
}

function Install-WUDrivers {
    try {
        $session  = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        Info (T 'Ищу драйверы в Центре обновления Windows...' 'Searching Windows Update for drivers...')
        $res  = $searcher.Search("IsInstalled=0 and Type='Driver'")
        $coll = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $res.Updates) {
            if ($u.Title -match 'NVIDIA' -and $script:NvidiaHandled) { continue }
            if (-not $u.EulaAccepted) { $u.AcceptEula() }
            [void]$coll.Add($u)
            Info "- $($u.Title)"
        }
        if ($coll.Count -eq 0) { Ok (T 'Все драйверы уже установлены' 'All drivers are already installed'); return $true }
        Info (T 'Скачиваю и устанавливаю — это может занять несколько минут...' 'Downloading and installing, this can take a few minutes...')
        $dl = $session.CreateUpdateDownloader(); $dl.Updates = $coll; [void]$dl.Download()
        $inst = $session.CreateUpdateInstaller(); $inst.Updates = $coll
        $res2 = $inst.Install()
        $okCount = 0
        for ($i = 0; $i -lt $coll.Count; $i++) {
            $rc = $res2.GetUpdateResult($i).ResultCode
            if ($rc -eq 2 -or $rc -eq 3) { $okCount++ } else { Warn ((T 'Не установился: {0}' 'Not installed: {0}') -f $coll.Item($i).Title) }
        }
        Ok ((T 'Установлено драйверов: {0} из {1}' 'Drivers installed: {0} of {1}') -f $okCount, $coll.Count)
        return ($okCount -eq $coll.Count)
    } catch {
        Warn ((T 'Центр обновления не ответил: {0}' 'Windows Update did not respond: {0}') -f $_.Exception.Message)
        $Error.Clear()
        return $false
    }
}

function Install-WingetApp($name, $id) {
    winget list --id $id -e --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) { Ok ((T '{0} уже установлен' '{0} is already installed') -f $name); return $true }
    Info ((T 'Устанавливаю {0}...' 'Installing {0}...') -f $name)
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) { Ok $name; return $true }
    Warn ((T '{0} не установился (код {1})' '{0} failed to install (code {1})') -f $name, $LASTEXITCODE)
    return $false
}

# AmneziaVPN, если не встаёт через winget, — с GitHub (официальные релизы)
function Install-AmneziaGitHub {
    if (Test-Installed '*Amnezia*') { return $true }
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/amnezia-vpn/amnezia-client/releases/latest' -Headers @{ 'User-Agent' = 'optimizer-pc' } -ErrorAction Stop
        $asset = $rel.assets | Where-Object { $_.name -match 'windows_x64\.exe$' } | Select-Object -First 1
        if (-not $asset) { throw 'no installer' }
        $file = Join-Path $env:TEMP $asset.name
        Get-File $asset.browser_download_url $file 'AmneziaVPN'
        # GitHub отдаёт SHA-256 файла релиза — сверяем; подпись, если есть, должна быть действительной
        if ([string]$asset.digest -match '^sha256:([0-9a-fA-F]{64})$' -and (Get-FileHash $file -Algorithm SHA256).Hash -ne $Matches[1]) {
            Remove-Item $file -Force; throw 'hash mismatch'
        }
        if ((Get-AuthenticodeSignature -FilePath $file).Status -notin 'Valid', 'NotSigned') { Remove-Item $file -Force; throw 'bad signature' }
        Warn (T 'Откроется установщик AmneziaVPN — пройди его (Далее -> Установить).' 'The AmneziaVPN installer will open, click through it (Next -> Install).')
        Start-Process -FilePath $file -Wait
        return (Test-Installed '*Amnezia*')
    } catch { $Error.Clear(); return $false }
}

function Install-Programs {
    if (-not (Get-Command winget -ErrorAction Ignore)) {
        Info (T 'winget не найден, пробую активировать...' 'winget not found, trying to register it...')
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe
        Start-Sleep -Seconds 5
        $Error.Clear()
    }
    if (-not (Get-Command winget -ErrorAction Ignore)) {
        Fail (T 'winget недоступен. Обнови «Установщик приложений» (App Installer) в Microsoft Store и запусти настройку ещё раз.' 'winget is unavailable. Update "App Installer" in the Microsoft Store and run setup again.')
        foreach ($n in $P.Keys) { Add-Manual $n }
        return
    }
    # VPN первым: он может понадобиться для остальных загрузок
    $order = @($P.Keys | Sort-Object { if ($_ -eq 'AmneziaVPN') { 0 } else { 1 } })
    $progFailed = @()
    $k = 0
    foreach ($name in $order) {
        Send-Progress ((T 'Программы: {0} из {1}' 'Programs: {0} of {1}') -f ($k + 1), $order.Count) ([int](100 * $k / $order.Count))
        $k++
        $ok = Install-WingetApp $name $P[$name]
        if (-not $ok -and $name -eq 'AmneziaVPN') { $ok = Install-AmneziaGitHub; if ($ok) { Ok 'AmneziaVPN (GitHub)' } }
        if (-not $ok) { $progFailed += $name }
    }
    if ($progFailed.Count -gt 0 -and (Ask-Retry ($progFailed -join ', '))) {
        $retry = $progFailed; $progFailed = @()
        foreach ($name in $retry) { if (-not (Install-WingetApp $name $P[$name])) { $progFailed += $name } }
    }
    foreach ($n in $progFailed) { Add-Manual $n }
}

# Удаление приложений Store: у всех пользователей и из образа, чтобы не вернулись у новых пользователей
function Invoke-RemoveApps {
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Ignore)
    $removed = 0
    foreach ($app in $R) {
        $script:CurOpt = $app.Name
        $found = $false
        foreach ($pkgName in $app.Packages) {
            foreach ($pkg in @(Get-AppxPackage -AllUsers -Name $pkgName -ErrorAction Ignore)) {
                $found = $true
                Add-UndoEntry @{ Type = 'appx'; Key = "appx|$($pkg.PackageFamilyName)"; Name = $pkg.Name; Family = $pkg.PackageFamilyName; Title = (Get-OptTitle $app) }
                Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers
            }
            foreach ($pp in @($prov | Where-Object DisplayName -eq $pkgName)) {
                $found = $true
                Remove-AppxProvisionedPackage -Online -PackageName $pp.PackageName -AllUsers | Out-Null
            }
        }
        if ($found) { Ok ((T 'Удалено: {0}' 'Removed: {0}') -f (Get-OptTitle $app)); $removed++ }
    }
    $script:CurOpt = $null
    if (-not $removed) { Ok (T 'Нечего удалять' 'Nothing to remove') }
}

# Перезапуск проводника — только в своём сеансе, чужие сеансы не трогаем
function Restart-Explorer {
    $sid = (Get-Process -Id $PID).SessionId
    Get-Process -Name explorer -ErrorAction Ignore | Where-Object { $_.SessionId -eq $sid } | Stop-Process -Force
    Ok (T 'Готово' 'Done')
}

# ------------------------------------------------------------------
#  Шаги по порядку
# ------------------------------------------------------------------
$steps = New-Object System.Collections.ArrayList
foreach ($o in $Options | Where-Object { $_.Kind -eq 'Toggle' -and $S[$_.Name] -and $_.Apply }) {
    [void]$steps.Add([pscustomobject]@{ Order = $o.Order; Index = $o.Index; Name = $o.Name; Title = (Get-OptTitle $o); Run = $o.Apply })
}
if ($R.Count) { [void]$steps.Add([pscustomobject]@{ Order = 55; Index = 0; Name = 'RemoveApps'; Title = (T 'Удаление приложений' 'Removing apps'); Run = { Invoke-RemoveApps } }) }
if ($P.Count) { [void]$steps.Add([pscustomobject]@{ Order = 65; Index = 0; Name = 'Programs'; Title = (T 'Программы через winget' 'Programs via winget'); Run = { Install-Programs } }) }
if (Test-ExplorerRestart $steps.Name) {
    [void]$steps.Add([pscustomobject]@{ Order = 95; Index = 0; Name = 'Explorer'; Title = (T 'Перезапуск проводника' 'Restarting Explorer'); Run = { Restart-Explorer } })
}
$steps = @($steps | Sort-Object Order, Index)

$kind = if ($hw.IsLaptop) { T 'ноутбук' 'laptop' } else { T 'настольный ПК' 'desktop PC' }
$gpuNames = ($hw.Gpus | ForEach-Object Name) -join ', '
$pcLine = "{0}, {1} {2} {3}, {4}" -f $kind, $hw.RamGB, (T 'ГБ' 'GB'), (T 'ОЗУ' 'RAM'), $gpuNames
Write-Host "==============================================" -ForegroundColor Green
Write-Host ("   " + (T 'Оптимизация Windows 11 для игр' 'Windows 11 gaming optimization') + " $OptVersion") -ForegroundColor Green
Write-Host "==============================================" -ForegroundColor Green
Write-Host ("   {0}: {1}" -f (T 'Компьютер' 'Computer'), $pcLine)
Send-Event 'start' @{ n = $steps.Count; text = $pcLine }
if ($user.IsOther) {
    Warn ((T 'Окно UAC подтвердили другой учётной записью. Настройки применяются для «{0}», но программы из winget могут установиться в профиль администратора.' 'UAC was approved with another account. Settings are applied for "{0}", but winget programs may install into the administrator profile.') -f $user.Name)
}

$changeLock = $null
try {
try {
    $changeLock = Enter-ChangeLock
    Open-Journal
    New-ChangeRun (@($S.Keys | Where-Object { $S[$_] }) + @($P.Keys))
    Save-Journal
    $script:PersistBeforeChange = $true
}
catch {
    Fail $_.Exception.Message
    Stop-Transcript | Out-Null
    Send-Event 'done' @{ aborted = $true; problems = 1; restart = $false; dir = $ReportDir }
    return
}
$ran = New-Object System.Collections.ArrayList
$i = 0
foreach ($st in $steps) {
    $i++
    Start-Step $st.Name $st.Title $i $steps.Count
    try { & $st.Run } catch { Fail ('{0}: {1}' -f (T 'Ошибка' 'Error'), $_.Exception.Message) }
    if ($st.Name -eq 'CreateRestorePoint' -and $script:Problems.Contains($st.Title) -and -not $script:RestoreConfirmed) { $script:Abort = $true }
    $script:CurOpt = $null
    if ($script:JournalFailed) {
        Fail (T 'Не удалось сохранить исходное значение. Настройка остановлена.' 'Could not save an original value. Setup stopped.')
        $script:Abort = $true
        break
    }
    try { Save-Journal } catch {
        Fail ((T 'Не удалось сохранить журнал отката. Работа остановлена. ' 'Could not save undo journal. Stopping. ') + $_.Exception.Message)
        $script:Abort = $true
        break
    }
    [void]$ran.Add($st.Name)
    if ($script:Abort) { break }
}

if (-not $script:JournalFailed) {
    $script:History[0].Status = if ($script:Abort) { 'stopped' } elseif ($script:Problems.Count -or $script:Manual.Count) { 'partial' } else { 'done' }
    $script:History[0].Problems = $script:Problems.Count
    try { Save-Journal } catch { Fail $_.Exception.Message }
}

# Что применено (по этому файлу работает «Проверить результат»). Прошлые запуски сохраняются.
try {
    $prev = Read-JsonFile $OptAppliedFile
    $tg = [ordered]@{}
    foreach ($o in $Options | Where-Object Kind -ne 'Program') {
        $now = if ($o.Kind -eq 'Remove') { $ran -contains 'RemoveApps' -and $S[$o.Name] } else { $ran -contains $o.Name }
        if ($now -and $o.Kind -eq 'Toggle' -and $script:Problems.Contains((Get-OptTitle $o))) { $now = $false }
        $was = $prev -and $prev.Toggles -and [bool]$prev.Toggles.($o.Name)
        $tg[$o.Name] = [bool]($now -or $was)
    }
    $pg = [ordered]@{}
    if ($prev -and $prev.Programs) { foreach ($pp in $prev.Programs.PSObject.Properties) { $pg[$pp.Name] = $pp.Value } }
    if ($ran -contains 'Programs') { foreach ($k in $P.Keys) { $pg[$k] = $P[$k] } }
    Write-JsonFile $OptAppliedFile ([ordered]@{ Date = (Get-Date -Format 's'); Version = $OptVersion; Build = $hw.Build; Toggles = $tg; Programs = $pg })
} catch { Skip-LastError }

# ------------------------------------------------------------------
#  Итог
# ------------------------------------------------------------------
$reportFile = Join-Path $ReportDir (T 'Итог настройки.txt' 'Setup summary.txt')
$lines = New-Object System.Collections.ArrayList
[void]$lines.Add("OptimizerPC $OptVersion — $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
[void]$lines.Add(("{0}: {1}" -f (T 'Компьютер' 'Computer'), $pcLine))
[void]$lines.Add('')
if ($script:Abort) { [void]$lines.Add((T 'Настройка остановлена.' 'Setup stopped.')); [void]$lines.Add('') }
if ($script:Problems.Count) {
    [void]$lines.Add((T 'НЕ ВСЁ ПОЛУЧИЛОСЬ:' 'NOT EVERYTHING WORKED:'))
    foreach ($k in $script:Problems.Keys) { foreach ($m in $script:Problems[$k]) { [void]$lines.Add("- $k`: $m") } }
    [void]$lines.Add('')
}
if ($script:Manual.Count) {
    [void]$lines.Add((T 'ПОСТАВЬ ВРУЧНУЮ с официальных сайтов (если сайт заблокирован — через VPN):' 'INSTALL BY HAND from the official sites (use a VPN if a site is blocked):'))
    foreach ($m in $script:Manual) { [void]$lines.Add("- $m") }
    [void]$lines.Add('')
}
if (-not $script:Problems.Count -and -not $script:Manual.Count -and -not $script:Abort) { [void]$lines.Add((T 'Всё применилось.' 'Everything was applied.')); [void]$lines.Add('') }
[void]$lines.Add((T 'Лог: optimizer-log.txt в этой папке.' 'Log: optimizer-log.txt in this folder.'))
[void]$lines.Add((T 'Откатить: приложение -> Инструменты -> «Откатить настройку» (по пунктам или целиком).' 'Undo: app -> Tools -> "Undo setup" (item by item or everything).'))
try { [IO.File]::WriteAllLines($reportFile, [string[]]$lines, (New-Object System.Text.UTF8Encoding($true))) } catch { Skip-LastError }

Write-Host "`n==============================================" -ForegroundColor Green
if ($script:Abort) { Write-Host ("   " + (T 'НАСТРОЙКА ОСТАНОВЛЕНА' 'SETUP STOPPED')) -ForegroundColor Yellow }
else { Write-Host ("   " + (T 'ВСЁ ГОТОВО' 'ALL DONE')) -ForegroundColor Green }
Write-Host "==============================================" -ForegroundColor Green
if ($script:Problems.Count -or $script:Manual.Count) { Warn ((T 'Не всё получилось — подробности в «{0}»' 'Not everything worked, see "{0}"') -f $reportFile) }
Write-Host ((T 'Отчёт и лог: {0}' 'Report and log: {0}') -f $ReportDir)
Stop-Transcript | Out-Null

Send-Event 'done' @{
    aborted = [bool]$script:Abort; problems = $script:Problems.Count; manual = @($script:Manual)
    report = $reportFile; dir = $ReportDir; restart = (-not $script:Abort)
}

if (-not $script:OptRunDir -and -not $script:Abort) {
    $answer = Read-Host ("`n" + (T 'Для применения изменений нужна перезагрузка. Перезагрузить сейчас? (Y/N)' 'A restart is needed to apply the changes. Restart now? (Y/N)'))
    if ($answer -match '^[YyДд]') { Restart-Computer -Force }
}
} finally { if ($changeLock) { $changeLock.Dispose() } }
