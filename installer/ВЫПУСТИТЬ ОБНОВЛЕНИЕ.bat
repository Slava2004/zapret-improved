@echo off
rem Builds zapret-improved-update.zip and publishes it as a GitHub release (self-update for everyone)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0publish.ps1"
