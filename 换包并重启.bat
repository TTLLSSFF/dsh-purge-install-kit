@echo off
chcp 936 >nul
cd /d "%~dp0"
title dsh-purge 换包并重启（DSH 更新后用）
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\swap-asar.ps1" %*
echo.
pause
