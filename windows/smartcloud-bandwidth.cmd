@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-Bandwidth.ps1" %*
exit /b %ERRORLEVEL%
