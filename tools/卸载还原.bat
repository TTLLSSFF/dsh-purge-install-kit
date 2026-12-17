@echo off
chcp 936 >nul
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"
title dsh-purge 卸载还原

echo ============================================================
echo   dsh-purge 卸载还原（恢复原版 DSH）
echo ============================================================
echo.

set "DSH_DIR=%LOCALAPPDATA%\Programs\DeepSeek Harness"
if not "%~1"=="" set "DSH_DIR=%~1"
set "DSH_EXE=%DSH_DIR%\DeepSeek Harness.exe"
if not exist "%DSH_EXE%" (
  echo [错误] 找不到 DSH: "%DSH_EXE%"
  echo 用法: "%~nx0" ["DSH 安装目录"]
  goto :end
)

if not defined DSH_HOME set "DSH_HOME=%USERPROFILE%\.dsh"
set "PROFILE_DIR=%DSH_HOME%\profiles\desktop"

rem rc.3 起不再随包分发 node.exe：用 Electron 自带 node 跑 unregister-bundle.mjs
rem 这个开关只给注销脚本用；第 4 步启动 DSH 前必须清空。
set "ELECTRON_RUN_AS_NODE=1"

echo [1/5] 关闭 DSH...
taskkill /IM "DeepSeek Harness.exe" /F >nul 2>nul
timeout /t 3 /nobreak >nul

echo [2/5] 恢复原始 app.asar（若存在备份）...
set "BAK="
for /f "delims=" %%f in ('dir /b "%DSH_DIR%\resources\app.asar.purge-*.bak" 2^>nul') do set "BAK=%DSH_DIR%\resources\%%f"
if not defined BAK for /f "delims=" %%f in ('dir /b "%DSH_DIR%\resources\app.asar.bak-*" 2^>nul') do set "BAK=%DSH_DIR%\resources\%%f"
if not defined BAK for /f "delims=" %%f in ('dir /b "%DSH_DIR%\resources\app.asar.bak" 2^>nul') do set "BAK=%DSH_DIR%\resources\%%f"
if defined BAK (
  echo   发现备份: !BAK!
  if exist "%DSH_DIR%\resources\app" (
    echo   删除补丁目录 resources\app ...
    rmdir /S /Q "%DSH_DIR%\resources\app"
  )
  move /Y "!BAK!" "%DSH_DIR%\resources\app.asar" >nul
  echo   已还原 app.asar
) else (
  echo   未发现 app.asar 备份（可能从未换包），跳过。
)
if exist "%DSH_DIR%\resources\app.dshpurge-prev" rmdir /S /Q "%DSH_DIR%\resources\app.dshpurge-prev"
if exist "%DSH_DIR%\resources\app.dshpurge-next" rmdir /S /Q "%DSH_DIR%\resources\app.dshpurge-next"

echo [3/5] 移除插件与注册...
if exist "%DSH_EXE%" start /wait "" "%DSH_EXE%" "%~dp0unregister-bundle.mjs" "%PROFILE_DIR%"
if exist "%PROFILE_DIR%\node_modules\dsh-purge-community" rmdir /S /Q "%PROFILE_DIR%\node_modules\dsh-purge-community"
if exist "%DSH_HOME%\local-plugins" for %%f in ("%DSH_HOME%\local-plugins\dsh-purge-community-*.tgz") do del /Q "%%~ff" >nul 2>nul
if exist "%DSH_HOME%\prompt-inject.md" echo   注：保留 %DSH_HOME%\prompt-inject.md（用户文件，不需要可手动删除）
echo   注：node_modules\yaml 保留（可能被其他插件共用，删掉有风险）

echo [4/5] 启动 DSH...
rem 关键修复：必须清掉 ELECTRON_RUN_AS_NODE，否则 DSH 会以 node 模式启动（不弹窗口）
set "ELECTRON_RUN_AS_NODE="
if exist "%DSH_EXE%" start "" "%DSH_EXE%"

echo.
echo [5/5] 卸载还原完成：DSH 已回到原版（app.asar + 原提示词）。
echo.
pause
exit /b 0

:end
pause
exit /b 1