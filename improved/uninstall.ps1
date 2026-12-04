# Удаление «Улучшенного запрета» из системы: обход, сетевой фильтр, задачи Планировщика, прокси Telegram,
# защищённый DNS (возвращаются прежние настройки), ярлыки. Сами файлы программы не удаляются
# (это делает программа удаления из «Приложений Windows» или можно просто удалить папку).
# Ключ -Silent — для программы удаления: без вопросов и пауз.
param([switch]$Silent)
. (Join-Path $PSScriptRoot 'common.ps1')

function Say([string]$t, [string]$c = 'Gray') { if (-not $Silent) { Write-Host ('  ' + $t) -ForegroundColor $c } }

if (-not (Test-Admin)) {
    $a = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    if ($Silent) { $a += ' -Silent' }
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $a -ErrorAction Stop } catch {}
    exit
}

if (-not $Silent) {
    try { $Host.UI.RawUI.WindowTitle = 'Удаление: Улучшенный запрет' } catch {}
    Write-Host ''
    Say 'УДАЛЕНИЕ «УЛУЧШЕННОГО ЗАПРЕТА» ИЗ СИСТЕМЫ' 'Cyan'
    Say 'Обход выключится, задачи и ярлыки удалятся, настройки DNS вернутся прежние.'
    Write-Host ''
    $ans = Read-Host '  Продолжить? (д/н)'
    if ($ans -notmatch '^\s*[дДyY]') { exit }
    Write-Host ''
}

$s = Get-Settings

# 1. Закрыть окно приложения и фоновые операции
Say '1. Закрываю приложение...'
try {
    $me = $PID
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $me -and $_.CommandLine -and
                       ($_.CommandLine.Contains($ImprovedDir) -or $_.CommandLine.Contains('\zapret-improved\improved\')) } |
        ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop } catch {} }
} catch {}
try { [void](Stop-AppWindow -All) } catch {}

# 2. Обход и сетевой фильтр
Say '2. Выключаю обход и сетевой фильтр...'
try { Stop-Zapret -Full } catch {}

# 3. Задачи Планировщика
Say '3. Удаляю задачи Планировщика...'
try { Unregister-Watchdog } catch {}
try { Unregister-AutoUpdate } catch {}
try { Unregister-TrayAutostart } catch {}
try { Unregister-LaunchTask } catch {}
try { Remove-DefenderExclusion } catch {}

# 4. Прокси для Telegram
Say '4. Выключаю прокси для Telegram...'
try { Stop-TgProxy } catch {}
try { Set-TgAutostart $false } catch {}

# 5. DNS
if ($s.dnsSecure) {
    Say '5. Возвращаю прежние настройки DNS...'
    try { Disable-SecureDns } catch {}
}

# 6. Ярлыки
Say '6. Удаляю ярлыки...'
foreach ($d in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'),
                 [Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('CommonPrograms'))) {
    if (-not $d) { continue }
    $l = Join-Path $d 'Улучшенный запрет.lnk'
    if (Test-Path -LiteralPath $l) { Remove-Item -LiteralPath $l -Force -ErrorAction SilentlyContinue }
}

# 7. Ссылка C:\zapret-improved (удаляется только ссылка, не файлы)
try {
    if (Test-Path -LiteralPath $JunctionPath) {
        $item = Get-Item -LiteralPath $JunctionPath -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { cmd.exe /c rmdir $JunctionPath 2>&1 | Out-Null }
    }
} catch {}

# 8. Вернуть обычные права на папку, чтобы её можно было просто удалить
try { Unprotect-AppFolder } catch {}

try { Write-Log 'Программа удалена из системы (служба, задачи, ярлыки)' } catch {}
Say ''
Say 'Готово. Файлы программы остались в папке — её можно просто удалить.' 'Green'
if ($s.tgLinked) {
    Say ''
    Say 'Не забудьте в Telegram: Настройки → Продвинутые → Тип соединения → «Без прокси».' 'Yellow'
}
if (-not $Silent) {
    Write-Host ''
    [void](Read-Host '  Нажмите Enter, чтобы закрыть')
}
