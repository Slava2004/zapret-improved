# Фоновые действия для окна приложения. Окно запускает этот скрипт скрытно и читает ход работы из файла -Out.
# Строки, начинающиеся с ##, — служебные: окно их не показывает, а разбирает
# (##DONE ok|fail, ##PROGRESS n из, ##RESULT код, ##SUMMARY короткий итог, ##FAILED сайты, ##PREFLIGHT ...).
param(
    [Parameter(Mandatory = $true)][string]$Action,
    [string]$Arg = '',
    [Parameter(Mandatory = $true)][string]$Out
)

. (Join-Path $PSScriptRoot 'common.ps1')

function P([string]$t) { try { Add-Content -LiteralPath $Out -Value $t -Encoding UTF8 } catch {} }

# Проверка сайтов с объяснением простыми словами
function Show-SiteCheck($s) {
    P ''
    P 'Проверка сайтов:'
    $groups = @('Интернет') + (Get-CheckGroups $s) + (Get-GameGroups $s)
    $r = @(Test-Targets @(Get-Targets $groups))
    Get-Diagnosis $r | ForEach-Object { P $_ }
    P ('##SUMMARY ' + (Get-DiagnosisShort $r))
    # провайдер подменяет адреса — окно предложит включить защищённый DNS
    $dns = @($r | Where-Object { $_.Kind -eq 'dns' -and $_.Group -ne 'Интернет' })
    if ($dns -and -not $s.dnsSecure) { P ('##DNSHINT ' + (($dns | ForEach-Object { $_.Name }) -join ', ')) }
    # всё открывается — запоминаем стратегию для этой сети
    $key = @(Get-CheckGroups $s -NoTelegram)
    if ($s.strategy -and (Get-ZapretState).ServiceRunning -and -not @($r | Where-Object { ($key -contains $_.Group) -and -not $_.Ok }).Count) {
        Save-NetStrategy (Get-NetworkName) $s.strategy
        Send-Stat $s.strategy
    }
    return $r
}

# «Сайт не открывается»: проверить сайт с обходом и без и сделать, что поможет
function Invoke-SiteDoctor($s, [string]$d) {
    $t = [pscustomobject]@{ Group = 'Сайт'; Name = $d; Url = ('https://{0}/' -f $d) }
    $on = (Get-ZapretState).ServiceRunning
    P ('Проверяю {0}{1}...' -f $d, $(if ($on) { ' с обходом' } else { '' }))
    $r = @(Test-Targets @($t) 12)[0]
    if ($r.Ok) {
        if ($on) {
            P 'С обходом сайт открывается.'
            P 'Если в браузере его всё равно нет: обновите страницу (Ctrl+F5) и проверьте, не включён ли в браузере VPN или прокси.'
        } else { P 'Сайт открывается и без обхода — с ним всё в порядке.' }
        return $true
    }

    if (-not $on) {
        P ('Не открывается: {0}.' -f (Get-KindText $r.Kind))
        if ($r.Kind -eq 'dpi') {
            if (Add-ListSite 'list-general-user.txt' $d) { Write-Log ('Добавлен сайт: {0}' -f $d) }
            P 'Добавил сайт в список обхода. Включите обход переключателем и проверьте ещё раз.'
        } elseif ($r.Kind -eq 'dns' -and -not $s.dnsSecure) { P ('##DNSHINT ' + $d) }
        return $false
    }

    # С обходом не открывается. Сначала узнаём, не мешает ли ему сам обход.
    $lock = Enter-AutopickLock
    if (-not $lock) { P 'Сейчас идёт подбор стратегии — проверьте сайт чуть позже.'; return $false }
    $back = $false
    try {
        P 'Проверяю без обхода (он выключится секунд на 15)...'
        Stop-Zapret
        $r0 = @(Test-Targets @($t) 12)[0]
        if ($r0.Ok) {
            # без обхода открывается — значит, мешает обход: исключаем сайт
            Remove-ListSite 'list-general-user.txt' $d
            [void](Add-ListSite 'list-exclude-user.txt' $d)
            Write-Log ('Сайт {0} ломался из-за обхода — добавлен в исключения' -f $d)
        }
        P 'Включаю обход обратно...'
        $back = Install-ZapretService $s.strategy ([bool]$s.telegram)
    } finally {
        # что бы ни случилось — обход должен вернуться
        if (-not $back) { try { $back = Install-ZapretService $s.strategy ([bool]$s.telegram) } catch {} }
        Exit-NamedLock $lock
    }
    if (-not $back) { P 'Обход не включился — нажмите переключатель ещё раз.'; return $false }

    if ($r0.Ok) {
        $r2 = @(Test-Targets @($t) 12)[0]
        if ($r2.Ok) { P 'Готово: сайт ломался из-за обхода. Добавил его в исключения — теперь он открывается, а обход его не трогает.' ; return $true }
        P 'Без обхода сайт открывается, а с обходом — нет, даже после исключения. Добавил его в исключения; если не помогло, попробуйте «Подобрать заново».'
        return $false
    }
    switch ($r.Kind) {
        'dns' {
            P 'Адрес сайта не находится или подменён провайдером.'
            if ($s.dnsSecure) { P 'Защищённый DNS уже включён — похоже, сайт сейчас просто не работает.' }
            else { P 'Должен помочь «Защищённый DNS» в настройках.'; P ('##DNSHINT ' + $d) }
            return $false
        }
        'ip' {
            P 'Сервер сайта недоступен совсем: заблокирован сам адрес (или сайт не работает).'
            P 'Обход тут не поможет — такой сайт откроется только через VPN.'
            return $false
        }
    }
    if (@('list-general.txt', 'list-google.txt', 'list-general-user.txt' | Where-Object { Test-ListHas $_ $d }).Count) {
        P 'Сайт уже в списке обхода, но соединение всё равно обрывают.'
        P 'Попробуйте «Подобрать заново»: другой способ обхода может с ним справиться.'
        return $false
    }
    if (Test-ListHas 'list-exclude-user.txt' $d) {
        Remove-ListSite 'list-exclude-user.txt' $d
        P 'Этот сайт был в ваших исключениях — убрал его оттуда.'
    }
    [void](Add-ListSite 'list-general-user.txt' $d)
    Write-Log ('Добавлен сайт: {0}' -f $d)
    P 'Соединение обрывают — добавил сайт в список обхода и перезапускаю...'
    if (-not (Install-ZapretService $s.strategy ([bool]$s.telegram))) { P 'Обход не включился — нажмите переключатель ещё раз.'; return $false }
    $r2 = @(Test-Targets @($t) 12)[0]
    if ($r2.Ok) { P ('Готово: {0} теперь открывается.' -f $d); return $true }
    P 'Добавил сайт в список, но он пока не открывается. Попробуйте «Подобрать заново»: другой способ может справиться.'
    return $false
}

# «Проверить»: по шагам ищет, что мешает, и в конце говорит одну фразу — что делать.
# ##VERDICT код|текст — окно по коду показывает экран с нужной кнопкой.
function Invoke-Doctor($s) {
    function V([string]$code, [string]$text) { P ''; P ('Итог: ' + $text); P ('##VERDICT ' + $code + '|' + $text) }
    P 'Проверяю по шагам: интернет, файлы обхода, другие программы, VPN, сайты и скорость YouTube (до 40 секунд).'
    $pf = Test-Preflight
    if ($pf.Unsupported) { P ('[-] ' + $pf.Unsupported); V 'unsupported' $pf.Unsupported; return $true }
    if (-not $pf.Internet) {
        P '[-] Не открываются даже ya.ru и vk.com.'
        V 'nointernet' 'Интернета нет совсем — дело не в обходе. Проверьте Wi-Fi или кабель, перезагрузите роутер.'
        return $true
    }
    P '[+] Интернет есть.'
    if ($pf.Missing) {
        P ('[-] Нет файлов обхода: {0}.' -f ($pf.Missing -join ', '))
        V 'nofiles' 'Антивирус удалил файлы обхода. Нажмите «Вернуть файлы» — программа скачает их заново и добавит исключение.'
        return $true
    }
    P '[+] Файлы обхода на месте.'
    if ($pf.Conflicts) {
        P ('[-] Мешает: {0}.' -f ($pf.Conflicts -join ', '))
        V 'conflict' ('Мешает другая программа обхода: {0}. Выключите или удалите её — два обхода сразу ломают друг друга.' -f ($pf.Conflicts -join ', '))
        return $true
    }
    P '[+] Других программ обхода нет.'
    if ($pf.Vpn) { P ('[!] Включён VPN: {0}.' -f ($pf.Vpn -join ', ')) } else { P '[+] VPN не включён.' }
    $st = Get-ZapretState
    $running = ($st.ServiceRunning -or $st.ProcessRunning)
    if ($running) { P '[+] Обход работает.' } else { P '[!] Обход сейчас выключен — проверяю, что открывается без него.' }

    $r = @(Show-SiteCheck $s)
    $key = @(Get-CheckGroups $s -NoTelegram)
    $fail = @($r | Where-Object { ($key -contains $_.Group) -and -not $_.Ok })
    $names = (@($fail | ForEach-Object { $_.Group } | Select-Object -Unique) -join ' и ')

    if (-not $running) {
        if ($s.pauseReason) { V 'paused' $(if ($s.pauseReason -eq 'vpn') { 'Обход на паузе, пока включён VPN. Если нужен сейчас — нажмите «Продолжить».' } else { 'Обход на паузе. Нажмите «Продолжить», чтобы включить его сейчас.' }) }
        elseif (-not $fail.Count) { V 'okoff' 'Обход выключен, но всё и так открывается. Включите его, если что-то начнёт тормозить.' }
        elseif ($s.wantedOn) { V 'stopped' ('Обход должен работать, но не запущен, поэтому не открывается {0}. Нажмите «Включить обход».' -f $names) }
        else { V 'off' ('Обход выключен, поэтому не открывается {0}. Нажмите «Включить обход».' -f $names) }
        return $true
    }

    # выбранные игры: их серверы проверялись вместе с сайтами
    if (-not $fail.Count) {
        $games = @(Get-GameGroups $s)
        $gfail = @($r | Where-Object { ($games -contains $_.Group) -and -not $_.Ok })
        if ($gfail.Count -and $s.wantedOn -and (Get-ZapretState).ServiceRunning) {
            $gn = (@($gfail | ForEach-Object { $_.Group } | Select-Object -Unique) -join ' и ')
            if (@($gfail | Where-Object { $_.Kind -ne 'ip' }).Count -eq 0) { V 'ip' ('{0}: серверы игры недоступны совсем — заблокирован сам адрес. Обход тут бессилен, поможет только VPN.' -f $gn) }
            elseif (@($gfail | Where-Object { $_.Kind -eq 'dns' }).Count -and -not $s.dnsSecure) { V 'dns' ('{0}: провайдер подменяет адреса серверов игры. Нажмите «Включить защищённый DNS».' -f $gn) }
            else { V 'repick' ('YouTube и Discord работают, а {0} не отвечает. Нажмите «Подобрать заново» — подбор поищет способ, с которым работает и игра.' -f $gn) }
            return $true
        }
    }
    if ($fail.Count) {
        $kinds = @($fail | ForEach-Object { $_.Kind } | Select-Object -Unique)
        if ($pf.Vpn) { V 'vpn' ('Не открывается {0}, а включён VPN ({1}) — он может мешать обходу. Выключите VPN и нажмите «Проверить» ещё раз.' -f $names, ($pf.Vpn -join ', ')) }
        elseif ($kinds -contains 'dpi') { V 'repick' ('Не открывается {0} — провайдер научился обходить нынешний способ. Нажмите «Подобрать заново».' -f $names) }
        elseif ($kinds -contains 'dns' -and -not $s.dnsSecure) { V 'dns' ('Провайдер подменяет адреса сайтов ({0}). Нажмите «Включить защищённый DNS».' -f $names) }
        elseif ($kinds -contains 'ip') { V 'ip' ('{0}: сервер недоступен совсем — заблокирован сам адрес. Обход тут бессилен, поможет только VPN.' -f $names) }
        else { V 'repick' ('Не открывается {0}. Нажмите «Подобрать заново».' -f $names) }
        return $true
    }

    # через VPN скорость меряется у VPN, а не у обхода
    if ($pf.Vpn) { V 'okvpn' ('Всё открывается, но включён VPN ({0}) — сейчас работает он, а не обход.' -f ($pf.Vpn -join ', ')); return $true }
    if ($s.checkYouTube) {
        P ''
        P 'Меряю скорость YouTube (до 10 секунд)...'
        $sp = Measure-YoutubeSpeed
        P ('Скорость YouTube: {0}.' -f (Get-SpeedText $sp))
        if ($sp -ge 0) { Save-YoutubeSpeed $sp; P ('##SPEED ' + (Get-SpeedClass $sp)) }
        if ($sp -ge 0 -and $sp -lt $SpeedSlow) {
            # медленный сам интернет или именно YouTube? Сравниваем с сайтом, который никто не замедляет
            $base = Measure-DownloadSpeed $BaselineUrl
            if ($base -ge 0) { P ('Для сравнения, обычный сайт (зеркало Яндекса): {0}.' -f $(if ($base -ge 1024) { '{0:N1} МБ/с' -f ($base / 1024) } else { '{0:N0} КБ/с' -f $base })) }
            if ($base -ge 0 -and $base -lt [math]::Max($SpeedSlow * 2, $sp * 2)) {
                V 'slownet' 'Всё открывается, но интернет сам по себе медленный — YouTube тут не исключение, обход не поможет.'
            } else {
                V 'slow' 'YouTube открывается, но медленно: провайдер его замедляет. Нажмите «Подобрать быстрее» — программа поищет способ, с которым видео идёт без рывков.'
            }
            return $true
        }
    }
    V 'ok' 'Всё работает. Если не открывается какой-то сайт — впишите его в поле «Сайт не открывается?».'
    return $true
}

# ---------- перенос на другой компьютер ----------
# Файл «мои настройки»: стратегия, галочки, свои сайты, запомненные сети. Ничего, что привязано к этому
# компьютеру (журнал, история, пауза, адреса DNS адаптеров, секрет прокси Telegram), в файл не попадает.
$script:CfgKeys = @('strategy', 'telegram', 'wantedOn', 'watchdog', 'watchdogMinutes', 'tgProxy', 'autoUpdate',
    'checkYouTube', 'checkDiscord', 'games', 'gameList', 'dnsSecure', 'goodStrategies', 'vpnPause', 'netRemember',
    'netStrategies', 'notices', 'shareStats')

function Get-UserListSites([string]$name) {
    $file = Join-Path $RealRoot ('lists\' + $name)
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    return @(Get-Content -LiteralPath $file -Encoding UTF8 | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') -and $_ -ne 'domain.example.abc' })
}

function Export-MySettings($s) {
    $c = [ordered]@{}
    foreach ($k in $CfgKeys) { $c[$k] = $s[$k] }
    $c.tray = [bool](Test-TrayAutostart)
    $c.defender = [bool]((Test-DefenderActive) -and (Test-DefenderExcluded))
    $o = [ordered]@{
        app = 'zapret-improved'; kind = 'my-settings'; v = 1
        version = (Get-AppVersion); saved = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        settings = $c
        sites = [ordered]@{ general = @(Get-UserListSites 'list-general-user.txt'); exclude = @(Get-UserListSites 'list-exclude-user.txt') }
    }
    [IO.File]::WriteAllText($Arg, ($o | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    Write-Log ('Настройки сохранены в файл {0}' -f $Arg)
    P ('Сохранено: {0}' -f $Arg)
    P 'На новом компьютере установите программу и нажмите «Загрузить из файла» (на первом экране или в «Ещё настройках»).'
    P '##SUMMARY Настройки сохранены в файл'
    return $true
}

function Import-MySettings($s) {
    $j = $null
    try { $j = [IO.File]::ReadAllText($Arg, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch {}
    if (-not $j -or $j.app -ne 'zapret-improved' -or $j.kind -ne 'my-settings' -or -not $j.settings) {
        P 'Это не файл настроек «Улучшенного запрета». Его делает кнопка «Сохранить в файл» в «Ещё настройках».'
        return $false
    }
    $c = $j.settings
    $has = { param($k) ($c.PSObject.Properties.Name -contains $k) -and ($null -ne $c.$k) }
    P ('Файл настроек от {0} (версия программы {1}).' -f $j.saved, $j.version)

    # Защитник — первым, пока он не тронул файлы обхода
    if ((& $has 'defender') -and $c.defender -and (Test-DefenderActive)) {
        if (Add-DefenderExclusion) { P 'Папка программы добавлена в исключения Защитника Windows.' }
    }
    if ((& $has 'games') -and [bool]$c.games -ne [bool]$s.games) { Set-GamesMode ([bool]$c.games) }

    $s = Get-Settings
    foreach ($k in @('checkYouTube', 'checkDiscord', 'vpnPause', 'netRemember', 'notices', 'shareStats', 'telegram')) {
        if (& $has $k) { $s[$k] = [bool]$c.$k }
    }
    if (& $has 'watchdogMinutes') { $m = 10; [void][int]::TryParse([string]$c.watchdogMinutes, [ref]$m); $s.watchdogMinutes = [math]::Max(5, [math]::Min(240, $m)) }
    if (& $has 'goodStrategies') { $s.goodStrategies = [string]$c.goodStrategies }
    if (& $has 'gameList') { $s.gameList = [string]$c.gameList }
    # запомненные сети: добавляем к тем, что уже есть на этом компьютере
    if ((& $has 'netStrategies') -and $c.netStrategies) {
        try {
            $mine = @{}
            if ($s.netStrategies) { ($s.netStrategies | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $mine[$_.Name] = $_.Value } }
            ($c.netStrategies | ConvertFrom-Json).PSObject.Properties | ForEach-Object { if (-not $mine.ContainsKey($_.Name)) { $mine[$_.Name] = $_.Value } }
            $s.netStrategies = ($mine | ConvertTo-Json -Compress)
        } catch {}
    }
    $strat = [string]$c.strategy
    if ($strat -and -not (Test-StrategyExists $strat)) {
        P ('Стратегии {0} в этой версии запрета нет — подберу новую.' -f (Get-StrategyTitle $strat))
        $strat = ''
    }
    $s.strategy = $strat
    $s.lastPickFailed = ''
    $s.firstSetupDone = $true   # всё нужное включаем здесь, первый подбор больше ничего не включит сам
    Save-Settings $s

    # свои сайты: добавляем к тем, что уже есть
    if ($j.sites) {
        foreach ($pair in @(@('general', 'list-general-user.txt'), @('exclude', 'list-exclude-user.txt'))) {
            Initialize-UserLists
            $list = @(Get-UserListSites $pair[1])
            foreach ($l in @($j.sites.($pair[0]))) { $d = Get-SiteDomain ([string]$l); if ($d -and $list -notcontains $d) { $list += $d } }
            Set-UserList $pair[1] $list
        }
        P ('Свои сайты: через обход — {0}, не трогать — {1}.' -f @($j.sites.general).Count, @($j.sites.exclude).Count)
    }

    # сторож, автообновление, значок у часов
    $on = @()
    if ((& $has 'watchdog') -and $c.watchdog) {
        try { Register-Watchdog ([int]$s.watchdogMinutes); $s.watchdog = $true; $s.watchdogState = ''; $on += 'сторож' } catch { P ('Сторож не включился: ' + $_.Exception.Message) }
    }
    if ((& $has 'autoUpdate') -and $c.autoUpdate) {
        try { Register-AutoUpdate; $s.autoUpdate = $true; $on += 'автообновление' } catch { P ('Автообновление не включилось: ' + $_.Exception.Message) }
    }
    if ((& $has 'tray') -and $c.tray) {
        try { Register-TrayAutostart; $on += 'значок у часов' } catch {}
    }
    Save-Settings $s
    if ($on) { P ('Включено: {0}.' -f ($on -join ', ')) }

    if ((& $has 'dnsSecure') -and $c.dnsSecure -and -not $s.dnsSecure) {
        P 'Включаю защищённый DNS, как было...'
        try { [void](Enable-SecureDns); $s = Get-Settings } catch { P ('Защищённый DNS не включился: ' + $_.Exception.Message) }
    }

    $ok = $true
    $wantOn = -not (& $has 'wantedOn') -or [bool]$c.wantedOn
    if ($wantOn) { P ''; $ok = Turn-On (Get-Settings) }
    else { $ok = Restart-IfOn (Get-Settings) }   # обход здесь уже работал — перезапускаем с новыми настройками
    if ((& $has 'tgProxy') -and $c.tgProxy) {
        $s = Get-Settings
        try { Start-TelegramProxy $s; Save-Settings $s } catch { P ('Прокси для Telegram: ' + $_.Exception.Message) }
    }
    Write-Log ('Настройки загружены из файла {0}' -f $Arg)
    return $ok
}

# Пауза: обход выключен, но программа помнит, что его надо вернуть (по времени или когда выключат VPN)
function Start-Pause($s, [string]$reason, [int]$minutes) {
    # сначала отметка «на паузе», потом остановка: иначе окно успеет сказать «обход остановился»
    $s.pauseReason = $reason
    $s.pausedUntil = $(if ($minutes -gt 0) { (Get-Date).AddMinutes($minutes).ToString('o') } else { '' })
    Save-Settings $s
    Stop-Zapret
}

# Исключение в антивирусе и возврат удалённых файлов. Возвращает $true, если файлы на месте.
function Repair-Antivirus($s) {
    if ((Test-DefenderActive) -and (Test-DefenderExclusionsBlocked)) {
        P 'Этим компьютером управляет организация: администратор запретил добавлять исключения в Защитник.'
        P 'Защитник будет удалять файлы обхода, что бы ни делала программа. Тут поможет только администратор компьютера.'
        return $false
    }
    if (Test-DefenderActive) {
        if (Add-DefenderExclusion) { P 'Папка программы в исключениях Защитника Windows: он больше не будет удалять файлы обхода.' }
        else { P 'Не получилось добавить исключение в Защитник (подробности в журнале). Добавьте папку вручную: Безопасность Windows → Защита от вирусов и угроз → Управление настройками → Исключения.' }
    }
    $others = @(Get-OtherAntivirus)
    if ($others.Count) {
        P 'У вас стоит другой антивирус. В него исключение нужно добавить вручную, иначе он снова удалит файлы:'
        foreach ($a in $others) { P ('  ' + (Get-AntivirusHint $a)) }
        P '  (названия пунктов в вашей версии могут немного отличаться)'
    }
    $miss = @(Get-MissingCoreFiles)
    if (-not $miss.Count) {
        if (-not $others.Count) { P 'Файлы обхода на месте.' }
        return $true
    }
    P ('Антивирус удалил: {0}.' -f ($miss -join ', '))
    $n = Restore-ZapretFiles { param($t) P $t }
    Start-Sleep -Seconds 5   # Защитник удаляет не сразу — смотрим, остались ли файлы
    $miss = @(Get-MissingCoreFiles)
    if ($miss.Count) {
        P ('Файлы снова пропали: {0}. Их удаляет антивирус — добавьте исключение (см. выше) и нажмите ещё раз.' -f ($miss -join ', '))
        return $false
    }
    P ('Готово: вернул файлов — {0}.' -f $n)
    return $true
}

function Turn-On($s) {
    $miss = @(Get-MissingCoreFiles)
    if ($miss.Count) {
        P ('Нет файлов обхода: {0}. Скорее всего, их удалил антивирус.' -f ($miss -join ', '))
        P '##RESULT nofiles'
        return $false
    }
    if (Test-DriverRebootNeeded $s) {
        P 'Драйвер WinDivert занят после прежнего запуска. Перезагрузите Windows, затем включите обход снова.'
        P '##RESULT driver'
        return $false
    }
    if (-not $s.strategy) {
        P 'Стратегия ещё не выбрана — сначала подберу её автоматически.'
        & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -Fast -ProgressFile $Out | Out-Null
        return ((Get-ZapretState).ServiceRunning)
    }
    P ('Включаю обход ({0})...' -f (Get-StrategyTitle $s.strategy))
    Clear-Pause $s
    if (Install-ZapretService $s.strategy ([bool]$s.telegram)) {
        $s.wantedOn = $true; Save-Settings $s
        Write-Log ('Включён обход: {0}' -f (Get-StrategyTitle $s.strategy))
        P 'Готово: обход работает и будет включаться сам при запуске компьютера.'
        [void](Show-SiteCheck $s)
        return $true
    }
    Write-Log ('Ошибка: служба со стратегией {0} не запустилась' -f (Get-StrategyTitle $s.strategy))
    if ($LastStartError) { P ('Служба не запустилась: {0}.' -f $LastStartError); P ('##WHY ' + $LastStartError) }
    else { P 'Служба не запустилась. Чаще всего помогает перезагрузка компьютера. Можно также подобрать стратегию заново.' }
    if ((Get-Settings).driverStuck) { P '##RESULT driver' } else { P '##RESULT servicefail' }
    return $false
}

function Restart-IfOn($s) {
    if ($s.wantedOn -and $s.strategy -and -not $s.pauseReason) {
        P 'Перезапускаю обход с новой настройкой...'
        if (Install-ZapretService $s.strategy ([bool]$s.telegram)) { P 'Готово.' }
    else { P ('Служба не запустилась{0}' -f $(if ($LastStartError) { ': ' + $LastStartError + '.' } else { '.' })); return $false }
    }
    return $true
}

# Прокси для Telegram: скачать при необходимости, запустить, автозапуск, один раз открыть ссылку в Telegram
function Start-TelegramProxy($s) {
    if (-not (Test-TgInstalled)) { [void](Update-TgProxy { param($t) P $t }) }
    P 'Запускаю прокси для Telegram...'
    if (-not (Start-TgProxy)) { throw 'прокси для Telegram не запустился (возможно, его заблокировал антивирус)' }
    Set-TgAutostart $true
    $s.tgProxy = $true
    P ('Прокси для Telegram работает и будет запускаться сам при входе в Windows.')
    if (-not $s.tgLinked) {
        $link = Get-TgLink
        if ($link) {
            P 'Открываю Telegram: в нём появится окно с прокси — нажмите «Подключиться».'
            try { Start-Process $link; $s.tgLinked = $true } catch { P ('Telegram не открылся: ' + $_.Exception.Message + '. Нажмите «Подключить Telegram» в окне программы.') }
        }
    }
}

function Stop-TelegramProxy($s) {
    Stop-TgProxy
    Set-TgAutostart $false
    $wasLinked = [bool]$s.tgLinked
    $s.tgProxy = $false
    if ($wasLinked) {
        P ''
        P 'ВАЖНО: в самом Telegram прокси остался в настройках, и без него Telegram не подключится.'
        P 'Отключите его там: Настройки → Продвинутые настройки → Тип соединения → «Без прокси».'
        $s.tgLinked = $false
    }
}

# Первый запуск: проверка перед стартом, быстрый подбор, включение выбранного
# Arg: через запятую — что отмечено на первом экране (youtube, discord, telegram, games, watchdog, update, tray, force)
function Invoke-FirstRun($s) {
    $want = @($Arg -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
    P 'Проверяю компьютер перед стартом...'
    $pf = Test-Preflight
    if ($pf.Unsupported) {
        P $pf.Unsupported
        P ('##WHY ' + $pf.Unsupported)
        P '##RESULT unsupported'
        return $false
    }
    # исключение в Защитнике — до первого запуска winws, пока антивирус его не тронул
    if ($want -contains 'defender' -and (Test-DefenderActive)) {
        if (Add-DefenderExclusion) { P 'Папка программы добавлена в исключения Защитника Windows.' }
    }
    if ($pf.Missing) {
        P ('Не хватает файлов: {0}' -f ($pf.Missing -join ', '))
        P '##RESULT nofiles'
        return $false
    }
    if (-not $pf.Internet) { P 'Нет подключения к интернету.'; P '##RESULT nointernet'; return $false }
    if (($pf.Conflicts -or $pf.Vpn) -and ($want -notcontains 'force')) {
        if ($pf.Conflicts) { P ('##PREFLIGHT conflict ' + ($pf.Conflicts -join ', ')) }
        if ($pf.Vpn) { P ('##PREFLIGHT vpn ' + ($pf.Vpn -join ', ')) }
        P '##RESULT conflict'
        return $false
    }
    P 'Всё в порядке: интернет есть, файлы на месте, мешающих программ нет.'

    $s.checkYouTube = ($want -contains 'youtube')
    $s.checkDiscord = ($want -contains 'discord')
    $s.telegram = ($want -contains 'telegram')
    $s.firstRunWant = (@('watchdog', 'update', 'tray') | Where-Object { $want -contains $_ }) -join ','
    if (-not $s.firstRunWant) { $s.firstRunWant = 'none' }
    Save-Settings $s
    if ($want -contains 'games') { Set-GamesMode $true } elseif ($s.games) { Set-GamesMode $false }

    P ''
    & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -Fast -ProgressFile $Out | Out-Null
    $s = Get-Settings
    if (-not (Get-ZapretState).ServiceRunning) { return $false }

    if ($want -contains 'telegram') {
        try { Start-TelegramProxy $s; Save-Settings $s } catch { P ('Прокси для Telegram: ' + $_.Exception.Message) }
    }
    try { [void](Register-LaunchTask) } catch {}
    [void](Show-SiteCheck $s)
    return $true
}

# Пауза, пауза из-за VPN и возврат. Под той же блокировкой, что подбор: окно и сторож могут
# решить это одновременно, а подбор, закончившись, включил бы обход посреди паузы.
function Invoke-PauseAction([string]$what) {
    $lk = Enter-NamedLock 'autopick' 90000
    if (-not $lk) { P 'Сейчас идёт подбор стратегии — попробуйте чуть позже.'; return $false }
    try {
        $s = Get-Settings
        switch ($what) {
            'pause' {
                # Arg — минуты; пауза из значка у часов
                $m = 30; [void][int]::TryParse($Arg, [ref]$m)
                if (-not $s.wantedOn -or -not (Get-ZapretState).ServiceRunning) { P 'Обход и так выключен.'; return $false }
                Start-Pause $s 'timer' $m
                Write-Log ('Обход на паузе на {0} мин' -f $m)
                P ('Обход на паузе до {0}. Потом включится сам; вернуть раньше — «Продолжить» в значке у часов.' -f (Get-Date).AddMinutes($m).ToString('HH:mm'))
                return $true
            }
            'vpnpause' {
                # включили VPN: обход ему мешает и не нужен — встаёт на паузу, пока VPN не выключат
                if (-not $s.wantedOn -or $s.pauseReason -eq 'vpn' -or $s.vpnOverride) { return $true }
                Start-Pause $s 'vpn' 0
                $msg = 'Включён VPN — обход на паузе. Вернётся сам, когда VPN выключат.'
                if ($Arg -eq 'notice') { Add-Notice $msg } else { Write-Log 'Включён VPN — обход на паузе' }
                P $msg
                return $true
            }
            'resume' {
                if (-not $s.pauseReason) { P 'Обход не на паузе.'; return $true }
                $was = $s.pauseReason
                Clear-Pause $s; Save-Settings $s
                if (-not ($s.wantedOn -and $s.strategy)) { return $true }
                if (Install-ZapretService $s.strategy ([bool]$s.telegram)) {
                    $msg = $(if ($was -eq 'vpn') { 'VPN выключен — обход снова работает.' } else { 'Пауза закончилась — обход снова работает.' })
                    if ($Arg -eq 'notice') { Add-Notice $msg } else { Write-Log $msg }
                    P $msg
                    return $true
                }
                P ('Обход не включился{0}' -f $(if ($LastStartError) { ': ' + $LastStartError + '.' } else { '. Нажмите переключатель ещё раз.' }))
                return $false
            }
        }
    } finally { Exit-NamedLock $lk }
}

$ok = $true
try {
    if (-not (Test-Admin)) { throw 'нужны права администратора' }
    $s = Get-Settings
    switch ($Action) {
        'on'       { $ok = Turn-On $s }
        'off'      {
            Stop-Zapret -Full
            $s.wantedOn = $false; Clear-Pause $s; Save-Settings $s
            Write-Log 'Обход выключен вручную'
            P 'Обход выключен, автозапуск убран.'
        }
        'apply'    {
            if (-not (Test-StrategyExists $Arg)) { throw "нет файла стратегии $Arg" }
            $s.strategy = $Arg; Save-Settings $s
            $ok = Turn-On $s
        }
        'autopick' {
            # Arg 'fast' — быстрый подбор, иначе полный перебор
            if ($Arg -eq 'fast') { & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -Fast -ProgressFile $Out | Out-Null }
            else { & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -ProgressFile $Out | Out-Null }
            if ($LASTEXITCODE -eq 3) { $ok = $false }
            if ((Get-ZapretState).ServiceRunning) { [void](Show-SiteCheck (Get-Settings)) }
        }
        'firstrun' { $ok = Invoke-FirstRun $s }
        'check'    { $ok = Invoke-Doctor $s }
        'ping'     {
            $groups = @('Интернет', 'YouTube', 'Discord')
            if ($s.telegram) { $groups += 'Telegram' }
            $pt = @(Get-PingTargets $null | Where-Object { ($groups -contains $_.Group) -or (@('Интернет', 'YouTube', 'Discord', 'Telegram') -notcontains $_.Group) })
            if (-not $pt) { throw 'список адресов improved\ping-targets.txt пуст' }
            P ('Проверяю пинг: {0} адресов, по 4 запроса (около 10 секунд)...' -f $pt.Count)
            $r = Test-PingTargets $pt 4
            P ''
            Get-PingLines $r | ForEach-Object { P $_ }
            Get-PingSummary $r | ForEach-Object { P $_ }
        }
        'checkgroups' {
            # для чего обход: YouTube / Discord (влияет на подбор и сторожа, перезапуск не нужен)
            $g = @($Arg -split ',' | ForEach-Object { $_.Trim().ToLower() })
            $s.checkYouTube = ($g -contains 'youtube')
            $s.checkDiscord = ($g -contains 'discord')
            $s.lastPickFailed = ''
            Save-Settings $s
            Write-Log ('Для чего обход: {0}' -f ((Get-CheckGroups $s -NoTelegram) -join ', '))
            P ('Буду следить за: {0}.' -f ((Get-CheckGroups $s -NoTelegram) -join ', '))
        }
        'games'    {
            $on = ($Arg -eq '1')
            Set-GamesMode $on
            $s = Get-Settings
            if ($on) {
                P 'Обход для игр включён: все игровые порты и полный список адресов.'
                P 'Если интернет или игры стали работать хуже — снимите галочку «Игры».'
            } else { P 'Обход для игр выключен.' }
            $ok = Restart-IfOn $s
        }
        'gamelist' {
            # Arg: выбранные игры через запятую; «-» — обход для игр без проверки конкретных; пусто — выключить
            $list = @($Arg -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' })
            $on = ($Arg.Trim().Length -gt 0)
            $changed = ([bool]$s.games -ne $on)
            $s.gameList = ($list -join ','); Save-Settings $s
            if ($changed) { Set-GamesMode $on }
            $s = Get-Settings
            if (-not $on) { P 'Обход для игр выключен.' }
            else { P 'Обход для игр включён: все игровые порты и полный список адресов.' }
            # перезапуск нужен, только если включили или выключили сам режим: от списка игр обход не зависит
            if ($changed) { $ok = Restart-IfOn $s }
            $gg = @(Get-GameGroups $s)
            if ($gg.Count) { P ('Слежу за серверами: {0}.' -f ($gg -join ', ')) }
            if ($gg.Count -and $ok -and (Get-ZapretState).ServiceRunning) {
                $r = @(Show-SiteCheck $s)
                P ''
                $fail = $false
                foreach ($g in $gg) {
                    $bad = @($r | Where-Object { $_.Group -eq $g -and -not $_.Ok })
                    if (-not $bad) { P ('{0}: серверы отвечают.' -f $g) }
                    else { $fail = $true; P ('{0}: не отвечает {1} — {2}.' -f $g, (($bad | ForEach-Object { $_.Name }) -join ', '), (Get-KindText $bad[0].Kind)) }
                }
                if ($fail) { P 'Нажмите «Подобрать заново»: подбор будет искать способ, с которым работают и выбранные игры.' }
            }
        }
        'tgall'    {
            # одна галочка Telegram: обход для сайтов Telegram + прокси для приложения
            if ($Arg -eq '1') {
                $s.telegram = $true; Save-Settings $s
                Write-Log 'Telegram включён (сайты + прокси)'
                $ok = Restart-IfOn $s
                Start-TelegramProxy $s
                Save-Settings $s
            } else {
                $s.telegram = $false
                Stop-TelegramProxy $s
                Save-Settings $s
                Write-Log 'Telegram выключен (сайты + прокси)'
                P 'Telegram выключен.'
                $ok = Restart-IfOn $s
            }
        }
        'tglink'   {
            if (-not (Test-TgRunning)) { Start-TelegramProxy $s; Save-Settings $s }
            $link = Get-TgLink
            if (-not $link) { throw 'не нашёл настройки прокси' }
            try {
                Start-Process $link
                P 'Открываю Telegram: в появившемся окне нажмите «Подключиться».'
                $s.tgLinked = $true; Save-Settings $s
            } catch {
                P 'Telegram не открылся. Настройте вручную: Настройки → Продвинутые → Тип соединения → Прокси →'
                P '  тип MTProto, сервер 127.0.0.1, порт 1443, секрет — из ссылки ниже (после secret=):'
                P ('  ' + $link)
            }
        }
        'dns'      {
            if ($Arg -eq '1') {
                P 'Включаю защищённый DNS (Cloudflare 1.1.1.1 и Google 8.8.8.8)...'
                $r = Enable-SecureDns
                P ('Готово: {0}.' -f ($r.Adapters -join ', '))
                if ($r.Encrypted) { P 'Запросы к DNS шифруются (DNS over HTTPS) — провайдер не сможет подменить адреса сайтов.' }
                else { P 'В этой версии Windows шифрование DNS недоступно, но DNS провайдера больше не используется.' }
                P 'В браузере тоже можно включить: Настройки → Конфиденциальность → «Безопасный DNS».'
                Start-Sleep -Seconds 2   # дать Windows применить новые DNS
                Clear-DnsClientCache -ErrorAction SilentlyContinue
                [void](Show-SiteCheck (Get-Settings))
            } else {
                Disable-SecureDns
                P 'Защищённый DNS выключен, прежние настройки сети возвращены.'
            }
        }
        'telegram' {
            $s.telegram = ($Arg -eq '1'); Save-Settings $s
            Write-Log ('Telegram в обходе: {0}' -f $(if ($s.telegram) { 'включён' } else { 'выключен' }))
            $ok = Restart-IfOn $s
        }
        'addsite'  {
            $d = Add-UserSite $Arg
            if ($null -eq $d) { P 'Это не похоже на адрес сайта. Пример: rutracker.org'; $ok = $false }
            elseif ($d -eq '') { P 'Этот сайт уже есть в списке.' }
            else { P ('Добавлено: {0} (и все его поддомены).' -f $d); $ok = Restart-IfOn $s }
        }
        'site'     {
            # «Сайт не открывается»
            $d = Get-SiteDomain $Arg
            if (-not $d) { P 'Это не похоже на адрес сайта. Пример: rutracker.org'; $ok = $false }
            else { $ok = Invoke-SiteDoctor $s $d }
        }
        'lists'    {
            # свои списки из окна: Arg — папка с general.txt и exclude.txt (по сайту в строке)
            $n = @{}
            foreach ($pair in @(@('general.txt', 'list-general-user.txt'), @('exclude.txt', 'list-exclude-user.txt'))) {
                $src = Join-Path $Arg $pair[0]
                if (-not (Test-Path -LiteralPath $src)) { continue }
                $good = @(); $bad = @()
                foreach ($l in @(Get-Content -LiteralPath $src -Encoding UTF8)) {
                    if (-not $l.Trim()) { continue }
                    $d = Get-SiteDomain $l
                    if ($d) { if ($good -notcontains $d) { $good += $d } } else { $bad += $l.Trim() }
                }
                Set-UserList $pair[1] $good
                $n[$pair[0]] = $good.Count
                if ($bad) { P ('Пропустил — не похоже на адрес сайта: {0}' -f ($bad -join ', ')) }
            }
            Remove-Item -LiteralPath $Arg -Recurse -Force -ErrorAction SilentlyContinue
            Write-Log ('Свои списки сохранены: через обход {0}, исключений {1}' -f $n['general.txt'], $n['exclude.txt'])
            P ('Сохранено: через обход — {0}, не трогать — {1}.' -f $n['general.txt'], $n['exclude.txt'])
            $ok = Restart-IfOn $s
        }
        'sharecode' {
            # вставили код друга: та же стратегия и те же настройки, без подбора
            $c = Read-ShareCode $Arg
            if (-not $c) { P 'Код не распознан. Он должен начинаться с ZAPRET- — скопируйте его целиком.'; $ok = $false }
            elseif (-not (Test-StrategyExists $c.Strategy)) {
                P ('В вашей версии запрета нет стратегии {0}.' -f (Get-StrategyTitle $c.Strategy))
                P 'Обновите запрет (Настройки → «Проверить сейчас») и вставьте код ещё раз — или нажмите «Подобрать заново».'
                $ok = $false
            } else {
                P ('Код от друга: {0}.' -f (Get-StrategyTitle $c.Strategy))
                if ([bool]$s.games -ne $c.Games) { Set-GamesMode $c.Games; P ('Обход для игр {0}.' -f $(if ($c.Games) { 'включён' } else { 'выключен' })) }
                $s = Get-Settings
                if ($c.YouTube -or $c.Discord) { $s.checkYouTube = $c.YouTube; $s.checkDiscord = $c.Discord }
                $s.strategy = $c.Strategy
                $s.lastPickFailed = ''
                Save-Settings $s
                Write-Log ('Применён код друга: {0}' -f (Get-StrategyTitle $c.Strategy))
                $ok = Turn-On $s
                if ($c.Dns -and -not $s.dnsSecure) {
                    P 'У друга включён «Защищённый DNS» — если что-то не открывается, включите его тоже.'
                    P '##DNSHINT код друга'
                }
            }
        }
        'exportcfg' { $ok = Export-MySettings $s }
        'importcfg' { $ok = Import-MySettings $s }
        'pause'    { $ok = Invoke-PauseAction 'pause' }
        'vpnpause' { $ok = Invoke-PauseAction 'vpnpause' }
        'resume'   { $ok = Invoke-PauseAction 'resume' }
        'tgupdate' {
            $was = Update-TgProxy { param($t) P $t }
            if ($was -or $s.tgProxy) {
                P 'Перезапускаю прокси...'
                if (Start-TgProxy) { P 'Готово.' } else { P 'Прокси не запустился.'; $ok = $false }
            }
        }
        'update'   {
            & (Join-Path $PSScriptRoot 'update.ps1') -ProgressFile $Out | Out-Null
            if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 10) { $ok = $false }
        }
        'youtubews' {
            if (@('auto', 'disabled', 'ws-fake') -notcontains $Arg) { throw 'Неизвестный режим YouTube WS' }
            if ((Get-ZapretEngineName) -ne 'winws2.exe') { P 'YouTube WS появится после обновления Zapret до версии 2.0.0.'; $ok = $false; break }
            $s.youtubeWs = $Arg; Save-Settings $s
            $title = switch ($Arg) { 'auto' { 'автоматически' } 'disabled' { 'выключен' } 'ws-fake' { 'усиленный режим' } }
            Write-Log ('YouTube WS: ' + $title)
            P ('YouTube WS: {0}. Обход перезапускается с новой настройкой.' -f $title)
            $ok = Restart-IfOn $s
        }
        'dismissother' {
            $s.ignoreOtherInstalls = $true; $s.otherInstalls = ''; Save-Settings $s
            P 'Эта копия оставлена с текущими настройками. Другую папку не запускайте одновременно с ней.'
        }
        'migrate' {
            $other = Normalize-Path $Arg
            if (-not $other -or $other -ieq (Normalize-Path $RealRoot) -or -not (Test-Path -LiteralPath (Join-Path $other 'improved\settings.json'))) { throw 'Папка другой установки не найдена' }
            $j = [IO.File]::ReadAllText((Join-Path $other 'improved\settings.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
            P ('Переношу стратегию, выбранные сайты и свои списки из {0}...' -f $other)
            Stop-Zapret -Full
            foreach ($name in 'list-general-user.txt', 'list-exclude-user.txt', 'ipset-exclude-user.txt') {
                $src = Join-Path $other ('lists\' + $name)
                if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $RealRoot ('lists\' + $name)) -Force }
            }
            foreach ($key in 'strategy', 'telegram', 'wantedOn', 'checkYouTube', 'checkDiscord', 'games', 'gameList', 'youtubeWs', 'netRemember', 'netStrategies') {
                if ($j.PSObject.Properties.Name -contains $key -and $null -ne $j.$key) { $s[$key] = $j.$key }
            }
            $s.ignoreOtherInstalls = $true; $s.otherInstalls = ''
            Save-Settings $s
            [void](Initialize-Junction)
            [void](Register-LaunchTask)
            if ($s.watchdog) { Register-Watchdog ([int]$s.watchdogMinutes) }
            if ($s.autoUpdate) { Register-AutoUpdate }
            if (Test-TrayAutostart) { Register-TrayAutostart }
            Write-Log ('Настройки перенесены из другой копии: ' + $other)
            P 'Готово. Старая папка сохранена и не удаляется — не запускайте её одновременно с этой.'
            if ($s.wantedOn -and $s.strategy) { $ok = Turn-On $s }
        }
        'repair'   {
            $ok = Repair-Zapret { param($t) P $t }
            $s = Get-Settings
            if (-not $ok -and -not $s.driverStuck -and $s.wantedOn) {
                & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -Fast -ProgressFile $Out | Out-Null
                $ok = (Get-ZapretState).ServiceRunning
            } elseif ($ok -and $s.wantedOn -and -not $s.strategy) {
                & (Join-Path $PSScriptRoot 'autopick.ps1') -Install -Fast -ProgressFile $Out | Out-Null
                $ok = (Get-ZapretState).ServiceRunning
            }
            if ((Get-Settings).driverStuck) { P '##RESULT driver' }
            elseif ($ok -and -not $s.wantedOn) { P 'Остатки службы и драйвера очищены. Обход оставлен выключенным.' }
        }
        'antivirus' {
            # кнопка «Исключение в антивирусе» / «Вернуть файлы»
            $had = @(Get-MissingCoreFiles).Count -gt 0
            $ok = Repair-Antivirus $s
            if ($ok -and $had) {
                $s = Get-Settings
                if ($s.wantedOn -and $s.strategy) { $ok = Turn-On $s }
                else { P 'Обход сейчас выключен — включите его, когда понадобится.' }
            }
        }
        'startup'  {
            # при открытии окна: ссылка C:\zapret-improved, файлы своих списков, донастройка прежней установки
            [void](Initialize-Junction)
            Initialize-UserLists
            if (-not $s.ignoreOtherInstalls) {
                $other = @(Get-OtherInstallRoots)
                if (($other -join '|') -ne $s.otherInstalls) { $s.otherInstalls = ($other -join '|'); Save-Settings $s }
            }
            if (Test-InstallNeedsRepair) { Repair-Install }
        }
        'watchdog' {
            # Arg: интервал в минутах (5-240) или 0 — выключить
            $m = 0; [void][int]::TryParse($Arg, [ref]$m)
            if ($m -gt 0) {
                $m = [math]::Max(5, [math]::Min(240, $m))
                Register-Watchdog $m
                $s.watchdog = $true; $s.watchdogMinutes = $m; $s.watchdogState = ''
                Save-Settings $s
                Write-Log ('Сторож включён, проверка каждые {0} мин' -f $m)
                P ('Сторож включён: проверка каждые {0} мин, после включения компьютера, выхода из сна и смены сети.' -f $m)
            } else {
                Unregister-Watchdog
                $s.watchdog = $false; Save-Settings $s
                Write-Log 'Сторож выключен'
                P 'Сторож выключен.'
            }
        }
        'autoupdate' {
            if ($Arg -eq '1') {
                Register-AutoUpdate
                $s.autoUpdate = $true; Save-Settings $s
                Write-Log 'Автообновление запрета включено'
                P 'Автообновление включено: раз в день и после включения компьютера. Ваши настройки и списки сохраняются.'
            } else {
                Unregister-AutoUpdate
                $s.autoUpdate = $false; Save-Settings $s
                Write-Log 'Автообновление запрета выключено'
                P 'Автообновление выключено.'
            }
        }
        'tray'     {
            if ($Arg -eq '1') { Register-TrayAutostart; P 'Значок у часов будет появляться при входе в Windows.' }
            else { Unregister-TrayAutostart; P 'Значок у часов при входе в Windows отключён.' }
        }
        'report'   {
            # Arg — файл от окна: имя и что не работает (тогда отчёт сразу отправляется автору)
            $send = $null
            if ($Arg -and (Test-Path -LiteralPath $Arg)) {
                try { $send = [IO.File]::ReadAllText($Arg, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch {}
                Remove-Item -LiteralPath $Arg -Force -ErrorAction SilentlyContinue
            }
            P 'Собираю отчёт: журнал, итог подбора, настройки, сведения о Windows и проверку сайтов (около 20 секунд)...'
            $zip = New-SupportReport
            P ('Отчёт сохранён: {0}' -f $zip)
            $cfg = Get-ServiceConfig
            if ($send -and $cfg.Url) {
                if ($send.name) { $s = Get-Settings; $s.reportName = [string]$send.name; Save-Settings $s }
                P ('Отправляю {0}...' -f $cfg.To)
                $err = Send-SupportReport $zip ([string]$send.name) ([string]$send.comment)
                if (-not $err) {
                    Write-Log ('Отчёт отправлен {0}' -f $cfg.To)
                    P ('Готово: отчёт отправлен {0}. Он посмотрит и ответит.' -f $cfg.To)
                    P '##RESULT sent'
                } else {
                    Write-Log ('Отчёт не отправился: {0}' -f $err)
                    P ('Отправить не получилось: {0}.' -f $err)
                    P 'Файл отчёта лежит на рабочем столе — перешлите его сами (например, в Telegram).'
                    try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $zip) } catch {}
                    $ok = $false
                }
            } else {
                P 'Отправьте этот файл тому, кто помогает с программой. Паролей и секрета прокси Telegram в нём нет.'
                try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $zip) } catch {}
            }
        }
        default    { throw "неизвестное действие $Action" }
    }
} catch {
    $ok = $false
    P ('Ошибка: {0}' -f $_.Exception.Message)
    Write-Log ('Ошибка ({0}): {1}' -f $Action, $_.Exception.Message)
}
P ('##DONE ' + $(if ($ok) { 'ok' } else { 'fail' }))
