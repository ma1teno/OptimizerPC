# ==================================================================
#  ОБНОВЛЕНИЕ ПРОГРАММ — все программы, которые знает winget, одной кнопкой.
#  Сначала показывает список, обновляет только после согласия.
# ==================================================================

param([string]$Lang = '')
if ($Lang) { $global:OptLang = $Lang }
. (Join-Path $PSScriptRoot 'Common.ps1')

if (-not (Test-IsAdmin)) { Restart-Elevated $PSCommandPath $PSBoundParameters; exit }
$ProgressPreference = 'SilentlyContinue'
$Host.UI.RawUI.WindowTitle = (T 'Оптимизация ПК — обновление программ' 'PC Optimizer - update programs')

if (-not (Get-Command winget -ErrorAction Ignore)) {
    Write-Host (T 'winget не найден. Обнови «Установщик приложений» (App Installer) в Microsoft Store.' 'winget not found. Update "App Installer" in the Microsoft Store.') -ForegroundColor Yellow
    Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close')); exit
}

Write-Host (T 'Ищу обновления...' 'Looking for updates...') -ForegroundColor Green
winget upgrade --accept-source-agreements --disable-interactivity
Write-Host ''
$r = Read-Host (T 'Обновить всё из списка? Программы, которые сейчас открыты, лучше закрыть. (Y/N)' 'Update everything in the list? Close programs that are open right now. (Y/N)')
if ($r -match '^[YyДд]') {
    winget upgrade --all --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -eq 0) { Write-Host "`n$(T 'Готово: всё обновлено.' 'Done: everything is up to date.')" -ForegroundColor Green }
    else { Write-Host "`n$((T 'Часть программ не обновилась (код {0}) — их можно обновить вручную.' 'Some programs were not updated (code {0}), update them by hand.') -f $LASTEXITCODE)" -ForegroundColor Yellow }
}
Read-Host ("`n" + (T 'Нажми Enter, чтобы закрыть' 'Press Enter to close'))
