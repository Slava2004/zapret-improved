# Сторож: запускается Планировщиком Windows раз в N минут от имени системы, окон не показывает.
# 1) если обход должен работать, а служба упала — поднимает её;
# 2) если сайты перестали открываться — сначала просто перезапускает обход, и только если не помогло —
#    запускает быстрый автоподбор. Подбор выключает обход на время проверки, поэтому сторож его бережёт:
#    - не подбирает, если не открывается то же, что не открывалось и с лучшей стратегией при прошлом подборе;
#    - если не открылся только один сайт, считает это случайностью и подбирает не чаще раза в 6 часов;
#    - если подбор не помог (поставил ту же стратегию), следующий будет ещё реже (до раза в сутки).
# 3) запускается и через 30 с после выхода из сна или подключения к сети;
# 4) на лимитном подключении (мобильный интернет, раздача с телефона) проверяет сайты не чаще раза в 30 минут;
# 5) в новой сети включает стратегию, которая в ней уже работала (-NetChange);
# 6) пока обход на паузе (из значка у часов или на время VPN), ничего не делает.
# 7) при зависшем WinDivert не перебирает стратегии и просит перезагрузку Windows.
# Всё, что делает, пишет в improved\journal.log (кнопка «Журнал»).
# Обычно сторожа запускает «Улучшенный запрет.exe /watchdog»: он сам проверяет, что всё работает,
# и вызывает этот скрипт, только если служба упала (без ключей) или сайты не открылись (-FailedCheck).
param([switch]$FailedCheck, [switch]$NetChange)

. (Join-Path $PSScriptRoot 'common.ps1')

$s = Get-Settings
# имя сети обновляем сразу: по нему окно и сторож запоминают, где какая стратегия работает
if ($NetChange) {
    $net = Get-NetworkName
    if ($net -ne $s.netName) { $s.netName = $net; Save-Settings $s }
}
if (-not $s.watchdog -or -not $s.wantedOn -or -not $s.strategy) { exit 0 }
if ($s.pauseReason) { exit 0 }
if (Test-DriverRebootNeeded $s) {
    if ($s.watchdogState -ne 'driver') { Write-Log 'Сторож: WinDivert занят после прежнего запуска — до перезагрузки проверки и автоподбор остановлены'; $s.watchdogState = 'driver'; Save-Settings $s }
    exit 0
}
if (Test-AutopickRunning) { exit 0 }

# Сменилась сеть: если в ней уже работала другая стратегия — включаем её без подбора
if ($NetChange) {
    if (-not $net -or -not $s.netRemember) { exit 0 }
    $want = (Get-NetStrategies $s)[$net]
    if (-not $want -or $want -eq $s.strategy -or -not (Test-StrategyExists $want)) { exit 0 }
    $lock = Enter-AutopickLock
    if (-not $lock) { exit 0 }
    try {
        if (Install-ZapretService $want ([bool]$s.telegram)) {
            $s.strategy = $want; $s.lastPickFailed = ''; $s.repickBackoff = 60; $s.watchdogState = ''
            Save-Settings $s
            Add-Notice ('Сеть «{0}»: включил способ, который в ней уже работал ({1}).' -f $net, (Get-StrategyTitle $want))
        } else {
            [void](Install-ZapretService $s.strategy ([bool]$s.telegram))
        }
    } finally { Exit-NamedLock $lock }
    exit 0
}

function Set-WdState([string]$state, [string]$msg) {
    # пишем в журнал только при смене состояния, чтобы не засорять его
    if ($s.watchdogState -ne $state) {
        Write-Log $msg
        $s.watchdogState = $state
        Save-Settings $s
    }
}

# Человек мог выключить обход, пока сторож проверял сайты: тогда ничего не трогаем.
function Test-StillWanted {
    $x = Get-Settings
    return ($x.wantedOn -and $x.watchdog -and $x.strategy -eq $s.strategy -and -not $x.pauseReason)
}

function Get-Failed {
    $r = @(Test-Targets $key)
    return @($r | Where-Object { -not $_.Ok })
}

# Открывается ли то, ради чего включён обход? (Telegram не учитываем: его режут по IP, и сторож дёргался бы зря)
$key = @(Get-Targets (Get-CheckGroups $s -NoTelegram))

if (-not $FailedCheck) {
    # 1. Служба на месте?
    $st = Get-ZapretState
    if (-not $st.ServiceRunning -and (Test-StillWanted)) {
        Write-Log ('Сторож: обход не работал — запускаю заново ({0})' -f (Get-StrategyTitle $s.strategy))
        [void](Install-ZapretService $s.strategy ([bool]$s.telegram))
        Start-Sleep -Seconds 5
    }

    # 2. Интернет вообще есть?
    $base = @(Test-Targets @(Get-Targets @('Интернет')) 8)
    if (-not ($base | Where-Object { $_.Ok })) {
        Set-WdState 'offline' 'Сторож: нет интернета — проверка пропущена'
        exit 0
    }

    # 2а. Лимитный интернет: сайты проверяем не чаще раза в 30 минут, чтобы не тратить трафик
    if (Test-MeteredNetwork) {
        $recent = $false
        try { $recent = $s.lastSiteCheck -and ((Get-Date) - [datetime]::Parse($s.lastSiteCheck, $null, [Globalization.DateTimeStyles]::RoundtripKind)).TotalMinutes -lt 30 } catch {}
        if ($recent) { exit 0 }
    }
    $s.lastSiteCheck = (Get-Date).ToString('o'); Save-Settings $s

    # 3. Всё ли открывается
    $failed = @(Get-Failed)
    if (-not $failed) {
        if ([int]$s.repickBackoff -ne 60) { $s.repickBackoff = 60; Save-Settings $s }
        Set-WdState 'ok' 'Сторож: всё открывается'
        exit 0
    }
}

# перепроверка через 20 секунд, чтобы не реагировать на случайный сбой
Start-Sleep -Seconds 20
$failed = @(Get-Failed)
if (-not $failed) { exit 0 }
$names = ($failed | ForEach-Object { $_.Name }) -join ', '

# 4. Это не открывалось и с лучшей стратегией при прошлом подборе — новый подбор не поможет
$known = @(([string]$s.lastPickFailed) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$new = @($failed | Where-Object { $known -notcontains $_.Name })
if (-not $new) {
    Set-WdState ('known:' + $names) ('Сторож: не открывается {0}, но и при подборе это не открывалось ни с одной стратегией — подбор не запускаю' -f $names)
    exit 0
}

# 5. Сначала просто перезапускаем обход (обрыв на пару секунд вместо нескольких минут подбора)
if (-not (Test-StillWanted)) { exit 0 }
Write-Log ('Сторож: не открывается ({0}) — перезапускаю обход' -f $names)
[void](Install-ZapretService $s.strategy ([bool]$s.telegram))
Start-Sleep -Seconds 8
$failed = @(Get-Failed)
if (-not $failed) {
    $s.watchdogState = 'ok'; Save-Settings $s
    Write-Log 'Сторож: после перезапуска всё открывается'
    # о мелких починках — не чаще раза в час, чтобы не надоедать
    $quiet = $false
    try { $quiet = $s.noticeRestartAt -and ((Get-Date) - [datetime]::Parse($s.noticeRestartAt, $null, [Globalization.DateTimeStyles]::RoundtripKind)).TotalMinutes -lt 60 } catch {}
    if (-not $quiet) {
        $s.noticeRestartAt = (Get-Date).ToString('o'); Save-Settings $s
        Add-Notice ('Переставал открываться {0} — перезапустил обход, теперь всё работает.' -f $names)
    }
    Save-NetStrategy (Get-NetworkName) $s.strategy
    exit 0
}
$names = ($failed | ForEach-Object { $_.Name }) -join ', '
$new = @($failed | Where-Object { $known -notcontains $_.Name })
if (-not $new) {
    Set-WdState ('known:' + $names) ('Сторож: не открывается {0}, но и при подборе это не открывалось — подбор не запускаю' -f $names)
    exit 0
}

# 6. Как часто можно подбирать: базовый интервал растёт, если подбор не помогает; один сайт — не чаще раза в 6 часов
$wait = [int]$s.repickBackoff
if ($wait -lt 60) { $wait = 60 }
if ($new.Count -eq 1 -and $wait -lt 360) { $wait = 360 }
if ($s.lastAutoPick) {
    try {
        $last = [datetime]::Parse($s.lastAutoPick, $null, [Globalization.DateTimeStyles]::RoundtripKind)
        $ago = ((Get-Date) - $last).TotalMinutes
        if ($ago -lt $wait) {
            $why = $(if ($new.Count -eq 1) { 'не открылся один сайт — похоже на случайный сбой' } else { 'автоподбор был недавно' })
            Set-WdState ('wait:' + $names) ('Сторож: не открывается ({0}), но {1}; следующий подбор не раньше чем через {2} мин' -f $names, $why, [math]::Ceiling($wait - $ago))
            exit 0
        }
    } catch {}
}

# 7. Быстрый автоподбор
if (-not (Test-StillWanted)) { exit 0 }
Write-Log ('Сторож: не открывается ({0}) — запускаю быстрый автоподбор' -f $names)
Add-Notice ('Перестал открываться {0} — подбираю новый способ. Интернет может пропадать на минуту.' -f $names)
$before = $s.strategy
$s.watchdogState = 'repick'
Save-Settings $s
& (Join-Path $PSScriptRoot 'autopick.ps1') -Quiet -Install -Fast | Out-Null

$s = Get-Settings
if ($s.strategy -eq $before) {
    $s.repickBackoff = [math]::Min(1440, [math]::Max(60, [int]$s.repickBackoff) * 2)
    Write-Log ('Сторож: подбор оставил ту же стратегию — следующий не раньше чем через {0} мин' -f $s.repickBackoff)
} else {
    $s.repickBackoff = 60
}
Save-Settings $s
$left = @(Get-Failed)
if (-not $left) {
    Add-Notice $(if ($s.strategy -eq $before) { 'Готово: всё снова открывается.' } else { 'Готово: нашёл новый способ ({0}), всё открывается.' -f (Get-StrategyTitle $s.strategy) })
    Save-NetStrategy (Get-NetworkName) $s.strategy
} else {
    Add-Notice ('Подбор не помог: не открывается {0}. Нажмите «Проверить» в окне программы — она объяснит, в чём дело.' -f (($left | ForEach-Object { $_.Name }) -join ', '))
}
