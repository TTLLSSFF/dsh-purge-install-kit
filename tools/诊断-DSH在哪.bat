@echo off
chcp 936 >nul
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"
title DSH 安装位置诊断
set "FOUND="

echo ============================================================
echo   DSH 安装位置诊断（把整个黑窗口截图发回即可）
echo ============================================================
echo.
echo [1] 当前账户与路径
echo     USERNAME     = %USERNAME%
echo     USERPROFILE  = %USERPROFILE%
echo     LOCALAPPDATA = %LOCALAPPDATA%
echo.
echo [2] 安装包默认猜测的路径是否真实存在
if exist "%LOCALAPPDATA%\Programs\DeepSeek Harness\DeepSeek Harness.exe" echo     [OK]   "%LOCALAPPDATA%\Programs\DeepSeek Harness\DeepSeek Harness.exe"
if not exist "%LOCALAPPDATA%\Programs\DeepSeek Harness\DeepSeek Harness.exe" echo     [缺失] "%LOCALAPPDATA%\Programs\DeepSeek Harness\DeepSeek Harness.exe"
echo.
echo [3] 注册表卸载项（DIR= 就是真实安装目录）
powershell -NoProfile -ExecutionPolicy Bypass -Command "$r=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'); $n=0; foreach($p in $r){ foreach($k in (Get-ChildItem $p -ErrorAction SilentlyContinue)){ $v=Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue; if($v -and $v.DisplayName -match 'DeepSeek'){ $n++; '     NAME=' + $v.DisplayName + ' | VER=' + $v.DisplayVersion + ' | DIR=' + $v.InstallLocation } } }; if($n -eq 0){ '     (no DeepSeek uninstall entry)' }"
echo.
echo [4] 开始菜单 / 桌面快捷方式指向哪里
powershell -NoProfile -ExecutionPolicy Bypass -Command "$w=New-Object -ComObject WScript.Shell; $d=@([Environment]::GetFolderPath('Desktop'),[Environment]::GetFolderPath('CommonDesktopDirectory'),(Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),(Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs')); $n=0; foreach($x in $d){ if($x -and (Test-Path $x)){ foreach($f in (Get-ChildItem $x -Filter *.lnk -Recurse -ErrorAction SilentlyContinue)){ if($f.Name -match 'DeepSeek'){ $n++; '     ' + $f.Name + '  ->  ' + $w.CreateShortcut($f.FullName).TargetPath } } } }; if($n -eq 0){ '     (no DeepSeek shortcut)' }"
echo.
echo [5] 正在运行的 DSH 进程
tasklist /FI "IMAGENAME eq DeepSeek Harness.exe" /FO TABLE 2>nul
echo.
echo [6] 自动查找结果
if not exist "%~dp0find-dsh.ps1" goto :nofinder
set "OUTFILE=%TEMP%\dsh-found-%RANDOM%.txt"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0find-dsh.ps1" > "%OUTFILE%" 2>"%TEMP%\find-dsh.err"
if exist "%OUTFILE%" set /p FOUND=<"%OUTFILE%"
if exist "%OUTFILE%" del /q "%OUTFILE%" >nul 2>nul
goto :finderdone
:nofinder
echo     同目录缺少 find-dsh.ps1，跳过自动查找
:finderdone
if not defined FOUND goto :notfound
echo     [OK] 找到 DSH: "!FOUND!"
echo     下一步: "%~dp0一键安装-自动定位版.bat" "!FOUND!"
goto :tail
:notfound
echo     [未找到] 候选清单已写入 %TEMP%\find-dsh-tried.txt
:tail
echo.
echo [7] 现有磁盘
powershell -NoProfile -ExecutionPolicy Bypass -Command "(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Name + ':' }) -join '  '"
echo.
echo ============================================================
echo   诊断结束。请把本窗口内容截图发回。
echo ============================================================
pause
exit /b 0
