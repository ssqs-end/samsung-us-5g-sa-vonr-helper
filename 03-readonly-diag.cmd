@echo off
chcp 65001 >nul
echo 正在运行纯只读脱敏诊断（不修改手机任何设置）...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\readonly-diag.ps1"
echo.
pause
