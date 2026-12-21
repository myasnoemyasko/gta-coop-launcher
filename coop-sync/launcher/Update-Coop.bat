@echo off
setlocal
rem Положите Update-Coop.bat и CoopLauncher.ps1 в папку с gta_sa.exe и запустите.
rem Дополнительные параметры передаются лаунчеру: Update-Coop.bat -DryRun
if not exist "%~dp0CoopLauncher.ps1" (
  echo CoopLauncher.ps1 not found next to Update-Coop.bat.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0CoopLauncher.ps1" -GameDir "%~dp0." %*
exit /b %errorlevel%
