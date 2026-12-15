@echo off
setlocal
rem An inherited PowerShell 7 module path would break Windows PowerShell.
set "PSModulePath="
powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0tracker_urls.ps1" %*
