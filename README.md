# OptimizerPC — оптимизация Windows 11 для игр

**[English below](#english)**

Одно окно с переключателями: выбираешь, что сделать, нажимаешь «Запустить настройку». Приложение само определяет железо (NVIDIA / AMD / Intel, ноутбук или ПК, проводная сеть) и не даёт включить то, что этому компьютеру не подходит.

## Скачать

Раздел **[Releases](../../releases/latest)**:

| Файл | Как запускать |
|---|---|
| `OptimizerPC.zip` | Распаковать целиком, запустить `OptimizerPC.bat`. Все скрипты открыты — можно посмотреть Блокнотом. **Рекомендуется.** |
| `OptimizerPC.exe` | Один файл. Не подписан, поэтому Windows покажет «Система Windows защитила ваш компьютер» → «Подробнее» → «Выполнить в любом случае». |

> Если архив скачан из интернета: правой кнопкой → Свойства → галочка **«Разблокировать»**, потом распаковать. Тогда Windows не будет показывать предупреждения.

## Что умеет

- **Драйверы:** последний драйвер NVIDIA с официального сайта (только драйвер, без лишнего), остальные — через Центр обновления Windows. Для AMD откроется страница загрузки Adrenalin.
- **Игры:** игровой режим, HAGS, без Game DVR, без ускорения мыши и залипания клавиш, приоритет активному окну, USB и диски не засыпают, MSI-режим для NVIDIA.
- **Сеть и звук:** сетевая карта без энергосбережения, звук игры не приглушается при звонках.
- **Приватность и вид:** телеметрия, реклама, Bing в Пуске, Recall, удаление предустановленного мусора, тёмная тема, классическое меню.
- **Система:** точка восстановления перед изменениями, автоочистка, обслуживание по ночам без пробуждения, еженедельная проверка дисков.
- **Программы:** каталог из 36 штук через winget (Steam, Discord, браузеры, OBS, HWiNFO и др.) — по умолчанию ничего не выбрано.
- **Инструменты:** предпросмотр «Что будет сделано», проверка перед настройкой, проверка результата, резервная копия перед переустановкой, гайд, откат.

Спорные пункты (отключение «Целостности памяти», исключения Defender, удаление OneDrive, лимитное подключение и т.п.) помечены «по желанию» и выключены по умолчанию.

## Безопасность

- Перед изменениями создаётся точка восстановления **«OptimizerPC»**. Откатить: Инструменты → «Откатить настройку».
- Всё скачивается только с официальных источников (winget, nvidia.com, Центр обновления Windows).
- Рассчитано на обычную Windows 11. На сборках вроде Atlas OS / ReviOS запускать не нужно.

## Структура

```
OptimizerPC.bat          запуск окна приложения
app/Setup-GUI.ps1        интерфейс (WPF)
app/Setup-Windows.ps1    сама настройка
app/Options.ps1          список настроек и программ (RU/EN)
app/Common.ps1           язык и определение железа
app/Check-Setup.ps1      проверка перед настройкой
app/Verify-Setup.ps1     проверка результата
app/Backup-BeforeReinstall.ps1  резервная копия
app/Guide.html           гайд: монитор, BIOS, панель видеокарты, игры
launcher/Launcher.cs     оболочка для OptimizerPC.exe
build.sh                 сборка .exe и .zip (Mono)
```

Чтобы добавить пункт или программу, достаточно дописать строку в `app/Options.ps1` (и шаг в `Setup-Windows.ps1`) — в окне он появится сам.

---

## English

One window with toggles: pick what you want and click "Start setup". The app detects your hardware (NVIDIA / AMD / Intel, laptop or desktop, wired network) and disables items that do not fit this PC. Interface in Russian and English, chosen automatically.

**Download** from **[Releases](../../releases/latest)**: `OptimizerPC.zip` (extract, run `OptimizerPC.bat`; recommended) or `OptimizerPC.exe` (single file, unsigned, so SmartScreen will warn: "More info" → "Run anyway").

**What it does:** latest NVIDIA driver from the official site plus other drivers via Windows Update; gaming tweaks (Game Mode, HAGS, no Game DVR, no mouse acceleration, foreground priority, USB/disk never sleep, NVIDIA MSI mode); network adapter power saving off; privacy (telemetry, ads, Bing, Recall) and bloatware removal; maintenance scheduling and weekly disk health checks; optional install of 36 programs via winget; tools for preview, pre-check, verification, backup, guide and undo.

**Safety:** a restore point named "OptimizerPC" is created first, and Tools → "Undo setup" rolls everything back. Downloads come only from official sources. Made for regular Windows 11, not for modified builds.

## License

MIT
