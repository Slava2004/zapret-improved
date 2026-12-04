# Простое меню на русском для «улучшенного запрета».
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Admin)) {
    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath)
    exit
}

$Host.UI.RawUI.WindowTitle = 'Улучшенный запрет'
try { if ($Host.UI.RawUI.BufferSize.Width -lt 100) { $Host.UI.RawUI.BufferSize = New-Object Management.Automation.Host.Size(100, 3000) } } catch {}

function Pause-Menu { Write-Host ''; [void](Read-Host '  Нажмите Enter, чтобы вернуться в меню') }

function Show-Check($results) {
    $lastGroup = ''
    foreach ($r in $results) {
        if ($r.Group -ne $lastGroup) { Write-Host ''; Write-Host ('  ' + $r.Group) -ForegroundColor Cyan; $lastGroup = $r.Group }
        if ($r.Ok) {
            Write-Host ('    [+] {0,-26} открывается   ({1}, {2:N1} с)' -f $r.Name, (Format-Kb $r.Bytes), $r.Seconds) -ForegroundColor Green
        } else {
            Write-Host ('    [-] {0,-26} НЕ открывается ({1})' -f $r.Name, (Get-ExitReason $r.Exit)) -ForegroundColor Red
        }
    }
}

function Run-QuickCheck($s) {
    Write-Host ''
    Write-Host '  Проверяю сайты (до 15 секунд)...' -ForegroundColor DarkGray
    $groups = @('Интернет') + (Get-CheckGroups $s)
    Show-Check (Test-Targets @(Get-Targets $groups))
}

function Run-PingCheck($s) {
    $groups = @('Интернет', 'YouTube', 'Discord')
    if ($s.telegram) { $groups += 'Telegram' }
    $pt = @(Get-PingTargets $null | Where-Object { ($groups -contains $_.Group) -or (@('Интернет', 'YouTube', 'Discord', 'Telegram') -notcontains $_.Group) })
    Write-Host ''
    Write-Host ('  Проверяю пинг: {0} адресов, по 4 запроса (около 10 секунд)...' -f $pt.Count) -ForegroundColor DarkGray
    $r = Test-PingTargets $pt 4
    Write-Host ''
    foreach ($l in (Get-PingLines $r)) {
        $c = 'Gray'
        if ($l -match '^\S') { $c = 'Cyan' } elseif ($l -match '\[\+\]') { $c = 'Green' } elseif ($l -match '\[!\]') { $c = 'Yellow' } elseif ($l -match '\[-\]') { $c = 'Red' }
        Write-Host ('  ' + $l) -ForegroundColor $c
    }
    Get-PingSummary $r | ForEach-Object { Write-Host ('  ' + $_) -ForegroundColor DarkGray }
}

function Turn-On($s) {
    if (-not $s.strategy) {
        Write-Host ''
        Write-Host '  Стратегия ещё не выбрана — сначала подберу её автоматически.' -ForegroundColor Yellow
        & (Join-Path $PSScriptRoot 'autopick.ps1') -Install
        return
    }
    Write-Host ''
    Write-Host ('  Включаю обход ({0})...' -f (Get-StrategyTitle $s.strategy))
    if (Install-ZapretService $s.strategy ([bool]$s.telegram)) {
        $s.wantedOn = $true; Clear-Pause $s; Save-Settings $s
        Write-Log ('Включён обход: {0}' -f (Get-StrategyTitle $s.strategy))
        Write-Host '  Готово. Обход работает и будет включаться сам при запуске компьютера.' -ForegroundColor Green
        Run-QuickCheck $s
    } else {
        Write-Log ('Ошибка: служба со стратегией {0} не запустилась' -f (Get-StrategyTitle $s.strategy))
        Write-Host '  Служба не запустилась. Попробуйте другую стратегию или «Оригинальное меню» → Run Diagnostics.' -ForegroundColor Red
    }
}

function Turn-Off($s) {
    Stop-Zapret -Full
    $s.wantedOn = $false; Clear-Pause $s; Save-Settings $s
    Write-Log 'Обход выключен вручную'
    Write-Host ''
    Write-Host '  Обход выключен, автозапуск убран.' -ForegroundColor Yellow
    if ($s.watchdog) { Write-Host '  Сторож остаётся включённым, но пока обход выключен, он ничего не делает.' -ForegroundColor DarkGray }
}

function Choose-Manual($s) {
    $list = @(Get-Strategies)
    Write-Host ''
    for ($i = 0; $i -lt $list.Count; $i++) {
        $mark = '  '; if ($list[$i] -eq $s.strategy) { $mark = '* ' }
        Write-Host ('   {0}{1,2}. {2}' -f $mark, ($i + 1), (Get-StrategyTitle $list[$i]))
    }
    Write-Host '      0. Назад'
    $c = Read-Host ('  Номер стратегии (1-{0})' -f $list.Count)
    $n = 0
    if (-not [int]::TryParse($c, [ref]$n) -or $n -lt 1 -or $n -gt $list.Count) { return }
    $s.strategy = $list[$n - 1]; Save-Settings $s
    Turn-On $s
}

function Toggle-Watchdog($s) {
    Write-Host ''
    if ($s.watchdog) {
        Unregister-Watchdog
        $s.watchdog = $false; Save-Settings $s
        Write-Log 'Сторож выключен'
        Write-Host '  Сторож выключен.' -ForegroundColor Yellow
        return
    }
    Write-Host '  Сторож раз в N минут тихо проверяет YouTube и Discord. Если обход упал — поднимает его,'
    Write-Host '  если сайты перестали открываться — сам подбирает новую стратегию (не чаще раза в час).'
    $c = Read-Host '  Как часто проверять, в минутах? [10]'
    $m = 10
    if ($c) { if (-not [int]::TryParse($c, [ref]$m)) { $m = 10 } }
    if ($m -lt 5) { $m = 5 }; if ($m -gt 240) { $m = 240 }
    try {
        Register-Watchdog $m
        $s.watchdog = $true; $s.watchdogMinutes = $m; $s.watchdogState = ''; Save-Settings $s
        Write-Log ('Сторож включён, проверка каждые {0} мин' -f $m)
        Write-Host ('  Сторож включён: проверка каждые {0} мин и после включения компьютера.' -f $m) -ForegroundColor Green
        if (-not $s.wantedOn) { Write-Host '  Обход сейчас выключен — сторож начнёт работать, когда вы его включите (пункт 1).' -ForegroundColor DarkGray }
    } catch {
        Write-Host ('  Не получилось создать задачу в Планировщике: {0}' -f $_.Exception.Message) -ForegroundColor Red
    }
}

function Toggle-Telegram($s) {
    $s.telegram = -not [bool]$s.telegram; Save-Settings $s
    Write-Host ''
    if ($s.telegram) {
        Write-Host '  Telegram включён в обход (сайты telegram.org, t.me, web.telegram.org и приложение по IP).' -ForegroundColor Green
        Write-Host '  Важно: сейчас Telegram замедляют в основном по IP-адресам, и обход DPI помогает не всегда.' -ForegroundColor DarkYellow
        Write-Host '  Если не поможет — надёжнее встроенный в Telegram прокси (Настройки → Продвинутые → Тип соединения).' -ForegroundColor DarkYellow
    } else {
        Write-Host '  Telegram убран из обхода.' -ForegroundColor Yellow
    }
    Write-Log ('Telegram в обходе: {0}' -f $(if ($s.telegram) { 'включён' } else { 'выключен' }))
    if ($s.wantedOn -and $s.strategy -and -not $s.pauseReason) {
        Write-Host '  Перезапускаю обход с новой настройкой...'
        [void](Install-ZapretService $s.strategy ([bool]$s.telegram))
    }
}

function Add-Site($s) {
    Write-Host ''
    Write-Host '  Впишите адрес сайта, например: rutracker.org или https://www.example.com/page'
    $raw = Read-Host '  Сайт'
    if (-not $raw) { return }
    $d = $raw.Trim().ToLower()
    $d = $d -replace '^[a-z]+://', '' -replace '[/?#:].*$', '' -replace '^www\.', ''
    try { $d = (New-Object System.Globalization.IdnMapping).GetAscii($d) } catch {}
    if ($d -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') { Write-Host '  Это не похоже на адрес сайта.' -ForegroundColor Red; return }
    $file = Join-Path $RealRoot 'lists\list-general-user.txt'
    Initialize-UserLists
    $existing = @(Get-Content -LiteralPath $file -Encoding UTF8 | ForEach-Object { $_.Trim().ToLower() })
    if ($existing -contains $d) { Write-Host ('  {0} уже есть в списке.' -f $d) -ForegroundColor Yellow; return }
    $text = [IO.File]::ReadAllText($file)
    if ($text.Length -and -not $text.EndsWith("`n")) { $text += "`r`n" }
    [IO.File]::WriteAllText($file, $text + $d + "`r`n", [Text.Encoding]::ASCII)
    Write-Log ('Добавлен сайт: {0}' -f $d)
    Write-Host ('  Добавлено: {0} (и все его поддомены).' -f $d) -ForegroundColor Green
    if ($s.wantedOn -and $s.strategy -and -not $s.pauseReason) {
        Write-Host '  Перезапускаю обход, чтобы список подхватился...'
        [void](Install-ZapretService $s.strategy ([bool]$s.telegram))
    }
}

function Show-Journal {
    Write-Host ''
    if (Test-Path -LiteralPath $LastPickFile) {
        Write-Host '  Последний автоподбор:' -ForegroundColor Cyan
        Get-Content -LiteralPath $LastPickFile -Encoding UTF8 | ForEach-Object { Write-Host ('    ' + $_) }
        Write-Host ''
    }
    Write-Host '  Последние события:' -ForegroundColor Cyan
    if (Test-Path -LiteralPath $LogFile) {
        Get-Content -LiteralPath $LogFile -Encoding UTF8 -Tail 25 | ForEach-Object { Write-Host ('    ' + $_) }
    } else { Write-Host '    (пока пусто)' }
}

function Open-Original {
    Write-Host ''
    Write-Host '  Открываю оригинальное меню Flowseal (на английском) в отдельном окне.' -ForegroundColor DarkGray
    Write-Host '  Если поставите там службу (Install Service), это меню будет показывать её, но сторож' -ForegroundColor DarkGray
    Write-Host '  при следующей починке вернёт стратегию, выбранную здесь.' -ForegroundColor DarkGray
    Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "{0}"' -f (Join-Path $RealRoot 'service.bat')) -WorkingDirectory $RealRoot
}

# ---------- главный цикл ----------
[void](Initialize-Junction)
Initialize-UserLists

while ($true) {
    $s = Get-Settings
    $st = Get-ZapretState
    Clear-Host
    Write-Host ''
    Write-Host '  УЛУЧШЕННЫЙ ЗАПРЕТ' -ForegroundColor Cyan -NoNewline
    Write-Host ('   (на основе zapret-discord-youtube {0})' -f (Get-ZapretVersion)) -ForegroundColor DarkGray
    Write-Host '  ------------------------------------------------------------'
    Write-Host '  Обход:      ' -NoNewline
    if ($st.ServiceRunning) { Write-Host 'РАБОТАЕТ (служба, включается сама)' -ForegroundColor Green }
    elseif ($st.ProcessRunning) { Write-Host 'РАБОТАЕТ (запущен вручную из general*.bat)' -ForegroundColor Yellow }
    else { Write-Host 'ВЫКЛЮЧЕН' -ForegroundColor Red }
    $stratText = Get-StrategyTitle $s.strategy
    if ($st.ServiceRunning -and $st.Installed -and $st.Installed -ne (Get-StrategyTitle $s.strategy)) { $stratText = '{0}  (служба сейчас: {1})' -f $stratText, $st.Installed }
    Write-Host ('  Стратегия:  {0}' -f $stratText)
    Write-Host ('  Telegram:   {0}' -f $(if ($s.telegram) { 'включён' } else { 'выключен' }))
    $wd = 'выключен'
    if ($s.watchdog) {
        $wd = 'включён, проверка каждые {0} мин' -f $s.watchdogMinutes
        if (-not (Test-WatchdogRegistered)) { $wd += '  (задача пропала — включите заново)' }
    }
    Write-Host ('  Сторож:     {0}' -f $wd)
    Write-Host '  ------------------------------------------------------------'
    Write-Host '   1. Включить обход'
    Write-Host '   2. Выключить обход'
    Write-Host '   3. Подобрать стратегию автоматически'
    Write-Host '   4. Выбрать стратегию вручную'
    Write-Host '   5. Проверить, что сейчас открывается'
    Write-Host ('   6. Сторож: {0}' -f $(if ($s.watchdog) { 'выключить' } else { 'включить' }))
    Write-Host ('   7. Telegram: {0}' -f $(if ($s.telegram) { 'убрать из обхода' } else { 'добавить в обход' }))
    Write-Host '   8. Добавить свой сайт в обход'
    Write-Host '   9. Журнал событий'
    Write-Host '  10. Оригинальное меню (service.bat, для опытных)'
    Write-Host '  11. Проверить пинг'
    Write-Host '  12. Обновить запрет (сборку Flowseal)'
    Write-Host '   0. Выход'
    Write-Host ''
    $c = Read-Host '  Выберите пункт'
    try {
        switch ($c) {
            '1'  { Turn-On $s; Pause-Menu }
            '2'  { Turn-Off $s; Pause-Menu }
            '3'  { & (Join-Path $PSScriptRoot 'autopick.ps1'); Pause-Menu }
            '4'  { Choose-Manual $s; Pause-Menu }
            '5'  { Run-QuickCheck $s; Pause-Menu }
            '6'  { Toggle-Watchdog $s; Pause-Menu }
            '7'  { Toggle-Telegram $s; Pause-Menu }
            '8'  { Add-Site $s; Pause-Menu }
            '9'  { Show-Journal; Pause-Menu }
            '10' { Open-Original; Pause-Menu }
            '11' { Run-PingCheck $s; Pause-Menu }
            '12' { Write-Host ''; & (Join-Path $PSScriptRoot 'update.ps1'); Pause-Menu }
            '0'  { exit }
        }
    } catch {
        Write-Host ''
        Write-Host ('  Ошибка: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Write-Log ('Ошибка в меню: {0}' -f $_.Exception.Message)
        Pause-Menu
    }
}
