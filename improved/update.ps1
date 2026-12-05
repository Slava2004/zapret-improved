# Обновление оригинальной сборки zapret-discord-youtube (Flowseal) до последней версии.
# Перед этим обновляется и сама программа (improved\app-update.ps1), если задан источник её обновлений.
# Наши файлы (improved\, tgproxy\, ваши списки *-user.txt, Telegram-списки) не трогаются.
# Перед обновлением делается резервная копия; если после обновления сайты открываются хуже — откат.
param(
    [switch]$CheckOnly,         # только узнать, есть ли новая версия
    [switch]$Quiet,             # без вывода (для фоновой задачи)
    [string]$ProgressFile = ''  # куда писать ход работы (для окна приложения)
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Say([string]$text) {
    if ($ProgressFile) { try { Add-Content -LiteralPath $ProgressFile -Value $text -Encoding UTF8 } catch {} }
    elseif (-not $Quiet) { Write-Host ('  ' + $text) }
}

# Сначала сама программа: новая версия может чинить и это обновление. Отдельным процессом —
# app-update.ps1 заменяет файлы, в том числе этот скрипт и common.ps1.
if (-not $CheckOnly -and (Get-AppUpdateSource)) {
    $appBefore = Get-AppVersion
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'app-update.ps1'))
    if ($Quiet) { $a += '-Quiet' }
    if ($ProgressFile) { $a += @('-ProgressFile', $ProgressFile) }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $ps @a | Out-Host
    if ($LASTEXITCODE -eq 0 -and (Get-AppVersion) -ne $appBefore) {
        Say 'Программа обновлена — продолжаю уже её новым средством обновления...'
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'update.ps1'))
        if ($Quiet) { $a += '-Quiet' }
        if ($ProgressFile) { $a += @('-ProgressFile', $ProgressFile) }
        & $ps @a | Out-Host
        exit $LASTEXITCODE
    }
}

$s = Get-Settings
$prevStrategy = $s.strategy
$local = Get-ZapretVersion
$remote = Get-RemoteZapretVersion
$s.lastUpdateCheck = (Get-Date).ToString('o')
if ($remote) { $s.latestKnown = $remote }
Save-Settings $s

# Свежий список адресов между версиями (раз в сутки; при ручной проверке — сразу).
# Если список, по которому сейчас работает обход, изменился, — перезапускаем обход.
function Update-ListsIfDue([switch]$Force) {
    $x = Get-Settings
    if (-not $Force -and $x.lastListsUpdate) {
        try { if (((Get-Date) - [datetime]::Parse($x.lastListsUpdate, $null, [Globalization.DateTimeStyles]::RoundtripKind)).TotalHours -lt 20) { return } } catch {}
    }
    $changed = $false
    try { $changed = Update-IpsetList { param($t) Say $t } } catch { Write-Log ('Список адресов: ошибка — ' + $_.Exception.Message) }
    $x = Get-Settings
    $x.lastListsUpdate = (Get-Date).ToString('o')
    Save-Settings $x
    if ($changed -and $x.wantedOn -and $x.strategy -and (Get-ZapretState).ServiceRunning -and -not (Test-AutopickRunning)) {
        Say 'Перезапускаю обход с новым списком...'
        [void](Install-ZapretService $x.strategy ([bool]$x.telegram))
    }
}

if (-not $remote) {
    Say 'Не удалось узнать последнюю версию (GitHub недоступен). Попробуйте позже.'
    exit 4
}
$newer = (Compare-ZapretVersion $remote $local) -gt 0
if (-not $newer) {
    Say ('У вас последняя версия запрета: {0}.' -f $local)
    if (-not $CheckOnly) { Update-ListsIfDue -Force:(-not $Quiet) }
    exit 0
}
Say ('Доступна новая версия запрета: {0} (у вас {1}).' -f $remote, $local)
if ($CheckOnly) { exit 10 }

if (-not (Test-Admin)) { Say 'Нужны права администратора.'; exit 1 }
$upLock = Enter-AutopickLock
if (-not $upLock) { Say 'Сейчас идёт автоподбор — обновлю в другой раз.'; exit 3 }

$work = Join-Path $env:TEMP 'zapret-improved-update'
$backup = Join-Path $RealRoot ('backup\' + $local)
$applied = $false
$result = 1
try {
    # 1. скачать и распаковать
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $work | Out-Null
    $zip = Join-Path $work 'z.zip'
    Say 'Скачиваю новую версию с GitHub...'
    # контрольная сумма берётся у GitHub: подменённый по дороге архив не будет установлен
    $asset = Get-GithubAsset 'Flowseal/zapret-discord-youtube' $remote ('zapret-discord-youtube-{0}.zip' -f $remote)
    $s = Get-Settings; $s.zapretReleaseNotes = [string]$asset.Notes; Save-Settings $s
    Save-VerifiedDownload $asset $zip 300
    Say 'Архив совпадает с оригиналом на GitHub (SHA-256).'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $x = Join-Path $work 'x'
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $x)
    $pkg = Find-ZapretPackage $x
    if (-not $pkg) { throw 'в архиве нет bin\winws.exe или bin\winws2.exe — архив не похож на сборку zapret' }
    $src = $pkg.Root
    $newBats = @(Get-ChildItem -LiteralPath $src -Filter 'general*.bat')
    if ($newBats.Count -lt 3 -or -not (Test-Path -LiteralPath (Join-Path $src 'service.bat'))) { throw 'в архиве не хватает файлов стратегий' }
    if ($pkg.Engine -eq 'winws2.exe' -and -not (Test-Path -LiteralPath (Join-Path $src 'lua\zapret-lib.lua'))) { throw 'в архиве не хватает файлов lua для winws2' }
    $fs = [IO.File]::OpenRead((Join-Path $src ('bin\' + $pkg.Engine)))
    try { $mz = ($fs.ReadByte() -eq 0x4D) -and ($fs.ReadByte() -eq 0x5A) } finally { $fs.Dispose() }
    if (-not $mz) { throw ($pkg.Engine + ' в архиве повреждён') }
    Say ('Архив проверен: {0} стратегий.' -f $newBats.Count)

    # 2. как работает сейчас (для сравнения после обновления)
    $keyTargets = @(Get-Targets @('YouTube', 'Discord'))
    $before = -1
    if ($s.wantedOn -and (Get-ZapretState).ServiceRunning) {
        Say 'Проверяю, как сайты открываются сейчас...'
        $before = @(Test-Targets $keyTargets | Where-Object { $_.Ok }).Count
        Say ('Сейчас открывается {0} из {1}.' -f $before, $keyTargets.Count)
    }

    # 3. резервная копия текущей версии (храним одну, последнюю)
    Say ('Делаю резервную копию версии {0}...' -f $local)
    $bkRoot = Join-Path $RealRoot 'backup'
    Remove-Item -LiteralPath $bkRoot -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    foreach ($d in 'bin', 'lists', 'utils', 'lua') {
        $p = Join-Path $RealRoot $d
        if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $backup -Recurse -Force }
    }
    Get-ChildItem -LiteralPath $RealRoot -Filter '*.bat' | Where-Object { $_.Name -like 'general*' -or $_.Name -eq 'service.bat' } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $backup -Force }

    # 4. замена файлов
    Say 'Останавливаю обход и ставлю новые файлы...'
    Stop-Zapret -Full
    Start-Sleep -Seconds 1
    $applied = $true
    Get-ChildItem -LiteralPath $RealRoot -Filter 'general*.bat' | Remove-Item -Force
    foreach ($f in $newBats) { Copy-Item -LiteralPath $f.FullName -Destination $RealRoot -Force }
    Copy-Item -LiteralPath (Join-Path $src 'service.bat') -Destination $RealRoot -Force
    Repair-BinFolder
    New-Item -ItemType Directory -Path (Join-Path $RealRoot 'bin') -Force | Out-Null
    Copy-Item -Path (Join-Path $src 'bin\*') -Destination (Join-Path $RealRoot 'bin') -Recurse -Force
    if ($pkg.Engine -eq 'winws2.exe') {
        $lua = Join-Path $RealRoot 'lua'
        Remove-Item -LiteralPath $lua -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Path $lua -Force | Out-Null
        Copy-Item -Path (Join-Path $src 'lua\*') -Destination $lua -Recurse -Force
    }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $src 'lists') -File)) {
        $dst = Join-Path (Join-Path $RealRoot 'lists') $f.Name
        if ($f.Name -eq 'ipset-all.txt' -and (Test-Path -LiteralPath $dst)) { continue }  # режим IPSet — ваша настройка
        Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
    }
    if (Test-Path -LiteralPath (Join-Path $src 'utils')) {
        New-Item -ItemType Directory -Path (Join-Path $RealRoot 'utils') -Force | Out-Null
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $src 'utils') -File)) {
            $dst = Join-Path (Join-Path $RealRoot 'utils') $f.Name
            if ($f.Name -like 'check_updates*') { continue }
            Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
        }
    }
    Get-ChildItem -LiteralPath $RealRoot -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
    Initialize-UserLists
    Say ('Файлы версии {0} установлены.' -f $remote)
    Write-Log ('Обновление запрета: {0} → {1}' -f $local, $remote)

    # 5. снова включаем
    $s = Get-Settings
    if ($s.wantedOn -and -not $s.pauseReason) {
        $stratOk = Test-StrategyExists $s.strategy
        if ($stratOk) {
            Say ('Включаю обход ({0})...' -f (Get-StrategyTitle $s.strategy))
            [void](Install-ZapretService $s.strategy ([bool]$s.telegram))
        }
        $after = @(Test-Targets $keyTargets | Where-Object { $_.Ok }).Count
        if (-not $stratOk -or ($before -ge 0 -and ($before - $after) -ge 2)) {
            if (-not $stratOk) { Say 'Вашей стратегии в новой версии нет — подбираю заново.' }
            else { Say ('После обновления заметно хуже ({0} из {1}) — подбираю стратегию заново.' -f $after, $keyTargets.Count) }
            # блокировка остаётся у нас: подбор запускается в этом же процессе и пройдёт под ней
            & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -Quiet:$Quiet -ProgressFile $ProgressFile | Out-Null
            $s = Get-Settings
            $after = @(Test-Targets $keyTargets | Where-Object { $_.Ok }).Count
        }
        if ($before -ge 0 -and ($before - $after) -ge 2) { throw ('после обновления стало заметно хуже: {0} из {1} вместо {2}' -f $after, $keyTargets.Count, $before) }
        if ($before -ge 0 -and $after -eq ($before - 1)) { Say 'Один сайт не ответил один раз — это может быть случайный сбой, поэтому новую версию не откатываю. Сторож проверит её позже.' }
        Say ('Готово: открывается {0} из {1}.' -f $after, $keyTargets.Count)
    }
    $result = 0
    Say ('Запрет обновлён до версии {0}.' -f $remote)
}
catch {
    Say ('Ошибка обновления: {0}' -f $_.Exception.Message)
    Write-Log ('Ошибка обновления запрета: {0}' -f $_.Exception.Message)
    if ($applied -and (Test-Path -LiteralPath $backup)) {
        Say ('Возвращаю прежнюю версию {0}...' -f $local)
        try {
            Stop-Zapret -Full
            Start-Sleep -Seconds 1
            Get-ChildItem -LiteralPath $RealRoot -Filter 'general*.bat' | Remove-Item -Force
            Copy-Item -Path (Join-Path $backup '*') -Destination $RealRoot -Recurse -Force
            $s = Get-Settings
            # возвращаем ту стратегию, что работала до обновления
            if (Test-StrategyExists $prevStrategy) { $s.strategy = $prevStrategy }
            if ($s.wantedOn -and $s.strategy -and -not $s.pauseReason) { [void](Install-ZapretService $s.strategy ([bool]$s.telegram)) }
            Save-Settings $s
            Say 'Прежняя версия возвращена.'
            Write-Log ('Обновление отменено, возвращена версия {0}' -f $local)
        } catch {
            Say ('Не удалось вернуть прежнюю версию: {0}. Резервная копия лежит в папке backup.' -f $_.Exception.Message)
        }
    }
    $result = 2
}
finally {
    Exit-NamedLock $upLock
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
exit $result
