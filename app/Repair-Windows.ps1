# ==================================================================
#  ПРОВЕРКА И ВОССТАНОВЛЕНИЕ ФАЙЛОВ WINDOWS — DISM /RestoreHealth + sfc /scannow.
#  Помогает при странных вылетах, ошибках обновления, сломанных системных программах.
#  Личные файлы и настройки не меняются.
# ==================================================================

param([string]$Lang = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')

if (-not (Test-IsAdmin)) { Restart-Elevated $PSCommandPath $PSBoundParameters; exit }
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — восстановление Windows' 'PC Optimizer - repair Windows')

Write-Host (T 'Проверка и восстановление системных файлов. Займёт 10–30 минут, нужен интернет. Не закрывай окно.' 'Checking and repairing system files. Takes 10-30 minutes, internet is required. Keep this window open.') -ForegroundColor Green

Write-Host "`n>> 1/2 DISM /RestoreHealth" -ForegroundColor Cyan
DISM.exe /Online /Cleanup-Image /RestoreHealth
$dism = $LASTEXITCODE

Write-Host "`n>> 2/2 sfc /scannow" -ForegroundColor Cyan
sfc.exe /scannow
$sfc = $LASTEXITCODE

Write-Host "`n==============================================" -ForegroundColor Green
if ($dism -eq 0) { Write-Host ("   " + (T 'Образ Windows в порядке или восстановлен.' 'Windows image is healthy or was repaired.')) -ForegroundColor Green }
else { Write-Host ("   " + ((T 'DISM завершился с кодом {0} — проверь интернет и запусти ещё раз.' 'DISM exited with code {0}: check the internet and run again.') -f $dism)) -ForegroundColor Yellow }
if ($sfc -eq 0) { Write-Host ("   " + (T 'sfc: повреждённых файлов не найдено.' 'sfc: no corrupted files found.')) -ForegroundColor Green }
else { Write-Host ("   " + (T 'sfc что-то нашёл — смотри сообщение выше. Если файлы исправлены, перезагрузи компьютер.' 'sfc found something, see the message above. If files were repaired, restart the PC.')) -ForegroundColor Yellow }
Write-Host "==============================================" -ForegroundColor Green
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
