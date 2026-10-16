# ==================================================================
#  СПИСОК НАСТРОЕК И ПРОГРАММ — общий для приложения, настройки и проверки.
#  Default    — включено ли по умолчанию (рекомендуемые)
#  Laptop     — значение по умолчанию на ноутбуке (если отличается)
#  Optional   — пометка "по желанию": есть плюсы и минусы
#  Requires   — nvidia / gpu / ethernet / gpuaudio / desktop (иначе пункт недоступен)
# ==================================================================

$Categories = @(
    [pscustomobject]@{ Key = 'programs'; Ru = 'Программы';               En = 'Programs' }
    [pscustomobject]@{ Key = 'drivers';  Ru = 'Драйверы';                En = 'Drivers' }
    [pscustomobject]@{ Key = 'games';    Ru = 'Игры и производительность'; En = 'Gaming & performance' }
    [pscustomobject]@{ Key = 'network';  Ru = 'Сеть и звук';             En = 'Network & sound' }
    [pscustomobject]@{ Key = 'privacy';  Ru = 'Приватность и вид';       En = 'Privacy & look' }
    [pscustomobject]@{ Key = 'system';   Ru = 'Система и диски';         En = 'System & disks' }
)

$Options = New-Object System.Collections.ArrayList
function Add-Opt {
    param([string]$Name, [string]$Cat, [bool]$Default, [string]$Ru, [string]$En, [string]$DescRu, [string]$DescEn,
          [switch]$Optional, [string]$Requires = '', $Laptop = $null)
    [void]$Options.Add([pscustomobject]@{
        Kind = 'Toggle'; Name = $Name; Cat = $Cat; Default = $Default; Laptop = $Laptop
        Ru = $Ru; En = $En; DescRu = $DescRu; DescEn = $DescEn; Optional = [bool]$Optional; Requires = $Requires
    })
}

# --- Драйверы ---
Add-Opt InstallGpuDriver drivers $true 'Драйвер видеокарты' 'Graphics driver' `
    'NVIDIA: последний драйвер с официального сайта, только сам драйвер без лишнего. AMD: откроется страница загрузки. Intel: через Центр обновления.' `
    'NVIDIA: latest driver from the official site, driver only, no extras. AMD: opens the download page. Intel: via Windows Update.' -Requires gpu
Add-Opt InstallWUDrivers drivers $true 'Остальные драйверы из Центра обновления' 'Other drivers from Windows Update' `
    'Чипсет, сеть, звук, Wi-Fi, Bluetooth — всё, чего не хватает в системе.' `
    'Chipset, network, audio, Wi-Fi, Bluetooth: anything the system is missing.'
Add-Opt BlockDriverUpdates drivers $false 'Запретить драйверы из Windows Update' 'Block drivers from Windows Update' `
    'Windows перестанет сама менять драйверы. Тогда все драйверы ставишь вручную.' `
    'Windows stops replacing drivers on its own. You will then update all drivers manually.' -Optional

# --- Игры и производительность ---
Add-Opt GamingTweaks games $true 'Игровые настройки Windows' 'Windows gaming settings' `
    'Игровой режим, аппаратное планирование GPU, оптимизация оконных игр, без фоновой записи, без ускорения мыши и залипания клавиш.' `
    'Game Mode, hardware GPU scheduling, windowed game optimizations, no background recording, no mouse acceleration or Sticky Keys.'
Add-Opt AtlasTweaks games $true 'Твики из Atlas OS' 'Atlas OS tweaks' `
    'Приоритет активному окну, без задержек меню и автозагрузки, быстрее выключение, без авто-перезагрузки и резерва 7 ГБ под обновления.' `
    'Foreground priority, no menu/startup delays, faster shutdown, no forced restarts, no 7 GB reserved storage.'
Add-Opt DisableBackgroundApps games $true 'Запретить фоновые приложения' 'Block background apps' `
    'Приложения из Microsoft Store не работают в фоне.' 'Microsoft Store apps do not run in the background.'
Add-Opt DisableUsbPowerSaving games $true 'USB-устройства не засыпают' 'USB devices never sleep' `
    'Мышь, клавиатура и гарнитура не отключаются для экономии энергии. На ноутбуке — только от сети.' `
    'Mouse, keyboard and headset are never powered down. On laptops only while plugged in.'
Add-Opt DiskNeverSleep games $true 'Диски не засыпают' 'Disks never sleep' `
    'Против фризов при подгрузке игры. На ноутбуке — только от сети.' 'Prevents stutter when a game loads data. On laptops only while plugged in.'
Add-Opt GpuMsiMode games $true 'MSI-режим для видеокарты' 'MSI mode for the GPU' `
    'Режим прерываний с меньшими скачками задержки. Обновление драйвера NVIDIA обычно его сбрасывает — тогда запусти настройку снова.' `
    'Interrupt mode with fewer latency spikes. NVIDIA driver updates usually reset it, so run setup again after one.' -Requires nvidia
Add-Opt UltimatePowerPlan games $false 'Схема «Максимальная производительность»' 'Ultimate Performance power plan' `
    'Прирост обычно нулевой, процессор греется сильнее. Не для ноутбуков от батареи.' `
    'Usually no FPS gain, CPU runs hotter. Not for laptops on battery.' -Optional
Add-Opt DisableMemoryIntegrity games $false 'Выключить «Целостность памяти»' 'Turn off Memory Integrity' `
    'До ~5% FPS, когда упираешься в процессор, но система защищена хуже.' `
    'Up to ~5% FPS when CPU-bound, but the system is less protected.' -Optional
Add-Opt ReduceSvchostRam games $false 'Меньше процессов служб' 'Fewer service processes' `
    'Службы объединяются в меньше процессов — экономия ОЗУ. Штатная настройка Windows. Полезно при 8–16 ГБ.' `
    'Services share fewer processes, saving RAM. A built-in Windows setting. Useful with 8-16 GB.' -Optional
Add-Opt DefenderGameExclusions games $false 'Исключения Defender для игр' 'Defender exclusions for games' `
    'Defender не проверяет папки с играми и кэш шейдеров: быстрее обновления и загрузка. Чуть меньше защиты.' `
    'Defender skips game folders and shader caches: faster updates and loading. Slightly less protection.' -Optional

# --- Сеть и звук ---
Add-Opt NicPowerSaving network $true 'Сетевая карта без энергосбережения' 'Network adapter without power saving' `
    'Выключает EEE и Green Ethernet — стабильнее пинг.' 'Turns off EEE and Green Ethernet for a steadier ping.' -Requires ethernet
Add-Opt NicNoInterruptModeration network $false 'Без Interrupt Moderation' 'No interrupt moderation' `
    'Задержка сети чуть ниже, процессор нагружен чуть больше.' 'Slightly lower network latency, slightly more CPU load.' -Optional -Requires ethernet
Add-Opt DisableDeliveryOpt network $true 'Не раздавать обновления другим ПК' 'Do not share updates with other PCs' `
    'Windows не использует твой интернет для раздачи обновлений.' 'Windows does not use your connection to upload updates to others.'
Add-Opt NoAudioDucking network $true 'Не приглушать звук при звонках' 'No volume ducking during calls' `
    'Звук игры не становится тише, когда говоришь в Discord.' 'Game audio is not lowered while you talk in Discord.'
Add-Opt SetCloudflareDNS network $false 'DNS Cloudflare 1.1.1.1' 'Cloudflare DNS 1.1.1.1' `
    'DNS провайдера часто не хуже. Включай, если сайты долго открываются.' 'Your ISP DNS is often just as fast. Enable if sites open slowly.' -Optional
Add-Opt DisableGpuHDAudio network $false 'Отключить звук через видеокарту' 'Disable GPU audio (HDMI/DP)' `
    'Убирает лишние аудиоустройства монитора. Не включай, если звук идёт через монитор или телевизор.' `
    'Removes extra monitor audio devices. Do not enable if your sound goes through the monitor or TV.' -Optional -Requires gpuaudio
Add-Opt MeteredConnection network $false 'Лимитное подключение' 'Metered connection' `
    'Windows не качает обновления сама, только показывает. Обновления безопасности не откладывай.' `
    'Windows no longer downloads updates by itself. Do not postpone security updates.' -Optional

# --- Приватность и вид ---
Add-Opt PrivacyTweaks privacy $true 'Приватность и реклама' 'Privacy and ads' `
    'Телеметрия, реклама, рекомендации, Bing в Пуске, Recall, журнал действий, недавние файлы.' `
    'Telemetry, ads, suggestions, Bing in Start, Recall, activity history, recent files.'
Add-Opt RemoveBloatware privacy $true 'Удалить предустановленный мусор' 'Remove preinstalled bloat' `
    'Clipchamp, новости, погода, пасьянс, Office Hub, Центр отзывов, Power Automate и т.п. Xbox не трогается.' `
    'Clipchamp, News, Weather, Solitaire, Office Hub, Feedback Hub, Power Automate and similar. Xbox apps are kept.'
Add-Opt DisableEdgeBackground privacy $true 'Edge не висит в фоне' 'Edge does not run in background' `
    'Edge не остаётся в памяти после закрытия.' 'Edge does not stay in memory after closing.'
Add-Opt DarkTheme privacy $true 'Тёмная тема' 'Dark theme' 'Тёмная тема Windows и приложений.' 'Dark mode for Windows and apps.'
Add-Opt ClassicContextMenu privacy $true 'Классическое контекстное меню' 'Classic context menu' `
    'Без пункта «Показать дополнительные параметры».' 'No more "Show more options".'
Add-Opt CleanTaskbar privacy $true 'Чистая панель задач' 'Clean taskbar' `
    'Без виджетов и «Представления задач», поиск значком, пункт «Завершить задачу».' `
    'No widgets or Task View, search as icon, adds "End task".'
Add-Opt ExplorerTweaks privacy $true 'Удобный проводник' 'Better File Explorer' `
    'Видны расширения файлов, открывается «Этот компьютер», ярлыки без «- Ярлык».' `
    'File extensions shown, opens to This PC, no "- Shortcut" suffix.'
Add-Opt ClipboardHistory privacy $true 'Журнал буфера обмена (Win+V)' 'Clipboard history (Win+V)' `
    'Несколько последних скопированных фрагментов.' 'Keeps your last copied items.'

# --- Система и диски ---
Add-Opt CreateRestorePoint system $true 'Точка восстановления' 'Restore point' `
    'Создаётся перед изменениями — всё можно откатить.' 'Created before any change, so everything can be undone.'
Add-Opt DisableFastStartup system $true 'Выключить «Быстрый запуск»' 'Turn off Fast Startup' `
    'Компьютер полноценно выключается — меньше проблем с драйверами и обновлениями.' `
    'The PC fully shuts down: fewer driver and update issues.'
Add-Opt DisableHibernation system $true 'Выключить гибернацию' 'Turn off hibernation' `
    'Освобождает несколько ГБ на диске C:. На ноутбуке по умолчанию не трогается.' `
    'Frees several GB on drive C:. Left alone on laptops by default.' -Laptop $false
Add-Opt StorageSense system $true 'Автоочистка временных файлов' 'Automatic temp cleanup' `
    'Раз в месяц: временные файлы и корзина старше 30 дней. «Загрузки» не трогаются.' `
    'Monthly: temp files and Recycle Bin items older than 30 days. Downloads are kept.'
Add-Opt MaintenanceSchedule system $true 'Обслуживание Windows в 23:00' 'Maintenance at 23:00' `
    'И без пробуждения компьютера ночью.' 'And never wakes the PC at night.'
Add-Opt MaintenanceShortcut system $true 'Ярлык «Запустить обслуживание»' '"Run maintenance" shortcut' `
    'В меню Пуск: запустить обслуживание, пока не играешь.' 'In Start: run maintenance while you are not playing.'
Add-Opt DiskHealthWatch system $true 'Еженедельная проверка дисков' 'Weekly disk health check' `
    'Предупредит, если диск начинает сыпаться.' 'Warns you if a drive starts failing.'
Add-Opt DisableAppArchiving system $true 'Не архивировать приложения' 'No app archiving' `
    'Windows не удаляет «редко используемые» приложения сама.' 'Windows does not remove "rarely used" apps by itself.'
Add-Opt DisableRemoteAssist system $true 'Выключить удалённый помощник' 'Turn off Remote Assistance' `
    'Меньше способов подключиться к компьютеру извне.' 'Fewer ways to connect to this PC from outside.'
Add-Opt RemoveOneDrive system $false 'Удалить OneDrive' 'Remove OneDrive' `
    'Пропускается, если Рабочий стол или Документы хранятся в OneDrive.' 'Skipped if Desktop or Documents are stored in OneDrive.' -Optional
Add-Opt DisableDeviceEncryption system $false 'Расшифровать диск C:' 'Decrypt drive C:' `
    'Если Windows сама включила шифрование. Немного быстрее диск, но данные не защищены при краже.' `
    'If Windows turned on encryption by itself. Slightly faster disk, but data is unprotected if stolen.' -Optional
Add-Opt GuidesToDesktop system $true 'Гайд на рабочий стол' 'Guide on the desktop' `
    'Что настроить вручную: BIOS, монитор, панель видеокарты, игры.' 'What to set up by hand: BIOS, monitor, GPU panel, games.'

# ------------------------------------------------------------------
#  КАТАЛОГ ПРОГРАММ (все выключены — человек сам выбирает нужное)
# ------------------------------------------------------------------
$ProgramGroups = @(
    [pscustomobject]@{ Key = 'launchers'; Ru = 'Игровые магазины'; En = 'Game launchers' }
    [pscustomobject]@{ Key = 'chat';      Ru = 'Общение и VPN';    En = 'Chat & VPN' }
    [pscustomobject]@{ Key = 'browsers';  Ru = 'Браузеры';         En = 'Browsers' }
    [pscustomobject]@{ Key = 'tools';     Ru = 'Полезные программы'; En = 'Useful tools' }
    [pscustomobject]@{ Key = 'monitor';   Ru = 'Железо и мониторинг'; En = 'Hardware & monitoring' }
    [pscustomobject]@{ Key = 'libs';      Ru = 'Библиотеки для игр'; En = 'Game libraries' }
)

function Add-Prog([string]$Name, [string]$Id, [string]$Group, [string]$DescRu, [string]$DescEn, [string]$En = '') {
    [void]$Options.Add([pscustomobject]@{
        Kind = 'Program'; Name = $Name; Id = $Id; Group = $Group; Cat = 'programs'; Default = $false; Laptop = $null
        Ru = $Name; En = $(if ($En) { $En } else { $Name }); DescRu = $DescRu; DescEn = $DescEn; Optional = $false; Requires = ''
    })
}

Add-Prog 'Steam'            'Valve.Steam'                  launchers 'CS2, Dota 2 и тысячи игр' 'CS2, Dota 2 and thousands of games'
Add-Prog 'Epic Games'       'EpicGames.EpicGamesLauncher'  launchers 'Fortnite и бесплатные игры каждую неделю' 'Fortnite and weekly free games'
Add-Prog 'EA app'           'ElectronicArts.EADesktop'     launchers 'Battlefield, Apex, EA FC' 'Battlefield, Apex, EA FC'
Add-Prog 'Ubisoft Connect'  'Ubisoft.Connect'              launchers 'Rainbow Six, Assassin''s Creed' 'Rainbow Six, Assassin''s Creed'
Add-Prog 'Battle.net'       'Blizzard.BattleNet'           launchers 'Overwatch, Diablo, WoW' 'Overwatch, Diablo, WoW'
Add-Prog 'GOG Galaxy'       'GOG.Galaxy'                   launchers 'Игры без DRM' 'DRM-free games'

Add-Prog 'Discord'          'Discord.Discord'              chat 'Голосовой чат' 'Voice chat'
Add-Prog 'Telegram'         'Telegram.TelegramDesktop'     chat 'Мессенджер' 'Messenger'
Add-Prog 'TeamSpeak'        'TeamSpeakSystems.TeamSpeakClient' chat 'Голосовая связь с низкой задержкой' 'Low-latency voice chat'
Add-Prog 'AmneziaVPN'       'AmneziaVPN.AmneziaVPN'        chat 'VPN — если что-то не скачивается из-за блокировок' 'VPN, if downloads are blocked in your country'

Add-Prog 'Google Chrome'    'Google.Chrome'                browsers 'Браузер' 'Browser'
Add-Prog 'Mozilla Firefox'  'Mozilla.Firefox'              browsers 'Браузер' 'Browser'
Add-Prog 'Brave'            'Brave.Brave'                  browsers 'Браузер со встроенной блокировкой рекламы' 'Browser with a built-in ad blocker'
Add-Prog 'Opera GX'         'Opera.OperaGX'                browsers 'Игровой браузер с лимитами ОЗУ и ЦП' 'Gaming browser with RAM/CPU limits'
Add-Prog 'Яндекс Браузер'   'Yandex.Browser'               browsers 'Браузер' 'Browser' -En 'Yandex Browser'

Add-Prog '7-Zip'            '7zip.7zip'                    tools 'Архиватор' 'Archiver'
Add-Prog 'VLC'              'VideoLAN.VLC'                 tools 'Видеоплеер' 'Video player'
Add-Prog 'OBS Studio'       'OBSProject.OBSStudio'         tools 'Запись и стримы' 'Recording and streaming'
Add-Prog 'ShareX'           'ShareX.ShareX'                tools 'Скриншоты и запись экрана' 'Screenshots and screen recording'
Add-Prog 'PowerToys'        'Microsoft.PowerToys'          tools 'Полезные утилиты от Microsoft' 'Handy utilities from Microsoft'
Add-Prog 'Everything'       'voidtools.Everything'         tools 'Мгновенный поиск файлов' 'Instant file search'
Add-Prog 'Revo Uninstaller' 'RevoUninstaller.RevoUninstaller' tools 'Удаление программ без остатков' 'Uninstall apps without leftovers'
Add-Prog 'Notepad++'        'Notepad++.Notepad++'          tools 'Текстовый редактор' 'Text editor'
Add-Prog 'qBittorrent'      'qBittorrent.qBittorrent'      tools 'Торрент-клиент без рекламы' 'Ad-free torrent client'
Add-Prog 'WizTree'          'AntibodySoftware.WizTree'     tools 'Что занимает место на диске' 'See what fills up your disk'

Add-Prog 'HWiNFO'           'REALiX.HWiNFO'                monitor 'Температуры и нагрузка' 'Temperatures and load'
Add-Prog 'CrystalDiskInfo'  'CrystalDewWorld.CrystalDiskInfo' monitor 'Здоровье дисков' 'Disk health'
Add-Prog 'CPU-Z'            'CPUID.CPU-Z'                  monitor 'Сведения о процессоре и памяти' 'CPU and memory info'
Add-Prog 'GPU-Z'            'TechPowerUp.GPU-Z'            monitor 'Сведения о видеокарте' 'Graphics card info'
Add-Prog 'MSI Afterburner'  'Guru3D.Afterburner'           monitor 'FPS на экране, разгон и кривая вентиляторов' 'On-screen FPS, overclocking, fan curve'
Add-Prog 'Process Lasso'    'BitSum.ProcessLasso'          monitor 'Только если в играх статтеры' 'Only if games stutter'
Add-Prog 'Intel Driver Assistant' 'Intel.IntelDriverAndSupportAssistant' monitor 'Драйверы для Intel (графика, Wi-Fi)' 'Drivers for Intel (graphics, Wi-Fi)'

Add-Prog 'Visual C++ x64'   'Microsoft.VCRedist.2015+.x64' libs 'Нужен многим играм и программам' 'Needed by many games and apps'
Add-Prog 'Visual C++ x86'   'Microsoft.VCRedist.2015+.x86' libs 'Тоже нужен — для 32-битных игр' 'Also needed, for 32-bit games'
Add-Prog 'DirectX (старые игры)' 'Microsoft.DirectX'       libs 'Библиотеки DirectX 9–11 для старых игр' 'DirectX 9-11 libraries for older games'
Add-Prog '.NET Desktop Runtime 10' 'Microsoft.DotNet.DesktopRuntime.10' libs 'Нужен некоторым программам и модам' 'Needed by some apps and mods'

# Название и описание на текущем языке
function Get-OptTitle($o) { if ($global:OptLang -eq 'en') { $o.En } else { $o.Ru } }
function Get-OptDesc($o)  { if ($global:OptLang -eq 'en') { $o.DescEn } else { $o.DescRu } }
function Get-CatTitle($key) { $c = $Categories | Where-Object Key -eq $key; if ($global:OptLang -eq 'en') { $c.En } else { $c.Ru } }

# Значение по умолчанию с учётом железа ($null-проблема = пункт доступен)
function Get-OptDefault($o, $hw) {
    if ($o.Requires -and (Get-RequirementProblem $o.Requires $hw)) { return $false }
    if ($hw.IsLaptop -and $null -ne $o.Laptop) { return [bool]$o.Laptop }
    return [bool]$o.Default
}
