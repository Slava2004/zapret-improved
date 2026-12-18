param([switch]$HostedMarker, [switch]$IPv4Only, [string]$NativeLab)
if ($HostedMarker -and $IPv4Only) { throw 'Hosted marker requires both IP families' }
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$lab = Join-Path ([IO.Path]::GetTempPath()) ('wfp-lab-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $lab | Out-Null
$options = @()
if ($NativeLab) { $options += @("--native",(Resolve-Path -LiteralPath $NativeLab).Path) }
if ($IPv4Only) { $options += "--ipv4-only" }
if ($HostedMarker) {
    if ($NativeLab) { throw "Run hosted marker and native lab separately" }
    $options += "--marker"
}
Push-Location $lab
try {
    $cs = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    New-Item -ItemType Directory -Path A,B | Out-Null
    & $cs /nologo /out:A\Game.exe "$root\Fixture.cs"
    if ($LASTEXITCODE) { throw 'Fixture build failed' }
    Copy-Item A\Game.exe B/Game.exe
    & $cs /nologo /out:Layers.exe "$root\Layers.cs"
    if ($LASTEXITCODE) { throw 'Layers build failed' }
    $layers = Get-Content "$root\layers.txt" | Where-Object { !$IPv4Only -or $_ -match '_V4=' }
    & ./Layers.exe @layers
    if ($LASTEXITCODE) { Write-Warning 'Layer inspection unavailable' }
    & $cs /nologo /out:Lab.exe "$root\Lab.cs" "$root\WfpIdentity.cs" "$root\LoopbackMarker.cs"
    if ($LASTEXITCODE) { throw 'Lab build failed' }
    & ./Lab.exe @options
    if ($LASTEXITCODE) { throw "Loopback test incomplete or failed ($LASTEXITCODE)" }
} finally { Pop-Location }
