# Сборка установщика «Улучшенный запрет - установка.exe» программой Inno Setup 6.
# Запуск: build-installer.bat в этой папке. Готовый установщик появится здесь же, в папке Output.
$ErrorActionPreference = 'Stop'
function Say([string]$t, [string]$c = 'Gray') { Write-Host ('  ' + $t) -ForegroundColor $c }

$iss = Join-Path $PSScriptRoot 'zapret-improved.iss'
$iscc = $null
foreach ($p in @(
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'))) {
    if ($p -and (Test-Path -LiteralPath $p)) { $iscc = $p; break }
}
if (-not $iscc) {
    $c = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($c) { $iscc = $c.Source }
}
Write-Host ''
if (-not $iscc) {
    Say 'Не найдена программа Inno Setup 6 — она нужна, чтобы собрать установщик.' 'Yellow'
    Say 'Установите её одним из способов и запустите build-installer.bat ещё раз:'
    Say '  1) в командной строке: winget install JRSoftware.InnoSetup'
    Say '  2) или скачайте с https://jrsoftware.org/isdl.php (кнопка «innosetup-6...exe»)'
    try { Start-Process 'https://jrsoftware.org/isdl.php' } catch {}
    exit 1
}

# версия установщика = версия программы (improved\version.txt)
$ver = '2.0'
try {
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'improved\common.ps1')
    $ver = Get-AppVersion
} catch {}

Say ('Собираю установщик (версия {0})...' -f $ver) 'Cyan'
& $iscc /Qp "/DAppVer=$ver" $iss
if ($LASTEXITCODE -ne 0) { Say 'Сборка не удалась — сообщение Inno Setup выше.' 'Red'; exit 1 }
$out = Join-Path $PSScriptRoot 'Output'
Say ('Готово: {0}' -f (Join-Path $out 'Улучшенный запрет - установка.exe')) 'Green'
Say 'Этот файл и отправляйте другу: больше ничего не нужно.'
try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $out) } catch {}
