# Общие функции «улучшенного запрета». Подключается из menu.ps1, autopick.ps1, watchdog.ps1.
# Оригинальные файлы сборки Flowseal не изменяются: стратегии читаются из general*.bat как есть.

$script:ImprovedDir  = $PSScriptRoot
$script:RealRoot     = Split-Path -Parent $PSScriptRoot
$script:JunctionPath = 'C:\zapret-improved'
$script:SettingsFile = Join-Path $PSScriptRoot 'settings.json'
$script:LogFile      = Join-Path $PSScriptRoot 'journal.log'
$script:TargetsFile  = Join-Path $PSScriptRoot 'targets.txt'
$script:GamesFile    = Join-Path $PSScriptRoot 'games.txt'
$script:LastPickFile = Join-Path $PSScriptRoot 'last-autopick.txt'
$script:LockFile     = Join-Path $PSScriptRoot 'autopick.lock'
$script:ServiceName  = 'zapret'
$script:TaskName     = 'Zapret Watchdog (улучшенный запрет)'
$script:Inv          = [Globalization.CultureInfo]::InvariantCulture

function Normalize-Path([string]$p) {
    if (-not $p) { return '' }
    $p = $p -replace '^\\\\\?\\', '' -replace '^\\\?\?\\', ''
    try { $p = [IO.Path]::GetFullPath($p) } catch {}
    return $p.TrimEnd('\')
}

# Если скрипт запущен через ссылку C:\zapret-improved (так работает сторож), находим настоящую папку.
try {
    $it = Get-Item -LiteralPath $RealRoot -Force
    if (($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        $tg = @($it.Target)[0]
        if ($tg) { $script:RealRoot = Normalize-Path $tg }
    }
} catch {}


# ---------- права администратора ----------
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------- журнал ----------
function Write-Log([string]$msg) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    $lock = Enter-NamedLock 'log' 2000   # пишут несколько процессов сразу
    try {
        if ((Test-Path -LiteralPath $LogFile) -and ((Get-Item -LiteralPath $LogFile).Length -gt 300KB)) {
            $tail = Get-Content -LiteralPath $LogFile -Encoding UTF8 -Tail 1000
            Set-Content -LiteralPath $LogFile -Value $tail -Encoding UTF8
        }
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch {} finally { Exit-NamedLock $lock }
}

# ---------- настройки ----------
function Get-Settings {
    $d = [ordered]@{
        strategy        = ''
        telegram        = $true
        wantedOn        = $false
        watchdog        = $false
        watchdogMinutes = 10
        lastAutoPick    = ''
        watchdogState   = ''
        tgProxy         = $false
        tgLinked        = $false
        autoUpdate      = $false
        lastUpdateCheck = ''
        latestKnown     = ''
        firstSetupDone  = $false   # после первого удачного подбора включены сторож, автообновление и значок у часов
        firstRunWant    = ''       # что включить после первого подбора (watchdog,update,tray); пусто — всё
        lastPickFailed  = ''       # что не открылось даже с лучшей стратегией при последнем подборе
        goodStrategies  = ''       # стратегии, с которыми недавно открывалось всё (через запятую, новые первыми)
        repickBackoff   = 60       # сторож: минимум минут между автоподборами (растёт, если подбор не помогает)
        checkYouTube    = $true    # для чего нужен обход: проверять YouTube
        checkDiscord    = $true    # проверять Discord
        games           = $false   # обход для игр (Game Filter + полный список IP)
        gameList        = ''       # какие игры выбраны (названия из games.txt через запятую): их серверы проверяются
        ipsetByGames    = $false   # список IP включили мы ради игр (при выключении игр вернём как было)
        dnsSecure       = $false   # защищённый DNS включён нами
        dnsBackup       = ''       # прежние DNS-серверы адаптеров (JSON), чтобы вернуть
        repairDone      = 0        # до какой версии донастроена установка (см. Repair-Install)
        lastSiteCheck   = ''       # сторож: когда последний раз проверял сайты (на лимитном интернете — реже)
        lastListsUpdate = ''       # когда последний раз обновлялись списки адресов
        appUpdateCheck  = ''       # когда последний раз проверялась новая версия самой программы
        appLatestKnown  = ''       # последняя известная версия программы на GitHub
        appFailedVersion = ''      # версия программы, которая не встала (ночью её не пробуем снова)
        pauseReason     = ''       # обход на паузе: timer — на время из значка у часов, vpn — пока включён VPN
        pausedUntil     = ''       # до какого времени пауза (для timer)
        vpnPause        = $false   # ставить обход на паузу, пока включён VPN
        netRemember     = $true    # запоминать рабочую стратегию для каждой сети и переключаться самому
        netStrategies   = ''       # JSON: имя сети → стратегия, с которой в ней всё открывалось
        netName         = ''       # в какой сети компьютер сейчас (по мнению сторожа)
        netSig          = ''       # «отпечаток» сети (шлюзы), по нему сторож замечает смену сети
        notices         = $true    # уведомления у часов о том, что сделал сторож
        notice          = ''       # последнее уведомление для окна: время|текст
        noticeRestartAt = ''       # когда последний раз сообщали «перезапустил обход» (не чаще раза в час)
        shareStats      = $true    # сообщать серверу программы, какая стратегия заработала (анонимно, для других)
        ytSpeed         = -1       # скорость YouTube при последней проверке, КБ/с (-1 — не мерили)
        ytSpeedAt       = ''       # когда мерили
        ytSpeedFor      = ''       # для какой стратегии
        statSent        = ''       # что и когда последний раз сообщили в статистику (стратегия|дата)
        reportName      = ''       # как подписывать отчёт (имя, которое человек ввёл сам)
        vpnOverride     = $false   # обход включили вручную при работающем VPN — не ставить на паузу, пока VPN не выключат
        driverStuck     = $false   # WinDivert занят после прежнего запуска: до перезагрузки не перебирать стратегии
        youtubeWs       = 'auto'   # auto, disabled или ws-fake (усиленный режим для видео)
        otherInstalls   = ''       # другие найденные копии программы (пути через |)
        ignoreOtherInstalls = $false
        appReleaseNotes = ''
        zapretReleaseNotes = ''
    }
    $j = Read-SettingsFile
    if ($j) {
        foreach ($k in @($d.Keys)) {
            if ($j.PSObject.Properties.Name -contains $k -and $null -ne $j.$k) { $d[$k] = $j.$k }
        }
    }
    # запоминаем, какими настройки были при чтении: Save-Settings запишет только то, что изменили
    try { $SettingsOrig.Remove($d) | Out-Null; $SettingsOrig.Add($d, (Copy-SettingsValues $d)) } catch {}
    return $d
}

# Окно, сторож, подбор и обновление работают одновременно и пишут один файл. Поэтому:
#  - запись идёт через временный файл с заменой (при отключении света файл не испортится);
#  - прежняя версия остаётся в settings.json.bak и читается, если основной файл повреждён;
#  - запись под общей блокировкой, и пишутся только поля, которые этот процесс изменил,
#    поверх свежих значений из файла (иначе сторож мог вернуть «включено» после нажатия «Выключить»).
$script:SettingsOrig = New-Object 'System.Runtime.CompilerServices.ConditionalWeakTable[object,object]'

function Copy-SettingsValues($s) {
    $h = @{}
    foreach ($k in @($s.Keys)) { $h[$k] = [string]$s[$k] }
    return $h
}

function Read-SettingsFile {
    foreach ($f in @($SettingsFile, ($SettingsFile + '.bak'))) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        try {
            $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($j) { return $j }
        } catch {}
    }
    return $null
}

# ---------- блокировки (общие для всех процессов программы) ----------
# Системный mutex освобождается сам, если процесс упал, поэтому «вечных» блокировок не бывает.
function Enter-NamedLock([string]$name, [int]$ms = 8000) {
    $m = $null
    try {
        $created = $false
        $m = New-Object System.Threading.Mutex($false, ('Global\ZapretImproved-' + $name), [ref]$created)
    } catch { return $null }
    try { if ($m.WaitOne($ms)) { return $m } }
    catch [System.Threading.AbandonedMutexException] { return $m }  # прежний владелец упал — блокировка наша
    catch {}
    try { $m.Dispose() } catch {}
    return $null
}

function Exit-NamedLock($m) {
    if (-not $m) { return }
    try { $m.ReleaseMutex() } catch {}
    try { $m.Dispose() } catch {}
}

function Write-SettingsFile($h) {
    $tmp = $SettingsFile + '.tmp'
    $json = ([pscustomobject]$h | ConvertTo-Json)
    [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($true)))
    for ($i = 1; $i -le 5; $i++) {
        try {
            if (Test-Path -LiteralPath $SettingsFile) {
                [IO.File]::Replace($tmp, $SettingsFile, ($SettingsFile + '.bak'))
            } else {
                [IO.File]::Move($tmp, $SettingsFile)
            }
            return
        } catch {
            # файл держит антивирус или поиск Windows — подождём; на последней попытке пишем как раньше
            if ($i -lt 5) { Start-Sleep -Milliseconds (150 * $i) }
            else { Copy-Item -LiteralPath $tmp -Destination $SettingsFile -Force; Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        }
    }
}

function Save-Settings($s) {
    $lock = Enter-NamedLock 'settings'
    try {
        $orig = $null
        try { [void]$SettingsOrig.TryGetValue($s, [ref]$orig) } catch {}
        # свежие значения из файла
        $cur = [ordered]@{}
        foreach ($k in @($s.Keys)) { $cur[$k] = $s[$k] }
        $j = Read-SettingsFile
        if ($j -and $orig) {
            foreach ($k in @($s.Keys)) {
                $changed = ([string]$s[$k]) -cne ([string]$orig[$k])
                if (-not $changed -and $j.PSObject.Properties.Name -contains $k -and $null -ne $j.$k) { $cur[$k] = $j.$k }
            }
        }
        Write-SettingsFile $cur
        # теперь в $s то, что лежит в файле, и следующее сохранение сравнивается уже с этим
        foreach ($k in @($cur.Keys)) { $s[$k] = $cur[$k] }
        try { $SettingsOrig.Remove($s) | Out-Null; $SettingsOrig.Add($s, (Copy-SettingsValues $s)) } catch {}
    } catch {
        try { Write-Log ('Не удалось сохранить настройки: ' + $_.Exception.Message) } catch {}
    } finally { Exit-NamedLock $lock }
}

# ---------- пути ----------
function Get-ZapretEngineName([string]$root = $RealRoot) {
    try {
        if (Select-String -LiteralPath (Join-Path $root 'service.bat') -Pattern 'winws2\.exe' -Quiet -ErrorAction Stop) { return 'winws2.exe' }
    } catch {}
    return 'winws.exe'
}

function Find-ZapretPackage([string]$root) {
    foreach ($d in @(Get-Item -LiteralPath $root) + @(Get-ChildItem -LiteralPath $root -Directory)) {
        foreach ($engine in 'winws2.exe', 'winws.exe') {
            if (Test-Path -LiteralPath (Join-Path $d.FullName ('bin\' + $engine))) {
                return [pscustomobject]@{ Root = $d.FullName; Engine = $engine }
            }
        }
    }
    return $null
}

function Get-OtherInstallRoots {
    $candidates = New-Object System.Collections.ArrayList
    foreach ($key in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\ZapretImproved',
                     'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{6B0E4C2A-7F1D-4B8E-9C33-2A5D7E1F9A10}_is1') {
        try { $p = (Get-ItemProperty -Path $key -Name InstallLocation -ErrorAction Stop).InstallLocation; if ($p) { [void]$candidates.Add([string]$p) } } catch {}
    }
    try {
        $j = Get-Item -LiteralPath $JunctionPath -Force -ErrorAction Stop
        if (@($j.Target)[0]) { [void]$candidates.Add([string]@($j.Target)[0]) }
    } catch {}
    try {
        foreach ($d in @(Get-ChildItem -LiteralPath (Split-Path -Parent $RealRoot) -Directory -ErrorAction Stop)) {
            if (Test-Path -LiteralPath (Join-Path $d.FullName 'improved\common.ps1')) { [void]$candidates.Add($d.FullName) }
        }
    } catch {}
    try { [void]$candidates.Add((Join-Path $env:ProgramFiles 'Улучшенный запрет')) } catch {}
    $result = New-Object System.Collections.ArrayList
    foreach ($p in $candidates) {
        $n = Normalize-Path $p
        if ($n -and $n -ine (Normalize-Path $RealRoot) -and (Test-Path -LiteralPath (Join-Path $n 'improved\common.ps1')) -and -not $result.Contains($n)) { [void]$result.Add($n) }
    }
    return @($result)
}

# winws плохо переносит кириллицу и пробелы в путях, поэтому работаем через
# ссылку-«ярлык» папки C:\zapret-improved -> эта папка (ничего не копируется).
function Initialize-Junction {
    $j = $JunctionPath
    try {
        if (Test-Path -LiteralPath $j) {
            $item = Get-Item -LiteralPath $j -Force
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
                return $RealRoot  # там настоящая папка — не трогаем её
            }
            $target = $null
            try { $target = @($item.Target)[0] } catch {}
            if ($target -and ((Normalize-Path $target) -ieq (Normalize-Path $RealRoot)) -and
                (Test-Path -LiteralPath (Join-Path $j ('bin\' + (Get-ZapretEngineName $j))))) {
                return $j
            }
            cmd.exe /c rmdir $j 2>&1 | Out-Null   # удаляет только ссылку, не содержимое
        }
        cmd.exe /c mklink /J $j "$RealRoot" 2>&1 | Out-Null
        if (Test-Path -LiteralPath (Join-Path $j ('bin\' + (Get-ZapretEngineName $j)))) { [void](Protect-Junction); return $j }
    } catch {}
    return $RealRoot
}

function Initialize-UserLists {
    $lists = Join-Path $RealRoot 'lists'
    $files = @(
        @{ n = 'ipset-exclude-user.txt'; c = "203.0.113.113/32`r`n" },
        @{ n = 'list-general-user.txt';  c = "# Never leave this file empty`r`ndomain.example.abc`r`n" },
        @{ n = 'list-exclude-user.txt';  c = "domain.example.abc`r`n" }
    )
    if (-not (Test-Path -LiteralPath $lists)) { New-Item -ItemType Directory -Path $lists -Force | Out-Null }
    foreach ($f in $files) {
        $p = Join-Path $lists $f.n
        if (-not (Test-Path -LiteralPath $p)) { [IO.File]::WriteAllText($p, $f.c, [Text.Encoding]::ASCII) }
    }
    # списки Telegram — наши, в сборке Flowseal их нет (онлайн-установщик ставит запрет прямо от Flowseal)
    foreach ($n in 'list-telegram.txt', 'ipset-telegram.txt') {
        $p = Join-Path $lists $n
        $src = Join-Path $PSScriptRoot ('lists\' + $n)
        if (-not (Test-Path -LiteralPath $p) -and (Test-Path -LiteralPath $src)) { Copy-Item -LiteralPath $src -Destination $p -Force }
    }
}

# ---------- стратегии ----------
function Get-Strategies {
    Get-ChildItem -LiteralPath $RealRoot -Filter 'general*.bat' |
        Sort-Object { if ($_.Name -ieq 'general.bat') { '0' } else { '1' + [Regex]::Replace($_.Name, '\d+', { param($m) $m.Value.PadLeft(8, '0') }) } } |
        ForEach-Object { $_.Name }
}

# Порядок проверки при автоподборе: текущая, недавно удачные, обычно удачные, потом остальные.
$script:DefaultGoodStrategies = @('general (ALT12).bat', 'general (SIMPLE FAKE).bat', 'general (FAKE TLS AUTO).bat',
                                  'general (SIMPLE FAKE ALT2).bat', 'general (FAKE TLS AUTO ALT3).bat', 'general (ALT).bat', 'general.bat')
function Get-PriorityStrategies([string]$current) {
    $all = @(Get-Strategies)
    $first = @()
    if ($current) { $first += @($current -split '\+') }   # сборная стратегия: сначала обе её части
    $first += @(([string](Get-Settings).goodStrategies) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $first += @($script:CommunityBest | ForEach-Object { $_.s })   # что работает у других с тем же провайдером
    $first += $DefaultGoodStrategies
    $out = New-Object System.Collections.ArrayList
    foreach ($b in $first + $all) {
        if (($all -contains $b) -and -not ($out -contains $b)) { [void]$out.Add($b) }
    }
    return @($out)
}

function Add-GoodStrategy([string]$list, [string]$bat) {
    $l = @($bat) + @(($list -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne $bat })
    return (($l | Select-Object -First 5) -join ',')
}

function Get-StrategyTitle([string]$bat) {
    if (-not $bat) { return '(не выбрана)' }
    $p = @($bat -split '\+')
    if ($p.Count -ge 2) {
        return ('{0} + YouTube из {1}' -f [IO.Path]::GetFileNameWithoutExtension($p[0]), [IO.Path]::GetFileNameWithoutExtension($p[1]))
    }
    return [IO.Path]::GetFileNameWithoutExtension($bat)
}

# Сборная стратегия «основа.bat+донор.bat»: всё как в основной, а YouTube (профиль list-google.txt) — как в донорской.
# Её подбирает автоподбор, когда ни одна стратегия не открывает и YouTube, и Discord сразу.
function Test-StrategyExists([string]$bat) {
    if (-not $bat) { return $false }
    foreach ($p in @($bat -split '\+')) {
        if (-not (Test-Path -LiteralPath (Join-Path $RealRoot $p))) { return $false }
    }
    return $true
}

function Test-HasYouTubeProfile([string]$bat) {
    try { return [bool](Select-String -LiteralPath (Join-Path $RealRoot $bat) -Pattern 'list-google.txt' -SimpleMatch -Quiet) } catch { return $false }
}

# Разбирает аргументы winws на общие (--wf-*) и профили (между --new).
function Split-WinwsProfiles([string]$a) {
    $globals = New-Object System.Collections.ArrayList
    $profiles = New-Object System.Collections.ArrayList
    $cur = $null
    $v2 = $a -match '--lua-(?:init|desync)='
    foreach ($t in (Split-WinwsArgs $a)) {
        if ($null -eq $cur) {
            if ($t -like '--wf-*' -or ($v2 -and $t -notlike '--template=*')) { [void]$globals.Add($t); continue }
            $cur = New-Object System.Collections.ArrayList
        }
        if ($t -eq '--new') { [void]$profiles.Add($cur); $cur = New-Object System.Collections.ArrayList; continue }
        [void]$cur.Add($t)
    }
    if ($cur -and $cur.Count) { [void]$profiles.Add($cur) }
    return [pscustomobject]@{ Globals = $globals; Profiles = $profiles }
}

function Merge-YouTubeProfile([string]$baseArgs, [string]$ytArgs) {
    $b = Split-WinwsProfiles $baseArgs
    $y = Split-WinwsProfiles $ytArgs
    $isYt = { param($p) [bool](@($p) | Where-Object { $_ -like '*list-google.txt*' }) -and -not [bool](@($p) | Where-Object { $_ -like '*list-general.txt*' }) }
    $ytProfiles = @($y.Profiles | Where-Object { & $isYt $_ })
    if (-not $ytProfiles) { return $baseArgs }
    $out = New-Object System.Collections.ArrayList
    $placed = $false
    foreach ($p in $b.Profiles) {
        if (& $isYt $p) {
            if (-not $placed) { foreach ($q in $ytProfiles) { [void]$out.Add($q) }; $placed = $true }
            continue
        }
        # у основы нет профиля YouTube — ставим донорский перед общим профилем сайтов
        if (-not $placed -and ((@($p) -join ' ') -like '*list-general.txt*') -and (@($p) | Where-Object { $_ -like '--filter-tcp=*' })) {
            foreach ($q in $ytProfiles) { [void]$out.Add($q) }; $placed = $true
        }
        [void]$out.Add($p)
    }
    if (-not $placed) { $tmp = @($ytProfiles) + @($out); $out = $tmp }
    # порты перехвата: объединяем, чтобы донорский профиль точно получал свои пакеты
    $glob = @()
    foreach ($g in $b.Globals) {
        $m = [regex]::Match($g, '^(--wf-(?:tcp|udp)(?:-out)?)=(.*)$')
        $other = @($y.Globals | Where-Object { $m.Success -and $_ -like ($m.Groups[1].Value + '=*') })
        if ($m.Success -and $other) {
            $ports = New-Object System.Collections.ArrayList
            foreach ($x in @($m.Groups[2].Value -split ',') + @(($other[0] -split '=', 2)[1] -split ',')) {
                if ($x -and -not $ports.Contains($x)) { [void]$ports.Add($x) }
            }
            $glob += ($m.Groups[1].Value + '=' + ($ports -join ','))
        } else { $glob += $g }
    }
    return (($glob -join ' ') + ' ' + ((@($out) | ForEach-Object { @($_) -join ' ' }) -join ' --new '))
}

function Split-WinwsArgs([string]$a) {
    return @([Regex]::Split($a.Trim(), '\s+(?=--)') | Where-Object { $_ -ne '' })
}

function Add-Telegram2Profiles([string]$a, [string]$lists) {
    $parts = Split-WinwsProfiles $a
    $webDonor = $null
    $appDonor = $null
    foreach ($p in $parts.Profiles) {
        $text = @($p) -join ' '
        if (-not $webDonor -and @($p | Where-Object { $_ -like '--filter-tcp=80,443*' }).Count -and $text -like '*list-general.txt*' -and $text -like '*--lua-desync=*') { $webDonor = $p }
        if (-not $appDonor -and $text -like '*--name="GameFilter TCP"*' -and $text -like '*ipset-all.txt*') { $appDonor = $p }
    }
    if (-not $webDonor -or -not $appDonor) { return $a }

    $web = New-Object System.Collections.ArrayList
    foreach ($t in $webDonor) {
        if ($t -like '--hostlist=*list-general*' -or $t -like '--hostlist=*list-google*') { continue }
        if ($t -like '--name=*') { [void]$web.Add('--name=TelegramWeb'); continue }
        if ($t -like '--filter-tcp=80,443*') {
            [void]$web.Add('--filter-tcp=80,443')
            [void]$web.Add(('--hostlist="{0}list-telegram.txt"' -f $lists))
            continue
        }
        [void]$web.Add($t)
    }
    $app = New-Object System.Collections.ArrayList
    foreach ($t in $appDonor) {
        if ($t -like '--name=*') { [void]$app.Add('--name=TelegramApp'); continue }
        if ($t -like '--filter-tcp=*') { [void]$app.Add('--filter-tcp=80,443,5222'); continue }
        if ($t -like '--ipset=*') { [void]$app.Add(('--ipset="{0}ipset-telegram.txt"' -f $lists)); continue }
        [void]$app.Add($t)
    }
    $all = @($parts.Profiles | ForEach-Object { @($_) -join ' ' }) + @(($web -join ' '), ($app -join ' '))
    return (($parts.Globals -join ' ') + ' ' + ($all -join ' --new '))
}

# Добавляет профили для Telegram: сайты по списку доменов + приложение по IP-адресам Telegram.
# Способ обхода берётся тот же, что у стратегии для обычных сайтов (профиль 80,443 + list-general.txt).
function Add-TelegramProfiles([string]$a, [string]$lists, [string]$bin) {
    if ($a -match '--lua-desync=') {
        $a = Add-Telegram2Profiles $a $lists
        $a = [Regex]::Replace($a, '--wf-tcp-out=([^\s]+)', { param($m) if (($m.Groups[1].Value -split ',') -notcontains '5222') { return '--wf-tcp-out=' + $m.Groups[1].Value + ',5222' } return $m.Value })
        return $a
    }
    $tokens = Split-WinwsArgs $a
    $globals = New-Object System.Collections.ArrayList
    $profiles = New-Object System.Collections.ArrayList
    $cur = $null
    foreach ($t in $tokens) {
        if ($null -eq $cur) {
            if ($t -like '--wf-*') { [void]$globals.Add($t); continue }
            $cur = New-Object System.Collections.ArrayList
        }
        if ($t -eq '--new') { [void]$profiles.Add($cur); $cur = New-Object System.Collections.ArrayList; continue }
        [void]$cur.Add($t)
    }
    if ($cur -and $cur.Count) { [void]$profiles.Add($cur) }

    $donor = $null
    foreach ($p in $profiles) {
        if (($p -contains '--filter-tcp=80,443') -and (($p -join ' ') -like '*list-general.txt*')) { $donor = $p; break }
    }
    $desync = @()
    if ($donor) {
        $desync = @($donor | Where-Object { $_ -notmatch '^--(filter-|hostlist|ipset|new$)' })
    }
    if (-not ($desync | Where-Object { $_ -like '--dpi-desync=*' })) {
        $desync = @('--dpi-desync=multisplit', '--dpi-desync-split-seqovl=568', '--dpi-desync-split-pos=1',
                    ('--dpi-desync-split-seqovl-pattern="{0}tls_clienthello_4pda_to.bin"' -f $bin))
    }
    $appDesync = @($desync | Where-Object { $_ -notmatch '^--dpi-desync-(any-protocol|cutoff)' }) +
                 @('--dpi-desync-any-protocol=1', '--dpi-desync-cutoff=n4')

    $tgWeb = @('--filter-tcp=80,443', ('--hostlist="{0}list-telegram.txt"' -f $lists)) + $desync
    $tgApp = @('--filter-tcp=80,443,5222', ('--ipset="{0}ipset-telegram.txt"' -f $lists)) + $appDesync

    for ($i = 0; $i -lt $globals.Count; $i++) {
        if ($globals[$i] -like '--wf-tcp=*' -and ($globals[$i] -split '[=,]') -notcontains '5222') {
            $globals[$i] = $globals[$i] + ',5222'
        }
    }
    $all = @(($tgWeb -join ' '), ($tgApp -join ' ')) + @($profiles | ForEach-Object { $_ -join ' ' })
    return (($globals -join ' ') + ' ' + ($all -join ' --new '))
}

function Get-YoutubeWsConfig([string]$root) {
    $mode = 'ws-disorder'
    $file = Join-Path $root 'utils\youtube_ws.enabled'
    try {
        $line = @(Get-Content -LiteralPath $file -ErrorAction Stop | Where-Object { $_ -match '^mode=(disabled|ws-fake|ws-disorder2?)$' } | Select-Object -First 1)
        if ($line) { $mode = ($line -split '=', 2)[1] }
    } catch {}
    $configured = [string](Get-Settings).youtubeWs
    if ($configured -eq 'disabled' -or $configured -eq 'ws-fake') { $mode = $configured }
    if ($mode -eq 'disabled') { return [pscustomobject]@{ Options = ''; Profile = '' } }
    $actions = switch ($mode) {
        'ws-fake' { '--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 --lua-desync=multidisorder:pos=1,midsld:ip_id=zero'; break }
        'ws-disorder2' { '--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero'; break }
        default { '--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero' }
    }
    $lua = $root.TrimEnd('\') + '\lua\'
    $options = ('--wf-tcp-empty=1 --ipcache-hostname=1 --lua-init=@"{0}wssize-compensate.lua" --lua-init=@"{0}wssize-retry.lua"' -f $lua)
    if ($mode -eq 'ws-fake') { $options += ' --blob=gz:0x00000000' }
    $profile = '--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com --payload=all --in-range=-s1 --lua-desync=wssize_first_retry --lua-desync=wssize_compensate --in-range=x --lua-desync=wssize:wsize=1:scale=1 --payload=tls_client_hello ' + $actions + ' --new'
    return [pscustomobject]@{ Options = $options; Profile = $profile }
}

# Читает команду winws/winws2 из general*.bat и подставляет пути и настройки.
function Get-StrategyArgs([string]$bat, [string]$root, [bool]$telegram) {
    $parts = @($bat -split '\+')
    if ($parts.Count -ge 2) {
        $a = Merge-YouTubeProfile (Get-StrategyArgs $parts[0] $root $false) (Get-StrategyArgs $parts[1] $root $false)
        if ($telegram) { $a = Add-TelegramProfiles $a ($root.TrimEnd('\') + '\lists\') ($root.TrimEnd('\') + '\bin\') }
        return $a
    }
    $path = Join-Path $RealRoot $bat
    if (-not (Test-Path -LiteralPath $path)) { throw "Не найден файл стратегии: $bat" }
    $sb = New-Object System.Text.StringBuilder
    $capture = $false
    foreach ($l in (Get-Content -LiteralPath $path -Encoding UTF8)) {
        if ($capture -and [string]::IsNullOrWhiteSpace($l)) { continue }
        if (-not $capture) {
            $m = [regex]::Match($l, 'winws2?\.exe"', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if (-not $m.Success) { continue }
            $capture = $true
            $l = $l.Substring($m.Index + $m.Length)
        }
        $t = $l.TrimEnd()
        $cont = $t.EndsWith('^')
        if ($cont) { $t = $t.Substring(0, $t.Length - 1) }
        [void]$sb.Append(' ').Append($t.Trim())
        if (-not $cont) { break }
    }
    if (-not $capture) { throw "В файле $bat не найдена команда winws/winws2" }
    $bin   = $root.TrimEnd('\') + '\bin\'
    $lists = $root.TrimEnd('\') + '\lists\'
    $a = $sb.ToString()
    $a = $a.Replace('%BIN%', $bin).Replace('%LISTS%', $lists).Replace('%LUA%', ($root.TrimEnd('\') + '\lua\'))
    # «Игры»: Game Filter Flowseal — все порты 1024-65535 (иначе заглушка 12, как при выключенном Game Filter)
    $gf = '12'
    if ((Get-Settings).games) { $gf = '1024-65535' }
    $a = $a.Replace('%GameFilterTCP%', $gf).Replace('%GameFilterUDP%', $gf).Replace('%GameFilter%', $gf)
    $ws = Get-YoutubeWsConfig $root
    $a = $a.Replace('%YoutubeWSOptions%', $ws.Options).Replace('%YoutubeWSProfile%', $ws.Profile)
    $a = $a.Replace('^!', '!').Replace('^^', '^')
    $a = [Regex]::Replace($a, '\s+', ' ').Trim()
    if ($telegram) { $a = Add-TelegramProfiles $a $lists $bin }
    return $a
}

# ---------- запуск / остановка ----------
function Wait-ServiceGone([string]$name, [int]$sec = 8) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $sec) {
        & sc.exe query $name 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 1060) { return $true }
        Start-Sleep -Milliseconds 300
    }
    return $false
}

function Stop-Zapret([switch]$Full) {
    & sc.exe query $ServiceName 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 1060) {
        & sc.exe stop $ServiceName 2>&1 | Out-Null
        Start-Sleep -Milliseconds 700
        & sc.exe delete $ServiceName 2>&1 | Out-Null
        [void](Wait-ServiceGone $ServiceName)
    }
    Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
    if ($Full) {
        foreach ($d in 'WinDivert', 'WinDivert14') {
            & sc.exe stop $d 2>&1 | Out-Null
            $sw = [Diagnostics.Stopwatch]::StartNew()
            while ($sw.Elapsed.TotalSeconds -lt 8) {
                $drv = Get-Service -Name $d -ErrorAction SilentlyContinue
                if (-not $drv -or $drv.Status -eq 'Stopped') { break }
                Start-Sleep -Milliseconds 250
            }
            & sc.exe delete $d 2>&1 | Out-Null
        }
    }
}

function Enable-TcpTimestamps {
    try {
        $g = (& netsh interface tcp show global) -join "`n"
        if ($g -notmatch '(?im)timestamps.*enabled') { & netsh interface tcp set global timestamps=enabled 2>&1 | Out-Null }
    } catch {}
}

# Ждём, пока winws поднимет драйвер WinDivert, вместо фиксированной паузы в 2,5 с:
# обычно это доли секунды, и полный подбор из 20 стратегий заметно быстрее.
function Wait-WinwsReady($p, [int]$maxMs = 3000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $maxMs) {
        if ($p.HasExited) { return $false }
        if ($sw.ElapsedMilliseconds -ge 500) {
            $q = (& sc.exe query WinDivert 2>$null) -join ' '
            if ($q -match 'RUNNING') { Start-Sleep -Milliseconds 300; return (-not $p.HasExited) }
        }
        Start-Sleep -Milliseconds 150
    }
    return (-not $p.HasExited)
}

$script:LastStartError = ''

function Start-ZapretProcess([string]$bat, [bool]$telegram) {
    $script:LastStartError = ''
    Stop-Zapret -Full
    $root = Initialize-Junction
    Initialize-UserLists
    $winwsArgs = Get-StrategyArgs $bat $root $telegram
    $p = Start-WinwsCaptured $root $winwsArgs
    if (-not $p) { return $null }
    if (-not (Wait-WinwsReady $p.Proc)) {
        $script:LastStartError = Get-WinwsError $p
        if (Test-WinwsDriverStuck $script:LastStartError) {
            $settings = Get-Settings
            $wasStuck = [bool]$settings.driverStuck
            $settings.driverStuck = $true; $settings.watchdogState = 'driver'; Save-Settings $settings
            if (-not $wasStuck) { Add-Notice 'Драйвер WinDivert занят после прежнего запуска. Перезагрузите Windows — автоподбор до этого остановлен.' }
        }
        return $null
    }
    return $p.Proc
}

# winws/winws2 с перехватом вывода: если он сразу завершится, станет понятно почему.
function Start-WinwsCaptured([string]$root, [string]$winwsArgs) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $root ('bin\' + (Get-ZapretEngineName $root))
    $psi.Arguments = $winwsArgs
    $psi.WorkingDirectory = Join-Path $root 'bin'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    try { $proc = [System.Diagnostics.Process]::Start($psi) } catch {
        $script:LastStartError = Get-WinwsErrorText ('' + $_.Exception.Message)
        return $null
    }
    return [pscustomobject]@{ Proc = $proc; Out = $proc.StandardOutput.ReadToEndAsync(); Err = $proc.StandardError.ReadToEndAsync() }
}

function Get-WinwsError($p) {
    $text = ''
    try { [void]$p.Proc.WaitForExit(2000) } catch {}
    try { if ($p.Out.Wait(1000)) { $text += $p.Out.Result } } catch {}
    try { if ($p.Err.Wait(1000)) { $text += "`n" + $p.Err.Result } } catch {}
    $code = $null
    try { if ($p.Proc.HasExited) { $code = $p.Proc.ExitCode } } catch {}
    $last = @($text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Last 4) -join ' | '
    if (-not $last -and $null -ne $code) { $last = 'код выхода ' + $code }
    return (Get-WinwsErrorText $last)
}

function Test-WinwsDriverStuck([string]$raw) {
    return ($raw -match '(?i)object is referenced by other objects|объект не может быть удален.*ссылаются')
}

function Test-DriverRebootNeeded($s) {
    if (-not $s.driverStuck) { return $false }
    $running = @(Get-Service -Name WinDivert,WinDivert14 -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' })
    if ($running.Count -and -not (Get-ZapretState).ServiceRunning) { return $true }
    $x = Get-Settings
    if ($x.driverStuck) { $x.driverStuck = $false; $x.watchdogState = ''; Save-Settings $x }
    return $false
}

# Ошибка winws/WinDivert простыми словами + исходный текст (для журнала и отчёта).
function Get-WinwsErrorText([string]$raw) {
    if (-not $raw) { return '' }
    $why = 'обход сразу завершился'
    if (Test-WinwsDriverStuck $raw) { $why = 'драйвер WinDivert занят после прежнего запуска — перезагрузите Windows, подбор стратегий пока не поможет' }
    elseif ($raw -match '(?i)error\s*577|signature|подпис') { $why = 'Windows не пустила драйвер WinDivert (проверка подписи: Secure Boot, «Целостность памяти» или антивирус)' }
    elseif ($raw -match '(?i)error\s*1275|blocked|заблокир') { $why = 'драйвер WinDivert заблокирован (часто антивирусом или политикой)' }
    elseif ($raw -match '(?i)error\s*5\b|access.*denied|отказано') { $why = 'нет доступа к драйверу WinDivert: нужен запуск от администратора или его держит другая программа' }
    elseif ($raw -match '(?i)error\s*2\b|cannot find|not found|не удается найти|не найден') { $why = 'не найден файл обхода (возможно, его удалил антивирус)' }
    elseif ($raw -match '(?i)error\s*1060|1058') { $why = 'служба драйвера WinDivert повреждена — поможет перезагрузка' }
    elseif ($raw -match '(?i)error\s*87|invalid|unrecognized|неверн') { $why = 'стратегия не подходит к этой версии winws' }
    elseif ($raw -match '(?i)already|in use|занят') { $why = 'драйвер занят другим обходчиком (GoodbyeDPI, другой zapret)' }
    return ('{0} ({1})' -f $why, $raw)
}

# При сбое службы — один пробный запуск winws с перехватом вывода, чтобы записать настоящую причину.
function Get-ServiceStartError([string]$bat, [bool]$telegram) {
    try {
        Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $root = Initialize-Junction
        $p = Start-WinwsCaptured $root (Get-StrategyArgs $bat $root $telegram)
        if (-not $p) { return $script:LastStartError }
        if (Wait-WinwsReady $p.Proc 3000) {
            try { $p.Proc.Kill() } catch {}
            return 'сам winws запускается, не стартует именно служба — чаще всего помогает перезагрузка'
        }
        return (Get-WinwsError $p)
    } catch { return ('' + $_.Exception.Message) }
}

function Install-ZapretService([string]$bat, [bool]$telegram) {
    $script:LastStartError = ''
    $root = Initialize-Junction
    Initialize-UserLists
    $winwsArgs = Get-StrategyArgs $bat $root $telegram
    Stop-Zapret -Full
    Enable-TcpTimestamps
    $exe = Join-Path $root ('bin\' + (Get-ZapretEngineName $root))
    New-Service -Name $ServiceName -BinaryPathName ('"{0}" {1}' -f $exe, $winwsArgs) -DisplayName 'zapret' `
        -StartupType Automatic -Description 'Zapret DPI bypass (улучшенный запрет)' | Out-Null
    try {
        Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName" -Name 'zapret-discord-youtube' `
            -Value (Get-StrategyTitle $bat) -ErrorAction Stop
    } catch {}
    # если winws упадёт, Windows сама перезапустит его через 5 с, 10 с и 1 мин (счётчик сбоев сбрасывается раз в сутки)
    Set-ServiceRecovery
    try { Start-Service -Name $ServiceName -ErrorAction Stop } catch {}
    Start-Sleep -Seconds 2
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    $ok = ($svc -and $svc.Status -eq 'Running')
    if (-not $ok) {
        $script:LastStartError = Get-ServiceStartError $bat $telegram
        if ($script:LastStartError) { Write-Log ('Почему не запустилась служба: ' + $script:LastStartError) }
    }
    $settings = Get-Settings
    if (Test-WinwsDriverStuck $script:LastStartError) {
        $wasStuck = [bool]$settings.driverStuck
        $settings.driverStuck = $true; $settings.watchdogState = 'driver'; Save-Settings $settings
        if (-not $wasStuck) { Add-Notice 'Драйвер WinDivert занят после прежнего запуска. Перезагрузите Windows — автоподбор до этого остановлен.' }
    } elseif ($ok -and $settings.driverStuck) {
        $settings.driverStuck = $false; $settings.watchdogState = ''; Save-Settings $settings
    }
    return $ok
}

function Get-ZapretState {
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    $proc = Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue
    $installed = ''
    try { $installed = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName" -ErrorAction Stop).'zapret-discord-youtube' } catch {}
    return [pscustomobject]@{
        ServiceExists  = [bool]$svc
        ServiceRunning = [bool]($svc -and $svc.Status -eq 'Running')
        ProcessRunning = [bool]$proc
        Installed      = $installed
    }
}

# ---------- проверка сайтов ----------
function Get-Targets([string[]]$groups) {
    $list = @()
    $lines = @(Get-Content -LiteralPath $TargetsFile -Encoding UTF8)
    # игры — только под своими названиями: строка с группой «YouTube» в games.txt не попадёт в главные проверки
    if (Test-Path -LiteralPath $GamesFile) {
        $lines += @(Get-Content -LiteralPath $GamesFile -Encoding UTF8 | Where-Object {
            @('Интернет', 'YouTube', 'Discord', 'Telegram') -notcontains (($_ -split '\|')[0].Trim()) })
    }
    foreach ($l in $lines) {
        $t = $l.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $p = $t -split '\|'
        if ($p.Count -lt 3) { continue }
        $g = $p[0].Trim()
        if ($groups -and ($groups -notcontains $g)) { continue }
        $list += [pscustomobject]@{ Group = $g; Name = $p[1].Trim(); Url = $p[2].Trim() }
    }
    return $list
}

# Игры, которые человек выбрал в плитке «Игры» (группы из games.txt). Пусто — игры не выбраны или выключены.
function Get-GameGroups($s) {
    if (-not $s.games) { return @() }
    $known = @(Get-Content -LiteralPath $GamesFile -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object {
        $t = $_.Trim(); if ($t -and -not $t.StartsWith('#') -and $t -match '\|') { ($t -split '\|')[0].Trim() } } | Select-Object -Unique)
    return @(([string]$s.gameList) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $known -contains $_ })
}

# По каким сайтам судить, работает ли обход: то, что человек отметил в «Для чего обход».
function Get-CheckGroups($s, [switch]$NoTelegram) {
    $g = @()
    if ($s.checkYouTube) { $g += 'YouTube' }
    if ($s.checkDiscord) { $g += 'Discord' }
    if (-not $g) { $g = @('YouTube', 'Discord') }
    if ($s.telegram -and -not $NoTelegram) { $g += 'Telegram' }
    return $g
}

# Параллельно открывает страницы через curl и читает первые 128 КБ каждой.
# «Открылось» = пришло 128 КБ или страница целиком. Так ловится и полная блокировка, и типичное
# «зависание» на 16-20 КБ, а трафика в разы меньше, чем при скачивании страниц целиком
# (главная YouTube — около мегабайта, сторож проверяет её раз в 10 минут).
$script:TestCapBytes = 128KB

# Последние $max байт из (старый хвост + первые $n байт буфера) — без побайтового цикла.
function Join-TailBytes([byte[]]$tail, [byte[]]$buf, [int]$n, [int]$max) {
    $fromBuf = [math]::Min($n, $max)
    $fromTail = [math]::Min($tail.Length, $max - $fromBuf)
    $r = New-Object byte[] ($fromTail + $fromBuf)
    if ($fromTail -gt 0) { [Array]::Copy($tail, $tail.Length - $fromTail, $r, 0, $fromTail) }
    [Array]::Copy($buf, $n - $fromBuf, $r, $fromTail, $fromBuf)
    return ,$r
}

function Test-Targets($targets, [int]$maxTime = 10) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    $marker = [Text.Encoding]::ASCII.GetBytes('@@ZW@@')
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $jobs = @()
    foreach ($t in @($targets)) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $curl
        # тело страницы идёт в наш поток (читаем сами и обрываем на 128 КБ), итог curl — строкой после метки @@ZW@@
        $psi.Arguments = ('-s -L --ssl-no-revoke --connect-timeout 5 --max-time {0} -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" -w "\n@@ZW@@%{{http_code}} %{{size_download}} %{{time_total}} %{{time_connect}} %{{remote_ip}}" "{1}"' -f $maxTime, $t.Url)
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $j = [pscustomobject]@{ T = $t; P = $null; Stream = $null; Buf = (New-Object byte[] 16384); Task = $null
                                Total = [int64]0; Tail = (New-Object byte[] 0); Done = $false; Capped = $false; Ms = 0 }
        try {
            $j.P = [System.Diagnostics.Process]::Start($psi)
            [void]$j.P.StandardError.ReadToEndAsync()   # чтобы curl не встал на заполненном потоке ошибок
            $j.Stream = $j.P.StandardOutput.BaseStream
            $j.Task = $j.Stream.ReadAsync($j.Buf, 0, $j.Buf.Length)
        } catch { $j.Done = $true }
        $jobs += $j
    }
    # читаем все потоки одновременно: если читать по очереди, curl встанет на заполненном канале и упрётся в тайм-аут
    $deadline = ($maxTime + 5) * 1000
    while ($sw.ElapsedMilliseconds -lt $deadline) {
        $left = 0
        foreach ($j in $jobs) {
            if ($j.Done) { continue }
            if (-not $j.Task.IsCompleted) { $left++; continue }
            $n = 0
            try { $n = $j.Task.Result } catch { $n = 0 }
            if ($n -le 0) { $j.Done = $true; $j.Ms = $sw.ElapsedMilliseconds; continue }
            $j.Total += $n
            $j.Tail = Join-TailBytes $j.Tail $j.Buf $n 600
            if ($j.Total -ge $TestCapBytes) {
                $j.Capped = $true; $j.Done = $true; $j.Ms = $sw.ElapsedMilliseconds
                try { $j.P.Kill() } catch {}
                continue
            }
            try { $j.Task = $j.Stream.ReadAsync($j.Buf, 0, $j.Buf.Length); $left++ } catch { $j.Done = $true; $j.Ms = $sw.ElapsedMilliseconds }
        }
        if ($left -eq 0) { break }
        Start-Sleep -Milliseconds 15
    }
    $res = @()
    foreach ($j in $jobs) {
        $code = -1; $text = ''
        if ($j.P) {
            if (-not $j.Done) { try { $j.P.Kill() } catch {}; $j.Ms = $sw.ElapsedMilliseconds; $code = 28 }
            elseif ($j.Capped) { $code = 0 }
            else {
                try { [void]$j.P.WaitForExit(2000); $code = $j.P.ExitCode } catch {}
            }
            try { $j.P.Dispose() } catch {}
        }
        if (-not $j.Capped -and $j.Tail.Length) {
            $tb = $j.Tail
            $pos = -1
            for ($k = $tb.Length - $marker.Length; $k -ge 0; $k--) {
                $m = $true
                for ($q = 0; $q -lt $marker.Length; $q++) { if ($tb[$k + $q] -ne $marker[$q]) { $m = $false; break } }
                if ($m) { $pos = $k; break }
            }
            if ($pos -ge 0) { $text = [Text.Encoding]::ASCII.GetString($tb, $pos + $marker.Length, $tb.Length - $pos - $marker.Length) }
        }
        $parts = @($text.Trim() -split '\s+')
        $http = '000'; $bytes = $j.Total; $secs = [double]$maxTime; $conn = 0.0; $ip = ''
        if ($j.Capped) {
            # 128 КБ пришли без задержек — сайт точно открывается (подробностей curl не дождались, да они и не нужны)
            $http = '200'; $secs = [math]::Round($j.Ms / 1000.0, 2); $conn = 0.001
        } elseif ($parts.Count -ge 3) {
            $http = $parts[0]
            [void][int64]::TryParse($parts[1], [ref]$bytes)
            [void][double]::TryParse($parts[2], [Globalization.NumberStyles]::Float, $Inv, [ref]$secs)
        }
        if (-not $j.Capped -and $parts.Count -ge 4) { [void][double]::TryParse($parts[3], [Globalization.NumberStyles]::Float, $Inv, [ref]$conn) }
        if (-not $j.Capped -and $parts.Count -ge 5) { $ip = $parts[4] }
        $kind = Get-FailKind (($code -eq 0) -and ($http -ne '000')) $code $conn $ip
        $res += [pscustomobject]@{
            Group = $j.T.Group; Name = $j.T.Name; Url = $j.T.Url
            Ok = ($kind -eq 'ok'); Http = $http; Bytes = $bytes; Seconds = $secs; Exit = $code; Connect = $conn; Ip = $ip
            Kind = $kind
        }
    }
    return $res
}

# Почему не открылось, простыми словами:
#   ok  — открылось;  dns — адрес не находится или подменён провайдером;
#   ip  — к серверу не подключиться вообще (заблокирован сам адрес, обход DPI тут бессилен);
#   dpi — подключение есть, но его обрывают или «замораживают» — это лечит обход/другая стратегия.
function Test-FakeIp([string]$ip) {
    if (-not $ip) { return $false }
    return ($ip -match '^(0\.|127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|::1$|::$)')
}
function Get-FailKind([bool]$ok, [int]$code, [double]$conn, [string]$ip) {
    if ($ok) { if (Test-FakeIp $ip) { return 'dns' } else { return 'ok' } }
    if ($code -eq 6) { return 'dns' }
    if (Test-FakeIp $ip) { return 'dns' }
    if ($conn -le 0 -and @(7, 28) -contains $code) { return 'ip' }
    return 'dpi'
}

function Get-KindText([string]$kind) {
    switch ($kind) {
        'ok'  { return 'открывается' }
        'dns' { return 'адрес не находится или подменён — поможет «Защищённый DNS» в настройках' }
        'ip'  { return 'сервер недоступен совсем — похоже, заблокирован сам адрес; обход тут не поможет' }
        default { return 'соединение обрывают — это снимает обход; если он включён, нажмите «Подобрать заново»' }
    }
}

# Итог проверки понятными словами: строка на группу и совет, что делать.
function Get-Diagnosis($results) {
    $lines = @()
    $groups = @(@($results) | ForEach-Object { $_.Group } | Select-Object -Unique)
    $kinds = @()
    foreach ($g in $groups) {
        $all = @(@($results) | Where-Object { $_.Group -eq $g })
        $bad = @($all | Where-Object { $_.Kind -ne 'ok' })
        if (-not $bad) { $lines += ('[+] {0} — всё открывается' -f $g); continue }
        if ($bad.Count -eq $all.Count -and $g -eq 'Интернет') { $lines += '[-] Интернет — не открываются даже обычные сайты: нет подключения к интернету'; $kinds += 'offline'; continue }
        $lines += ('[-] {0} — открывается {1} из {2}:' -f $g, ($all.Count - $bad.Count), $all.Count)
        foreach ($b in $bad) { $lines += ('      {0}: {1}' -f $b.Name, (Get-KindText $b.Kind)); $kinds += $b.Kind }
    }
    $lines += ''
    if ($kinds -contains 'offline') { $lines += 'Что делать: проверьте Wi-Fi или кабель.' }
    elseif (-not $kinds) { $lines += 'Всё в порядке.' }
    else {
        if ($kinds -contains 'dpi') { $lines += 'Что делать: обрывы соединения лечит обход. Если он включён, нажмите «Подобрать заново».' }
        if ($kinds -contains 'dns') { $lines += 'Что делать: провайдер подменяет адреса сайтов. Включите «Защищённый DNS» в настройках.' }
        if ($kinds -contains 'ip')  { $lines += 'Учтите: если заблокирован сам адрес сервера, обход не поможет. Для Telegram включите прокси (галочка Telegram), для остального нужен VPN.' }
    }
    return $lines
}

# Короткая строка для окна: «YouTube ✓ · Discord ✓ · Telegram ✗»
function Get-DiagnosisShort($results) {
    $parts = @()
    foreach ($g in @(@($results) | ForEach-Object { $_.Group } | Select-Object -Unique)) {
        if ($g -eq 'Интернет') { continue }
        $all = @(@($results) | Where-Object { $_.Group -eq $g })
        $okc = @($all | Where-Object { $_.Kind -eq 'ok' }).Count
        if ($okc -eq $all.Count) { $parts += ($g + ' ✓') } elseif ($okc -gt 0) { $parts += ('{0} {1}/{2}' -f $g, $okc, $all.Count) } else { $parts += ($g + ' ✗') }
    }
    return ($parts -join '  ·  ')
}

function Format-Kb([int64]$b) { return ('{0:N0} КБ' -f [math]::Round($b / 1KB)) }

function Get-ExitReason([int]$code) {
    switch ($code) {
        0  { return 'ок' }
        6  { return 'не найден адрес (DNS)' }
        7  { return 'нет соединения' }
        28 { return 'зависло / таймаут' }
        35 { return 'сбой TLS' }
        56 { return 'соединение сброшено' }
        -1 { return 'curl не запустился' }
        default { return "ошибка curl $code" }
    }
}

# ---------- блокировка от одновременного автоподбора и обновления ----------
# Раньше это был файл с номером процесса: если подбор падал, а Windows отдавала тот же номер другому
# процессу, программа навсегда считала, что «подбор уже идёт». Системный mutex такого не допускает.
function Test-AutopickRunning {
    $m = Enter-NamedLock 'autopick' 0
    if ($m) { Exit-NamedLock $m; return $false }
    return $true
}

# Занять блокировку на время подбора/обновления. Возвращает её (или $null, если уже занята).
function Enter-AutopickLock {
    Remove-Item -LiteralPath $LockFile -Force -ErrorAction SilentlyContinue   # файл от старых версий
    return (Enter-NamedLock 'autopick' 0)
}

# Лимитное подключение (мобильный интернет, раздача с телефона, отмеченное «лимитным» в настройках Windows).
function Test-MeteredNetwork {
    try {
        [void][Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime]
        $p = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
        if (-not $p) { return $false }
        $c = $p.GetConnectionCost()
        return ($c.NetworkCostType -in @('Fixed', 'Variable') -or $c.ApproachingDataLimit -or $c.OverDataLimit)
    } catch { return $false }
}

# ---------- сторож (задача в Планировщике Windows) ----------
function Register-Watchdog([int]$minutes) {
    $root = Initialize-Junction
    $exe = Get-AppExe
    if ($exe -and (Test-AppExeIsNew $exe)) {
        # «Улучшенный запрет.exe /watchdog» проверяет всё сам и запускает PowerShell, только если что-то не так
        $action = New-ScheduledTaskAction -Execute $exe -Argument '/watchdog' -WorkingDirectory $RealRoot
    } else {
        $ps1 = Join-Path $root 'improved\watchdog.ps1'
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $ps1)
    }
    $start = (Get-Date).AddMinutes(1)
    try {
        $t1 = New-ScheduledTaskTrigger -Once -At $start -RepetitionInterval (New-TimeSpan -Minutes $minutes)
    } catch {
        $t1 = New-ScheduledTaskTrigger -Once -At $start -RepetitionInterval (New-TimeSpan -Minutes $minutes) -RepetitionDuration (New-TimeSpan -Days 3650)
    }
    $t2 = New-ScheduledTaskTrigger -AtStartup
    try { $t2.Delay = 'PT2M' } catch {}
    $triggers = @($t1, $t2)
    # ещё сторож запускается через 30 с после выхода из сна и после подключения к сети (смена Wi-Fi, кабель):
    # раньше сайты в такой момент могли не открываться до следующей проверки по таймеру
    $t3 = New-WakeNetworkTrigger
    if ($t3) { $triggers += $t3 }
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
    try {
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $triggers -Principal $principal -Settings $set -Force -ErrorAction Stop | Out-Null
    } catch {
        if (-not $t3) { throw }
        # если Windows не приняла событийный запуск — регистрируем как раньше, только по таймеру
        Write-Log ('Сторож: запуск после сна и смены сети не настроился — ' + $_.Exception.Message)
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($t1, $t2) -Principal $principal -Settings $set -Force | Out-Null
    }
}

function New-WakeNetworkTrigger {
    try {
        $cls = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ErrorAction Stop
        $t = New-CimInstance -CimClass $cls -ClientOnly
        $t.Enabled = $true
        $t.Delay = 'PT30S'
        $t.Subscription = '<QueryList><Query Id="0" Path="System">' +
            '<Select Path="System">*[System[Provider[@Name=''Microsoft-Windows-Power-Troubleshooter''] and EventID=1]]</Select>' +
            '<Select Path="Microsoft-Windows-NetworkProfile/Operational">*[System[EventID=10000]]</Select>' +
            '</Query></QueryList>'
        return $t
    } catch { return $null }
}

# Включён ли у сторожа запуск после сна/смены сети (у сторожей, поставленных старыми версиями, его нет).
function Test-WatchdogHasWakeTrigger {
    try {
        $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        return [bool](@($t.Triggers) | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_TaskEventTrigger' })
    } catch { return $false }
}

function Unregister-Watchdog {
    try { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop } catch {}
}

function Test-WatchdogRegistered {
    return [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)
}

# ---------- общие действия для меню и окна приложения ----------
function Get-CheckLines($results) {
    $lines = @()
    $lastGroup = ''
    foreach ($r in @($results)) {
        if ($r.Group -ne $lastGroup) { $lines += $r.Group; $lastGroup = $r.Group }
        if ($r.Ok) {
            $lines += ('  [+] {0} — открывается ({1}, {2:N1} с)' -f $r.Name, (Format-Kb $r.Bytes), $r.Seconds)
        } else {
            $lines += ('  [-] {0} — НЕ открывается ({1})' -f $r.Name, (Get-ExitReason $r.Exit))
        }
    }
    return $lines
}

# Возвращает домен, если добавлен; $null — если адрес неверный; '' — если уже был в списке.
function Add-UserSite([string]$raw) {
    $d = Get-SiteDomain $raw
    if (-not $d) { return $null }
    if (-not (Add-ListSite 'list-general-user.txt' $d)) { return '' }
    Write-Log ('Добавлен сайт: {0}' -f $d)
    return $d
}

# Адрес сайта из того, что вставил человек (ссылка, «www.», русский домен) — или $null
function Get-SiteDomain([string]$raw) {
    $d = "$raw".Trim().ToLower()
    $d = $d -replace '^[a-z]+://', '' -replace '[/?#:].*$', '' -replace '^www\.', ''
    try { $d = (New-Object System.Globalization.IdnMapping).GetAscii($d) } catch {}
    if ($d -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') { return $null }
    return $d
}

function Get-ListSites([string]$name) {
    $file = Join-Path $RealRoot ('lists\' + $name)
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    return @(Get-Content -LiteralPath $file -Encoding UTF8 | ForEach-Object { $_.Trim().TrimStart('^').ToLower() } |
        Where-Object { $_ -and -not $_.StartsWith('#') -and $_ -ne 'domain.example.abc' })
}

# Есть ли сайт в списке (сам или его родительский домен: в списке youtube.com — значит, и m.youtube.com)
function Test-ListHas([string]$name, [string]$d) {
    $all = Get-ListSites $name
    $p = $d
    while ($p -match '\.') {
        if ($all -contains $p) { return $true }
        $p = $p.Substring($p.IndexOf('.') + 1)
    }
    return $false
}

function Add-ListSite([string]$name, [string]$d) {
    Initialize-UserLists
    if (Test-ListHas $name $d) { return $false }
    $file = Join-Path $RealRoot ('lists\' + $name)
    $text = [IO.File]::ReadAllText($file)
    if ($text.Length -and -not $text.EndsWith("`n")) { $text += "`r`n" }
    [IO.File]::WriteAllText($file, $text + $d + "`r`n", [Text.Encoding]::ASCII)
    return $true
}

function Remove-ListSite([string]$name, [string]$d) {
    $file = Join-Path $RealRoot ('lists\' + $name)
    if (-not (Test-Path -LiteralPath $file)) { return }
    $lines = @(Get-Content -LiteralPath $file -Encoding UTF8 | Where-Object { $_.Trim().ToLower() -ne $d })
    Set-UserList $name $lines
}

# Записать свой список целиком. Пустым файл оставлять нельзя: со списком без строк запрет не запускается.
function Set-UserList([string]$name, [string[]]$lines) {
    $file = Join-Path $RealRoot ('lists\' + $name)
    $keep = @($lines | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
    if (-not @($keep | Where-Object { -not $_.StartsWith('#') }).Count) {
        $keep += $(if ($name -like 'ipset*') { '203.0.113.113/32' } else { 'domain.example.abc' })
    }
    [IO.File]::WriteAllText($file, (($keep -join "`r`n") + "`r`n"), [Text.Encoding]::ASCII)
}

# ---------- сервер программы: отчёты и общая статистика ----------
# Маленький бесплатный сервер на Cloudflare (installer\cloudflare-worker.js), адрес — в improved\service.txt.
# Отчёт он пересылает автору в Telegram (ключ бота хранится на сервере, не в программе).
# Статистика: программа сообщает только «стратегия X заработала» и номер версии; провайдера и регион
# сервер определяет сам по адресу запроса, а сам адрес не хранит. Нет файла — всё это выключено.
$script:ServiceFile = Join-Path $PSScriptRoot 'service.txt'
$script:CommunityBest = @()

function Get-ServiceConfig {
    $c = @{ Url = ''; To = 'автору программы' }
    try {
        foreach ($l in [IO.File]::ReadAllLines($ServiceFile, [Text.Encoding]::UTF8)) {
            $t = $l.Trim()
            if ($t -match '^url\s*=\s*(https://[A-Za-z0-9.-]+(/[^\s]*)?)$') { $c.Url = $Matches[1].TrimEnd('/') }
            elseif ($t -match '^to\s*=\s*(.+)$') { $c.To = $Matches[1].Trim() }
        }
    } catch {}
    return $c
}

# curl с путями только из латиницы: встроенный в Windows curl путает русские буквы в аргументах
# (а в пути к временной папке бывает русское имя пользователя). Поэтому работаем из этой папки.
function Invoke-ServiceCurl([string]$dir, [string[]]$curlArgs, [int]$maxTime) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    Push-Location -LiteralPath $dir
    try {
        $out = & $curl -sS (Get-CurlTlsArg) --connect-timeout 10 --max-time $maxTime -H 'User-Agent: zapret-improved' -o 'answer.txt' -w '%{http_code}' @curlArgs 2>$null
        $code = 0; [void][int]::TryParse(("$out" -replace '\D', ''), [ref]$code)
        $ans = ''
        if (Test-Path -LiteralPath 'answer.txt') { $ans = [IO.File]::ReadAllText((Join-Path $dir 'answer.txt'), [Text.Encoding]::UTF8) }
        return [pscustomobject]@{ Code = $code; Text = $ans }
    } finally { Pop-Location }
}

function New-ServiceTemp {
    $d = Join-Path $env:TEMP ('zapret-svc-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    return $d
}

# Что чаще всего работает у людей с тем же провайдером (для порядка автоподбора). Тихо, до 8 секунд.
function Update-CommunityBest {
    $script:CommunityBest = @()
    $cfg = Get-ServiceConfig
    if (-not $cfg.Url) { return $null }
    $d = New-ServiceTemp
    try {
        $r = Invoke-ServiceCurl $d @(($cfg.Url + '/best')) 8
        if ($r.Code -ne 200) { return $null }
        $j = $r.Text | ConvertFrom-Json
        $all = @(Get-Strategies)
        $script:CommunityBest = @(@($j.list) | Where-Object { $all -contains [string]$_.s } | Select-Object -First 3)
        return $j
    } catch { return $null } finally { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
}

# «С этой стратегией всё открылось» — анонимно, если человек не выключил это в настройках
function Send-Stat([string]$strategy) {
    try {
        $cfg = Get-ServiceConfig
        $x = Get-Settings
        if (-not $cfg.Url -or -not $strategy -or -not $x.shareStats) { return }
        # одна и та же стратегия — не чаще раза в день
        $mark = $strategy + '|' + (Get-Date -Format 'yyyy-MM-dd')
        if ($x.statSent -eq $mark) { return }
        $x.statSent = $mark; Save-Settings $x
        $d = New-ServiceTemp
        try {
            $body = @{ s = $strategy; v = (Get-AppVersion) } | ConvertTo-Json -Compress
            [IO.File]::WriteAllText((Join-Path $d 'stat.json'), $body, (New-Object Text.UTF8Encoding($false)))
            [void](Invoke-ServiceCurl $d @('-H', 'Content-Type: application/json', '--data-binary', '@stat.json', ($cfg.Url + '/stat')) 8)
        } finally { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
    } catch {}
}

# Отправить отчёт автору. Возвращает текст ошибки или '' при успехе.
function Send-SupportReport([string]$zip, [string]$name, [string]$comment) {
    $cfg = Get-ServiceConfig
    if (-not $cfg.Url) { return 'отправка не настроена' }
    $d = New-ServiceTemp
    try {
        Copy-Item -LiteralPath $zip -Destination (Join-Path $d 'report.zip')
        $u8 = New-Object Text.UTF8Encoding($false)
        [IO.File]::WriteAllText((Join-Path $d 'name.txt'), $name, $u8)
        [IO.File]::WriteAllText((Join-Path $d 'comment.txt'), $comment, $u8)
        $r = Invoke-ServiceCurl $d @('-F', 'file=@report.zip;type=application/zip', '-F', 'name=<name.txt', '-F', 'comment=<comment.txt',
                                     '-F', ('v=' + (Get-AppVersion)), ($cfg.Url + '/report')) 90
        if ($r.Code -eq 200) { return '' }
        if ($r.Code -eq 0) { return 'сервер не ответил (нет связи?)' }
        $why = ''
        try { $why = ($r.Text | ConvertFrom-Json).error } catch {}
        return $(if ($why) { $why } else { 'сервер ответил ошибкой ' + $r.Code })
    } catch { return $_.Exception.Message }
    finally { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
}

# ---------- скорость YouTube ----------
# Провайдеры часто не блокируют YouTube, а замедляют: страница открывается, видео грузится рывками.
# Скорость меряем на большом файле самого YouTube (скрипт плеера, ~2,5 МБ): качаем до 8 секунд.
$script:YtSpeedUrl = $null
$script:SpeedFast = 700   # КБ/с и больше — видео в хорошем качестве идёт без рывков
$script:SpeedSlow = 250   # меньше — заметно тормозит
$script:BaselineUrl = 'https://mirror.yandex.ru/ubuntu/ls-lR.gz'   # не заблокировано и не замедлено — для сравнения

function Get-YoutubeSpeedUrl {
    if ($null -ne $script:YtSpeedUrl) { return $script:YtSpeedUrl }
    $script:YtSpeedUrl = ''   # одна попытка за запуск: не нашли — больше не ищем
    $html = Get-WebText 'https://www.youtube.com/?hl=ru' 12
    if ($html) {
        $m = [regex]::Match($html, '"jsUrl":"(/s/player/[^"]+?/base\.js)"')
        if ($m.Success) { $script:YtSpeedUrl = 'https://www.youtube.com' + $m.Groups[1].Value }
    }
    return $script:YtSpeedUrl
}

# Скорость скачивания в КБ/с (-1 — не получилось)
function Measure-DownloadSpeed([string]$url, [int]$maxTime = 8) {
    if (-not $url) { return -1 }
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    try {
        $out = & $curl -s -L (Get-CurlTlsArg) --connect-timeout 5 --max-time $maxTime -r 0-4999999 `
            -A 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' -o NUL -w '%{http_code} %{speed_download} %{size_download}' $url 2>$null
        $p = "$out".Trim() -split '\s+'
        $speed = 0.0; $size = 0.0
        if ($p.Count -lt 3 -or ($p[0] -ne '200' -and $p[0] -ne '206')) { return -1 }   # ошибка или заглушка провайдера
        $inv = [Globalization.CultureInfo]::InvariantCulture
        if (-not [double]::TryParse($p[1], [Globalization.NumberStyles]::Float, $inv, [ref]$speed)) { return -1 }
        if (-not [double]::TryParse($p[2], [Globalization.NumberStyles]::Float, $inv, [ref]$size)) { return -1 }
        if ($size -lt 65536) { return -1 }   # слишком мало скачалось — замер ничего не говорит
        return [math]::Round($speed / 1024, 0)
    } catch { return -1 }
}

function Measure-YoutubeSpeed { return (Measure-DownloadSpeed (Get-YoutubeSpeedUrl)) }

function Get-SpeedClass([double]$kbs) {
    if ($kbs -lt 0) { return '' }
    if ($kbs -ge $SpeedFast) { return 'fast' }
    if ($kbs -ge $SpeedSlow) { return 'medium' }
    return 'slow'
}

function Get-SpeedText([double]$kbs) {
    if ($kbs -lt 0) { return 'не удалось измерить' }
    $v = $(if ($kbs -ge 1024) { '{0:N1} МБ/с' -f ($kbs / 1024) } else { '{0:N0} КБ/с' -f $kbs })
    $w = @{ fast = 'быстро'; medium = 'средне, в высоком качестве может подтормаживать'; slow = 'медленно, видео будет грузиться рывками' }[(Get-SpeedClass $kbs)]
    return ('{0} — {1}' -f $v, $w)
}

function Save-YoutubeSpeed([double]$kbs) {
    try { $x = Get-Settings; $x.ytSpeed = [int]$kbs; $x.ytSpeedAt = (Get-Date).ToString('o'); $x.ytSpeedFor = $x.strategy; Save-Settings $x } catch {}
}

# ---------- код «поделиться способом» ----------
# ZAPRET-<base64 JSON>: стратегия и для чего обход (YouTube, Discord, игры, нужен ли защищённый DNS).
# Ничего личного: ни имён сетей, ни адресов. Код делает окно (Настройки → «Поделиться»).
function Read-ShareCode([string]$text) {
    $m = [regex]::Match("$text", 'ZAPRET-([A-Za-z0-9+/=_-]{8,})')
    if (-not $m.Success) { return $null }
    try {
        $b = $m.Groups[1].Value.Replace('-', '+').Replace('_', '/')
        while ($b.Length % 4) { $b += '=' }
        $j = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b)) | ConvertFrom-Json
        if (-not $j.s -or "$($j.s)" -notmatch '^general[^\\/:*?"<>|]*\.bat$') { return $null }
        return [pscustomobject]@{ Strategy = [string]$j.s; YouTube = [bool]$j.y; Discord = [bool]$j.d; Games = [bool]$j.g; Dns = [bool]$j.n }
    } catch { return $null }
}

# ---------- уведомления у часов ----------
# Сторож работает от имени системы и показать уведомление не может: он оставляет его в настройках,
# а окно (значок у часов) показывает. Пишем коротко и только о том, что человек заметил бы сам.
function Add-Notice([string]$text) {
    Write-Log ('Уведомление: {0}' -f $text)
    try { $x = Get-Settings; $x.notice = (Get-Date).ToString('o') + '|' + $text; Save-Settings $x } catch {}
}

# ---------- пауза и VPN ----------
$script:VpnRx = 'WireGuard|Wintun|TAP-Windows|OpenVPN|AmneziaWG|Outline|NordLynx|Hiddify|sing-?box|sing-tun|WARP|Windscribe|VPN'

function Get-VpnAdapters {
    $r = @()
    try {
        foreach ($a in @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })) {
            if (($a.InterfaceDescription + ' ' + $a.Name) -match $VpnRx) { $r += $a.Name }
        }
    } catch {}
    return $r
}

function Clear-Pause($s) {
    if ($s.pauseReason -or $s.pausedUntil) { $s.pauseReason = ''; $s.pausedUntil = '' }
    # включили вручную, когда VPN работает, — значит, так и надо: не ставим на паузу до выключения VPN
    $o = [bool]($s.vpnPause -and @(Get-VpnAdapters).Count)
    if ([bool]$s.vpnOverride -ne $o) { $s.vpnOverride = $o }
}

# ---------- способ для каждой сети ----------
# Имя сети — как его показывает Windows (имя Wi-Fi, «Сеть 2» и т.п.); VPN-подключения не считаются.
function Get-NetworkName {
    try {
        $vpn = @(Get-VpnAdapters)
        foreach ($p in @(Get-NetConnectionProfile -ErrorAction Stop | Sort-Object { if ("$($_.IPv4Connectivity)" -eq 'Internet') { 0 } else { 1 } })) {
            if ($vpn -contains $p.InterfaceAlias) { continue }
            if (("$($p.InterfaceAlias) $($p.Name)") -match $VpnRx) { continue }
            if ($p.Name) { return [string]$p.Name }
        }
    } catch {}
    return ''
}

function Get-NetStrategies($s) {
    $h = [ordered]@{}
    try {
        if ($s.netStrategies) {
            $j = $s.netStrategies | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { $h[$p.Name] = [string]$p.Value }
        }
    } catch {}
    return $h
}

# Запомнить: в этой сети с этой стратегией всё открывается (хранятся последние 10 сетей)
function Save-NetStrategy([string]$net, [string]$strategy) {
    if (-not $net -or -not $strategy) { return }
    $x = Get-Settings
    if (-not $x.netRemember) { return }
    $h = Get-NetStrategies $x
    if ($h.Contains($net) -and $h[$net] -eq $strategy) { return }
    $n = [ordered]@{}
    $n[$net] = $strategy
    foreach ($k in @($h.Keys)) { if ($k -ne $net -and $n.Count -lt 10) { $n[$k] = $h[$k] } }
    $x.netStrategies = ($n | ConvertTo-Json -Compress)
    Save-Settings $x
    Write-Log ('Запомнил: в сети «{0}» работает {1}' -f $net, (Get-StrategyTitle $strategy))
}

# ---------- значок у часов при входе в Windows ----------
$script:TrayTaskName = 'Улучшенный запрет (значок у часов)'

function Get-AppExe {
    $exe = Join-Path $RealRoot 'Улучшенный запрет.exe'
    if (Test-Path -LiteralPath $exe) { return $exe }
    return $null
}

# Закрыть окно программы: новое (.exe) и прежнее (PowerShell, app.ps1). Сторожа (/watchdog) — только с -All.
function Stop-AppWindow([switch]$All) {
    $n = 0
    try {
        Get-CimInstance Win32_Process -Filter "Name='Улучшенный запрет.exe'" -ErrorAction Stop |
            Where-Object { $All -or "$($_.CommandLine)" -notmatch '/watchdog' } |
            ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop; $n++ } catch {} }
    } catch {}
    try {
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop |
            Where-Object { "$($_.CommandLine)" -like '*\improved\app.ps1*' } |
            ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop; $n++ } catch {} }
    } catch {}
    return $n
}

# Новая программа (окно на C#, версия 2+) умеет работать сторожем; прежняя запускалка — нет.
function Test-AppExeIsNew([string]$exe) {
    try { return ([version](Get-Item -LiteralPath $exe).VersionInfo.FileVersion).Major -ge 2 } catch { return $false }
}

# Чем сейчас запускается сторож: 'exe', 'ps1' или '' (сторожа нет)
function Get-WatchdogRunner {
    try {
        $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        if (@($t.Actions)[0].Execute -like '*.exe' -and @($t.Actions)[0].Execute -notlike '*powershell.exe') { return 'exe' }
        return 'ps1'
    } catch { return '' }
}

function Register-TrayAutostart {
    $exe = Get-AppExe
    if ($exe) {
        $action = New-ScheduledTaskAction -Execute $exe -Argument '/tray' -WorkingDirectory $RealRoot
    } else {
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{0}" -Tray' -f (Join-Path $ImprovedDir 'app.ps1'))
    }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    try { $trigger.Delay = 'PT20S' } catch {}
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TrayTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $set -Force | Out-Null
}

function Unregister-TrayAutostart {
    try { Unregister-ScheduledTask -TaskName $TrayTaskName -Confirm:$false -ErrorAction Stop } catch {}
}

function Test-TrayAutostart {
    return [bool](Get-ScheduledTask -TaskName $TrayTaskName -ErrorAction SilentlyContinue)
}

# ---------- пинг ----------
$script:PingTargetsFile = Join-Path $PSScriptRoot 'ping-targets.txt'
$script:LivePingHost = '77.88.8.8'

function Get-PingTargets([string[]]$groups) {
    $list = @()
    if (-not (Test-Path -LiteralPath $PingTargetsFile)) { return $list }
    foreach ($l in (Get-Content -LiteralPath $PingTargetsFile -Encoding UTF8)) {
        $t = $l.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $p = $t -split '\|'
        if ($p.Count -lt 3) { continue }
        $g = $p[0].Trim()
        if ($groups -and ($groups -notcontains $g)) { continue }
        $list += [pscustomobject]@{ Group = $g; Name = $p[1].Trim(); Host = $p[2].Trim() }
    }
    return $list
}

# ICMP-пинг (count раз, все адреса параллельно) + время TCP-подключения к порту 443.
# TCP показывает, пускает ли провайдер к серверу вообще (полезно, когда пинг закрыт или IP заблокирован).
function Test-PingTargets($targets, [int]$count = 4) {
    $targets = @($targets)
    $n = $targets.Count
    $times = @(); $sent = @(); $dnsOk = @()
    foreach ($t in $targets) {
        $times += , (New-Object System.Collections.ArrayList); $sent += 0
        $ok = $true
        try { [void][System.Net.Dns]::GetHostAddresses($t.Host) } catch { $ok = $false }
        $dnsOk += $ok
    }

    for ($round = 0; $round -lt $count; $round++) {
        $tasks = New-Object 'System.Collections.Generic.List[System.Threading.Tasks.Task]'
        $pings = @()
        foreach ($t in $targets) {
            $pg = New-Object System.Net.NetworkInformation.Ping
            $pings += $pg
            try { $tasks.Add($pg.SendPingAsync($t.Host, 1500)) } catch { $tasks.Add([System.Threading.Tasks.Task]::Delay(0)) }
        }
        try { [void][System.Threading.Tasks.Task]::WaitAll($tasks.ToArray(), 3000) } catch {}
        for ($i = 0; $i -lt $n; $i++) {
            $sent[$i]++
            $tk = $tasks[$i]
            try {
                if ($tk.Status -eq 'RanToCompletion' -and $tk.Result -and $tk.Result.Status -eq 'Success') {
                    [void]$times[$i].Add([int]$tk.Result.RoundtripTime)
                }
            } catch {}
        }
        foreach ($pg in $pings) { try { $pg.Dispose() } catch {} }
        if ($round -lt $count - 1) { Start-Sleep -Milliseconds 250 }
    }

    # TCP 443: запускаем все подключения сразу и засекаем, когда каждое завершилось
    $tcpMs = @(); $clients = @(); $ctasks = @()
    foreach ($t in $targets) {
        $c = New-Object System.Net.Sockets.TcpClient
        $clients += $c
        $tcpMs += $null
        try { $ctasks += $c.ConnectAsync($t.Host, 443) } catch { $ctasks += $null }
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $pending = $n
    while ($pending -gt 0 -and $sw.ElapsedMilliseconds -lt 3000) {
        $pending = 0
        for ($i = 0; $i -lt $n; $i++) {
            if ($null -ne $tcpMs[$i]) { continue }
            $ct = $ctasks[$i]
            if ($null -eq $ct) { $tcpMs[$i] = -1; continue }
            if ($ct.IsCompleted) {
                if ($ct.Status -eq 'RanToCompletion') { $tcpMs[$i] = [int]$sw.ElapsedMilliseconds } else { $tcpMs[$i] = -1 }
            } else { $pending++ }
        }
        if ($pending -gt 0) { Start-Sleep -Milliseconds 2 }
    }
    foreach ($c in $clients) { try { $c.Close() } catch {} }

    $res = @()
    for ($i = 0; $i -lt $n; $i++) {
        $tm = @($times[$i])
        $recv = $tm.Count
        $avg = $null; $min = $null; $max = $null
        if ($recv) {
            $m = $tm | Measure-Object -Average -Minimum -Maximum
            $avg = [int][math]::Round($m.Average); $min = [int]$m.Minimum; $max = [int]$m.Maximum
        }
        $tcp = $tcpMs[$i]; if ($null -eq $tcp) { $tcp = -1 }  # не дождались
        $res += [pscustomobject]@{
            Group = $targets[$i].Group; Name = $targets[$i].Name; Host = $targets[$i].Host
            Sent = $sent[$i]; Recv = $recv; Loss = [int][math]::Round(100 * ($sent[$i] - $recv) / [math]::Max(1, $sent[$i]))
            Avg = $avg; Min = $min; Max = $max; Tcp = $tcp; DnsOk = $dnsOk[$i]
        }
    }
    return $res
}

function Get-PingGrade([int]$ms) {
    if ($ms -le 50) { return 'отлично' }
    if ($ms -le 100) { return 'хорошо' }
    if ($ms -le 200) { return 'средне' }
    return 'плохо'
}

function Get-PingLines($results) {
    $lines = @()
    $lastGroup = ''
    foreach ($r in @($results)) {
        if ($r.Group -ne $lastGroup) { $lines += $r.Group; $lastGroup = $r.Group }
        $tcpText = if ($r.Tcp -ge 0) { 'подключение {0} мс' -f $r.Tcp } else { 'подключиться не удалось' }
        if ($r.Recv -gt 0) {
            $grade = Get-PingGrade $r.Avg
            $loss = if ($r.Loss -gt 0) { ', потери {0}%' -f $r.Loss } else { '' }
            $mark = if ($r.Loss -ge 50 -or $r.Avg -gt 200) { '[!]' } else { '[+]' }
            $lines += ('  {0} {1,-22} пинг {2} мс ({3}–{4}){5} · {6} — {7}' -f $mark, $r.Name, $r.Avg, $r.Min, $r.Max, $loss, $tcpText, $grade)
        } elseif (-not $r.DnsOk) {
            $lines += ('  [-] {0,-22} адрес не найден (DNS) — проверьте написание или интернет' -f $r.Name)
        } elseif ($r.Tcp -ge 0) {
            $lines += ('  [+] {0,-22} пинг закрыт сервером · {1} — {2}' -f $r.Name, $tcpText, (Get-PingGrade $r.Tcp))
        } else {
            $lines += ('  [-] {0,-22} не отвечает (ни пинг, ни подключение) — возможно, адрес заблокирован' -f $r.Name)
        }
    }
    return $lines
}

function Get-PingSummary($results) {
    $ok = @($results | Where-Object { $_.Recv -gt 0 })
    $base = @($results | Where-Object { $_.Group -eq 'Интернет' -and $_.Recv -gt 0 })
    $out = @('')
    if (-not $ok) {
        $out += 'Ни один адрес не ответил на пинг. Проверьте интернет (или пинг закрыт сетью/антивирусом).'
    } elseif ($base) {
        $avg = [int][math]::Round(($base | Measure-Object -Property Avg -Average).Average)
        $loss = [int][math]::Round(($base | Measure-Object -Property Loss -Average).Average)
        $out += ('Итого: обычный интернет — {0} мс ({1}){2}.' -f $avg, (Get-PingGrade $avg), $(if ($loss -gt 0) { ", потери $loss% — связь нестабильна" } else { ', без потерь' }))
    }
    $out += 'Пинг — это задержка самой сети. Запрет на него не влияет: он не ускоряет интернет, а снимает блокировку.'
    $out += 'Если пинг большой везде — дело в Wi-Fi, провайдере или загрузке сети, а не в стратегии.'
    return $out
}

# ---------- прокси для Telegram (TG WS Proxy от Flowseal, MIT) ----------
# Локальный MTProto-прокси: Telegram Desktop → 127.0.0.1:1443 → WebSocket через домены Telegram.
# Обходит замедление Telegram по IP-адресам, сторонние серверы не нужны.
$script:TgExeName   = 'TgWsProxy_windows.exe'
$script:TgProcName  = 'TgWsProxy_windows'
$script:TgUrl       = 'https://github.com/Flowseal/tg-ws-proxy/releases/latest/download/TgWsProxy_windows.exe'
$script:TgRunKey    = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:TgRunName   = 'TgWsProxy'

function Get-TgDir([string]$root) {
    if (-not $root) { $root = $RealRoot }
    return (Join-Path $root 'tgproxy')
}

function Get-TgExe([string]$root) { return (Join-Path (Get-TgDir $root) $TgExeName) }

function Test-TgInstalled { return (Test-Path -LiteralPath (Get-TgExe)) }

# Создаёт настройки прокси (переносной режим — всё хранится в tgproxy\TgWsProxy_data).
# Секрет генерируется свой на каждом компьютере.
function Initialize-TgConfig {
    $data = Join-Path (Get-TgDir) 'TgWsProxy_data'
    if (-not (Test-Path -LiteralPath $data)) { New-Item -ItemType Directory -Path $data | Out-Null }
    $cfgPath = Join-Path $data 'config.json'
    if (-not (Test-Path -LiteralPath $cfgPath)) {
        $bytes = New-Object byte[] 16
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $secret = -join ($bytes | ForEach-Object { $_.ToString('x2') })
        $cfg = [ordered]@{
            port = 1443; host = '127.0.0.1'; secret = $secret
            dc_ip = @('2:149.154.167.220', '4:149.154.167.220')
            verbose = $false; check_updates = $false; log_max_mb = 5; buf_kb = 256; pool_size = 4
            cfproxy = $true; h2 = $true
            cfproxy_user_domain_enabled = $false; cfproxy_user_domain = @()
            cfproxy_worker_enabled = $false; cfproxy_worker_domain = @()
            force_test_dc = $false; no_secure = $false; appearance = 'auto'; language = 'ru'; autostart = $false
        }
        [IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
    }
    # своё окно-инструкцию прокси не показываем: подключение делает наше приложение
    $marker = Join-Path $data '.first_run_done_mtproto'
    if (-not (Test-Path -LiteralPath $marker)) { [IO.File]::WriteAllText($marker, '') }
    return $cfgPath
}

function Get-TgConfig {
    $cfgPath = Initialize-TgConfig
    try { return (Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Get-TgLink {
    $c = Get-TgConfig
    if (-not $c -or -not $c.secret) { return $null }
    $h = [string]$c.host; if (-not $h -or $h -eq '0.0.0.0') { $h = '127.0.0.1' }
    $p = 1443; if ($c.port) { $p = [int]$c.port }
    return ('tg://proxy?server={0}&port={1}&secret=dd{2}' -f $h, $p, $c.secret)
}

function Test-TgRunning { return [bool](Get-Process -Name $TgProcName -ErrorAction SilentlyContinue) }

function Test-TgListening {
    $c = Get-TgConfig
    $p = 1443; if ($c -and $c.port) { $p = [int]$c.port }
    $tc = New-Object System.Net.Sockets.TcpClient
    try {
        $t = $tc.ConnectAsync('127.0.0.1', $p)
        return ($t.Wait(1500) -and $tc.Connected)
    } catch { return $false } finally { $tc.Close() }
}

# Скачивает свежую версию с GitHub (официальный релиз Flowseal/tg-ws-proxy).
function Update-TgProxy([scriptblock]$say) {
    if (-not $say) { $say = { param($t) } }
    $dir = Get-TgDir
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $tmp = Join-Path $dir 'download.tmp'
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    & $say 'Узнаю у GitHub последнюю версию TG WS Proxy и её контрольную сумму...'
    try { $asset = Get-GithubAsset 'Flowseal/tg-ws-proxy' 'latest' $TgExeName }
    catch { throw ('не удалось узнать версию TG WS Proxy: {0}. Можно скачать TgWsProxy_windows.exe вручную со страницы github.com/Flowseal/tg-ws-proxy/releases и положить в папку tgproxy.' -f $_.Exception.Message) }
    & $say ('Скачиваю TG WS Proxy {0} (около {1} МБ)...' -f $asset.Tag, [math]::Max(1, [math]::Round($asset.Size / 1MB)))
    Save-VerifiedDownload $asset $tmp 300
    & $say 'Файл совпадает с оригиналом на GitHub (SHA-256).'
    $wasRunning = Test-TgRunning
    if ($wasRunning) { Stop-TgProxy }
    Move-Item -LiteralPath $tmp -Destination (Get-TgExe) -Force
    try { Unblock-File -LiteralPath (Get-TgExe) -ErrorAction SilentlyContinue } catch {}
    & $say 'Скачано.'
    Write-Log 'TG WS Proxy: скачана свежая версия'
    return $wasRunning
}

function Start-TgProxy {
    if (Test-TgRunning) { return $true }
    $root = Initialize-Junction
    [void](Initialize-TgConfig)
    $exe = Get-TgExe $root
    if (-not (Test-Path -LiteralPath $exe)) { throw 'TG WS Proxy не установлен' }
    Start-Process -FilePath $exe -WorkingDirectory (Get-TgDir $root) | Out-Null
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-TgListening) { return $true }
    }
    return (Test-TgRunning)
}

function Stop-TgProxy {
    Get-Process -Name $TgProcName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
}

function Test-TgAutostart {
    try { return [bool]((Get-ItemProperty -Path $TgRunKey -Name $TgRunName -ErrorAction Stop).$TgRunName) } catch { return $false }
}

function Set-TgAutostart([bool]$on) {
    if ($on) {
        $root = Initialize-Junction
        Set-ItemProperty -Path $TgRunKey -Name $TgRunName -Value ('"{0}"' -f (Get-TgExe $root))
    } else {
        Remove-ItemProperty -Path $TgRunKey -Name $TgRunName -ErrorAction SilentlyContinue
    }
}


# ---------- версия запрета и автообновление ----------
$script:UpdateTaskName = 'Zapret AutoUpdate (улучшенный запрет)'

function Get-ZapretVersion {
    try {
        $m = Select-String -LiteralPath (Join-Path $RealRoot 'service.bat') -Pattern 'set "LOCAL_VERSION=([^"]+)"' | Select-Object -First 1
        if ($m) { return $m.Matches[0].Groups[1].Value.Trim() }
    } catch {}
    return '?'
}

function Test-VersionString([string]$v) { return ($v -match '^\d+(\.\d+)*[a-z]?$') }

function Get-RemoteZapretVersion {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    $v = ''
    try {
        $v = (& $curl -sSL --ssl-no-revoke --connect-timeout 10 --max-time 20 `
            ('https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/.service/version.txt?t=' + (Get-Random)) 2>$null | Out-String).Trim()
    } catch {}
    if (Test-VersionString $v) { return $v }
    # запасной путь: куда ведёт ссылка «последний релиз»
    try {
        $hdr = & $curl -sSI --ssl-no-revoke --connect-timeout 10 --max-time 20 'https://github.com/Flowseal/zapret-discord-youtube/releases/latest' 2>$null | Out-String
        $m = [regex]::Match($hdr, '(?im)^location:.*?/releases/tag/([^\s/]+)')
        if ($m.Success -and (Test-VersionString $m.Groups[1].Value)) { return $m.Groups[1].Value }
    } catch {}
    return $null
}

# >0 если a новее b. Версии вида 1.10.3 или 1.9.7b
function Compare-ZapretVersion([string]$a, [string]$b) {
    function Split-V([string]$v) {
        $m = [regex]::Match("$v", '^(\d+(?:\.\d+)*)([a-z]?)$')
        if (-not $m.Success) { return @(@(0), '') }
        return @(@($m.Groups[1].Value.Split('.') | ForEach-Object { [int]$_ }), $m.Groups[2].Value)
    }
    $pa = Split-V $a; $pb = Split-V $b
    $na = $pa[0]; $nb = $pb[0]
    $len = [math]::Max($na.Count, $nb.Count)
    for ($i = 0; $i -lt $len; $i++) {
        $x = 0; if ($i -lt $na.Count) { $x = $na[$i] }
        $y = 0; if ($i -lt $nb.Count) { $y = $nb[$i] }
        if ($x -ne $y) { return [math]::Sign($x - $y) }
    }
    # 1.9.8 новее 1.9.8b? У Flowseal буква — это подверсия: 1.9.8b новее 1.9.8a, а без буквы — самая ранняя
    return [math]::Sign([string]::CompareOrdinal($pa[1], $pb[1]))
}

function Register-AutoUpdate {
    $root = Initialize-Junction
    $ps1 = Join-Path $root 'improved\update.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Quiet' -f $ps1)
    $t1 = New-ScheduledTaskTrigger -Daily -At ([datetime]::Today.AddHours(4).AddMinutes(17))
    $t2 = New-ScheduledTaskTrigger -AtStartup
    try { $t2.Delay = 'PT10M' } catch {}
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
    Register-ScheduledTask -TaskName $UpdateTaskName -Action $action -Trigger @($t1, $t2) -Principal $principal -Settings $set -Force | Out-Null
}

function Unregister-AutoUpdate {
    try { Unregister-ScheduledTask -TaskName $UpdateTaskName -Confirm:$false -ErrorAction Stop } catch {}
}

function Test-AutoUpdateRegistered {
    return [bool](Get-ScheduledTask -TaskName $UpdateTaskName -ErrorAction SilentlyContinue)
}


# ---------- совместимость ----------
# Настоящая архитектура процессора. На Windows для ARM программы x64 работают в эмуляции и видят «AMD64»,
# но драйвер WinDivert там не загрузится, поэтому смотрим системное значение.
function Get-NativeArch {
    $a = ''
    try { $a = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -Name PROCESSOR_ARCHITECTURE -ErrorAction Stop).PROCESSOR_ARCHITECTURE } catch {}
    if (-not $a) { $a = $env:PROCESSOR_ARCHITEW6432 }
    if (-not $a) { $a = $env:PROCESSOR_ARCHITECTURE }
    return ([string]$a).ToUpper()
}

# Пустая строка — всё в порядке, иначе понятное объяснение, почему обход здесь работать не будет.
function Get-UnsupportedReason {
    $arch = Get-NativeArch
    if ($arch -eq 'ARM64') { return 'Это компьютер на процессоре ARM (например, Snapdragon). Сетевой фильтр WinDivert, на котором держится обход, на таких компьютерах не работает.' }
    if ($arch -eq 'X86') { return 'Это 32-битная Windows. Обходу нужна 64-битная Windows 10 или 11.' }
    if (-not (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\curl.exe'))) { return 'Windows слишком старая: нет встроенной программы curl. Обновите Windows 10 до версии 1803 или новее.' }
    return ''
}

# ---------- проверка перед стартом (первый запуск и кнопка «Проверить») ----------
# Возвращает, что может помешать: нет интернета, другой обходчик или VPN, антивирус удалил файлы.
function Test-Preflight([switch]$SkipInternet) {
    $r = [ordered]@{ Internet = $true; Conflicts = @(); Vpn = @(); Missing = @(); Unsupported = (Get-UnsupportedReason) }
    $r.Missing = @(Get-MissingCoreFiles)
    foreach ($svc in 'GoodbyeDPI', 'discordfix_zapret', 'winws1', 'winws2') {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) { $r.Conflicts += $svc }
    }
    foreach ($pn in 'goodbyedpi', 'byedpi', 'ciadpi', 'SpoofDPI') {
        if (Get-Process -Name $pn -ErrorAction SilentlyContinue) { $r.Conflicts += $pn }
    }
    # winws, запущенный не нами (например, из другой папки zapret)
    foreach ($p in @(Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue)) {
        $path = ''
        try { $path = $p.Path } catch {}
        if ($path -and ($path -notlike ($JunctionPath + '\*')) -and ($path -notlike ($RealRoot + '\*'))) { $r.Conflicts += ('zapret из другой папки (' + $path + ')') }
    }
    $r.Vpn = @(Get-VpnAdapters)
    if (-not $SkipInternet) {
        $r.Internet = [bool](@(Test-Targets @(Get-Targets @('Интернет')) 8) | Where-Object { $_.Ok })
    }
    return [pscustomobject]$r
}


# ---------- «Игры»: Game Filter + полный список IP ----------
# Без полного списка IP (ipset-all.txt в режиме «none» с заглушкой) игровой профиль ничего не ловит,
# поэтому вместе с играми включаем список, а при выключении возвращаем как было.
function Set-GamesMode([bool]$on) {
    $s = Get-Settings
    $list = Join-Path $RealRoot 'lists\ipset-all.txt'
    $backup = $list + '.backup'
    $isStub = $false
    try { $isStub = ((Get-Content -LiteralPath $list -Raw -ErrorAction Stop) -match '203\.0\.113\.113/32') } catch {}
    if ($on) {
        if ($isStub -and (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $backup -Destination $list -Force
            $s.ipsetByGames = $true
        }
    } elseif ($s.ipsetByGames) {
        [IO.File]::WriteAllText($list, "203.0.113.113/32`r`n", [Text.Encoding]::ASCII)
        $s.ipsetByGames = $false
    }
    $s.games = $on
    Save-Settings $s
    Write-Log ('Игры: {0}' -f $(if ($on) { 'включены' } else { 'выключены' }))
}


# ---------- защищённый DNS ----------
# Ставит на подключённые адаптеры DNS Cloudflare и Google — и для IPv4, и для IPv6 (раньше только IPv4,
# и при работающем IPv6 Windows продолжала спрашивать DNS провайдера). В Windows 11 включает шифрование
# (DNS over HTTPS) на самом адаптере. Если провайдер заблокирует шифрованный DNS, Windows откатится на обычный
# запрос к тем же серверам, а не останется без интернета.
# Прежние адреса сохраняются в настройках и возвращаются при выключении.
$script:SecureDns  = @('1.1.1.1', '8.8.8.8')
$script:SecureDns6 = @('2606:4700:4700::1111', '2001:4860:4860::8888')
$script:SecureDnsDoh = @{
    '1.1.1.1' = 'https://cloudflare-dns.com/dns-query'; '2606:4700:4700::1111' = 'https://cloudflare-dns.com/dns-query'
    '8.8.8.8' = 'https://dns.google/dns-query';         '2001:4860:4860::8888' = 'https://dns.google/dns-query'
}

function Get-DnsAdapters {
    return @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.Status -eq 'Up' -and ($_.InterfaceDescription + ' ' + $_.Name) -notmatch 'WireGuard|Wintun|TAP-Windows|OpenVPN|Hyper-V|VirtualBox|VMware|Loopback|\bVPN\b'
    })
}

# Адреса DNS адаптера, заданные вручную (а не полученные от роутера): 'dhcp' или 'a,b'.
function Get-StaticDns($a, [string]$family) {
    $key = if ($family -eq 'IPv6') { 'Tcpip6' } else { 'Tcpip' }
    try {
        $ns = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$key\Parameters\Interfaces\$($a.InterfaceGuid)" -Name NameServer -ErrorAction Stop).NameServer
        if ($ns) { return (($ns -split '[,\s]+' | Where-Object { $_ }) -join ',') }
    } catch {}
    return 'dhcp'
}

function Test-AdapterIPv6($a) {
    try { return [bool](Get-NetAdapterBinding -Name $a.Name -ComponentID ms_tcpip6 -ErrorAction Stop | Where-Object { $_.Enabled }) } catch { return $true }
}

# Включить шифрование на адаптере (так делает переключатель «Шифрование DNS» в Параметрах Windows 11).
function Set-AdapterDoh($a, [string[]]$servers, [bool]$on) {
    $base = "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$($a.InterfaceGuid)\DohInterfaceSettings"
    foreach ($ip in $servers) {
        $sub = if ($ip.Contains(':')) { 'Doh6' } else { 'Doh' }
        $k = "$base\$sub\$ip"
        try {
            if ($on) {
                if (-not (Test-Path -LiteralPath $k)) { New-Item -Path $k -Force | Out-Null }
                New-ItemProperty -Path $k -Name 'DohFlags' -PropertyType QWord -Value 1 -Force | Out-Null
            } elseif (Test-Path -LiteralPath $k) {
                Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
}

function Enable-SecureDns {
    $s = Get-Settings
    $backup = @{}
    if ($s.dnsBackup) { try { $o = $s.dnsBackup | ConvertFrom-Json; foreach ($p in $o.PSObject.Properties) { $backup[$p.Name] = $p.Value } } catch {} }
    $done = @()
    $doh = $false
    $hasDoh = [bool](Get-Command Add-DnsClientDohServerAddress -ErrorAction SilentlyContinue)
    if ($hasDoh) {
        foreach ($ip in $SecureDns + $SecureDns6) {
            try {
                if (-not (Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue)) {
                    Add-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $SecureDnsDoh[$ip] -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction Stop | Out-Null
                } else {
                    Set-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $SecureDnsDoh[$ip] -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction Stop | Out-Null
                }
            } catch {}
        }
    }
    foreach ($a in Get-DnsAdapters) {
        $key = [string]$a.ifIndex
        # прежние адреса: { v4: 'dhcp' | 'a,b', v6: ... }; у старых версий здесь была просто строка для IPv4
        if (-not $backup.ContainsKey($key)) {
            $backup[$key] = [pscustomobject]@{ v4 = (Get-StaticDns $a 'IPv4'); v6 = (Get-StaticDns $a 'IPv6') }
        }
        $servers = @($SecureDns)
        if (Test-AdapterIPv6 $a) { $servers += $SecureDns6 }
        Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $servers -ErrorAction Stop
        if ($hasDoh) { Set-AdapterDoh $a $servers $true; $doh = $true }
        $done += $a.Name
    }
    if (-not $done) { throw 'не нашёл подключённых сетевых адаптеров' }
    try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch {}
    $s.dnsBackup = ($backup | ConvertTo-Json -Compress)
    $s.dnsSecure = $true
    Save-Settings $s
    Write-Log ('Защищённый DNS включён ({0}), IPv4 и IPv6{1}' -f ($done -join ', '), $(if ($doh) { ', с шифрованием' } else { '' }))
    return [pscustomobject]@{ Adapters = $done; Encrypted = $doh }
}

function Disable-SecureDns {
    $s = Get-Settings
    $backup = $null
    if ($s.dnsBackup) { try { $backup = $s.dnsBackup | ConvertFrom-Json } catch {} }
    if ($backup) {
        foreach ($p in $backup.PSObject.Properties) {
            $idx = [int]$p.Name
            $a = Get-NetAdapter -InterfaceIndex $idx -ErrorAction SilentlyContinue
            if (-not $a) { continue }
            $v4 = 'dhcp'; $v6 = 'dhcp'
            if ($p.Value -is [string]) { $v4 = $(if ($p.Value) { $p.Value } else { 'dhcp' }) }
            else { $v4 = [string]$p.Value.v4; $v6 = [string]$p.Value.v6 }
            try {
                # сначала «автоматически» для обоих протоколов, потом возвращаем то, что было задано вручную
                Set-DnsClientServerAddress -InterfaceIndex $idx -ResetServerAddresses -ErrorAction Stop
                $static = @()
                if ($v4 -and $v4 -ne 'dhcp') { $static += ($v4 -split ',') }
                if ($v6 -and $v6 -ne 'dhcp') { $static += ($v6 -split ',') }
                if ($static) { Set-DnsClientServerAddress -InterfaceIndex $idx -ServerAddresses $static -ErrorAction Stop }
            } catch {}
            Set-AdapterDoh $a ($SecureDns + $SecureDns6) $false
        }
    }
    try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch {}
    $s.dnsSecure = $false
    $s.dnsBackup = ''
    Save-Settings $s
    Write-Log 'Защищённый DNS выключен, прежние настройки возвращены'
}


# ---------- окно без запроса прав (задача Планировщика) ----------
# Ярлык запускает «Улучшенный запрет.exe»; тот через эту задачу открывает окно сразу с правами администратора,
# без окна «Разрешить этому приложению вносить изменения?» при каждом запуске.
$script:LaunchTaskName = 'Улучшенный запрет (окно)'

function Register-LaunchTask {
    $exe = Get-AppExe
    if (-not $exe) { return $false }
    $action = New-ScheduledTaskAction -Execute $exe -WorkingDirectory $RealRoot
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $LaunchTaskName -Action $action -Principal $principal -Settings $set -Force | Out-Null
    return $true
}

function Unregister-LaunchTask {
    try { Unregister-ScheduledTask -TaskName $LaunchTaskName -Confirm:$false -ErrorAction Stop } catch {}
}


# ---------- Telegram одной галочкой ----------
# Галочка «Telegram» включает сразу обе вещи: обход для сайтов Telegram и локальный прокси для приложения.
function Test-TelegramOn($s) { return ([bool]$s.tgProxy -or [bool]$s.telegram) }


# ---------- отчёт для помощи ----------
# Один zip на рабочем столе: журнал, итог подбора, настройки, сведения о Windows, службах и задачах,
# свежая проверка сайтов и последние ошибки Windows о службе. Секрета прокси Telegram в нём нет.
function New-SupportReport {
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm'
    $work = Join-Path $env:TEMP ('zapret-report-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    try {
        foreach ($f in @($LogFile, $LastPickFile, $SettingsFile, $TargetsFile, (Join-Path $ImprovedDir 'history.log'))) {
            if (Test-Path -LiteralPath $f) { Copy-Item -LiteralPath $f -Destination $work -Force }
        }
        # имена ваших сетей (Wi-Fi) и подпись — личное, в отчёт не кладём
        try {
            $sf = Join-Path $work (Split-Path -Leaf $SettingsFile)
            if (Test-Path -LiteralPath $sf) {
                $j = [IO.File]::ReadAllText($sf, [Text.Encoding]::UTF8) | ConvertFrom-Json
                foreach ($k in 'netStrategies', 'netName', 'netSig', 'reportName') {
                    if ($j.PSObject.Properties.Name -contains $k) { $j.$k = '(скрыто)' }
                }
                [IO.File]::WriteAllText($sf, ($j | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($true)))
            }
        } catch {}
        $i = New-Object System.Collections.ArrayList
        function Add-Section([string]$title, $lines) {
            [void]$i.Add(''); [void]$i.Add('===== ' + $title + ' =====')
            foreach ($l in @($lines)) { [void]$i.Add([string]$l) }
        }
        $os = $null; try { $os = Get-CimInstance Win32_OperatingSystem } catch {}
        Add-Section 'Система' @(
            ('Windows: {0} {1} (сборка {2})' -f $os.Caption, $os.OSArchitecture, $os.BuildNumber),
            ('Процессор: {0}' -f (Get-NativeArch)),
            ('PowerShell: {0}' -f $PSVersionTable.PSVersion),
            ('Запрет (Flowseal): {0}' -f (Get-ZapretVersion)),
            ('Папка: {0}' -f $RealRoot),
            ('Время: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')))
        $st = Get-ZapretState
        Add-Section 'Обход' @(
            ('Служба есть: {0}; работает: {1}; процесс winws: {2}; стратегия службы: {3}' -f $st.ServiceExists, $st.ServiceRunning, $st.ProcessRunning, $st.Installed),
            ((& sc.exe qc $ServiceName 2>&1) -join "`r`n"),
            ((& sc.exe qfailure $ServiceName 2>&1) -join "`r`n"),
            ((& sc.exe query WinDivert 2>&1) -join "`r`n"))
        $tasks = foreach ($n in @($TaskName, $UpdateTaskName, $TrayTaskName, $LaunchTaskName)) {
            $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
            if ($t) {
                $ti = $null; try { $ti = $t | Get-ScheduledTaskInfo } catch {}
                '{0}: {1}, последний запуск {2}, результат {3}' -f $n, $t.State, $ti.LastRunTime, $ti.LastTaskResult
            } else { '{0}: нет' -f $n }
        }
        Add-Section 'Задачи Планировщика' $tasks
        $pf = Test-Preflight -SkipInternet
        Add-Section 'Проверка перед стартом' @(
            ('Не хватает файлов: {0}' -f ($pf.Missing -join ', ')),
            ('Мешающие программы: {0}' -f ($pf.Conflicts -join ', ')),
            ('VPN: {0}' -f ($pf.Vpn -join ', ')))
        try {
            $r = @(Test-Targets @(Get-Targets @('Интернет', 'YouTube', 'Discord', 'Telegram')))
            Add-Section 'Проверка сайтов' (@(Get-Diagnosis $r) + '' + @($r | ForEach-Object {
                '{0} | {1} | http {2} | {3} байт | {4} с | curl {5} | ip {6}' -f $_.Group, $_.Name, $_.Http, $_.Bytes, $_.Seconds, $_.Exit, $_.Ip }))
        } catch { Add-Section 'Проверка сайтов' ('ошибка: ' + $_.Exception.Message) }
        try {
            $dns = foreach ($a in @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })) {
                $v = @((Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue).ServerAddresses) -join ', '
                '{0} ({1}): DNS {2}' -f $a.Name, $a.InterfaceDescription, $v
            }
            Add-Section 'Сеть' $dns
        } catch {}
        try {
            $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Service Control Manager'; StartTime = (Get-Date).AddDays(-3) } -MaxEvents 400 -ErrorAction Stop |
                Where-Object { $_.Message -match 'zapret|WinDivert' } | Select-Object -First 30 |
                ForEach-Object { '{0:yyyy-MM-dd HH:mm} [{1}] {2}' -f $_.TimeCreated, $_.Id, ($_.Message -replace '\s+', ' ') }
            Add-Section 'Ошибки служб за 3 дня' $ev
        } catch {}
        try {
            $th = Get-MpThreatDetection -ErrorAction Stop | Where-Object { ($_.Resources -join ' ') -match 'winws|WinDivert|zapret|TgWsProxy' } |
                Select-Object -First 10 | ForEach-Object { '{0:yyyy-MM-dd HH:mm} {1}' -f $_.InitialDetectionTime, ($_.Resources -join ', ') }
            Add-Section 'Защитник Windows: срабатывания на файлы обхода' $(if ($th) { $th } else { 'нет' })
        } catch {}
        $files = Get-ChildItem -LiteralPath $RealRoot -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '\\(backup|tgproxy\\TgWsProxy_data)\\' } |
            ForEach-Object { '{0}  {1}  {2:yyyy-MM-dd HH:mm}' -f $_.FullName.Substring($RealRoot.Length + 1), $_.Length, $_.LastWriteTime }
        Add-Section 'Файлы программы' $files
        [IO.File]::WriteAllLines((Join-Path $work 'сведения.txt'), [string[]]$i, (New-Object System.Text.UTF8Encoding($true)))

        $desk = [Environment]::GetFolderPath('Desktop')
        if (-not $desk -or -not (Test-Path -LiteralPath $desk)) { $desk = $RealRoot }
        $zip = Join-Path $desk ('Отчёт улучшенный запрет {0}.zip' -f $stamp)
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
        Write-Log ('Собран отчёт: ' + $zip)
        return $zip
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}


# ---------- защита папки программы от подмены ----------
# Сторож, автообновление и служба обхода работают от имени системы и запускают файлы из папки программы
# (через ссылку C:\zapret-improved). Если в папку может писать обычный пользователь — например, она
# распакована в «Загрузки» или C:\MyFiles, — любая программа без прав администратора могла бы подменить
# watchdog.ps1 и получить полные права. Поэтому папка и ссылка закрываются так же, как Program Files:
# менять файлы могут только администраторы (Windows спросит разрешение), читать и запускать — все.
$script:SidSystem = '*S-1-5-18'
$script:SidAdmins = '*S-1-5-32-544'
$script:SidUsers  = '*S-1-5-32-545'

function Test-AppFolderProtected {
    try {
        $acl = Get-Acl -LiteralPath $RealRoot
        if (-not $acl.AreAccessRulesProtected) { return $false }
        $own = (New-Object System.Security.Principal.NTAccount($acl.Owner)).Translate([System.Security.Principal.SecurityIdentifier]).Value
        return ($own -in @('S-1-5-32-544', 'S-1-5-18'))
    } catch { return $false }
}

function Protect-AppFolder {
    $root = $RealRoot
    if (-not (Test-AppFolderDedicated)) {
        Write-Log ('Защита папки от подмены не включена: в папке {0} лежат посторонние файлы. Положите программу в отдельную папку.' -f $root)
        return $false
    }
    # 1) владелец — администраторы (иначе владелец-пользователь мог бы сам вернуть себе права)
    & icacls.exe $root /setowner $SidAdmins /T /C /Q 2>&1 | Out-Null
    # 2) на саму папку — только эти права, без наследования от C:\MyFiles и т. п.
    & icacls.exe $root /inheritance:r /grant:r "$($SidSystem):(OI)(CI)F" "$($SidAdmins):(OI)(CI)F" "$($SidUsers):(OI)(CI)RX" '*S-1-3-4:(OI)(CI)RX' /C /Q 2>&1 | Out-Null
    # 3) вложенные файлы и папки — сбросить личные права, пусть наследуют от папки
    & icacls.exe (Join-Path $root '*') /reset /T /C /Q 2>&1 | Out-Null
    # прокси Telegram работает с правами пользователя и пишет свои настройки и журнал — эту папку оставляем ему
    $data = Join-Path (Get-TgDir) 'TgWsProxy_data'
    if (-not (Test-Path -LiteralPath $data)) { try { New-Item -ItemType Directory -Path $data -Force | Out-Null } catch {} }
    if (Test-Path -LiteralPath $data) { & icacls.exe $data /grant "$($SidUsers):(OI)(CI)M" /C /Q 2>&1 | Out-Null }
    $ok = Test-AppFolderProtected
    Write-Log ('Защита папки программы от подмены: {0}' -f $(if ($ok) { 'включена' } else { 'не удалось включить' }))
    return $ok
}

# Вернуть обычные права (при удалении программы, чтобы папку можно было просто удалить).
function Unprotect-AppFolder {
    & icacls.exe $RealRoot /reset /T /C /Q 2>&1 | Out-Null
}

# Ссылка C:\zapret-improved лежит в корне диска, где обычные пользователи по умолчанию могут удалять
# созданные папки. Закрываем саму ссылку (/L — права на ссылку, а не на папку, куда она ведёт).
function Protect-Junction {
    if (-not (Test-Path -LiteralPath $JunctionPath)) { return $false }
    & icacls.exe $JunctionPath /L /setowner $SidAdmins /C /Q 2>&1 | Out-Null
    & icacls.exe $JunctionPath /L /inheritance:r /grant:r "$($SidSystem):F" "$($SidAdmins):F" "$($SidUsers):RX" /C /Q 2>&1 | Out-Null
    return (Test-JunctionProtected)
}

function Test-JunctionProtected {
    if (-not (Test-Path -LiteralPath $JunctionPath)) { return $true }
    try {
        $it = Get-Item -LiteralPath $JunctionPath -Force
        if (($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) { return $true }   # это не наша ссылка, её мы не используем
    } catch { return $false }
    $lines = @(& icacls.exe $JunctionPath /L 2>&1 | ForEach-Object { [string]$_ })
    $write = '\(([A-Z]+,)*(F|M|W|D|WD|AD|DC|WDAC|WO)(,[A-Z]+)*\)'
    foreach ($l in $lines) {
        # «Прошедшие проверку», «Все», «Создатель-владелец» — не должно быть вовсе; «Пользователи» — только чтение
        if ($l -match '(?i)S-1-5-11|Authenticated Users|Прошедшие проверку|Everyone|\bВсе:|CREATOR OWNER|СОЗДАТЕЛЬ-ВЛАДЕЛЕЦ') { return $false }
        if ($l -match '(?i)\\(Users|Пользователи):' -and $l -match $write) { return $false }
    }
    return $true
}

# Закрывать можно только отдельную папку программы. Если её распаковали прямо на рабочий стол или
# в «Загрузки» вперемешку с другими файлами, права на всю папку не трогаем.
function Test-AppFolderDedicated {
    if (-not (Test-Path -LiteralPath (Join-Path $RealRoot ('bin\' + (Get-ZapretEngineName))))) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $RealRoot 'improved\common.ps1'))) { return $false }
    $known = @('bin', 'lists', 'utils', 'lua', 'improved', 'tgproxy', 'installer', 'backup', 'backup-app', '.service', '.github')
    $odd = @(Get-ChildItem -LiteralPath $RealRoot -Force -ErrorAction SilentlyContinue | Where-Object {
        -not ($known -contains $_.Name.ToLower()) -and -not ($_.Name -match '\.(bat|cmd|txt|md|exe|ico|zip|lnk|url)$')
    })
    return ($odd.Count -le 3)
}

# ---------- донастройка после обновления программы ----------
# Новые версии кое-что настраивают иначе. Это догоняет то, что поставили старые версии:
# запуск сторожа после сна/смены сети, автоперезапуск службы, защита папки и ссылки.
$script:RepairVersion = 3

function Test-InstallNeedsRepair {
    $s = Get-Settings
    if ([int]$s.repairDone -lt $RepairVersion) { return $true }
    if ($s.watchdog -and (Test-WatchdogRegistered) -and -not (Test-WatchdogHasWakeTrigger)) { return $true }
    if ($s.watchdog) {
        $r = Get-WatchdogRunner; $e = Get-AppExe
        if ($r -and (($r -eq 'exe') -ne [bool]($e -and (Test-AppExeIsNew $e)))) { return $true }
    }
    if ((Get-ZapretState).ServiceExists -and -not (Test-ServiceRecoverySet)) { return $true }
    if (-not (Test-AppFolderProtected) -and (Test-AppFolderDedicated)) { return $true }
    if (-not (Test-JunctionProtected)) { return $true }
    return $false
}

# Настройки перезапуска хранятся в реестре службы (значение FailureActions) — проверяем там:
# вывод sc.exe зависит от языка Windows.
function Test-ServiceRecoverySet {
    try {
        $v = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName" -Name FailureActions -ErrorAction Stop).FailureActions
        return ($v -and $v.Length -ge 28)
    } catch { return $false }
}

# Перезапуск только при падении winws. Обычная остановка («Выключить») его не вызывает.
function Set-ServiceRecovery {
    & sc.exe failure $ServiceName reset= 86400 actions= restart/5000/restart/10000/restart/60000 2>&1 | Out-Null
}

function Repair-Install {
    $state = Get-ZapretState
    $orphaned = @(Get-Service -Name WinDivert,WinDivert14 -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' })
    if (-not $state.ServiceRunning -and -not $state.ProcessRunning -and $orphaned.Count) {
        Stop-Zapret -Full
        Write-Log 'Остановлен драйвер WinDivert, оставшийся без работающего обхода'
    }
    $s = Get-Settings
    if ($s.watchdog -and (Test-WatchdogRegistered) -and -not (Test-WatchdogHasWakeTrigger)) {
        try { Register-Watchdog ([int]$s.watchdogMinutes); Write-Log 'Сторож: теперь проверяет и после сна, и после смены сети' } catch {}
    }
    # сторож через программу, а не через PowerShell (быстрее и без окон), если программа собрана
    $exe = Get-AppExe
    $runner = Get-WatchdogRunner
    if ($s.watchdog -and $runner) {
        $wantExe = [bool]($exe -and (Test-AppExeIsNew $exe))
        if (($runner -eq 'exe') -ne $wantExe) {
            try { Register-Watchdog ([int]$s.watchdogMinutes); Write-Log ('Сторож: теперь запускается ' + $(if ($wantExe) { 'программой' } else { 'через PowerShell' })) } catch {}
        }
    }
    if ((Get-ZapretState).ServiceExists -and -not (Test-ServiceRecoverySet)) {
        Set-ServiceRecovery
        Write-Log 'Служба обхода: Windows сама перезапустит её при сбое'
    }
    if (-not (Test-AppFolderProtected) -and (Test-AppFolderDedicated)) { [void](Protect-AppFolder) }
    # ссылку закрываем всегда: проверка по тексту icacls зависит от языка Windows, а сама операция быстрая
    if (Test-Path -LiteralPath $JunctionPath) {
        if (-not (Protect-Junction)) { Write-Log 'Не удалось закрыть ссылку C:\zapret-improved от изменения обычными пользователями' }
    }
    $s = Get-Settings
    $s.repairDone = $RepairVersion
    Save-Settings $s
}


# ---------- проверенные загрузки с GitHub ----------
# Всё, что программа скачивает и потом запускает (новая версия запрета, прокси Telegram), сверяется
# с контрольной суммой SHA-256, которую GitHub сам считает для каждого файла релиза. Если провайдер
# или кто-то в сети подсунет другой файл, суммы не совпадут, и файл не будет установлен.

# Проверка отзыва сертификата «по возможности», как в service.bat Flowseal (в curl 7.70+);
# у старого curl — без неё, иначе в России загрузка часто падает из-за недоступного сервера отзыва.
$script:CurlTlsArg = $null
function Get-CurlTlsArg {
    if ($null -eq $script:CurlTlsArg) {
        $script:CurlTlsArg = '--ssl-no-revoke'
        try {
            $v = (& (Join-Path $env:SystemRoot 'System32\curl.exe') --version 2>$null | Select-Object -First 1)
            $m = [regex]::Match([string]$v, 'curl (\d+)\.(\d+)')
            if ($m.Success -and (([int]$m.Groups[1].Value -gt 7) -or ([int]$m.Groups[1].Value -eq 7 -and [int]$m.Groups[2].Value -ge 70))) {
                $script:CurlTlsArg = '--ssl-revoke-best-effort'
            }
        } catch {}
    }
    return $script:CurlTlsArg
}

# Скачать текст (JSON, список) в строку. $null — не получилось.
function Get-WebText([string]$url, [int]$maxTime = 30) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    $tmp = Join-Path $env:TEMP ('zapret-dl-' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        & $curl -sSL -f (Get-CurlTlsArg) --connect-timeout 15 --max-time $maxTime -H 'User-Agent: zapret-improved' -o $tmp $url 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmp)) { return $null }
        return [IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8)
    } catch { return $null } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

# Файл релиза с GitHub: адрес и контрольная сумма из API. $tag — версия или 'latest'.
function Get-GithubAsset([string]$repo, [string]$tag, [string]$name) {
    $api = if ($tag -eq 'latest') { "https://api.github.com/repos/$repo/releases/latest" } else { "https://api.github.com/repos/$repo/releases/tags/$tag" }
    $json = Get-WebText $api 30
    if (-not $json) { throw 'GitHub не ответил на запрос о релизе (нет связи или превышен лимит запросов — попробуйте через час)' }
    $rel = $json | ConvertFrom-Json
    $a = @($rel.assets | Where-Object { $_.name -eq $name }) | Select-Object -First 1
    if (-not $a) { throw ('в релизе {0} нет файла {1}' -f $rel.tag_name, $name) }
    $sha = ''
    if ($a.PSObject.Properties.Name -contains 'digest' -and ([string]$a.digest) -match '^sha256:([0-9a-fA-F]{64})$') { $sha = $Matches[1].ToLower() }
    if (-not $sha) { throw ('GitHub не сообщил контрольную сумму файла {0} — без неё ставить его небезопасно' -f $name) }
    return [pscustomobject]@{ Url = $a.browser_download_url; Sha256 = $sha; Size = [int64]$a.size; Tag = [string]$rel.tag_name; Name = $name; Notes = [string]$rel.body; HtmlUrl = [string]$rel.html_url }
}

# Скачать файл и сверить SHA-256. При несовпадении файл удаляется и выбрасывается ошибка.
function Save-VerifiedDownload($asset, [string]$dest, [int]$maxTime = 300) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    & $curl -sSL -f (Get-CurlTlsArg) --connect-timeout 15 --max-time $maxTime -o $dest $asset.Url 2>&1 | Out-Null
    if (-not (Test-Path -LiteralPath $dest)) { throw ('не удалось скачать {0}' -f $asset.Name) }
    $h = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLower()
    if ($h -ne $asset.Sha256) {
        Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
        Write-Log ('ВНИМАНИЕ: контрольная сумма {0} не совпала (ожидалась {1}, пришла {2}) — файл не установлен' -f $asset.Name, $asset.Sha256, $h)
        throw ('скачанный файл {0} не совпал с оригиналом на GitHub — возможно, его подменили по дороге. Ничего не установлено.' -f $asset.Name)
    }
    Write-Log ('Скачан и проверен {0} {1} (SHA-256 совпала)' -f $asset.Name, $asset.Tag)
}


# ---------- обновление списков адресов между версиями ----------
# Flowseal обновляет список IP-адресов (ipset) чаще, чем выпускает версии. Раньше он обновлялся только
# вместе с новой версией, теперь — раз в сутки вместе с проверкой обновлений.
$script:IpsetUrl = 'https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt'

# Возвращает $true, если список изменился (тогда обход надо перезапустить).
function Update-IpsetList([scriptblock]$say) {
    if (-not $say) { $say = { param($t) } }
    $text = Get-WebText $IpsetUrl 60
    if (-not $text) { & $say 'Список адресов: GitHub недоступен, обновлю в другой раз.'; return $false }
    $lines = @($text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
    # это должен быть список IP/подсетей, а не страница с ошибкой
    $bad = @($lines | Where-Object { $_ -notmatch '^[0-9a-fA-F:.]+(/\d{1,3})?$' })
    if ($lines.Count -lt 50 -or $bad.Count -gt 0) {
        Write-Log ('Список адресов: скачанный файл не похож на список ({0} строк, неверных {1}) — оставляю прежний' -f $lines.Count, $bad.Count)
        return $false
    }
    $listDir = Join-Path $RealRoot 'lists'
    $full = Join-Path $listDir 'ipset-all.txt.backup'   # полный список (включается галочкой «Игры»)
    $cur  = Join-Path $listDir 'ipset-all.txt'
    $old = @()
    if (Test-Path -LiteralPath $full) { $old = @(Get-Content -LiteralPath $full | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    elseif (Test-Path -LiteralPath $cur) { $old = @(Get-Content -LiteralPath $cur | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    # список вдруг стал вдвое короче — скорее ошибка, чем правда
    if ($old.Count -gt 200 -and $lines.Count -lt ($old.Count / 2)) {
        Write-Log ('Список адресов: новый вдвое короче прежнего ({0} против {1}) — оставляю прежний' -f $lines.Count, $old.Count)
        return $false
    }
    if (($old -join "`n") -eq ($lines -join "`n")) { return $false }
    $body = ($lines -join "`r`n") + "`r`n"
    [IO.File]::WriteAllText($full, $body, [Text.Encoding]::ASCII)
    $isStub = $false
    try { $isStub = ((Get-Content -LiteralPath $cur -Raw -ErrorAction Stop) -match '203\.0\.113\.113/32') } catch {}
    $changedActive = $false
    if ((Test-Path -LiteralPath $cur) -and -not $isStub) { [IO.File]::WriteAllText($cur, $body, [Text.Encoding]::ASCII); $changedActive = $true }
    Write-Log ('Список адресов обновлён: {0} строк (было {1})' -f $lines.Count, $old.Count)
    & $say ('Список адресов обновлён: {0} записей.' -f $lines.Count)
    return $changedActive
}


# ---------- обновление самой программы ----------
# Версия программы — в improved\version.txt, источник новых версий — релизы GitHub-репозитория из
# improved\update-source.txt (строка вида владелец/репозиторий). В каждом релизе лежит архив
# zapret-improved-update.zip с файлами программы; его готовит installer\ВЫПУСТИТЬ ОБНОВЛЕНИЕ.bat.
$script:AppUpdateAsset = 'zapret-improved-update.zip'
$script:AppVersionFile = Join-Path $PSScriptRoot 'version.txt'
$script:AppSourceFile  = Join-Path $PSScriptRoot 'update-source.txt'
# Файлы в корне папки, которые принадлежат программе (остальное в корне — сборка Flowseal)
$script:AppRootFiles   = @('ПРОЧТИ МЕНЯ.txt', 'УСТАНОВИТЬ ПРИЛОЖЕНИЕ.bat', 'УДАЛИТЬ ИЗ СИСТЕМЫ.bat', 'ЗАПУСК - меню.bat')
# Личные файлы в improved\: в архив обновления не попадают и при обновлении не заменяются
$script:AppPersonalRx  = '^(settings\.json(\.bak|\.tmp)?|journal\.log.*|history\.log|last-autopick\.txt|autopick\.lock|.*\.old)$'

function Get-AppVersion([string]$root = $RealRoot) {
    try {
        $v = ([IO.File]::ReadAllLines((Join-Path $root 'improved\version.txt')) | Where-Object { $_.Trim() } | Select-Object -First 1).Trim()
        if (Test-VersionString $v) { return $v }
    } catch {}
    return '2.0'
}

function Get-AppUpdateSource {
    try {
        foreach ($l in [IO.File]::ReadAllLines($AppSourceFile)) {
            $t = $l.Trim()
            if ($t -match '^(https?://github\.com/)?([A-Za-z0-9-]+/[A-Za-z0-9._-]+?)(\.git)?/?$') { return $Matches[2] }
        }
    } catch {}
    return ''
}

# Файлы программы в папке $root — пути относительно неё (improved\..., installer\..., файлы из корня)
function Get-AppPackageFiles([string]$root) {
    $r = New-Object System.Collections.ArrayList
    $base = (Resolve-Path -LiteralPath $root).ProviderPath.TrimEnd('\') + '\'
    foreach ($d in 'improved', 'installer') {
        $p = Join-Path $root $d
        if (-not (Test-Path -LiteralPath $p)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue)) {
            $rel = $f.FullName.Substring($base.Length)
            if ($d -eq 'improved' -and $f.Name -match $AppPersonalRx) { continue }
            if ($d -eq 'installer' -and $rel -like 'installer\Output\*') { continue }
            [void]$r.Add($rel)
        }
    }
    foreach ($n in $AppRootFiles) { if (Test-Path -LiteralPath (Join-Path $root $n)) { [void]$r.Add($n) } }
    return @($r)
}

# Распаковать архив обновления, пропуская всё лишнее и опасное (пути вне папки, личные файлы)
function Expand-AppPackage([string]$zip, [string]$dest) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $destFull = (Resolve-Path -LiteralPath $dest).ProviderPath.TrimEnd('\') + '\'
    $z = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        foreach ($e in $z.Entries) {
            $rel = $e.FullName.Replace('/', '\').TrimStart('\')
            if (-not $e.Name -or $rel -match '(^|\\)\.\.(\\|$)' -or $rel -match ':') { continue }
            $top = $rel.Split('\')[0]
            if (-not ($top -eq 'improved' -or $top -eq 'installer' -or $AppRootFiles -contains $rel)) { continue }
            if ($top -eq 'improved' -and $e.Name -match $AppPersonalRx) { continue }
            $out = [IO.Path]::GetFullPath((Join-Path $dest $rel))
            if (-not $out.StartsWith($destFull, [StringComparison]::OrdinalIgnoreCase)) { continue }
            New-Item -ItemType Directory -Path (Split-Path -Parent $out) -Force | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
        }
    } finally { $z.Dispose() }
    foreach ($need in 'improved\common.ps1', 'improved\task.ps1', 'improved\setup.ps1', 'improved\app-update.ps1', 'improved\version.txt', 'improved\app\Program.cs', 'improved\app\MainForm.cs') {
        if (-not (Test-Path -LiteralPath (Join-Path $dest $need))) { throw ('в архиве обновления нет файла {0} — архив не похож на программу' -f $need) }
    }
}

# Собрать .exe новой версии и донастроить установку. Отдельный процесс: в нём уже новые скрипты.
function Invoke-AppSetupUpdate {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $p = Start-Process -FilePath $ps -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Update' -f (Join-Path $ImprovedDir 'setup.ps1'))
    $null = $p.Handle   # без этого PowerShell 5 не отдаёт код выхода
    if (-not $p.WaitForExit(300000)) { try { $p.Kill() } catch {}; return 99 }
    return $p.ExitCode
}

# ---------- антивирус: исключение и возврат удалённых файлов ----------
# winws.exe и драйвер WinDivert для антивирусов выглядят подозрительно (перехват сетевых пакетов),
# поэтому их нередко удаляют. С согласия человека папку программы добавляем в исключения Защитника,
# а удалённые файлы скачиваем заново из официального релиза Flowseal с проверкой SHA-256.

# Сторонние антивирусы, которые сейчас включены (по данным Центра безопасности Windows)
function Get-OtherAntivirus {
    $r = @()
    try {
        foreach ($p in @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)) {
            $name = [string]$p.displayName
            if ($name -match 'Defender') { continue }
            # productState: вторая шестнадцатеричная тетрада 1 — защита включена
            if ((([int]$p.productState -shr 12) -band 0xF) -eq 1) { $r += $name }
        }
    } catch {}
    return @($r | Select-Object -Unique)
}

# Защитник Windows работает (не выключен и не отдал защиту другому антивирусу)
function Test-DefenderActive {
    try {
        $st = Get-MpComputerStatus -ErrorAction Stop
        return ([bool]$st.AntivirusEnabled -and [bool]$st.RealTimeProtectionEnabled)
    } catch { return $false }
}

function Get-DefenderExclusionPaths {
    $p = @($RealRoot)
    if (Test-Path -LiteralPath $JunctionPath) { $p += $JunctionPath }
    return $p
}

function Test-DefenderExcluded {
    try {
        $have = @((Get-MpPreference -ErrorAction Stop).ExclusionPath | ForEach-Object { ([string]$_).TrimEnd('\') })
        foreach ($p in Get-DefenderExclusionPaths) { if ($have -notcontains $p.TrimEnd('\')) { return $false } }
        return $true
    } catch { return $false }
}

# $true — папка в исключениях Защитника (или уже была)
function Add-DefenderExclusion {
    if (Test-DefenderExcluded) { return $true }
    try {
        Add-MpPreference -ExclusionPath (Get-DefenderExclusionPaths) -ErrorAction Stop
        Write-Log ('Папка программы добавлена в исключения Защитника Windows: {0}' -f ((Get-DefenderExclusionPaths) -join ', '))
        return $true
    } catch {
        Write-Log ('Не удалось добавить исключение в Защитник: ' + $_.Exception.Message)
        return $false
    }
}

# Защитник удалил всю папку bin, а копирование «bin\* → bin» создало вместо неё ФАЙЛ bin.
# Тогда в папку ничего не положить («Не удалось найти часть пути ...\bin\...»). Убираем такой файл.
function Repair-BinFolder {
    $bin = Join-Path $RealRoot 'bin'
    if (Test-Path -LiteralPath $bin -PathType Leaf) {
        Remove-Item -LiteralPath $bin -Force -ErrorAction SilentlyContinue
        Write-Log 'Вместо папки bin был файл bin — удалён'
    }
}

# Компьютер под управлением организации: администратор запретил свои исключения в Защитнике
# (тогда Add-MpPreference «срабатывает», но Защитник их не учитывает)
function Test-DefenderExclusionsBlocked {
    foreach ($k in 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender', 'HKLM:\SOFTWARE\Microsoft\Windows Defender') {
        try { if ((Get-ItemProperty -LiteralPath $k -Name DisableLocalAdminMerge -ErrorAction Stop).DisableLocalAdminMerge -eq 1) { return $true } } catch {}
    }
    return $false
}

function Remove-DefenderExclusion {
    try { Remove-MpPreference -ExclusionPath (Get-DefenderExclusionPaths) -ErrorAction Stop } catch {}
}

# Где в стороннем антивирусе добавить исключение (меню в разных версиях может называться чуть иначе)
function Get-AntivirusHint([string]$name) {
    $where = switch -Regex ($name) {
        'Kaspersky|Касперск' { 'Настройки → Угрозы и исключения → Исключения → Добавить → выберите папку'; break }
        'ESET'               { 'Настройка → Дополнительные параметры (F5) → Обнаружение → Исключения → Исключения производительности → Добавить'; break }
        'Avast|AVG'          { 'Меню → Настройки → Общее → Исключения → Добавить исключение'; break }
        'Dr\.?Web'           { 'значок паука у часов → Центр безопасности → замок (разрешить изменения) → Исключения → Файлы и папки → +'; break }
        'Norton'             { 'Настройки → Антивирус → Сканирование и риски → Элементы, исключаемые из проверки → Настроить'; break }
        'McAfee'             { 'Моя защита → Проверка в реальном времени → Исключённые файлы → Добавить файл'; break }
        'Bitdefender'        { 'Защита → Антивирус → Настройки → Управление исключениями → Добавить исключение'; break }
        default              { 'найдите в настройках раздел «Исключения» и добавьте туда папку' }
    }
    return ('{0}: {1}. Папка: {2}' -f $name, $where, $RealRoot)
}

function Get-MissingCoreFiles {
    $engine = Get-ZapretEngineName
    $files = @(('bin\' + $engine), 'bin\WinDivert.dll', 'bin\WinDivert64.sys', 'bin\cygwin1.dll')
    if ($engine -eq 'winws2.exe') { $files += @('lua\blobs.lua', 'lua\zapret-lib.lua', 'lua\zapret-antidpi.lua') }
    return @($files | Where-Object { -not (Test-Path -LiteralPath (Join-Path $RealRoot $_)) })
}

function Repair-Zapret([scriptblock]$say) {
    if (-not $say) { $say = { param($t) } }
    $s = Get-Settings
    $s.driverStuck = $false
    Save-Settings $s
    & $say 'Удаляю остатки прежней службы и останавливаю драйвер...'
    Stop-Zapret -Full
    $state = Get-ZapretState
    $left = @(Get-Service -Name WinDivert,WinDivert14 -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' })
    if ($left.Count -and -not $state.ProcessRunning) {
        $s.driverStuck = $true; $s.watchdogState = 'driver'; Save-Settings $s
        & $say 'Драйвер не отпускает старый фильтр. Перезагрузите Windows и нажмите «Исправить обход» ещё раз.'
        return $false
    }
    $missing = @(Get-MissingCoreFiles)
    if ($missing.Count) {
        & $say ('Возвращаю отсутствующие файлы: {0}.' -f ($missing -join ', '))
        [void](Restore-ZapretFiles $say)
    }
    $s = Get-Settings
    if ($s.wantedOn -and $s.strategy) {
        & $say ('Возвращаю прежнюю стратегию: {0}.' -f (Get-StrategyTitle $s.strategy))
        if (Install-ZapretService $s.strategy ([bool]$s.telegram)) { & $say 'Прежняя стратегия снова работает.'; return $true }
        if ((Get-Settings).driverStuck) { & $say 'Драйвер занят после прежнего запуска. Нужна перезагрузка Windows.'; return $false }
        & $say 'Прежняя стратегия не запустилась — попробую подобрать другую.'
        return $false
    }
    return $true
}

# Скачать сборку Flowseal той же версии и вернуть папку bin. Возвращает, сколько файлов восстановлено.
function Restore-ZapretFiles([scriptblock]$say) {
    $ver = Get-ZapretVersion
    if (-not (Test-VersionString $ver)) { throw 'не удалось узнать версию запрета (нет файла service.bat)' }
    $work = Join-Path $env:TEMP 'zapret-improved-restore'
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        & $say ('Скачиваю файлы запрета {0} с GitHub...' -f $ver)
        $asset = Get-GithubAsset 'Flowseal/zapret-discord-youtube' $ver ('zapret-discord-youtube-{0}.zip' -f $ver)
        $zip = Join-Path $work 'z.zip'
        Save-VerifiedDownload $asset $zip 300
        & $say 'Архив совпадает с оригиналом на GitHub (SHA-256).'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $x = Join-Path $work 'x'
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $x)
        $pkg = Find-ZapretPackage $x
        if (-not $pkg) { throw 'в архиве нет bin\winws.exe или bin\winws2.exe' }
        $src = $pkg.Root
        Stop-Zapret -Full
        Start-Sleep -Seconds 1
        $bin = Join-Path $RealRoot 'bin'
        Repair-BinFolder
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        $n = 0
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $src 'bin') -File)) {
            $dst = Join-Path $bin $f.Name
            $same = (Test-Path -LiteralPath $dst) -and ((Get-FileHash -LiteralPath $dst).Hash -eq (Get-FileHash -LiteralPath $f.FullName).Hash)
            if (-not $same) { Copy-Item -LiteralPath $f.FullName -Destination $dst -Force; $n++ }
        }
        if ($pkg.Engine -eq 'winws2.exe') {
            $lua = Join-Path $RealRoot 'lua'
            New-Item -ItemType Directory -Path $lua -Force | Out-Null
            foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $src 'lua') -File)) {
                $dst = Join-Path $lua $f.Name
                $same = (Test-Path -LiteralPath $dst) -and ((Get-FileHash -LiteralPath $dst).Hash -eq (Get-FileHash -LiteralPath $f.FullName).Hash)
                if (-not $same) { Copy-Item -LiteralPath $f.FullName -Destination $dst -Force; $n++ }
            }
            Get-ChildItem -LiteralPath $lua -File | Unblock-File -ErrorAction SilentlyContinue
        }
        Get-ChildItem -LiteralPath $bin -File | Unblock-File -ErrorAction SilentlyContinue
        Write-Log ('Файлы запрета восстановлены из релиза {0}: {1} шт.' -f $ver, $n)
        return $n
    } finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
