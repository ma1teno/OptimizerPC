# ==================================================================
#  ОЧИСТКА ДИСКА — временные файлы, кэш обновлений Windows, отчёты об ошибках.
#  Кэш шейдеров не трогается: после его удаления игры фризят при первом запуске.
#  Корзина и очистка хранилища компонентов — только по согласию.
# ==================================================================

param([string]$Lang = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')

if (-not (Test-IsAdmin)) { Restart-Elevated $PSCommandPath $PSBoundParameters; exit }
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — очистка диска' 'PC Optimizer - disk cleanup')

function Get-FreeBytes { (Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free }
function Show-Size([double]$b) { if ($b -ge 1GB) { '{0:N1} {1}' -f ($b / 1GB), (T 'ГБ' 'GB') } else { '{0:N0} {1}' -f ($b / 1MB), (T 'МБ' 'MB') } }

# Удаляет содержимое папки, кроме файлов, изменённых за последние сутки (их может использовать идущая установка)
function Clear-Folder([string]$path, [string]$label) {
    if (-not (Test-Path -LiteralPath $path)) { return }
    $cutoff = (Get-Date).AddDays(-1)
    $size = 0
    foreach ($f in Get-ChildItem -LiteralPath $path -Recurse -Force -File -ErrorAction Ignore) {
        if ($f.LastWriteTime -gt $cutoff) { continue }
        $len = $f.Length
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Ignore
        if (-not (Test-Path -LiteralPath $f.FullName)) { $size += $len }
    }
    # Пустые папки снизу вверх
    Get-ChildItem -LiteralPath $path -Recurse -Force -Directory -ErrorAction Ignore | Sort-Object { $_.FullName.Length } -Descending |
        ForEach-Object { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction Ignore)) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Ignore } }
    Write-Host ("   [OK] {0}: {1}" -f $label, (Show-Size $size)) -ForegroundColor Green
}

$start = Get-FreeBytes
Write-Host (T 'Очистка диска. Личные файлы, «Загрузки» и кэш шейдеров не трогаются.' 'Disk cleanup. Personal files, Downloads and shader caches are not touched.') -ForegroundColor Green

Write-Host "`n>> $(T 'Временные файлы' 'Temporary files')" -ForegroundColor Cyan
Clear-Folder (Join-Path (Get-UserLocalAppData) 'Temp') (T 'Временные файлы пользователя' 'User temp files')
if ($env:TEMP -and $env:TEMP -ne (Join-Path (Get-UserLocalAppData) 'Temp')) { Clear-Folder $env:TEMP (T 'Временные файлы администратора' 'Administrator temp files') }
Clear-Folder "$env:SystemRoot\Temp" (T 'Временные файлы Windows' 'Windows temp files')

Write-Host "`n>> $(T 'Кэш обновлений Windows' 'Windows Update cache')" -ForegroundColor Cyan
Stop-Service wuauserv, bits -Force -ErrorAction Ignore
Clear-Folder "$env:SystemRoot\SoftwareDistribution\Download" (T 'Скачанные обновления (при необходимости скачаются заново)' 'Downloaded updates (will be downloaded again if needed)')
Start-Service bits, wuauserv -ErrorAction Ignore
if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction Ignore) {
    $before = Get-FreeBytes
    Delete-DeliveryOptimizationCache -Force -ErrorAction Ignore
    Write-Host ("   [OK] {0}: {1}" -f (T 'Кэш оптимизации доставки' 'Delivery Optimization cache'), (Show-Size ([math]::Max(0, (Get-FreeBytes) - $before)))) -ForegroundColor Green
}

Write-Host "`n>> $(T 'Отчёты об ошибках' 'Error reports')" -ForegroundColor Cyan
Clear-Folder "$env:ProgramData\Microsoft\Windows\WER\ReportArchive" (T 'Архив отчётов' 'Report archive')
Clear-Folder "$env:ProgramData\Microsoft\Windows\WER\ReportQueue" (T 'Очередь отчётов' 'Report queue')

Write-Host ''
$r = Read-Host (T 'Очистить корзину? (Y/N)' 'Empty the Recycle Bin? (Y/N)')
if ($r -match '^[YyДд]') {
    $before = Get-FreeBytes
    Clear-RecycleBin -Force -ErrorAction Ignore
    Write-Host ("   [OK] {0}: {1}" -f (T 'Корзина' 'Recycle Bin'), (Show-Size ([math]::Max(0, (Get-FreeBytes) - $before)))) -ForegroundColor Green
}
$r = Read-Host (T 'Убрать старые версии обновлений Windows (DISM, 5–15 минут)? (Y/N)' 'Remove old versions of Windows updates (DISM, 5-15 minutes)? (Y/N)')
if ($r -match '^[YyДд]') {
    Write-Host (T '   Идёт очистка хранилища компонентов, не закрывай окно...' '   Cleaning up the component store, keep this window open...')
    $before = Get-FreeBytes
    DISM.exe /Online /Cleanup-Image /StartComponentCleanup | Out-Null
    Write-Host ("   [OK] {0}: {1}" -f (T 'Старые обновления' 'Old updates'), (Show-Size ([math]::Max(0, (Get-FreeBytes) - $before)))) -ForegroundColor Green
}

$freed = [math]::Max(0, (Get-FreeBytes) - $start)
Write-Host "`n==============================================" -ForegroundColor Green
Write-Host ("   " + ((T 'Освобождено: {0}. Свободно на {1} {2}' 'Freed: {0}. Free on {1} {2}') -f (Show-Size $freed), $env:SystemDrive, (Show-Size (Get-FreeBytes)))) -ForegroundColor Green
Write-Host "==============================================" -ForegroundColor Green
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
