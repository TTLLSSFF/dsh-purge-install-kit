@echo off
chcp 936 >nul
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"
title dsh-purge 一键安装（双击后不用管，全程自动）
set "LOG=%~dp0install-log.txt"
set "DSH_DIR=%LOCALAPPDATA%\Programs\DeepSeek Harness"
set "EXE=%DSH_DIR%\DeepSeek Harness.exe"
set "INSTALLER_URL=https://download.deepseek.com/dsh-desk/bin/win-x64/deepseek-harness-0.2.2-rc.5-win-x64.exe"

> "%LOG%" echo === dsh-purge one-click install %DATE% %TIME% ===
echo ============================================================
echo   dsh-purge 一键安装
echo   双击后自动完成：找 DSH -> 装插件 -> 打补丁 -> 换包 -> 启动 DSH
echo   过程约 3-10 分钟，不要关窗口；日志：%LOG%
echo ============================================================
echo.

rem ---------- 1. 找 DSH ----------
if exist "%EXE%" goto :dsh_found
if "%~1"=="" goto :no_arg
if not exist "%~1\DeepSeek Harness.exe" goto :no_arg
set "DSH_DIR=%~1"
set "EXE=!DSH_DIR!\DeepSeek Harness.exe"
:no_arg
if exist "%EXE%" goto :dsh_found
echo [1/5] 默认路径没找到 DSH，正在自动搜索...
if exist "%~dp0tools\find-dsh.ps1" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\find-dsh.ps1" > "%TEMP%\dsh-dir.txt" 2>nul
if exist "%TEMP%\dsh-dir.txt" set /p FOUND=<"%TEMP%\dsh-dir.txt"
if exist "%TEMP%\dsh-dir.txt" del /q "%TEMP%\dsh-dir.txt" >nul 2>nul
if defined FOUND if exist "!FOUND!\DeepSeek Harness.exe" set "DSH_DIR=!FOUND!"
if defined DSH_DIR set "EXE=!DSH_DIR!\DeepSeek Harness.exe"
if exist "%EXE%" goto :dsh_found

rem ---------- 1b. 没装 DSH：自动下载并静默安装 ----------
echo [1/5] 这台机器没装 DeepSeek Harness 桌面版。
echo       正在自动下载官方安装包（约 286MB，需要联网）...
set "DL=%TEMP%\deepseek-harness-0.2.2-rc.5-win-x64.exe"
if exist "%DL%" del /q "%DL%"
curl.exe -L --fail --retry 2 -o "%DL%" "%INSTALLER_URL%"
if errorlevel 1 goto :dl_failed
if not exist "%DL%" goto :dl_failed
for %%A in ("%DL%") do set "DLSIZE=%%~zA"
if not "%DLSIZE%"=="299595752" goto :dl_failed
echo       下载完成，静默安装...
taskkill /IM "DeepSeek Harness.exe" /F >nul 2>nul
start /wait "" "%DL%" /S /D=%DSH_DIR%
if exist "%EXE%" goto :dsh_found
ping -n 6 127.0.0.1 >nul
if exist "%EXE%" goto :dsh_found
goto :dsh_install_failed

:dsh_found
echo [1/5] DSH 安装目录: "%DSH_DIR%"
>>"%LOG%" echo DSH_DIR=%DSH_DIR%
echo.

echo [2/5] 结束正在运行的 DSH（装完会自动重开）...
taskkill /IM "DeepSeek Harness.exe" /F >nul 2>nul
ping -n 4 127.0.0.1 >nul
echo.

echo [3/5] 开始部署（解包与打补丁 3-10 分钟，请等）...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\setup.ps1" -DshDir "%DSH_DIR%" -KitRoot "%~dp0" -NoPause
set "RC=%errorlevel%"
>>"%LOG%" echo setup.ps1 exit=%RC%
echo.
if not "%RC%"=="0" goto :fail

echo [4/5] 等待 DSH 启动...
set /a T=0
:wait_up
tasklist /FI "IMAGENAME eq DeepSeek Harness.exe" 2>nul | find /I "DeepSeek Harness.exe" >nul
if not errorlevel 1 goto :up
ping -n 2 127.0.0.1 >nul
set /a T+=1
if !T! lss 30 goto :wait_up
echo       [提示] 没检测到 DSH 进程，请手动双击桌面图标。
goto :done
:up
echo       DSH 已启动。

:done
echo [5/5] 部署完成：插件已装好、宿主补丁已打、DSH 已启动。
echo.
echo ============================================================
echo   完成。打开 DSH 就能看到 Purge 面板（无需再点"应用"）。
echo   卸载请双击 卸载.bat；排错请打开 tools\先跑我-自检.bat
echo ============================================================
>>"%LOG%" echo DONE
ping -n 5 127.0.0.1 >nul
exit /b 0

:dl_failed
echo [错误] 下载 DSH 安装包失败（网络问题）。
echo        请手动装 DeepSeek Harness 桌面版后再双击本文件。
>>"%LOG%" echo ERR download failed
goto :fail_holder
:dsh_install_failed
echo [错误] DSH 静默安装没成功。
echo        请手动装 DeepSeek Harness 桌面版后再双击本文件。
>>"%LOG%" echo ERR dsh install failed
goto :fail_holder

:fail
echo [错误] 部署失败，setup.ps1 返回 %RC%。
echo        把 %LOG% 和上面的输出发回即可定位。
:fail_holder
echo.
pause
exit /b 1