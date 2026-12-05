# Автоподбор стратегии: по очереди запускает general*.bat, проверяет сайты,
# выбирает ту, с которой открывается больше всего, и (по желанию) ставит её службой.
param(
    [switch]$Quiet,    # без вопросов и с минимумом вывода (для сторожа)
    [switch]$Install,  # сразу поставить лучшую стратегию службой
    [switch]$Fast,     # быстрый подбор: сначала проверенные стратегии, остановиться на первой, где открылось всё
    [string]$ProgressFile = ''  # куда писать ход работы (для окна приложения)
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Say([string]$text, [string]$color = 'Gray') {
    if ($ProgressFile) { try { Add-Content -LiteralPath $ProgressFile -Value $text.TrimStart() -Encoding UTF8 } catch {} }
    if (-not $Quiet -and -not $ProgressFile) { Write-Host $text -ForegroundColor $color }
}
# служебные строки для окна приложения (в журнал окна не попадают)
function Mark([string]$text) {
    if ($ProgressFile) { try { Add-Content -LiteralPath $ProgressFile -Value ('##' + $text) -Encoding UTF8 } catch {} }
}

if (-not (Test-Admin)) { Write-Host 'Нужны права администратора.' -ForegroundColor Red; exit 1 }
$apLock = Enter-AutopickLock
if (-not $apLock) { Say 'Автоподбор уже идёт в другом окне.' 'Yellow'; Mark 'RESULT busy'; exit 3 }

$s = Get-Settings
if (Test-DriverRebootNeeded $s) {
    Say '  Драйвер WinDivert занят после прежнего запуска. Перезагрузите Windows — перебирать стратегии до этого бесполезно.' 'Yellow'
    Mark 'RESULT driver'
    exit 6
}
$prev = $s.strategy
$wasOn = $s.wantedOn
$startPause = [string]$s.pauseReason
# обход поставили на паузу, пока шёл подбор (например, включили VPN) — тогда ничего не включаем
function Test-PausedMeanwhile { $x = Get-Settings; return ($x.pauseReason -and -not $startPause) }
$chosen = $null
$testProc = $null
$lastWhy = ''
$exitCode = 0

try {
    $root = Initialize-Junction
    Initialize-UserLists
    # По чему судить: то, что человек отметил (YouTube, Discord). Сайты Telegram проверяются отдельно и на выбор
    # почти не влияют: их часто режут по адресу, а это обход не снимает (приложению Telegram помогает прокси).
    $groups = @(Get-CheckGroups $s -NoTelegram)
    $targets = @(Get-Targets $groups)
    $tgTargets = @()
    if ($s.telegram) { $tgTargets = @(Get-Targets @('Telegram')) }
    # выбранные игры: тоже проверяются, при равенстве выигрывает стратегия, с которой отвечают их серверы
    $gameGroups = @(Get-GameGroups $s)
    $gameTargets = @()
    if ($gameGroups) { $gameTargets = @(Get-Targets $gameGroups) }
    $allTargets = @($targets) + @($tgTargets) + @($gameTargets)
    $baseTargets = @(Get-Targets @('Интернет'))
    # что работает у других с тем же провайдером — проверим это пораньше (спрашиваем, пока интернет точно есть)
    $community = Update-CommunityBest
    $strategies = @(Get-PriorityStrategies $prev)
    if ($strategies.Count -eq 0) { throw 'в папке нет файлов стратегий general*.bat' }

    Say ''
    Say '  АВТОПОДБОР СТРАТЕГИИ' 'Cyan'
    if ($Fast) {
        Say ('  Сначала проверю стратегии, которые обычно работают, и остановлюсь на первой удачной. Сайтов для проверки: {0}.' -f $targets.Count)
    } else {
        Say ('  Стратегий: {0}, сайтов для проверки: {1}. Займёт примерно {2} мин.' -f $strategies.Count, $targets.Count, [math]::Ceiling($strategies.Count * 14 / 60))
    }
    if ($tgTargets) { Say '  Сайты Telegram проверяю отдельно: их часто блокируют по адресу, и тогда помогает только прокси.' }
    Say '  На время проверки обход будет выключаться и включаться — это нормально.'
    if ($script:CommunityBest.Count) {
        $top = $script:CommunityBest[0]
        Say ('  У других с вашим провайдером ({0}) чаще всего работает {1} (у {2} чел.) — проверю её пораньше.' -f $community.isp, (Get-StrategyTitle ([string]$top.s)), $top.n)
    }
    Say ''

    Stop-Zapret
    Write-Log ('Автоподбор: начало{0}' -f $(if ($Fast) { ' (быстрый)' } else { '' }))

    $base = @(Test-Targets $baseTargets 8)
    if (-not ($base | Where-Object { $_.Ok })) {
        Say '  Похоже, интернета нет совсем (не открываются даже ya.ru и vk.com). Подбор отменён.' 'Red'
        Write-Log 'Автоподбор: отменён — нет интернета'
        Mark 'RESULT nointernet'
        exit 2
    }

    # Что открывается без обхода. В быстром подборе это нужно, только если ни одна стратегия не открыла всё,
    # поэтому проверка откладывается до конца (экономит до 10 секунд).
    $script:withoutOk = -1
    function Measure-Without {
        $w = @(Test-Targets $targets 7)
        $script:withoutOk = @($w | Where-Object { $_.Ok }).Count
        Say ('  Без обхода открывается: {0} из {1}' -f $script:withoutOk, $targets.Count) 'DarkGray'
    }
    if (-not $Fast) { Measure-Without; Say '' }

    # Скорость YouTube меряем у стратегий, с которыми открылось всё (если YouTube отмечен).
    # В зачёт идёт худший замер: случайно быстрый прогон не делает стратегию быстрой.
    # Сторож (-Quiet) скорость не ищет: ему важно поскорее вернуть то, что сломалось.
    $measureSpeed = (($groups -contains 'YouTube') -and -not $Quiet)
    $script:speeds = @{}
    function Get-PickSpeed([string]$bat) { if ($script:speeds.ContainsKey($bat)) { return $script:speeds[$bat] } return -1 }
    function Get-PickSpeedRank([string]$bat) {
        switch (Get-SpeedClass (Get-PickSpeed $bat)) { 'fast' { 3 } 'medium' { 2 } 'slow' { 1 } default { 0 } }
    }

    # Один прогон стратегии: запустить winws, проверить сайты, остановить. $null — не запустилась.
    function Invoke-StrategyTest([string]$bat) {
        $script:testProc = $null
        try { $script:testProc = Start-ZapretProcess $bat ([bool]$s.telegram) } catch {}
        if (-not $script:testProc) {
            Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            return $null
        }
        # 7 секунд на сайт хватает: страницы качаются не целиком, а первые 128 КБ
        $r = @(Test-Targets $allTargets 7)
        if ($measureSpeed -and -not @($r | Where-Object { ($groups -contains $_.Group) -and -not $_.Ok }).Count) {
            $sp = Measure-YoutubeSpeed
            if ($sp -ge 0) {
                $was = Get-PickSpeed $bat
                $script:speeds[$bat] = $(if ($was -ge 0) { [math]::Min($was, $sp) } else { $sp })
            }
        }
        try { $script:testProc.Kill() } catch {}
        Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 400
        return ,$r
    }

    # Итог по прогонам: в зачёт идёт худший прогон (случайная удача не делает стратегию лучшей)
    function New-PickResult([string]$bat, $rounds) {
        $best = $null
        foreach ($r in $rounds) {
            $key = @($r | Where-Object { $groups -contains $_.Group })
            $ok = @($key | Where-Object { $_.Ok })
            $x = [pscustomobject]@{
                Ok = $ok.Count
                Yt = @($ok | Where-Object { $_.Group -eq 'YouTube' }).Count
                Tg = @($r | Where-Object { $_.Group -eq 'Telegram' -and $_.Ok }).Count
                Gm = @($r | Where-Object { ($gameGroups -contains $_.Group) -and $_.Ok }).Count
                Time = ($ok | Measure-Object -Property Seconds -Sum).Sum
                Detail = (@($groups + $(if ($tgTargets) { 'Telegram' }) + $gameGroups) | Where-Object { $_ } | ForEach-Object {
                    $g = $_
                    $all = @($r | Where-Object { $_.Group -eq $g })
                    '{0} {1}/{2}' -f $g, @($all | Where-Object { $_.Ok }).Count, $all.Count
                }) -join ', '
                Failed = (@($key | Where-Object { -not $_.Ok }) | ForEach-Object { $_.Name }) -join ', '
                Dns = (@($key | Where-Object { $_.Kind -eq 'dns' }) | ForEach-Object { $_.Name }) -join ', '
            }
            if ($null -eq $x.Time) { $x.Time = 999 }
            if (-not $best -or $x.Ok -lt $best.Ok -or ($x.Ok -eq $best.Ok -and $x.Gm -lt $best.Gm) -or ($x.Ok -eq $best.Ok -and $x.Gm -eq $best.Gm -and $x.Tg -lt $best.Tg)) { $best = $x }
        }
        $sp = Get-PickSpeed $bat
        if ($sp -ge 0) { $best.Detail += (', скорость YouTube {0}' -f $(if ($sp -ge 1024) { '{0:N1} МБ/с' -f ($sp / 1024) } else { '{0:N0} КБ/с' -f $sp })) }
        return [pscustomobject]@{ Strategy = $bat; Ok = $best.Ok; Yt = $best.Yt; Other = $best.Ok - $best.Yt; Tg = $best.Tg; Gm = $best.Gm
                                  Time = [math]::Round($best.Time, 1); Detail = $best.Detail; Failed = $best.Failed; Dns = $best.Dns
                                  Rounds = @($rounds).Count; Data = @($rounds) }
    }

    function Say-Result([string]$head, $res) {
        $color = 'Red'
        if ($res.Ok -eq $targets.Count) { $color = 'Green' } elseif ($res.Ok -gt [math]::Max(0, $script:withoutOk)) { $color = 'Yellow' }
        Say ($head + ('{0,2} из {1}   ({2})' -f $res.Ok, $targets.Count, $res.Detail)) $color
    }

    # повторная проверка: добавляет прогон и пересчитывает итог
    function Confirm-Result($res) {
        Say ('  [повтор] {0,-28}' -f (Get-StrategyTitle $res.Strategy)) 'DarkGray'
        $r = Invoke-StrategyTest $res.Strategy
        if ($null -eq $r) { return $res }
        $nr = New-PickResult $res.Strategy (@($res.Data) + ,$r)
        Say-Result ('  [повтор] {0,-28}' -f (Get-StrategyTitle $res.Strategy)) $nr
        return $nr
    }

    $results = New-Object System.Collections.ArrayList
    $n = 0
    $allStarted = $false
    $stopped = $false
    $slowSince = -1
    foreach ($bat in $strategies) {
        # нашлась рабочая, но медленная — ищем быструю, но не дольше 5 стратегий
        if ($slowSince -ge 0 -and ($n - $slowSince) -ge 5) { Say '  Лучше не нашлось — беру лучшую из рабочих.' 'DarkGray'; $stopped = $true; break }
        $n++
        Mark ('PROGRESS {0} {1}' -f ($n - 1), $strategies.Count)
        $title = Get-StrategyTitle $bat
        $head = '  [{0,2}/{1}] {2,-28}' -f $n, $strategies.Count, $title
        $r = Invoke-StrategyTest $bat
        if (Test-DriverRebootNeeded (Get-Settings)) {
            Say '  Останавливаю подбор: WinDivert занят после прежнего запуска. Нужна перезагрузка Windows.' 'Yellow'
            Mark 'RESULT driver'
            exit 6
        }
        if ($null -eq $r) {
            $why = $LastStartError
            Say ($head + 'не запустилась') 'DarkYellow'
            if ($why) { Write-Log ('Автоподбор: {0} не запустилась — {1}' -f $title, $why); $lastWhy = $why }
            [void]$results.Add([pscustomobject]@{ Strategy = $bat; Ok = -1; Yt = 0; Other = 0; Tg = 0; Gm = 0; Time = 999
                Detail = ('не запустилась' + $(if ($why) { ': ' + $why } else { '' })); Failed = ''; Dns = ''; Rounds = 1; Data = @() })
            continue
        }
        $allStarted = $true
        $res = New-PickResult $bat @(,$r)
        Say-Result $head $res

        # быстрый подбор: всё открылось — перепроверяем и, если подтвердилось, дальше не ищем
        if ($Fast -and $res.Ok -eq $targets.Count) {
            $res = Confirm-Result $res
            [void]$results.Add($res)
            if ($res.Ok -eq $targets.Count) {
                $sp = Get-PickSpeed $res.Strategy
                # скорость не измерилась: если медленная уже есть, ищем дальше, иначе берём эту
                if ($measureSpeed -and $sp -lt 0 -and $slowSince -ge 0) { continue }
                $slow = $measureSpeed -and $sp -ge 0 -and $sp -lt $SpeedFast
                # игры: ищем дальше, только если их серверы обрывают (это лечит другая стратегия), и не для сторожа
                $last = @($res.Data)[-1]
                $gmMiss = (-not $Quiet) -and @($last | Where-Object { ($gameGroups -contains $_.Group) -and -not $_.Ok -and $_.Kind -eq 'dpi' }).Count -gt 0
                if (-not $slow -and -not $gmMiss) { Say '  Всё открывается — дальше не проверяю.' 'DarkGray'; $stopped = $true; break }
                if ($slowSince -lt 0) {
                    $slowSince = $n
                    if ($gmMiss) { Say '  Сайты открываются, но не отвечают серверы выбранных игр — поищу способ, с которым работают и они.' 'Yellow' }
                    else { Say ('  Всё открывается, но YouTube медленный ({0}) — поищу способ быстрее.' -f (Get-SpeedText $sp)) 'Yellow' }
                }
            }
            continue
        }
        [void]$results.Add($res)
    }
    Mark ('PROGRESS {0} {0}' -f $strategies.Count)

    $rank = {
        param($list)
        $list | Sort-Object -Property @{ Expression = 'Ok'; Descending = $true }, @{ Expression = 'Gm'; Descending = $true },
                                      @{ Expression = { Get-PickSpeedRank $_.Strategy }; Descending = $true },
                                      @{ Expression = { Get-PickSpeed $_.Strategy }; Descending = $true },
                                      @{ Expression = 'Tg'; Descending = $true },
                                      @{ Expression = { if ($_.Strategy -eq $prev) { 0 } else { 1 } } },
                                      @{ Expression = 'Time'; Descending = $false } | Select-Object -First 1
    }

    if ($allStarted -and -not $stopped) {
        # лидер должен подтвердиться повторной проверкой; если просел — смотрим следующего (не больше 4 повторов)
        for ($i = 0; $i -lt 4; $i++) {
            $top = & $rank @($results | Where-Object { $_.Ok -ge 0 })
            if (-not $top -or $top.Rounds -ge 2 -or $top.Ok -le 0) { break }
            for ($k = 0; $k -lt $results.Count; $k++) {
                if ($results[$k].Strategy -eq $top.Strategy) { $results[$k] = Confirm-Result $top; break }
            }
        }

        # сборная стратегия: если ни одна не открывает всё, YouTube берём у лучшей по YouTube, остальное — у лучшей по Discord
        $top = & $rank @($results | Where-Object { $_.Ok -ge 0 })
        $hasYt = $groups -contains 'YouTube'
        if ($top -and $top.Ok -lt $targets.Count -and $hasYt -and $groups.Count -gt 1) {
            $plain = @($results | Where-Object { $_.Ok -ge 0 -and $_.Strategy -notlike '*+*' })
            $yt = $plain | Where-Object { Test-HasYouTubeProfile $_.Strategy } |
                  Sort-Object -Property @{ Expression = 'Yt'; Descending = $true }, @{ Expression = 'Ok'; Descending = $true } | Select-Object -First 1
            $other = $plain | Sort-Object -Property @{ Expression = 'Other'; Descending = $true }, @{ Expression = 'Ok'; Descending = $true } | Select-Object -First 1
            if ($yt -and $other -and $yt.Strategy -ne $other.Strategy -and ($yt.Yt + $other.Other) -gt $top.Ok) {
                $combo = $other.Strategy + '+' + $yt.Strategy
                $head = '  [сборная] {0,-28}' -f (Get-StrategyTitle $combo)
                Say ''
                Say ('  Ни одна стратегия не открыла всё. Пробую сборную: YouTube — как в {0}, остальное — как в {1}.' -f (Get-StrategyTitle $yt.Strategy), (Get-StrategyTitle $other.Strategy))
                $r = Invoke-StrategyTest $combo
                if ($null -ne $r) {
                    $res = New-PickResult $combo @(,$r)
                    Say-Result $head $res
                    if ($res.Ok -gt $top.Ok) { $res = Confirm-Result $res }
                    [void]$results.Add($res)
                } else { Say ($head + 'не запустилась') 'DarkYellow' }
            }
        }
    }

    # что открывается без обхода — для быстрого подбора только сейчас и только если всё открыть не вышло
    $top = & $rank @($results | Where-Object { $_.Ok -ge 0 })
    if ($script:withoutOk -lt 0 -and $allStarted -and -not ($top -and $top.Ok -eq $targets.Count)) { Say ''; Measure-Without }
    $withoutOk = [math]::Max(0, $script:withoutOk)

    # лучшая: больше всего открылось (по худшему прогону) -> больше Telegram -> текущая -> быстрее
    $best = & $rank @($results)

    # отчёт в файл
    $report = @("Автоподбор {0}{1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $(if ($Fast) { ' (быстрый)' } else { '' }),
                ("Без обхода: {0}" -f $(if ($script:withoutOk -ge 0) { '{0} из {1}' -f $script:withoutOk, $targets.Count } else { 'не проверялось' })),
                'В зачёт идут YouTube и Discord (что отмечено); сайты Telegram — справочно. Повторно проверенные — по худшему прогону.', '')
    $report += $results | Sort-Object Ok -Descending | ForEach-Object {
        '{0,-30} {1,2} из {2}  {3,6} с   {4}{5}{6}' -f (Get-StrategyTitle $_.Strategy), $_.Ok, $targets.Count, $_.Time, $_.Detail,
            $(if ($_.Rounds -ge 2) { '  (проверена дважды)' } else { '' }),
            $(if ($_.Failed) { "   не открылись: " + $_.Failed } else { '' })
    }
    Set-Content -LiteralPath $LastPickFile -Value $report -Encoding UTF8

    Say ''
    if (-not $allStarted) {
        if ($lastWhy) { Say ('  Ни одна стратегия не запустилась: {0}.' -f $lastWhy) 'Red' }
        else { Say '  Ни одна стратегия не запустилась. Скорее всего, антивирус удалил или заблокировал файлы обхода (winws/winws2, WinDivert).' 'Red' }
        Write-Log ('Автоподбор: ни одна стратегия не запустилась — {0}' -f $(if ($lastWhy) { $lastWhy } else { 'антивирус?' }))
        if ($lastWhy) { Mark ('WHY ' + $lastWhy) }
        Mark 'RESULT nostart'
    } elseif ($withoutOk -eq $targets.Count) {
        Say '  Всё открывается и без обхода. Ничего не меняю.' 'Green'
        Write-Log ('Автоподбор: всё открывается без обхода ({0}/{0})' -f $targets.Count)
        Mark 'RESULT nobypass'
    } elseif (-not $best -or $best.Ok -le 0 -or $best.Ok -le $withoutOk) {
        Say '  Ни одна стратегия не улучшила ситуацию. Ничего не меняю.' 'Red'
        Write-Log ('Автоподбор: ни одна стратегия не помогла (без обхода {0}/{1})' -f $withoutOk, $targets.Count)
        Mark 'RESULT nothing'
    } else {
        $chosen = $best.Strategy
        Say ('  Лучшая: {0} — открывается {1} из {2}' -f (Get-StrategyTitle $chosen), $best.Ok, $targets.Count) 'Green'
        if ($best.Failed) { Say ('  Не открылись: {0}' -f $best.Failed) 'DarkYellow' }
        Write-Log ('Автоподбор: лучшая {0} ({1}/{2}; {3})' -f (Get-StrategyTitle $chosen), $best.Ok, $targets.Count, $best.Detail)

        $doInstall = [bool]$Install
        if (-not $doInstall -and -not $Quiet -and -not $ProgressFile) {
            $ans = Read-Host '  Включить её сейчас (служба с автозапуском)? [Д/н]'
            $doInstall = ($ans -eq '' -or $ans -match '^(д|y|да|yes)$')
        }
        if ($doInstall -and (Test-PausedMeanwhile)) {
            $doInstall = $false
            Say '  Пока шёл подбор, обход поставили на паузу — включу его, когда пауза закончится.' 'Yellow'
            $s = Get-Settings; $s.strategy = $chosen; Save-Settings $s
        }
        if ($doInstall) {
            if (Install-ZapretService $chosen ([bool]$s.telegram)) {
                $s = Get-Settings
                $s.strategy = $chosen
                $s.wantedOn = $true
                Clear-Pause $s
                $s.lastAutoPick = (Get-Date).ToString('o')
                $sp = Get-PickSpeed $chosen
                $s.ytSpeed = [int]$sp; $s.ytSpeedAt = (Get-Date).ToString('o'); $s.ytSpeedFor = $chosen
                # что не открылось даже с лучшей стратегией: сторож не будет из-за этого подбирать заново
                $s.lastPickFailed = [string]$best.Failed
                if ($best.Ok -eq $targets.Count) { $s.goodStrategies = Add-GoodStrategy $s.goodStrategies $chosen }
                Save-Settings $s
                if ($best.Ok -eq $targets.Count) { Send-Stat $chosen }
                Say '  Готово: обход включён и будет запускаться сам при включении компьютера.' 'Green'
                Write-Log ('Включена стратегия {0}' -f (Get-StrategyTitle $chosen))
                if ($best.Ok -eq $targets.Count) { Mark 'RESULT ok' } else { Mark 'RESULT partial' }
                if ($best.Failed) { Mark ('FAILED ' + $best.Failed) }
                if ($best.Dns -and -not $s.dnsSecure) { Mark ('DNSHINT ' + $best.Dns) }

                # первый удачный подбор на этом компьютере: включаем сторожа, автообновление и значок у часов
                # (то, что человек оставил отмеченным на первом экране; по умолчанию всё)
                if (-not $prev -and -not $Quiet) {
                    $s1 = Get-Settings
                    if (-not $s1.firstSetupDone) {
                        $want = @(([string]$s1.firstRunWant) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                        if (-not $s1.firstRunWant) { $want = @('watchdog', 'update', 'tray') }
                        $on = @()
                        if ($want -contains 'watchdog') {
                            try { Register-Watchdog ([int]$s1.watchdogMinutes); $s1.watchdog = $true; $s1.watchdogState = ''; $on += 'сторож' }
                            catch { Write-Log ('Первый запуск: сторож не включился — ' + $_.Exception.Message) }
                        }
                        if ($want -contains 'update') {
                            try { Register-AutoUpdate; $s1.autoUpdate = $true; $on += 'автообновление' }
                            catch { Write-Log ('Первый запуск: автообновление не включилось — ' + $_.Exception.Message) }
                        }
                        if ($want -contains 'tray') {
                            try { Register-TrayAutostart; $on += 'значок у часов' }
                            catch { Write-Log ('Первый запуск: значок у часов не включился — ' + $_.Exception.Message) }
                        }
                        $s1.firstSetupDone = $true
                        Save-Settings $s1
                        if ($on.Count) {
                            Say ('  Также включено: {0}. Выключить можно в настройках.' -f ($on -join ', ')) 'Green'
                            Write-Log ('Первый запуск: включено — {0}' -f ($on -join ', '))
                        }
                    }
                }
            } else {
                if ($LastStartError) { Say ('  Не удалось запустить службу: {0}.' -f $LastStartError) 'Red'; Mark ('WHY ' + $LastStartError) }
                else { Say '  Не удалось запустить службу. Чаще всего помогает перезагрузка компьютера.' 'Red' }
                Write-Log ('Ошибка: служба со стратегией {0} не запустилась' -f (Get-StrategyTitle $chosen))
                Mark 'RESULT servicefail'
                $chosen = $null
            }
        } else {
            Say '  Хорошо, ничего не меняю. Включить её можно в меню: «Выбрать стратегию вручную».'
            $chosen = $null
        }
    }
}
catch {
    Say ('  Ошибка: {0}' -f $_.Exception.Message) 'Red'
    Write-Log ('Автоподбор: ошибка — {0}' -f $_.Exception.Message)
    Mark 'RESULT error'
    $exitCode = 1
}
finally {
    if ($testProc) { try { $testProc.Kill() } catch {} }
    # если новую стратегию не поставили, возвращаем как было
    if (-not $chosen -and $wasOn -and $prev -and -not (Test-PausedMeanwhile)) {
        $state = Get-ZapretState
        if (-not $state.ServiceRunning) {
            [void](Install-ZapretService $prev ([bool]$s.telegram))
            Write-Log ('Автоподбор: возвращена прежняя стратегия {0}' -f (Get-StrategyTitle $prev))
        }
    }
    $s2 = Get-Settings
    $s2.lastAutoPick = (Get-Date).ToString('o')
    Save-Settings $s2
    Exit-NamedLock $apLock
}
exit $exitCode
