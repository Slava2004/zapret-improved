$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC x64 required' }
$vc = Get-ChildItem "$vs\VC\Tools\MSVC" -Directory | Sort-Object Name -Descending | Select-Object -First 1
$bin = Join-Path $vc.FullName 'bin\Hostx64\x64'
$sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Include\10.0.26100.0'
if (!(Test-Path "$sdk\shared\fwptypes.h")) { throw 'Windows SDK 26100 required' }
$work = Join-Path $env:TEMP ('zi-wdk-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
Push-Location $work
try {
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest 'https://api.nuget.org/v3-flatcontainer/microsoft.windows.wdk.x64/10.0.26100.6584/microsoft.windows.wdk.x64.10.0.26100.6584.nupkg' -OutFile wdk.zip -UseBasicParsing
    if ((Get-FileHash wdk.zip).Hash -ne 'C393D03DFB640B5C92F546B32F6770EF68CD3AAF691956E7D66D8E2C28A1B55E') { throw 'WDK hash differs' }
    tar.exe -xf wdk.zip c/Include c/Lib/10.0.26100.0/km/x64
    if ($LASTEXITCODE) { throw 'WDK extraction failed' }
    $km = "$work\c\Include\10.0.26100.0\km"
    $env:INCLUDE = "$km;$km\crt;$sdk\shared;$($vc.FullName)\include;$sdk\ucrt"
    & "$bin\cl.exe" /nologo /c /TC /std:c17 /kernel /O2 /W3 /GS /D_AMD64_ /DAMD64 /DNDIS630=1 /DNDIS_SUPPORT_NDIS6=1 /D_WIN32_WINNT=0x0A00 /DNTDDI_VERSION=0x0A000008 /Zp8 "$root\inspect.c" "$root\host.c"
    if ($LASTEXITCODE) { throw 'WFP compilation failed' }
    & "$bin\lib.exe" /nologo /out:ZiInspect.lib inspect.obj
    if ($LASTEXITCODE) { throw 'WFP library failed' }
    $libs = "$work\c\Lib\10.0.26100.0\km\x64"
    & "$bin\link.exe" /nologo /driver /subsystem:native /machine:x64 /nodefaultlib /entry:GsDriverEntry /dynamicbase /nxcompat /out:ZiLab.sys host.obj ZiInspect.lib "$libs\ntoskrnl.lib" "$libs\fwpkclnt.lib" "$libs\bufferoverflowfastfailk.lib" "$libs\hal.lib"
    if ($LASTEXITCODE) { throw 'Driver link failed' }
    Write-Host 'WDK inspection library compiled. Unsigned test driver linked, not installed.'
} finally { Pop-Location }
