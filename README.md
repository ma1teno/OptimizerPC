# OptimizerPC — оптимизация Windows 11 для игр

**[English below](#english)**

Одно окно с переключателями: выбираешь, что сделать, нажимаешь «Запустить настройку» — ход работы виден прямо в окне. Приложение само определяет железо (NVIDIA / AMD / Intel, ноутбук или ПК, проводная сеть) и не даёт включить то, что этому компьютеру не подходит. Любой пункт можно откатить отдельно.

## Скачать

Раздел **[Releases](../../releases/latest)**:

| Файл | Как запускать |
|---|---|
| `OptimizerPC.zip` | Распаковать целиком, запустить `OptimizerPC.bat`. Все скрипты открыты — можно посмотреть Блокнотом. **Рекомендуется.** |
| `OptimizerPC.exe` | Один файл. Если он не подписан, Windows покажет «Система Windows защитила ваш компьютер» → «Подробнее» → «Выполнить в любом случае». |

> Если архив скачан из интернета: правой кнопкой → Свойства → галочка **«Разблокировать»**, потом распаковать. Тогда Windows не будет показывать предупреждения.

Когда выйдет новая версия, в окне приложения появится кнопка «Доступна версия …».

## Что умеет

- **Драйверы:** последний драйвер NVIDIA с официального сайта (только драйвер, подпись NVIDIA проверяется), остальные — через Центр обновления Windows. Для AMD откроется страница загрузки Adrenalin.
- **Игры:** игровой режим, HAGS, без Game DVR, без ускорения мыши и залипания клавиш, приоритет активному окну, USB и диски не засыпают, MSI-режим для NVIDIA.
- **Сеть и звук:** проводная сетевая карта без энергосбережения, звук игры не приглушается при звонках.
- **Приватность и вид:** телеметрия, реклама, Bing в Пуске, Recall, тёмная тема, классическое меню.
- **Удаление приложений:** каждое предустановленное приложение — отдельным переключателем (Clipchamp, новости, Copilot, LinkedIn и др.). Удаляется у всех пользователей и из образа, чтобы не вернулось. Xbox и Store не трогаются.
- **Система:** точка восстановления, автоочистка, обслуживание по ночам без пробуждения, еженедельная проверка дисков.
- **Программы:** каталог из 36 штук через winget (Steam, Discord, браузеры, OBS, HWiNFO и др.) — по умолчанию ничего не выбрано.
- **Наборы:** «Минимум» (только то, что ускоряет игры), «Рекомендуемые», «Максимум» (плюс пункты «по желанию» для FPS).
- **Бейдж «уже так»:** видно, какие настройки на этом компьютере уже применены.
- **Инструменты:**
  - *диагностика ПК* — частота монитора (60 Гц вместо 144), XMP и каналы памяти, Windows на HDD, выключенный файл подкачки, монитор в разъёме материнской платы;
  - *автозагрузка* — включить/выключить программы, запускающиеся с Windows;
  - *очистка диска* — временные файлы, кэш обновлений, отчёты об ошибках (кэш шейдеров не трогается);
  - *обновить все программы* через winget, *восстановить файлы Windows* (DISM + sfc);
  - предпросмотр «Что будет сделано», проверка перед настройкой и после, сохранить/загрузить выбор в файл, резервная копия перед переустановкой, гайд, откат.

Спорные пункты (отключение «Целостности памяти», исключения Defender, удаление OneDrive, лимитное подключение и т.п.) помечены «по желанию» и выключены по умолчанию.

## Безопасность и откат

- **Откат по пунктам.** Перед каждым изменением запоминается старое значение (журнал в `%ProgramData%\OptimizerPC\undo.json`). Инструменты → «Откатить настройку» → отметить, что вернуть. Не откатываются только драйверы и программы (их удаляют обычным способом) и расшифровка диска.
- **Точка восстановления «OptimizerPC»** создаётся перед изменениями — можно вернуть Windows целиком. Если она не создалась, приложение спросит, продолжать ли.
- **Честный отчёт.** «[OK]» пишется, только если шаг прошёл без ошибок. Итог, лог и отчёты — в папке `OptimizerPC` на рабочем столе.
- Всё скачивается только с официальных источников (winget, nvidia.com, Центр обновления Windows, GitHub-релизы AmneziaVPN). Подпись драйвера NVIDIA и контрольная сумма AmneziaVPN проверяются перед запуском.
- Если окно UAC подтвердили паролем другой учётной записи, настройки всё равно применяются к тому, кто сидит за компьютером.
- Рассчитано на обычную Windows 11. На сборках вроде Atlas OS / ReviOS запускать не нужно.

## Структура

```
OptimizerPC.bat              запуск окна приложения
app/Setup-GUI.ps1            интерфейс (WPF): переключатели, ход настройки, инструменты
app/Options.ps1              ВСЕ пункты: описание, что делает (Apply) и как проверить (Test); программы и приложения
app/Setup-Windows.ps1        настройка: выполняет выбранные пункты по порядку, драйверы, программы
app/Undo-Setup.ps1           откат по пунктам из журнала
app/Engine.ps1               ход работы, вопросы, журнал отката (Set-Reg и др.)
app/Common.ps1               язык, версия, железо, пользователь, чтение реестра
app/Diagnostics.ps1          диагностика ПК
app/StartupApps.ps1          автозагрузка
app/Check-Setup.ps1          проверка перед настройкой
app/Verify-Setup.ps1         проверка результата
app/Cleanup.ps1              очистка диска
app/Update-Programs.ps1      обновление программ через winget
app/Repair-Windows.ps1       DISM + sfc
app/Backup-BeforeReinstall.ps1  резервная копия
app/Guide.html               гайд: монитор, BIOS, панель видеокарты, игры
launcher/Launcher.cs         оболочка для OptimizerPC.exe
build.sh                     сборка .exe и .zip (Mono); версия берётся из app/Common.ps1
tests/                       проверка кода и тесты (запускаются в GitHub Actions)
```

**Добавить пункт** — одна запись `Add-Opt` в `app/Options.ps1`: название, описание, блок `-Apply { ... }` и `-Test { ... }`. Если менять реестр через `Set-Reg` (и другие функции из `Engine.ps1`), откат работает сам, а в окне пункт появится автоматически. Программа — одна строка `Add-Prog`, приложение для удаления — `Add-App`.

**Выпустить версию:** поменять `$OptVersion` в `app/Common.ps1`, поставить тег `vX.Y.Z` — GitHub Actions прогонит тесты (в том числе на Windows), соберёт `.exe` и `.zip` и выложит релиз. Чтобы `.exe` был подписан, добавь секреты `SIGN_PFX_BASE64` (сертификат .pfx в base64) и `SIGN_PASS`. Бесплатная подпись для open source — [SignPath Foundation](https://signpath.org).

Проверить локально: `pwsh ./tests/Lint.ps1` (нужен модуль PSScriptAnalyzer) и `pwsh ./tests/Logic.Tests.ps1`.

---

## English

One window with toggles: pick what you want and click "Start setup"; progress is shown right in the window. The app detects your hardware (NVIDIA / AMD / Intel, laptop or desktop, wired network) and disables items that do not fit this PC. Every item can be undone on its own. Interface in Russian and English, chosen automatically.

**Download** from **[Releases](../../releases/latest)**: `OptimizerPC.zip` (extract, run `OptimizerPC.bat`; recommended) or `OptimizerPC.exe` (single file; if unsigned, SmartScreen will warn: "More info" → "Run anyway"). The app shows a button when a new version is out.

**What it does:** latest NVIDIA driver from the official site (signature checked) plus other drivers via Windows Update; gaming tweaks (Game Mode, HAGS, no Game DVR, no mouse acceleration, foreground priority, USB/disk never sleep, NVIDIA MSI mode); wired network adapter power saving off; privacy (telemetry, ads, Bing, Recall); per-app removal of preinstalled apps (for all users and the image); maintenance scheduling and weekly disk health checks; optional install of 36 programs via winget. Presets: Minimal / Recommended / Maximum. An "already set" badge shows what is applied on this PC.

**Tools:** PC diagnostics (refresh rate stuck at 60 Hz, XMP off, single-channel memory, Windows on an HDD, page file off, monitor plugged into the motherboard), startup apps manager, disk cleanup, update all programs, repair Windows files (DISM + sfc), preview, pre-check and verify, save/load your choice, backup before reinstall, guide, undo.

**Safety:** the original value of everything that changes is saved, so Tools → "Undo setup" can roll back single items (drivers and programs are removed the usual way). A restore point named "OptimizerPC" is created first; if that fails you are asked whether to continue. "[OK]" is shown only when a step had no errors; the summary, log and reports go to the `OptimizerPC` folder on the desktop. Downloads come only from official sources. Made for regular Windows 11, not for modified builds.

**Adding an item:** one `Add-Opt` entry in `app/Options.ps1` with `-Apply { }` and `-Test { }`. Changes made with `Set-Reg` and the other `Engine.ps1` helpers are undoable automatically. **Releasing:** bump `$OptVersion` in `app/Common.ps1` and push a `vX.Y.Z` tag; GitHub Actions runs the tests (including on Windows), builds and publishes the release. Add the `SIGN_PFX_BASE64` and `SIGN_PASS` secrets to sign the `.exe`.

## License

MIT
