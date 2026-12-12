# Производительность: что изменилось и почему

Тестовая версия 2.0.0. Источники проверены 12 декабря 2026 года.

Программа настраивает общие возможности Windows. Игровых профилей и готовых конфигураций CS2/Dota 2 нет. Универсального набора с гарантированным приростом FPS не существует: результат зависит от процессора, GPU, драйвера, игры, охлаждения и фоновой нагрузки.

| Функция | Когда полезна | Что делает программа |
|---|---|---|
| Файл подкачки | Игра достигает лимита выделения памяти, закрывается или получает ошибки нехватки памяти | Включает AutomaticManagedPagefile через CIM. Сохраняет старый флаг и точный список PagingFiles. Нужна перезагрузка и место на диске |
| Исправление питания | Активна штатная схема Power saver | Выбирает Balanced только вместо Power saver. OEM, Balanced и производительные схемы сохраняются |
| Выбор производительной GPU | В системе несколько видеокарт, игра использует неподходящую | Задаёт предпочтение Windows для выбранного `.exe`, сохраняя остальные флаги; реальный выбор зависит от Windows, драйвера и приложения |
| Оптимизация оконных игр | Совместимая игра DX10/11 работает в окне или без рамки | Включает переход на современную модель представления кадров; можно исключить проблемную игру в параметрах Windows |
| Запись игр | Ресурсы занимает захват Xbox Game Bar | Отключает его отдельно от Game Mode. Steam/OBS/драйверные средства записи настраиваются отдельно |
| Эффекты рабочего стола | Слабая встроенная графика, тяжёлая работа с окнами | Убирает три вида эффектов; не обещает ускорить рендеринг самой игры |
| Нагрузка процессов | CPU или ОЗУ заняты перед игрой | Показывает снимок CPU за секунду и рабочие наборы процессов. Процессы автоматически не завершаются |
| Диагностика памяти | Нужно понять, насколько близко исчерпание памяти | Показывает доступную ОЗУ и долю занятого commit limit; это текущий снимок, а не мониторинг пика игры |
| Сравнение измерений | Нужно проверить пользу настройки именно на этом ПК | Анализирует интервалы Present() из двух CSV, без подключения к игре и без изменения её файлов |

## Что показывает обзор

Кнопка «Замерить 60 с» открывает мониторинг и начинает сбор до 60 интервалов длительностью примерно в секунду. Для каждого интервала программа вычисляет занятость CPU по разнице счётчиков. В обзоре показано среднее по интервалам. Пиковое значение — самый загруженный интервал. Доля CPU усреднена по логическим процессорам, поэтому один перегруженный поток может теряться в среднем. На системах с более чем 64 логическими процессорами данные CPU ограничены основной группой процессоров вызывающего потока. Подробности в [GetSystemTimes](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-getsystemtimes).

Минимум доступной ОЗУ и максимум отношения CommitTotal к CommitLimit вычисляются отдельно по [показаниям Windows](https://learn.microsoft.com/en-us/windows/win32/api/psapi/ns-psapi-performance_information). Лимит может меняться, когда растёт файл подкачки. Предупреждения при доступной ОЗУ ниже 1 ГБ, занятом лимите от 90% и свободном месте на системном диске ниже 20 ГБ служат ориентирами для проверки. Короткие пики между измерениями могут быть пропущены. Список программ с функциями записи показывает запущенные процессы. Активность записи нужно проверить в самих программах.

| Ручное изменение | Когда имеет смысл | Ограничения |
|---|---|---|
| [Максимум CPU от сети](https://learn.microsoft.com/en-us/windows-hardware/customize/power-settings/options-for-perf-state-engine-maxperformance) | В активной схеме случайно задан предел ниже 100% | Устанавливает верхний предел 100% после переключения схемы. Сохраняет минимум и значение от батареи. Возможен дополнительный нагрев |
| [Фоновые загрузки Windows](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-deliveryoptimization) | Фоновые обновления занимают канал | 1024 КБ/с для фоновых загрузок Delivery Optimization на ПК. Обновления займут больше времени. Steam и браузер настраиваются отдельно |
| [Сон вкладок Edge](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/sleepingtabstimeout) | Браузер остаётся открытым, доступной памяти мало | Пять минут простоя. [Исключения Edge](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/sleepingtabsenabled) включают профили с личной учётной записью Microsoft. Вкладки с воспроизведением могут продолжить работу |
| [Виджеты](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-newsandinterests) и [подборки поиска](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-search) | Не нужны лента и динамические материалы | Две отдельные политики. Пакеты и индексирование сохраняются. Ускорение игр не доказано |

Для политик Windows из таблицы программа требует Windows 11 Pro, Enterprise или Education 22H2 и новее. Бейдж применения подтверждает записанную настройку. Для проверки действующих политик Edge открой edge://policy. [Частоту дисплея](https://support.microsoft.com/en-us/windows/hardware/display-graphics/change-the-refresh-rate-on-your-monitor-in-windows) программа только показывает. Выбор режима остаётся за пользователем.

## Что учтено из других проектов и отзывов

В [каталоге AtlasOS](https://github.com/Atlas-OS/Atlas/blob/main/docs/catalog/toggles.md) виджеты, поиск и фоновые функции разделены. Здесь настройки тоже можно менять независимо. [Документация AtlasOS о службах](https://github.com/Atlas-OS/Atlas/blob/main/docs/services-startup-policy.md) и [руководство WinUtil](https://github.com/ChrisTitusTech/winutil/blob/main/docs/src/content/docs/guides/tweaks.mdx) помогли проверить побочные эффекты и порядок восстановления. Код этих проектов в приложение не включён.

В [обсуждении игровых настроек](https://www.reddit.com/r/OptimizedGaming/comments/1krwkvn/what_trick_or_tip_do_you_know_that_helped_you/) встречаются советы проверять фоновые приложения. В [обсуждении SysMain](https://www.reddit.com/r/Windows11/comments/1y6j5gs/is_disabling_sysmain_superfetch_on_windows_11/) опыт пользователей расходится. Отзывы использованы как подсказки для диагностики. Массовое отключение служб в наборы не входит.

## Измерения в версии 2.0

- [Системные счётчики PDH](https://learn.microsoft.com/en-us/windows/win32/api/pdh/nf-pdh-pdhgetformattedcounterarrayw) показывают логические процессоры, частоту CPU, трафик сетевых интерфейсов, чтение и запись на дисках. Для каждого движка GPU суммируются показания по процессам, затем выводится максимум среди движков. VRAM — сумма выделенной памяти по адаптерам. Сеть может учитывать один поток более одного раза при использовании виртуальных адаптеров. Датчики Libre Hardware Monitor читаются через WMI при наличии приложения. О троттлинге сообщается только при наличии соответствующего сигнала.
- В разделе FPS кнопка загрузки получает [PresentMon](https://github.com/GameTechDev/PresentMon/releases/tag/v2.6.1) с GitHub. [Захват](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md) ограничен PID выбранного процесса. Через 5 секунд начинается запись метрик v1 на 60 секунд. CSV остаются в %LocalAppData%\OptimizerPC\Captures. Кнопка сравнения последних записей действует в пределах текущего сеанса. Для старых записей выбери CSV вручную. 0,1% low вычисляется аналогично 1% low при наличии минимум 1000 интервалов. Ухудшение FPS или 1% low более чем на 5% либо рост P99 более чем на 5% служат поводом повторить эксперимент.
- Тест сети проверяет 1.1.1.1. Джиттер вычисляется как среднее абсолютных разностей соседних полученных ответов. Потери включают отсутствие ответа на ICMP. По запросу программа повторяет измерение при загрузке до 32 МБ с [Cloudflare](https://github.com/cloudflare/speedtest). Этот тест не гарантирует насыщения канала и не проверяет задержку при отправке данных. Проверка DNS запрашивает адреса www.microsoft.com, github.com и store.steampowered.com у системного DNS, 1.1.1.1 и 8.8.8.8. Кэш может влиять на результат.
- Ручная настройка [PCI Express](https://learn.microsoft.com/en-us/windows-hardware/customize/power-settings/pci-express-settings-link-state-power-management) меняет только параметр ASPM от сети. Используй её для сравнения при подозрении на задержки выхода устройств из режима экономии. Повышение потребления и нагрева возможно даже без улучшения плавности.
- Показания CPU и ОЗУ у служб относятся ко всему процессу. Несколько служб одного PID нельзя складывать. Переключатели временной остановки трёх служб выключены по умолчанию. Активные зависимости блокируют остановку.

## Как проверить результат

1. Запиши одну и ту же игровую сцену в PresentMon: один процесс, один swap chain, примерно 60 секунд без меню и загрузок. Сохрани CSV со столбцом `MsBetweenPresents` либо `Presented Frame Time` (мс), а также `Application`, `ProcessID`, `SwapChainAddress` (поддерживаются и названия с пробелами: `Application Name`, `Process ID`, `Swap Chain Address`). Разделитель — запятая, десятичная точка. Остальные метрики не подменяют время кадра.
2. Прогрей кэш шейдеров и повтори сцену три раза. Не удаляй кэш между прогонами.
3. Примени выбранные настройки, перезагрузи компьютер и повтори те же условия. Меняй один спорный пункт за раз.
4. В приложении: Инструменты → «Сравнить плавность до и после» → CSV до → CSV после.
5. Средний FPS и 1% low желательно выше, P99 времени кадра — ниже. Сравни несколько пар прогонов, учитывая температуру, фоновые программы и обычный разброс.

**Расчёт:** средний FPS = 1000 × количество интервалов / сумма миллисекунд. 1% low = 1000 / среднее время самого медленного 1% интервалов с округлением количества вверх. P99 — 99-й перцентиль по методу ближайшего ранга. У разных анализаторов определение 1% low может отличаться. Нулевые, отрицательные, пустые, NaN и бесконечные интервалы пропускаются с указанием количества. Менее 120 корректных интервалов, неподдерживаемые столбцы и несколько потоков отвергаются. Записи короче 30 секунд помечаются предупреждением.

Это статистика представляемых кадров, а не прямое измерение задержки мышь–экран или качества соединения. Генерация кадров и изменения условий эксперимента могут влиять на интерпретацию.

## Что выбирается только вручную

HAGS зависит от поддержки карты/драйвера и конкретной нагрузки. Включай после проверки переключателя в Параметры → Система → Дисплей → Графика; перезагрузи ПК и сравни. Запись `HwSchMode=2` подтверждает запрошенную конфигурацию, а не аппаратную поддержку.

USB selective suspend, MSI, Interrupt Moderation, объединение служб и Ultimate Performance не являются универсальными ускорителями. Отключение Memory Integrity и исключения Defender уменьшают защиту. Они доступны для самостоятельной проверки, но не выбираются автоматически даже набором «Расширенный». Блок Atlas также оставлен только для ручного экспериментирования: он меняет несколько несвязанных механизмов, а сокращённые таймауты выключения могут прервать сохранение работы.

Программа не добавляет HPET/таймерные команды в BCD, приоритет Realtime, случайные TCP-параметры, очистку standby RAM или массовое отключение служб. У этих действий нет общей гарантии улучшения игр.

Обновление само не отменяет настройки прежних версий. Запись виджетов из CleanTaskbar переносится в DisableWidgets. Сохранённый выбор пользователя продолжает действовать; проверь его перед запуском. Журнал объединённого GamingTweaks при чтении распределяется по новым независимым пунктам с сохранением исходных значений. «Проверить результат» учитывает и записи этого журнала. Ошибочные шаги нового запуска не отмечаются успешными в applied.json.

## Официальные источники

- [Microsoft: улучшение производительности Windows](https://support.microsoft.com/en-us/windows/experience/performance-optimization/tips-to-improve-pc-performance-in-windows) — свободное место, приложения автозагрузки, фоновые процессы, питание, обновления и эффекты. Эти рекомендации не означают гарантированного прироста FPS.
- [Microsoft: оптимизация оконных игр](https://support.microsoft.com/en-au/windows/hardware/display-graphics/optimizations-for-windowed-games-in-windows-11) — область действия DX10/11, модель flip, индивидуальный выбор GPU и исключения приложений.
- [Microsoft Learn: размер файла подкачки](https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/how-to-determine-the-appropriate-page-file-size-for-64-bit-versions-of-windows) — системное управление, commit limit и необходимое место на диске.
- [Microsoft Learn: Win32_ComputerSystem](https://learn.microsoft.com/en-us/windows/win32/cimwin32prov/win32-computersystem) — свойство AutomaticManagedPagefile.
- [Microsoft DirectX: HAGS](https://devblogs.microsoft.com/directx/hardware-accelerated-gpu-scheduling/) — требования к GPU, драйверу и проверка поддержки.
- [Microsoft Learn: USB selective suspend](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/usb-selective-suspend) — Microsoft рекомендует сохранять selective suspend включённым; глобальное отключение не рекомендуется как стандартная оптимизация.
- [PresentMon: документация захвата](https://github.com/GameTechDev/PresentMon/blob/main/README-CaptureApplication.md) — определения интервалов между Present() и отличие от других метрик.

## Проверки разработки

Новые функции проверяются на подменённых реестре, CIM и powercfg; тесты не оптимизируют компьютер разработчика. Покрыты применение/откат независимых пунктов, два `.exe`, сохранность других графических флагов, ручные файлы подкачки на двух дисках, сохранение OEM-схемы, отказ powercfg, миграция старого журнала, ошибки CSV и расчёты метрик. Отдельно проверяется WPF-разметка на русском и английском и сквозной сценарий с ошибочным шагом.

Тесты не заменяют измерения FPS и задержки на реальном игровом железе. Такие измерения в рамках этой доработки не проводились.

## Справка к подбору настроек 2.0

- [Microsoft, Remove-AppxPackage](https://learn.microsoft.com/en-us/powershell/module/appx/remove-appxpackage) и [Remove-AppxProvisionedPackage](https://learn.microsoft.com/en-us/powershell/module/dism/remove-appxprovisionedpackage) описывают удаление приложения у пользователя и изменение подготовки новых учётных записей.
- [Set-Service](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/set-service?view=powershell-5.1) и [sc.exe config](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/sc-config) используются для изменения типа запуска и восстановления отложенного старта.
- [Disable-ScheduledTask](https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/disable-scheduledtask) и [Enable-ScheduledTask](https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/enable-scheduledtask) управляют состоянием существующего задания.
- [Microsoft, fsutil behavior](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/fsutil-behavior) объясняет DisableDeleteNotify. Запрос не меняет состояние TRIM.
- Инструкции по ручной проверке [Resizable BAR у NVIDIA](https://www.nvidia.com/en-us/geforce/news/geforce-rtx-30-series-resizable-bar-support/), [платформы Intel Arc](https://www.intel.com/content/www/us/en/support/articles/000091128/graphics.html) и [AMD Software](https://www.amd.com/en/resources/support-articles/faqs/DH3-020.html).
- Управление оверлеями в [Steam](https://help.steampowered.com/en/faqs/view/3978-072C-18DF-FBF9) и [Discord](https://support.discord.com/hc/en-us/articles/217659737-Game-Overlay-101).
