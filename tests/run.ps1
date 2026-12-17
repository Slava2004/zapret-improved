$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$build = Join-Path ([IO.Path]::GetTempPath()) ('zapret-tests-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($build)
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$refs = @('/r:System.Windows.Forms.dll','/r:System.Drawing.dll','/r:System.Web.Extensions.dll','/r:System.ServiceProcess.dll')
$sources = @(Get-ChildItem improved/app/*.cs | ForEach-Object { $_.FullName })
& $csc /nologo /codepage:65001 /target:winexe /optimize+ "/out:$build\App.exe" /win32icon:improved/app.ico /win32manifest:improved/app.manifest $refs $sources
if ($LASTEXITCODE) { throw 'Application build failed' }
& $csc /nologo /codepage:65001 /target:winexe /optimize+ "/out:$build\Setup.exe" /win32icon:improved/app.ico /win32manifest:installer/online/manifest.xml /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll installer\online\Setup.cs
if ($LASTEXITCODE) { throw 'Installer build failed' }
& $csc /nologo /codepage:65001 /main:Checks "/out:$build\Checks.exe" $refs $sources tests\Checks.cs tests\DashboardChecks.cs tests\GameChecks.cs
if ($LASTEXITCODE) { throw 'Checks build failed' }
& "$build\Checks.exe"
if ($LASTEXITCODE) { throw 'Checks failed' }
foreach ($scriptFile in Get-ChildItem improved,installer,tests -Recurse -Filter *.ps1) {
    $errs = $null
    [void][Management.Automation.Language.Parser]::ParseFile($scriptFile.FullName,[ref]$null,[ref]$errs)
    if ($errs) { throw ($errs | Out-String) }
}
$version = (Get-Content improved/version.txt -Raw).Trim()
if ([Reflection.AssemblyName]::GetAssemblyName("$build\App.exe").Version.ToString(3) -ne $version) { throw 'Version mismatch' }
Write-Host "Built $version at $build"
. "$PSScriptRoot\snapshots.ps1"
