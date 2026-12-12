# The selectable catalog is static. Never remove an arbitrary package by file input.
function Get-RemovalBlock($app,$installed) {
    $targets = @($installed | Where-Object { $app.Packages -contains $_.Name })
    if (-not $targets.Count) { return (T 'Не установлено' 'Not installed') }
    if ($targets | Where-Object { $_.IsFramework -or $_.IsResourcePackage -or $_.NonRemovable -or -not $_.PackageFullName }) {
        return (T 'Системный компонент' 'Protected component')
    }
    foreach ($other in $installed) {
        if ($app.Packages -contains $other.Name) { continue }
        foreach ($dep in $other.Dependencies) {
            if ($app.Packages -contains $dep.Name -or $targets.PackageFullName -contains $dep.PackageFullName) {
                return ((T 'Использует ' 'Required by ') + $other.Name)
            }
        }
    }
}

function Get-AppGroup($key) {
    switch -Regex ($key) {
        '^App_(News|Weather|OfficeHub|Solitaire|LinkedIn|Clipchamp|BingSearch)$' { return (T 'Контент и развлечения' 'Content and entertainment') }
        '^App_(Teams|Outlook|Todo|People|PowerAutomate|DevHome|Copilot)$' { return (T 'Работа и общение' 'Productivity and chat') }
        default { return (T 'Возможности Windows · проверь перед удалением' 'Windows features · review before removing') }
    }
}

function Get-RemovalScopeText([bool]$everyone) {
    if ($everyone) { return (T 'Для всех пользователей, включая новые учётные записи.' 'All users, including future accounts.') }
    return (T 'Только текущая учётная запись.' 'Current user only.')
}

function Invoke-PackageRemoval($apps,[bool]$everyone) {
    if (-not $everyone -and (Get-SessionUser).IsOther) { throw (T 'Подтверди UAC своей учётной записью.' 'Approve using the current account.') }
    $scope = @{}
    $prov = @()
    if ($everyone) {
        $scope.AllUsers = $true
        $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
    }
    $installed = @(Get-AppxPackage @scope -ErrorAction Stop)
    foreach ($app in $apps) {
        $script:CurOpt = $app.Name
        $block = Get-RemovalBlock $app $installed
        if ($block) { Fail "$(Get-OptTitle $app) / $block"; continue }
        try {
            foreach ($pkg in $installed | Where-Object { $app.Packages -contains $_.Name }) {
                Add-UndoEntry @{ Type='appx'; Key="appx|$($pkg.PackageFamilyName)"; Name=$pkg.Name; Family=$pkg.PackageFamilyName; Title=(Get-OptTitle $app); Everyone=$everyone }
                Remove-AppxPackage -Package $pkg.PackageFullName @scope -ErrorAction Stop
            }
            foreach ($p in $prov | Where-Object { $app.Packages -contains $_.DisplayName }) {
                Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers -ErrorAction Stop | Out-Null
            }
            $script:removedOk += $app.Name
            Ok ((T 'Удалено · ' 'Removed · ') + (Get-OptTitle $app))
        } catch {
            Fail "$(Get-OptTitle $app) / $($_.Exception.Message)"
            if ($script:JournalFailed) { throw }
        }
    }
}

function New-PortablePlan($values,$unavailable) {
    $choice = [ordered]@{}
    foreach ($option in $Options) {
        if ($values[$option.Name] -and -not $unavailable[$option.Name] -and $option.Name -notlike 'Pause*' -and
            $option.Name -notin 'StartupBatch','GameGpuPreference') { $choice[$option.Name] = $true }
    }
    [ordered]@{ App='OptimizerPC'; Schema=2; Version=$OptVersion; Choice=$choice }
}

function Read-PortablePlan($data,$unavailable) {
    if ($data -isnot [pscustomobject] -or ($null -ne $data.App -and $data.App -ne 'OptimizerPC') -or
        ($null -ne $data.Schema -and $data.Schema -ne 2)) { throw (T 'Неизвестный формат плана.' 'Unknown plan format.') }
    $inputMap = if ($data.PSObject.Properties['Choice']) { $data.Choice } else { $data }
    if ($inputMap -isnot [pscustomobject]) { throw 'Invalid Choice' }
    $values = @{}; $skipped = @()
    foreach ($p in $inputMap.PSObject.Properties) {
        if ($p.Value -isnot [bool]) { throw (T 'В файле нужны логические значения.' 'Expected Boolean values.') }
        if (-not $p.Value) { continue }
        $opt = $Options | Where-Object Name -eq $p.Name | Select-Object -First 1
        if (-not $opt -or $unavailable[$p.Name] -or $p.Name -like 'Pause*' -or
            $p.Name -in 'StartupBatch','GameGpuPreference','DisableMemoryIntegrity','DefenderGameExclusions','DisableDeviceEncryption','RemoveOneDrive','AtlasTweaks','BlockDriverUpdates','DisableGpuHDAudio') {
            $skipped += $p.Name
        } else { $values[$opt.Name] = $true }
    }
    $errors = @(Get-PlanConflict $values)
    if ($errors.Count) { throw ($errors -join ' ') }
    return [pscustomobject]@{ Values=$values; Skipped=$skipped; Summary=(Get-SelectionSummary $values @{}) }
}

function Get-TrimState($lines) {
    foreach ($line in $lines) {
        if ($line -match '\bNTFS\b[^=]*=\s*([01])\b') { return ($Matches[1] -eq '0') }
    }
}

function Get-LocalAudit {
    $result = [ordered]@{
        Trim=$null; Firmware=''; Board=''; Memory=''; Utilities=@(); VC=@(); Processes=$null
        AutoServices=@(); Capture=(Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled')
        Advertising=(Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled')
        Hags=(Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode')
        Edge=$false; PowerTools=@()
    }
    try {
        $trim = & "$env:SystemRoot\System32\fsutil.exe" behavior query DisableDeleteNotify 2>$null
        if ($LASTEXITCODE -eq 0) { $result.Trim = Get-TrimState $trim }
    } catch { Skip-LastError }
    try {
        $result.Firmware = (Get-CimInstance Win32_BIOS -ErrorAction Stop | Select-Object -First 1).SMBIOSBIOSVersion
        $result.Board = (Get-CimInstance Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1).Product
        $speeds = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop | Where-Object ConfiguredClockSpeed -gt 0 | ForEach-Object ConfiguredClockSpeed)
        $result.Memory = $speeds -join ' / '
    } catch { Skip-LastError }
    try {
        $processes = @(Get-Process -ErrorAction Stop)
        $result.Processes = $processes.Count
        $result.Edge = $processes.ProcessName -contains 'msedge'
        $result.Utilities = @($processes | Where-Object ProcessName -in 'ProcessLasso','ProcessGovernor','PowerToys','ParkControl','QuickCPU','OOSU10','WinaeroTweaker','Optimizer','ISLC','MSIAfterburner','RTSS' | ForEach-Object ProcessName | Sort-Object -Unique)
        $result.PowerTools = @($result.Utilities | Where-Object { $_ -in 'ProcessLasso','ProcessGovernor','ParkControl','QuickCPU' })
    } catch { Skip-LastError }
    foreach ($name in 'Fax','MapsBroker','WMPNetworkSvc') {
        $svc = Get-Service -Name $name -ErrorAction Ignore
        if ($svc -and $svc.StartType -eq 'Automatic' -and -not $svc.DependentServices.Count) { $result.AutoServices += $name }
    }
    foreach ($arch in 'x86','x64') {
        $key = "HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\$arch"
        if ((Get-RegValue $key 'Installed') -eq 1 -or (Test-Installed "*Visual C++*2015*($arch)*")) { $result.VC += $arch }
    }
    return [pscustomobject]$result
}

function Get-AdviceOptions($scan,$hardware,$applied,$unavailable) {
    if (-not $scan) { return }
    $audit = $scan.Audit
    $fixes = @(Get-QuickFixes $scan)
    $suggest = @($fixes)
    if ($scan.MaxCpu -gt 0 -and $scan.MaxCpu -lt 100 -and -not $hardware.IsLaptop -and
        -not $scan.OnBattery -and -not $scan.PowerSaver -and -not $audit.PowerTools.Count) { $suggest += 'RestoreCpuCeiling' }
    if ($scan.Recorders -contains 'GameBarFTServer' -or $audit.Capture -eq 1) { $suggest += 'DisableGameRecording' }
    if ($audit.Advertising -eq 1) { $suggest += 'AdIdentifierOff' }
    if ($audit.Edge) {
        $suggest += 'DisableEdgeBackground'
        if (($hardware.RamGB -gt 0 -and $hardware.RamGB -le 16) -or $scan.Commit -ge 80) { $suggest += 'SleepEdgeTabs' }
    }
    if ($scan.Recorders -contains 'Discord') { $suggest += 'NoAudioDucking' }
    foreach ($name in $audit.AutoServices) { $suggest += "Manual$name" }
    foreach ($key in $suggest) {
        if ($unavailable[$key] -or $applied[$key]) { continue }
        if ($key -eq 'FixPowerSaver' -and $audit.PowerTools.Count) { continue }
        [pscustomobject]@{ Key=$key; Automatic=($fixes -contains $key) }
    }
}

function Get-RetrySettings {
    # Never reselect installations, removals, service pauses or security changes.
    'GamingTweaks','WindowedOptimizations','NoAudioDucking','DisableEdgeBackground',
        'DisableDeliveryOpt','LimitBackgroundDownloads','DisableWidgets','HideSearchHighlights',
        'SleepEdgeTabs','DisableGameRecording','DisableMouseAcceleration','CleanTaskbar','DarkTheme',
        'AutomaticPagefile','AdIdentifierOff','HideWindowsTips'
}

function Get-ChangedSettings($previous,$applied,$unavailable) {
    foreach ($key in Get-RetrySettings) {
        if ($previous.Toggles.$key -eq $true -and $applied.ContainsKey($key) -and $applied[$key] -eq $false -and -not $unavailable[$key]) { $key }
    }
}

# A step outcome is historical. A probe describes the current account at scan time.
function Get-RunResults($record, $observed, $unavailable) {
    $safe = @(Get-RetrySettings)
    foreach ($o in $Options) {
        $key = $o.Name
        if ($record.Options -notcontains $key) { continue }
        $outcome = $record.Results.$key
        $group = 'record'
        $label = switch ($outcome) {
            'failed' { $group = 'attention'; T 'Ошибка шага' 'Step error' }
            'manual' { $group = 'attention'; T 'Установить вручную' 'Manual install' }
            'manualUndo' { $group = 'attention'; T 'Заверши откат вручную' 'Finish undo manually' }
            'undone' { T 'Выполнен откат' 'Undone' }
            'pending' { T 'Нет результата' 'No result' }
            'done' {
                if ($o.Kind -eq 'Program') { T 'Установка подтверждена' 'Install confirmed' }
                elseif ($key -in 'StartupBatch','GameGpuPreference','InstallGpuDriver','InstallWUDrivers','CreateRestorePoint' -or $key -like 'Pause*') {
                    T 'Шаг выполнен' 'Step completed'
                } elseif ($o.TestNeedsAdmin) { T 'Нужны права админа' 'Admin check required' }
                elseif ($observed[$key] -is [bool]) {
                    if ($observed[$key]) {
                        $group = 'match'
                        if ($o.Kind -eq 'Remove') { T 'Нет в профиле' 'Absent for user' } else { T 'Совпадает' 'Matches' }
                    } else {
                        $group = 'different'
                        if ($o.Kind -eq 'Remove') { T 'Есть в профиле' 'Present for user' } else { T 'Отличается' 'Differs' }
                    }
                } else { T 'Без проверки' 'Unchecked' }
            }
            default { T 'Старая запись' 'Legacy entry' }
        }
        [pscustomobject]@{
            Name=$key; Title=(Get-OptTitle $o); Label=$label; Group=$group
            Retry=($group -eq 'different' -and $o.Kind -eq 'Toggle' -and $key -in $safe -and -not $unavailable[$key])
        }
    }
}

function New-ComparisonPoint($scan) {
    if (-not $scan) { return }
    [pscustomobject]@{
        Time=$scan.Captured; Build=$scan.Build
        Available=$scan.Available; Commit=$scan.Commit; FreeGB=$scan.FreeGB; Startup=$scan.Startup
        MaxCpu=$scan.MaxCpu; Processes=$scan.Audit.Processes; AutoServices=$scan.Audit.AutoServices.Count
    }
}

Add-Opt AdIdentifierOff privacy $false 'Отключить рекламный идентификатор' 'Turn off advertising ID' 'Только персонализация рекламы приложений для текущего пользователя.' 'Only affects app ad personalization for this account.' -Optional -Apply {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
    Ok (T 'Рекламный идентификатор отключён.' 'Advertising ID turned off.')
} -Test { (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled') -eq 0 }

Add-Opt HideWindowsTips privacy $false 'Убрать подсказки и предложения Windows' 'Hide Windows tips and suggestions' 'Настройки рекомендаций для текущей учётной записи. На некоторых сборках Windows может их игнорировать.' 'Per-user suggestion preferences. Some builds may ignore them.' -Optional -Apply {
    foreach ($key in 'SoftLandingEnabled','SystemPaneSuggestionsEnabled') {
        Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' $key 0
    }
    Ok (T 'Запрос на отключение подсказок сохранён.' 'Suggestion preferences saved.')
} -Test {
    $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    (Get-RegValue $path 'SoftLandingEnabled') -eq 0 -and (Get-RegValue $path 'SystemPaneSuggestionsEnabled') -eq 0
}
