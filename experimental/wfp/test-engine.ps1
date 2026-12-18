param([Parameter(Mandatory=$true)][string]$SourceRoot)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $SourceRoot).Path
$hashes = @{
    'conntrack.c' = '2E6318AECA1D38584EEEEEB8ACC9E049D588B78BC7160BF5699643C02D0D1B6F'
    'conntrack.h' = '487978007ED9B9FDFDA765EBE6DA6ED493043C1F60E0FEE165ACED1E7CAD7A4C'
    'darkmagic.h' = '57AFD5D48EA810B105CA7D47A71BABB3A9ACEE32BE8C30AAE072AB6284B388FB'
}
foreach ($n in $hashes.Keys) {
    if ((Get-FileHash -LiteralPath "$root\nfq2\$n").Hash -ne $hashes[$n]) {
        throw "Expected pristine v1.0.9 source with LF endings: $n"
    }
}
$work = Join-Path $env:TEMP ('zi-engine-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
Copy-Item -LiteralPath "$root\nfq2" -Destination "$work\nfq2" -Recurse
Copy-Item -LiteralPath "$PSScriptRoot\scope.h" -Destination "$work\nfq2"
foreach ($n in 'engine-test.c','callback-test.c','callback-fixture.h','inspect.c') {
    Copy-Item -LiteralPath "$PSScriptRoot\$n" -Destination $work
}
Push-Location $work
try {
    git -c core.autocrlf=false apply --unidiff-zero "$PSScriptRoot\engine.patch"
    if ($LASTEXITCODE) { throw 'Patch failed' }
    Set-Location nfq2
    $flags = @('-std=gnu99','-Os','-ffunction-sections','-fdata-sections','-Wno-address-of-packed-member','-I/usr/include/lua5.3','-Iwindows')
    & gcc.exe @flags -flto -fwhole-program -I. ../engine-test.c ../callback-test.c darkmagic.c -o ../engine-test.exe '-Wl,--gc-sections'
    if ($LASTEXITCODE) { throw 'Harness compilation failed' }
    & ../engine-test.exe
    if ($LASTEXITCODE) { throw 'Harness failed' }
    $sources = @(Get-ChildItem *.c -Name) + @(Get-ChildItem crypto/*.c -Name | ForEach-Object { "crypto/$_" })
    & gcc.exe @flags @sources windows/res/winws_res64.o -o ../engine-lab.exe -lz -Lwindows/windivert -lole32 -loleaut32 -liphlpapi -lntdll -lwindivert64 '-llua5.3' '-Wl,--gc-sections'
    if ($LASTEXITCODE) { throw 'Engine compilation failed' }
    Write-Host "Experimental build complete in $work. No engine service started."
} finally { Pop-Location }
