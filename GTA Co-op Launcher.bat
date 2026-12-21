@echo off
setlocal
rem GTA Co-op Launcher: opens the launcher window (PowerShell 5.1 + Windows Forms).
rem Works from the project root (coop-sync\launcher\LauncherUI.ps1)
rem or from a game folder where LauncherUI.ps1 and CoopLauncher.ps1 lie next to this file.
set "UI=%~dp0coop-sync\launcher\LauncherUI.ps1"
if not exist "%UI%" set "UI=%~dp0LauncherUI.ps1"
if not exist "%UI%" (
  echo LauncherUI.ps1 not found. Expected coop-sync\launcher\LauncherUI.ps1 next to this file.
  pause
  exit /b 1
)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%UI%"
exit /b 0
