@echo off
rem Builds the Windows installer with Inno Setup 6 (https://jrsoftware.org/isdl.php)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1"
pause
