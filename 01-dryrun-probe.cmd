@echo off
chcp 65001 >nul
set /p STACK="请输入目标卡槽 Stack (1 或 2，默认 2): "
if "%STACK%"=="" set STACK=2
echo.
echo 正在执行只读 DryRun 探测（绝不修改任何设置），请保持手机解锁亮屏...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\recover-5g-sa.ps1" -Stack %STACK% -EnableVoNR
echo.
pause
