@echo off
chcp 65001 >nul
set /p STACK="请输入目标卡槽 Stack (1 或 2，默认 2): "
if "%STACK%"=="" set STACK=2
set /p VONR="是否同时开启 VoNR 通话保持 5G? (Y/N，默认 Y): "
if "%VONR%"=="" set VONR=Y
set VONR_ARG=
if /I "%VONR%"=="Y" set VONR_ARG=-EnableVoNR
echo.
echo 即将启动恢复脚本（执行前需输入大写 YES 确认，完成后自动重启），请保持手机解锁亮屏...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\recover-5g-sa.ps1" -Stack %STACK% %VONR_ARG% -Apply -Reboot
echo.
pause
