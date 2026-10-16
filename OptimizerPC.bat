@echo off
rem PC Optimizer / Optimizatsiya PK - zapusk prilozheniya
rem Starts the app window. Scripts are in the "app" folder next to this file.
if not exist "%~dp0app\Setup-GUI.ps1" (
  echo Folder "app" not found. Extract the whole archive first, then run this file.
  echo Papka "app" ne naydena. Snachala raspakuy ves arkhiv, potom zapuskay etot fayl.
  pause
  exit /b 1
)
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0app\Setup-GUI.ps1" -AppHome "%~dp0."
