@echo off
rem Removes the bypass service, scheduled tasks, Telegram proxy autostart and shortcuts; restores DNS.
rem Program files stay in this folder - delete it afterwards.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0improved\uninstall.ps1"
