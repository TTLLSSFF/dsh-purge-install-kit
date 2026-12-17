@echo off
chcp 936 >nul
cd /d "%~dp0"
title dsh-purge –∂‘ÿªπ‘≠
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\uninstall.ps1" -KitRoot "%~dp0"
exit /b %errorlevel%