# Package a clean checkout after the offline checks have passed.
param([Parameter(Mandatory=$true)][string]$BuildDirectory)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'improved\common.ps1')
if ((Get-AppVersion $root) -ne '3.2.0') { throw 'Unexpected app version' }
Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
$packagePath = Join-Path $BuildDirectory $AppUpdateAsset
$entries = @(Get-AppPackageFiles $root)
$archive = [IO.Compression.ZipFile]::Open($packagePath, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($rel in $entries) {
        $entryName = $rel.Replace('\','/')
        git -C $root ls-files --error-unmatch -- $entryName | Out-Null
        if ($LASTEXITCODE) { throw "Untracked file $entryName" }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $root $rel),$entryName)
    }
} finally { $archive.Dispose() }
$expanded = Join-Path $BuildDirectory 'expanded'
Expand-AppPackage $packagePath $expanded
foreach ($rel in $entries) {
    $sourceHash = (Get-FileHash -LiteralPath (Join-Path $root $rel)).Hash
    if ((Get-FileHash -LiteralPath (Join-Path $expanded $rel)).Hash -ne $sourceHash) { throw "Mismatch $rel" }
}
if ((Get-AppVersion $expanded) -ne '3.2.0') { throw 'Incorrect package' }
Copy-Item -LiteralPath (Join-Path $BuildDirectory 'Setup.exe') -Destination (Join-Path $BuildDirectory 'zapret-improved-setup.exe')
Write-Host "Verified $($entries.Count) files"
