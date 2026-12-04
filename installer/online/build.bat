@echo off
rem Builds zapret-improved-setup.exe (online installer) with the C# compiler built into Windows
set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
"%CSC%" /nologo /codepage:65001 /target:winexe /optimize+ /out:"%~dp0zapret-improved-setup.exe" /win32icon:"%~dp0..\..\improved\app.ico" /win32manifest:"%~dp0manifest.xml" /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll "%~dp0Setup.cs"
pause
