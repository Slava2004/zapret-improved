# Установка приложения: собирает «Улучшенный запрет.exe» (окно, значок у часов и сторож — исходники в improved\app)
# встроенным в Windows компилятором
# и создаёт ярлыки на рабочем столе и в меню «Пуск».
# Ключ -Silent — для установщика: без вопросов и пауз, приложение не открывается (его откроет установщик).
# Ключ -Update — для самообновления (improved\app-update.ps1, может работать от имени системы): только собрать
# новый .exe и донастроить установку. Ярлыки, запуск окна и значок у часов уже настроены и не трогаются,
# открытое окно не закрывается — оно само перезапустится, увидев новый .exe.
param([switch]$Silent, [switch]$Update)
if ($Update) { $Silent = $true }
. (Join-Path $PSScriptRoot 'common.ps1')

try { $Host.UI.RawUI.WindowTitle = 'Установка: Улучшенный запрет' } catch {}
function Say([string]$t, [string]$c = 'Gray') { Write-Host ('  ' + $t) -ForegroundColor $c }

# запущено прямо из архива (папка во временных файлах Windows) — сначала нужно распаковать
if (-not $Silent -and ($env:TEMP -and $RealRoot -like ($env:TEMP.TrimEnd('\') + '\*')) -or $RealRoot -match '\\(Temp1_[^\\]*|7zO[^\\]*|Rar\$[^\\]*)(\\|$)') {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(
        "Сначала распакуйте архив.`n`nПравый клик по архиву → «Извлечь всё» → «Извлечь». Затем откройте распакованную папку и запустите «УСТАНОВИТЬ ПРИЛОЖЕНИЕ».",
        'Улучшенный запрет', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    exit
}

# компьютер на ARM или 32-битная Windows: обход здесь работать не может — говорим сразу, а не после установки
$unsup = Get-UnsupportedReason
if ($unsup) {
    if ($Silent) { Write-Log ('Установка: ' + $unsup); exit 2 }
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(($unsup + "`n`nУстановка отменена."), 'Улучшенный запрет',
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
    exit
}

if (-not (Test-Admin)) {
    if ($Update) { exit 1 }
    Write-Host ''
    Say 'Сейчас Windows спросит разрешение — нажмите «Да».' 'Cyan'
    Say 'Программе нужно поставить сетевой фильтр, без него обход не работает.'
    try {
        $a = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
        if ($Silent) { $a += ' -Silent' }
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $a -ErrorAction Stop
    } catch {
        Write-Host ''
        Say 'Без разрешения установить не получится. Запустите установщик ещё раз и нажмите «Да».' 'Yellow'
        Write-Host ''
        if (-not $Silent) { [void](Read-Host '  Нажмите Enter, чтобы закрыть') }
    }
    exit
}

Write-Host ''
Say 'УСТАНОВКА ПРИЛОЖЕНИЯ «УЛУЧШЕННЫЙ ЗАПРЕТ»' 'Cyan'
Say ('Папка: {0}' -f $RealRoot) 'DarkGray'
Write-Host ''

# снять пометку «скачано из интернета», если она есть
Get-ChildItem -LiteralPath $RealRoot -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue

[void](Initialize-Junction)
Initialize-UserLists

$appExe = Join-Path $RealRoot 'Улучшенный запрет.exe'
$ico    = Join-Path $PSScriptRoot 'app.ico'
$built  = $false
$wasOpen = $false
$failed = $false   # были ли ошибки — тогда окно не закрывается само

# 1. Сборка .exe
Say '1. Собираю «Улучшенный запрет.exe»...'
$csc = $null
foreach ($fw in 'Framework64', 'Framework') {
    $p = Join-Path $env:WINDIR "Microsoft.NET\$fw\v4.0.30319\csc.exe"
    if (Test-Path -LiteralPath $p) { $csc = $p; break }
}
if (-not $csc) {
    Say '   Компилятор .NET Framework 4 не найден — сделаю ярлык без .exe (работать будет так же).' 'Yellow'
} else {
    $tmp = Join-Path $env:TEMP 'zapret-improved-build'
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $tmp | Out-Null
    foreach ($f in 'app.manifest', 'app.ico') { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination $tmp }
    $sources = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'app') -Filter '*.cs' | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $tmp
        Join-Path $tmp $_.Name
    })
    $out = Join-Path $tmp 'ZapretImproved.exe'
    $log = & $csc /nologo /codepage:65001 /target:winexe /platform:anycpu /optimize+ `
        "/out:$out" "/win32icon:$(Join-Path $tmp 'app.ico')" "/win32manifest:$(Join-Path $tmp 'app.manifest')" `
        /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Web.Extensions.dll /r:System.ServiceProcess.dll `
        $sources 2>&1
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $out)) {
        # открытое окно держит старый .exe — закрываем его (потом откроем снова)
        if (-not $Update) {
            $wasOpen = (Stop-AppWindow) -gt 0
            if ($wasOpen) { Start-Sleep -Milliseconds 700 }
        }
        # старые копии от прошлых обновлений (если ещё работают — удалятся в следующий раз)
        Get-ChildItem -LiteralPath $RealRoot -Filter 'Улучшенный запрет.exe*.old' -Force -ErrorAction SilentlyContinue |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
        try {
            try { Copy-Item -LiteralPath $out -Destination $appExe -Force -ErrorAction Stop }
            catch {
                # .exe прямо сейчас работает (окно или сторож) — запущенный файл можно переименовать, но не перезаписать
                $old = $appExe + '.old'
                if (Test-Path -LiteralPath $old) { $old = '{0}.{1}.old' -f $appExe, (Get-Date -Format 'yyyyMMddHHmmss') }
                Move-Item -LiteralPath $appExe -Destination $old -Force -ErrorAction Stop
                Copy-Item -LiteralPath $out -Destination $appExe -Force -ErrorAction Stop
            }
            $built = $true
            Say '   Готово.' 'Green'
        } catch {
            Say ('   Не удалось положить .exe в папку: {0}' -f $_.Exception.Message) 'Red'
            $failed = $true
        }
    } else {
        Say '   Сборка не удалась, сделаю ярлык без .exe (работать будет так же). Сообщение компилятора:' 'Yellow'
        $log | ForEach-Object { Say ('   ' + $_) 'DarkGray' }
        Write-Log ('Установка: .exe не собрался — ' + (($log | Select-Object -First 3) -join ' | '))
        if ($Update) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; exit 3 }
    }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
if (-not $built -and (Test-Path -LiteralPath $appExe)) { $built = $true }  # остался от прошлой установки

if ($Update) {
    if (-not $built) { exit 3 }
    try { Repair-Install } catch { Write-Log ('Обновление программы: донастройка не удалась — ' + $_.Exception.Message) }
    Write-Log 'Обновление программы: новый .exe собран'
    exit 0
}

# 2. Ярлыки
Say '2. Создаю ярлыки...'
$shell = New-Object -ComObject WScript.Shell
$places = @(
    @{ Dir = [Environment]::GetFolderPath('Desktop');  Name = 'рабочий стол' },
    @{ Dir = [Environment]::GetFolderPath('Programs'); Name = 'меню «Пуск»' }
)
foreach ($pl in $places) {
    try {
        $lnkPath = Join-Path $pl.Dir 'Улучшенный запрет.lnk'
        $lnk = $shell.CreateShortcut($lnkPath)
        if ($built) {
            $lnk.TargetPath = $appExe
            $lnk.Arguments = ''
            $lnk.IconLocation = "$appExe,0"
        } else {
            $lnk.TargetPath = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $lnk.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{0}"' -f (Join-Path $PSScriptRoot 'app.ps1')
            $lnk.IconLocation = "$ico,0"
            $lnk.WindowStyle = 7
        }
        $lnk.WorkingDirectory = $RealRoot
        $lnk.Description = 'Обход блокировок YouTube, Discord и Telegram'
        $lnk.Save()
        Say ('   {0}: готово' -f $pl.Name) 'Green'
    } catch {
        Say ('   {0}: не получилось ({1})' -f $pl.Name, $_.Exception.Message) 'Red'
        $failed = $true
    }
}

# 3. Запуск без вопроса «Разрешить?»: задача Планировщика с наивысшими правами, её запускает .exe
if ($built) {
    Say '3. Настраиваю запуск без лишних вопросов Windows...'
    try {
        if (Register-LaunchTask) { Say '   Готово.' 'Green' }
    } catch {
        Say ('   Не получилось ({0}). Windows будет спрашивать разрешение при каждом запуске — это не страшно.' -f $_.Exception.Message) 'Yellow'
    }
}

# 4. Если значок у часов уже включён — перенастроить на новый .exe
if (Test-TrayAutostart) { try { Register-TrayAutostart } catch {} }

# 4а. Защита от подмены файлов и донастройка того, что ставили прежние версии
#     (сторож после сна и смены сети, автоперезапуск службы)
Say '4. Закрываю папку программы от изменения без прав администратора...'
try {
    Repair-Install
    if (Test-AppFolderProtected) { Say '   Готово. Менять файлы в папке теперь можно только с разрешения администратора.' 'Green' }
    elseif (-not (Test-AppFolderDedicated)) { Say '   Пропущено: в этой папке лежат и другие файлы. Лучше положить программу в отдельную папку.' 'Yellow' }
    else { Say '   Не получилось — подробности в журнале. Программа будет работать и так.' 'Yellow' }
} catch { Say ('   Не получилось: {0}' -f $_.Exception.Message) 'Yellow' }

# 5. Обновление поверх прежней установки: установщик останавливал обход, чтобы заменить файлы, — включаем снова
if ($Silent) {
    $s = Get-Settings
    if ($s.wantedOn -and $s.strategy -and -not $s.pauseReason -and -not (Get-ZapretState).ServiceRunning) {
        try { [void](Install-ZapretService $s.strategy ([bool]$s.telegram)) } catch {}
    }
    if ($s.tgProxy -and -not (Test-TgRunning)) { try { [void](Start-TgProxy) } catch {} }
}

Write-Log ('Установка приложения: exe={0}' -f $built)
if ($Silent) {
    # окно было открыто до обновления — возвращаем значок у часов
    if ($wasOpen -and $built) { try { Start-Process -FilePath $appExe -ArgumentList '/tray' -WorkingDirectory $RealRoot } catch {} }
    if ($failed) { exit 1 } else { exit 0 }
}
Write-Host ''
Say 'Готово! Открываю «Улучшенный запрет». Потом его можно запускать с рабочего стола или из меню «Пуск».' 'Green'
Write-Host ''
try {
    if ($built) { Start-Process -FilePath $appExe -WorkingDirectory $RealRoot }
    else { Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{0}"' -f (Join-Path $PSScriptRoot 'app.ps1')) }
} catch {
    Say ('Не удалось открыть приложение: {0}. Откройте его ярлыком с рабочего стола.' -f $_.Exception.Message) 'Red'
    $failed = $true
}
if ($failed) {
    Write-Host ''
    [void](Read-Host '  Нажмите Enter, чтобы закрыть')
} else {
    Start-Sleep -Seconds 3
}
