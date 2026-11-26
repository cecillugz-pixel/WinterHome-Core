@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ====================================================
echo   WinterHome-Core 本地极简创意工坊打包工具
echo ====================================================
echo.

py -3 "%~dp0pack_workshop_simple.py"
if %errorlevel% neq 0 (
    python "%~dp0pack_workshop_simple.py"
)
if %errorlevel% neq 0 (
    echo.
    echo [失败] 打包未完成，请查看上方提示。
    pause
    exit /b 1
)

echo.
echo 正在打开输出目录...
start "" explorer "%~dp0dist\01_Workshop_Upload_Mewren_ActivityCenter"
pause
