@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

cd /d "%~dp0"
echo ====================================================
echo   WinterHome-Core 一键校验与创意工坊交付包构建工具
echo ====================================================
echo 当前目录: %CD%
echo.

if not exist "tools\build.py" (
    echo [错误] 未找到 tools\build.py。
    echo 请把本脚本放到 WinterHome-Core 仓库根目录后双击运行。
    echo.
    pause
    exit /b 1
)

REM 1. 自动查找可用的 Python
set "PY_CMD="
py -3 --version >nul 2>&1
if !errorlevel! equ 0 (
    set "PY_CMD=py -3"
) else (
    python --version >nul 2>&1
    if !errorlevel! equ 0 (
        set "PY_CMD=python"
    )
)
if "!PY_CMD!"=="" (
    echo [错误] 未检测到可用的 Python，请先安装 Python 3 并勾选 Add to PATH。
    echo.
    pause
    exit /b 1
)
echo [OK] 检测到 Python: !PY_CMD!

REM 2. 自动查找 Git（优先 PATH，其次标准安装目录与 GitHub Desktop 内置 Git）
where git >nul 2>&1
if !errorlevel! neq 0 (
    if exist "C:\Program Files\Git\cmd\git.exe" (
        set "PATH=C:\Program Files\Git\cmd;!PATH!"
    ) else if exist "C:\Program Files (x86)\Git\cmd\git.exe" (
        set "PATH=C:\Program Files (x86)\Git\cmd;!PATH!"
    ) else (
        for /d %%D in ("%LOCALAPPDATA%\GitHubDesktop\app-*") do (
            if exist "%%~D\resources\app\git\cmd\git.exe" (
                set "PATH=%%~D\resources\app\git\cmd;!PATH!"
            )
        )
    )
)

where git >nul 2>&1
if !errorlevel! neq 0 (
    echo [错误] 未检测到 git.exe（已检查系统 PATH、Git 默认目录与 GitHub Desktop）。
    echo 请安装 Git for Windows，或在 Git Bash 中运行 python tools/build.py。
    echo.
    pause
    exit /b 1
)
for /f "delims=" %%V in ('git --version') do echo [OK] 检测到 Git: %%V
echo.

REM 3. 刷新版本冻结清单
echo [步骤 1/4] 正在刷新版本冻结清单 (tools/freeze_release.py)...
!PY_CMD! tools/freeze_release.py --reason "Automated release manifest refresh before workshop build"
if !errorlevel! neq 0 (
    echo [错误] 刷新清单失败，请检查上方报错。
    echo.
    pause
    exit /b 1
)
echo.

REM 4. 检查是否有未提交改动；如有则自动提交并推送到 origin/main
set "HAS_CHANGES="
for /f "delims=" %%S in ('git status --porcelain') do set "HAS_CHANGES=1"

if defined HAS_CHANGES (
    echo [步骤 2/4] 检测到本地有未提交改动（含更新后的 release manifest）：
    git status --short
    echo.
    set "COMMIT_MSG="
    set /p "COMMIT_MSG=请输入提交说明（直接回车使用默认说明）: "
    if "!COMMIT_MSG!"=="" set "COMMIT_MSG=chore: update release manifest and build workshop package"
    git add -A
    git commit -m "!COMMIT_MSG!"
    if !errorlevel! neq 0 (
        echo [错误] git commit 失败，请检查 Git 状态。
        echo.
        pause
        exit /b 1
    )
) else (
    echo [步骤 2/4] 本地工作区已干净，无需新提交。
)
echo.

echo [步骤 3/4] 正在推送到 origin/main...
git push origin main
if !errorlevel! neq 0 (
    echo.
    echo [警告] 推送到 origin/main 失败（可能是网络或凭据问题）。
    echo 你可以在 GitHub Desktop 手动点一次 Push 后再双击本脚本。
    echo.
    pause
    exit /b 1
)
echo.

REM 5. 运行正式构建（自动执行 tools/check.py 全套测试并打包到 dist\）
echo [步骤 4/4] 正在运行全套校验并构建创意工坊交付包 (tools/build.py)...
!PY_CMD! tools/build.py
if !errorlevel! neq 0 (
    echo.
    echo [错误] 构建或回归测试未通过，请查看上方报错信息。
    echo.
    pause
    exit /b 1
)

echo.
echo ====================================================
echo   构建成功！创意工坊交付包已生成在 dist\ 目录中
echo ====================================================
if exist "dist" start "" explorer "%CD%\dist"
echo.
pause
