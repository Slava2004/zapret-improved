# Обновление самой программы «Улучшенный запрет» (окно, сторож, подбор, скрипты) до последней версии.
# Новая версия берётся из релиза на GitHub, адрес которого записан в improved\update-source.txt.
# Скачанный архив сверяется с контрольной суммой SHA-256, которую считает GitHub; перед заменой
# делается резервная копия, и если новая версия не собралась, возвращается прежняя.
# Обход, стратегия, ваши настройки и списки не трогаются: меняются только файлы программы.
param(
    [switch]$CheckOnly,         # только узнать, есть ли новая версия (код 10 — есть)
    [switch]$Quiet,             # без вывода (для фоновой задачи)
    [string]$ProgressFile = ''  # куда писать ход работы (для окна приложения)
)
# Коды выхода: 0 — версия последняя или обновлено, 10 — есть новая (с -CheckOnly), 1 — нужны права,
# 2 — ошибка (прежняя версия возвращена), 3 — занято подбором, 4 — GitHub недоступен, 5 — источник не задан.

. (Join-Path $PSScriptRoot 'common.ps1')

function Say([string]$text) {
    if ($ProgressFile) { try { Add-Content -LiteralPath $ProgressFile -Value $text -Encoding UTF8 } catch {} }
    elseif (-not $Quiet) { Write-Host ('  ' + $text) }
}

$repo = Get-AppUpdateSource
if (-not $repo) {
    Say 'Источник обновлений программы не задан (файл improved\update-source.txt) — пропускаю.'
    exit 5
}
$local = Get-AppVersion
$s = Get-Settings
$s.appUpdateCheck = (Get-Date).ToString('o')
$asset = $null
try { $asset = Get-GithubAsset $repo 'latest' $AppUpdateAsset } catch { Say ('Не удалось узнать новую версию программы: {0}' -f $_.Exception.Message) }
if (-not $asset) { Save-Settings $s; exit 4 }
$remote = ([string]$asset.Tag).TrimStart('v', 'V')
if (-not (Test-VersionString $remote)) {
    Save-Settings $s
    Say ('Релиз на GitHub назван непонятно ({0}). Название должно быть номером версии, например v2.1.0.' -f $asset.Tag)
    exit 4
}
$s.appLatestKnown = $remote
$s.appReleaseNotes = [string]$asset.Notes
Save-Settings $s

if ((Compare-ZapretVersion $remote $local) -le 0) {
    Say ('У вас последняя версия программы: {0}.' -f $local)
    exit 0
}
Say ('Доступна новая версия программы: {0} (у вас {1}).' -f $remote, $local)
if ($CheckOnly) { exit 10 }
# ночью не пробуем снова версию, которая уже не встала (вручную из окна — можно)
if ($Quiet -and $s.appFailedVersion -eq $remote) { exit 2 }

if (-not (Test-Admin)) { Say 'Нужны права администратора.'; exit 1 }
$lock = Enter-AutopickLock
if (-not $lock) { Say 'Сейчас идёт подбор — обновлю программу в другой раз.'; exit 3 }

$work = Join-Path $env:TEMP 'zapret-improved-appupdate'
$backup = Join-Path $RealRoot 'backup-app'
$applied = $false
$result = 2
try {
    # 1. скачать, сверить, распаковать
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $work | Out-Null
    $zip = Join-Path $work 'app.zip'
    Say ('Скачиваю версию {0}...' -f $remote)
    Save-VerifiedDownload $asset $zip 120
    Say 'Архив совпадает с оригиналом на GitHub (SHA-256).'
    $x = Join-Path $work 'x'
    Expand-AppPackage $zip $x
    $pkgVer = Get-AppVersion $x
    if ($pkgVer -ne $remote) { throw ('внутри архива версия {0}, а релиз называется {1}' -f $pkgVer, $remote) }
    $files = @(Get-AppPackageFiles $x)
    Say ('Архив проверен: {0} файлов программы.' -f $files.Count)

    # 2. резервная копия того, что будет заменено (храним одну, последнюю)
    Say ('Делаю резервную копию версии {0}...' -f $local)
    Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    foreach ($rel in @(Get-AppPackageFiles $RealRoot)) {
        $dst = Join-Path $backup $rel
        New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $RealRoot $rel) -Destination $dst -Force
    }
    Set-Content -LiteralPath (Join-Path $backup 'версия.txt') -Value $local -Encoding UTF8

    # 3. замена файлов (запущенные скрипты уже прочитаны в память, их можно перезаписывать)
    Say 'Ставлю новые файлы...'
    # в списки сайтов для проверки и пинга можно дописывать свои строки — их сохраняем
    $own = @{}
    foreach ($rel in 'improved\targets.txt', 'improved\ping-targets.txt', 'improved\games.txt') {
        $p = Join-Path $RealRoot $rel
        if (Test-Path -LiteralPath $p) { $own[$rel] = @(Get-Content -LiteralPath $p -Encoding UTF8) }
    }
    $applied = $true
    foreach ($rel in $files) {
        $dst = Join-Path $RealRoot $rel
        New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $x $rel) -Destination $dst -Force
    }
    foreach ($rel in @($own.Keys)) {
        $p = Join-Path $RealRoot $rel
        $now = @(Get-Content -LiteralPath $p -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { $_.Trim() })
        $extra = @($own[$rel] | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') -and ($now -notcontains $_.Trim()) })
        if ($extra.Count) { Add-Content -LiteralPath $p -Value $extra -Encoding UTF8 }
    }
    Get-ChildItem -LiteralPath $ImprovedDir -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue

    # 4. собрать новый .exe и донастроить (отдельным процессом: там уже новые скрипты)
    Say 'Собираю новую версию программы...'
    $code = Invoke-AppSetupUpdate
    if ($code -ne 0) { throw ('новая версия не собралась (код {0}), подробности в журнале' -f $code) }

    Write-Log ('Программа обновлена: {0} → {1}' -f $local, $remote)
    $s = Get-Settings; $s.appFailedVersion = ''; Save-Settings $s
    Say ('Программа обновлена до версии {0}. Окно перезапустится само.' -f $remote)
    $result = 0
}
catch {
    Say ('Ошибка обновления программы: {0}' -f $_.Exception.Message)
    Write-Log ('Ошибка обновления программы до {0}: {1}' -f $remote, $_.Exception.Message)
    try { $s = Get-Settings; $s.appFailedVersion = $remote; Save-Settings $s } catch {}
    if ($applied -and (Test-Path -LiteralPath $backup)) {
        Say ('Возвращаю прежнюю версию {0}...' -f $local)
        try {
            # файлы, которых не было в прежней версии, убираем, остальные возвращаем
            $old = @(Get-AppPackageFiles $backup)
            foreach ($rel in $files) {
                if ($old -notcontains $rel) { Remove-Item -LiteralPath (Join-Path $RealRoot $rel) -Force -ErrorAction SilentlyContinue }
            }
            foreach ($rel in $old) { Copy-Item -LiteralPath (Join-Path $backup $rel) -Destination (Join-Path $RealRoot $rel) -Force }
            [void](Invoke-AppSetupUpdate)
            Say 'Прежняя версия возвращена.'
            Write-Log ('Обновление программы отменено, возвращена версия {0}' -f $local)
        } catch {
            Say ('Не удалось вернуть прежнюю версию: {0}. Копия лежит в папке backup-app.' -f $_.Exception.Message)
        }
    }
    $result = 2
}
finally {
    Exit-NamedLock $lock
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
exit $result
