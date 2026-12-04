# Окно приложения «Улучшенный запрет» + значок у часов.
# Запускается из «Улучшенный запрет.exe» (или ярлыка). Ключ -Tray — стартовать свёрнутым к часам.
# При первом запуске (стратегия ещё не выбрана) вместо обычного окна показывается мастер из трёх экранов.
param([switch]$Tray)

. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Admin)) {
    $a = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{0}"' -f $PSCommandPath
    if ($Tray) { $a += ' -Tray' }
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList $a } catch {}
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# прячем консольное окно PowerShell, если оно вдруг видно
try {
    Add-Type -Name Win -Namespace ZapretNative -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
    $hw = [ZapretNative.Win]::GetConsoleWindow()
    if ($hw -ne [IntPtr]::Zero) { [void][ZapretNative.Win]::ShowWindow($hw, 0) }
} catch {}

# одна копия приложения: вторая просто показывает окно первой
$created = $false
$script:mutex = New-Object System.Threading.Mutex($true, 'Local\ZapretImprovedApp', [ref]$created)
$script:showEvt = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, 'Local\ZapretImprovedShow')
if (-not $created) { [void]$script:showEvt.Set(); exit }

[System.Windows.Forms.Application]::EnableVisualStyles()
[void](Initialize-Junction)
Initialize-UserLists

# ---------- цвета и значки ----------
$cGreen = [System.Drawing.Color]::FromArgb(46, 160, 67)
$cRed   = [System.Drawing.Color]::FromArgb(207, 34, 46)
$cAmber = [System.Drawing.Color]::FromArgb(191, 135, 0)
$cGray  = [System.Drawing.Color]::FromArgb(110, 118, 129)
$cText  = [System.Drawing.Color]::FromArgb(36, 41, 47)
$cLight = [System.Drawing.Color]::FromArgb(246, 248, 250)

function New-DotIcon([System.Drawing.Color]$color) {
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $pts = @(
        (New-Object System.Drawing.PointF(16, 2)), (New-Object System.Drawing.PointF(29, 7)),
        (New-Object System.Drawing.PointF(27, 20)), (New-Object System.Drawing.PointF(16, 30)),
        (New-Object System.Drawing.PointF(5, 20)), (New-Object System.Drawing.PointF(3, 7))
    )
    $g.FillPolygon((New-Object System.Drawing.SolidBrush($color)), $pts)
    $g.DrawPolygon((New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2)), $pts)
    $g.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}
$icoOn   = New-DotIcon $cGreen
$icoOff  = New-DotIcon $cRed
$icoBusy = New-DotIcon $cAmber
$appIcoPath = Join-Path $PSScriptRoot 'app.ico'
$icoApp = $icoOn
if (Test-Path -LiteralPath $appIcoPath) { try { $icoApp = New-Object System.Drawing.Icon($appIcoPath) } catch {} }

# ---------- шрифты и помощники ----------
$fontMain  = New-Object System.Drawing.Font('Segoe UI', 10)
$fontBig   = New-Object System.Drawing.Font('Segoe UI Semibold', 15)
$fontBtn   = New-Object System.Drawing.Font('Segoe UI Semibold', 12)
$fontBold  = New-Object System.Drawing.Font('Segoe UI Semibold', 10)
$fontSmall = New-Object System.Drawing.Font('Segoe UI', 9)
$fontLog   = New-Object System.Drawing.Font('Consolas', 9)

function New-Ctl($type, $x, $y, $w, $h, $text) {
    $c = New-Object "System.Windows.Forms.$type"
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h)
    if ($null -ne $text) { $c.Text = $text }
    return $c
}

function New-BigButton($x, $y, $w, $h, $text, $color) {
    $b = New-Ctl Button $x $y $w $h $text
    $b.Font = $fontBtn
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.ForeColor = [System.Drawing.Color]::White
    $b.BackColor = $color
    $b.Cursor = 'Hand'
    return $b
}

function New-Text($x, $y, $w, $h, $text) {
    $l = New-Ctl Label $x $y $w $h $text
    $l.ForeColor = $cText
    return $l
}

function New-LogBox($x, $y, $w, $h) {
    $t = New-Ctl TextBox $x $y $w $h ''
    $t.Multiline = $true
    $t.ReadOnly = $true
    $t.ScrollBars = 'Vertical'
    $t.Font = $fontLog
    $t.BackColor = $cLight
    return $t
}

# ---------- главное окно ----------
$W = 480; $H = 446
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Улучшенный запрет'
$form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$form.AutoScaleMode = 'Dpi'
$form.ClientSize = New-Object System.Drawing.Size($W, $H)
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.Font = $fontMain
$form.Icon = $icoApp
$form.BackColor = [System.Drawing.Color]::White

function New-Page {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point(0, 0)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.Visible = $false
    $form.Controls.Add($p)
    return $p
}

# ===== страница «Главная» =====
$pgMain = New-Page
$lblStatus = New-Ctl Label 20 14 320 34 '…'
$lblStatus.Font = $fontBig
$lblPing = New-Ctl Label 340 22 120 24 'Пинг: …'
$lblPing.TextAlign = 'MiddleRight'
$lblPing.Font = $fontBold
$lblPing.ForeColor = $cGray
$lblPing.Cursor = 'Hand'
$lblSub = New-Ctl Label 22 50 440 20 ''
$lblSub.Font = $fontSmall
$lblSub.ForeColor = $cGray
$btnToggle = New-BigButton 20 76 440 46 'Включить обход' $cGreen

$grpFor = New-Ctl GroupBox 20 130 440 56 'Для чего обход'
$chkYt    = New-Ctl CheckBox 12 22 88 24 'YouTube'
$chkDc    = New-Ctl CheckBox 100 22 132 24 'Discord и голос'
$chkTgAll = New-Ctl CheckBox 234 22 96 24 'Telegram'
$chkGames = New-Ctl CheckBox 334 22 96 24 'Игры'
$grpFor.Controls.AddRange(@($chkYt, $chkDc, $chkTgAll, $chkGames))

$lblTgInfo = New-Ctl Label 22 190 270 20 ''
$lblTgInfo.Font = $fontSmall
$lnkTgConnect = New-Ctl LinkLabel 296 190 164 20 'Подключить Telegram'
$lnkTgConnect.Font = $fontSmall
$lnkTgConnect.TextAlign = 'TopRight'

$btnCheck = New-Ctl Button 20 214 140 34 'Проверить'
$btnAuto  = New-Ctl Button 166 214 150 34 'Подобрать заново'
$btnMore  = New-Ctl Button 322 214 138 34 'Настройки…'

$txtSite = New-Ctl TextBox 20 260 330 26 ''
$btnSite = New-Ctl Button 356 258 104 30 'Добавить'
$lblSiteHint = New-Ctl Label 22 288 438 18 'Свой сайт в обход, например: rutracker.org'
$lblSiteHint.Font = $fontSmall
$lblSiteHint.ForeColor = $cGray

$progress = New-Ctl ProgressBar 20 310 440 6 $null
$progress.Style = 'Marquee'
$progress.MarqueeAnimationSpeed = 30
$progress.Visible = $false
$txtLog = New-LogBox 20 320 440 96

$lnkJournal = New-Ctl LinkLabel 20 422 70 20 'Журнал'
$lnkFolder  = New-Ctl LinkLabel 92 422 110 20 'Открыть папку'
$lnkHelp    = New-Ctl LinkLabel 206 422 110 20 'Прочти меня'
foreach ($l in @($lnkJournal, $lnkFolder, $lnkHelp)) { $l.Font = $fontSmall }

$pgMain.Controls.AddRange(@($lblStatus, $lblPing, $lblSub, $btnToggle, $grpFor, $lblTgInfo, $lnkTgConnect,
                            $btnCheck, $btnAuto, $btnMore, $txtSite, $btnSite, $lblSiteHint, $progress, $txtLog,
                            $lnkJournal, $lnkFolder, $lnkHelp))

# ===== страница мастера 1: «Настроим обход» =====
$pgWelcome = New-Page
$lblW1 = New-Text 24 18 430 34 'Настроим обход блокировок'
$lblW1.Font = $fontBig
$lblW2 = New-Text 26 56 430 58 'Программа сама найдёт способ, который работает у вашего провайдера, и включит его. Обычно это занимает около минуты. Делать ничего не нужно.'
$grpWFor = New-Ctl GroupBox 24 120 432 120 'Для чего вам обход?'
$wYt    = New-Ctl CheckBox 14 24 190 24 'YouTube'
$wDc    = New-Ctl CheckBox 14 50 190 24 'Discord и голосовые'
$wTg    = New-Ctl CheckBox 214 24 210 24 'Telegram'
$wGames = New-Ctl CheckBox 214 50 210 24 'Игры'
$lblWForHint = New-Ctl Label 14 80 410 34 'Telegram — включит прокси прямо на компьютере, Telegram попросит нажать «Подключиться». Игры — обход для игровых серверов.'
$lblWForHint.Font = $fontSmall
$lblWForHint.ForeColor = $cGray
$wYt.Checked = $true; $wDc.Checked = $true
$grpWFor.Controls.AddRange(@($wYt, $wDc, $wTg, $wGames, $lblWForHint))

$lnkWMore = New-Ctl LinkLabel 26 248 300 20 'Что ещё включится ▾'
$lnkWMore.Font = $fontSmall
$pnlWMore = New-Object System.Windows.Forms.Panel
$pnlWMore.Location = New-Object System.Drawing.Point(24, 270)
$pnlWMore.Size = New-Object System.Drawing.Size(432, 84)
$pnlWMore.Visible = $false
$wWd   = New-Ctl CheckBox 2 0 430 24 'Следить за обходом и чинить его самостоятельно'
$wUpd  = New-Ctl CheckBox 2 26 430 24 'Обновляться самостоятельно (раз в день)'
$wTray = New-Ctl CheckBox 2 52 430 24 'Значок у часов при входе в Windows'
foreach ($c in @($wWd, $wUpd, $wTray)) { $c.Checked = $true; $c.Font = $fontSmall }
$pnlWMore.Controls.AddRange(@($wWd, $wUpd, $wTray))

$btnStart = New-BigButton 24 362 432 50 'Начать' $cGreen
$lnkWSkip = New-Ctl LinkLabel 26 420 300 20 'У меня уже есть своя стратегия'
$lnkWSkip.Font = $fontSmall
$pgWelcome.Controls.AddRange(@($lblW1, $lblW2, $grpWFor, $lnkWMore, $pnlWMore, $btnStart, $lnkWSkip))

# ===== страница мастера 2: подбор =====
$pgProgress = New-Page
$lblP1 = New-Text 24 18 430 34 'Ищу рабочий способ…'
$lblP1.Font = $fontBig
$barP = New-Ctl ProgressBar 24 66 432 18 $null
$barP.Style = 'Continuous'
$barP.Maximum = 100
$lblP2 = New-Text 26 90 430 22 'Проверяю компьютер…'
$lblP2.Font = $fontBold
$lblP3 = New-Text 26 118 430 58 'Интернет может ненадолго пропадать — это нормально. Окно можно закрыть: программа продолжит работу у часов и покажет уведомление, когда закончит.'
$lblP3.ForeColor = $cGray
$lnkPDetails = New-Ctl LinkLabel 26 184 200 20 'Подробности ▾'
$lnkPDetails.Font = $fontSmall
$txtWiz = New-LogBox 24 208 432 220
$txtWiz.Visible = $false
$pgProgress.Controls.AddRange(@($lblP1, $barP, $lblP2, $lblP3, $lnkPDetails, $txtWiz))

# ===== страница мастера 3: итог =====
$pgDone = New-Page
$lblD1 = New-Text 24 18 430 34 ''
$lblD1.Font = $fontBig
$lblD2 = New-Text 26 60 430 26 ''
$lblD2.Font = $fontBtn
$lblD3 = New-Text 26 94 430 120 ''
$btnD1 = New-BigButton 24 300 432 48 '' $cGreen
$btnD2 = New-Ctl Button 24 356 432 36 ''
$lnkD3 = New-Ctl LinkLabel 26 402 430 20 ''
$lnkD3.Font = $fontSmall
$pgDone.Controls.AddRange(@($lblD1, $lblD2, $lblD3, $btnD1, $btnD2, $lnkD3))

# ---------- окно «Настройки» ----------
$frmSet = New-Object System.Windows.Forms.Form
$frmSet.Text = 'Настройки — Улучшенный запрет'
$frmSet.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$frmSet.AutoScaleMode = 'Dpi'
$frmSet.ClientSize = New-Object System.Drawing.Size(440, 446)
$frmSet.FormBorderStyle = 'FixedDialog'
$frmSet.MaximizeBox = $false
$frmSet.MinimizeBox = $false
$frmSet.ShowInTaskbar = $false
$frmSet.StartPosition = 'CenterParent'
$frmSet.Font = $fontMain
$frmSet.Icon = $icoApp
$frmSet.BackColor = [System.Drawing.Color]::White

$grpAuto = New-Ctl GroupBox 16 10 408 148 'Работа без меня'
$chkWd = New-Ctl CheckBox 12 22 230 24 'Сторож: проверять каждые'
$nudWd = New-Ctl NumericUpDown 244 21 56 24 $null
$nudWd.Minimum = 5; $nudWd.Maximum = 240; $nudWd.Value = 10
$lblWd = New-Ctl Label 304 24 40 20 'мин'
$chkTray = New-Ctl CheckBox 12 50 390 24 'Значок у часов при входе в Windows'
$chkUpd = New-Ctl CheckBox 12 78 250 24 'Обновляться раз в день'
$lnkUpd = New-Ctl LinkLabel 264 82 136 20 'Проверить сейчас'
$lnkUpd.Font = $fontSmall
$lnkUpd.TextAlign = 'TopRight'
$chkDns = New-Ctl CheckBox 12 106 390 24 'Защищённый DNS (против подмены адресов)'
$grpAuto.Controls.AddRange(@($chkWd, $nudWd, $lblWd, $chkTray, $chkUpd, $lnkUpd, $chkDns))

$grpStrat = New-Ctl GroupBox 16 166 408 104 'Стратегия (для опытных)'
$cmbStrat = New-Ctl ComboBox 12 24 270 28 $null
$cmbStrat.DropDownStyle = 'DropDownList'
$btnApply = New-Ctl Button 290 22 106 30 'Применить'
$btnFull = New-Ctl Button 12 60 384 32 'Полный подбор: проверить все стратегии (~5 мин)'
$grpStrat.Controls.AddRange(@($cmbStrat, $btnApply, $btnFull))

$btnPing = New-Ctl Button 16 282 200 32 'Проверить пинг'
$btnTgUpd = New-Ctl Button 224 282 200 32 'Обновить прокси Telegram'
$lnkOld = New-Ctl LinkLabel 18 330 200 20 'Старое меню Flowseal'
$lnkOld.Font = $fontSmall
$lnkLastPick = New-Ctl LinkLabel 224 330 200 20 'Отчёт о последнем подборе'
$lnkLastPick.Font = $fontSmall
$lnkReport = New-Ctl LinkLabel 18 352 406 20 'Собрать отчёт для помощи (файл на рабочий стол)'
$lnkReport.Font = $fontSmall
$lblSetVer = New-Ctl Label 18 380 406 20 ''
$lblSetVer.Font = $fontSmall
$lblSetVer.ForeColor = $cGray
$btnSetClose = New-Ctl Button 324 406 100 30 'Закрыть'
$frmSet.Controls.AddRange(@($grpAuto, $grpStrat, $btnPing, $btnTgUpd, $lnkOld, $lnkLastPick, $lnkReport, $lblSetVer, $btnSetClose))
$frmSet.CancelButton = $btnSetClose

# ---------- подсказки ----------
$tips = New-Object System.Windows.Forms.ToolTip
$tips.SetToolTip($btnCheck, 'Проверяет YouTube, Discord и другие сайты и объясняет простыми словами, что мешает')
$tips.SetToolTip($btnAuto, 'Ищет рабочий способ заново: сначала проверенные стратегии, остановится на первой, где открывается всё')
$tips.SetToolTip($chkYt, 'Подбор и сторож будут следить, чтобы открывался YouTube')
$tips.SetToolTip($chkDc, 'Подбор и сторож будут следить, чтобы открывался Discord (голосовые каналы обходятся всегда)')
$tips.SetToolTip($chkTgAll, 'Обход для сайтов Telegram и прокси прямо на этом компьютере для приложения Telegram Desktop')
$tips.SetToolTip($chkGames, 'Обход для игровых серверов: все порты и полный список адресов. Если что-то стало хуже — снимите галочку')
$tips.SetToolTip($lblPing, 'Пинг до DNS Яндекса (77.88.8.8), обновляется каждые 5 секунд. Нажмите — подробная проверка.')
$tips.SetToolTip($chkWd, 'Тихо проверяет сайты; если обход упал — поднимает, если перестало открываться — сам чинит')
$tips.SetToolTip($chkUpd, 'Раз в день проверяет новую версию сборки Flowseal и ставит её. Если станет хуже — вернёт прежнюю.')
$tips.SetToolTip($chkDns, 'DNS Cloudflare и Google с шифрованием (в Windows 11). Помогает, когда провайдер подменяет адреса сайтов. При выключении вернутся прежние настройки.')
$tips.SetToolTip($chkTray, 'Окно будет стартовать свёрнутым к часам. Сам обход включается и без него.')

# список стратегий
$script:stratFiles = @(Get-Strategies)
foreach ($f in $script:stratFiles) { [void]$cmbStrat.Items.Add((Get-StrategyTitle $f)) }

# ---------- значок у часов ----------
$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = $icoOff
$notify.Text = 'Улучшенный запрет'
$notify.Visible = $true
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen  = $menu.Items.Add('Открыть')
$miOpen.Font = New-Object System.Drawing.Font($menu.Font, [System.Drawing.FontStyle]::Bold)
[void]$menu.Items.Add('-')
$miOn    = $menu.Items.Add('Включить обход')
$miOff   = $menu.Items.Add('Выключить обход')
$miCheck = $menu.Items.Add('Проверить сайты')
[void]$menu.Items.Add('-')
$miExit  = $menu.Items.Add('Выход')
$notify.ContextMenuStrip = $menu

# ---------- состояние ----------
$script:busy = $false
$script:loading = $false
$script:outFile = $null
$script:outPos = 0
$script:partial = ''
$script:taskProc = $null
$script:taskTitle = ''
$script:taskAction = ''
$script:wizard = $false
$script:lastRunning = $null
$script:exiting = $false
$script:hintShown = $false
$script:tick = 0
$script:livePing = $null
$script:livePinger = $null
$script:result = ''
$script:failedSites = ''
$script:why = ''
$script:preflight = @()
$script:summary = ''

# Самообновление: если файлы приложения поменялись (вышла новая версия), окно само перезапускается.
function Get-AppStamp {
    $st = ''
    foreach ($f in 'app.ps1', 'common.ps1', 'task.ps1') {
        try { $st += (Get-Item -LiteralPath (Join-Path $PSScriptRoot $f)).LastWriteTimeUtc.Ticks } catch {}
    }
    return $st
}
$script:appStamp = Get-AppStamp

function Restart-App {
    $a = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "{0}"' -f $PSCommandPath
    if (-not $form.Visible) { $a += ' -Tray' }
    $script:exiting = $true
    $notify.Visible = $false
    try { $script:mutex.ReleaseMutex(); $script:mutex.Dispose() } catch {}
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = $a
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    try { [void][System.Diagnostics.Process]::Start($psi) } catch {}
    $form.Close()
}

function Update-LivePing([bool]$start) {
    if ($script:livePing) {
        if (-not $script:livePing.IsCompleted) { return }
        $txt = 'Пинг: нет ответа'; $col = $cRed
        try {
            if ($script:livePing.Status -eq 'RanToCompletion' -and $script:livePing.Result.Status -eq 'Success') {
                $ms = [int]$script:livePing.Result.RoundtripTime
                $txt = 'Пинг: {0} мс' -f $ms
                if ($ms -le 50) { $col = $cGreen } elseif ($ms -le 100) { $col = [System.Drawing.Color]::FromArgb(87, 150, 60) } elseif ($ms -le 200) { $col = $cAmber } else { $col = $cRed }
            }
        } catch {}
        $lblPing.Text = $txt; $lblPing.ForeColor = $col
        try { $script:livePinger.Dispose() } catch {}
        $script:livePing = $null; $script:livePinger = $null
    }
    if ($start -and -not $script:livePing -and $form.Visible -and $form.WindowState -ne 'Minimized' -and $pgMain.Visible) {
        try {
            $script:livePinger = New-Object System.Net.NetworkInformation.Ping
            $script:livePing = $script:livePinger.SendPingAsync($LivePingHost, 2000)
        } catch { $script:livePing = $null }
    }
}

function Add-LogLine([string]$t) {
    $txtLog.AppendText($t + "`r`n")
    if ($script:wizard) { $txtWiz.AppendText($t + "`r`n") }
}

function Show-Main {
    $form.Opacity = 1
    $form.ShowInTaskbar = $true
    $form.Show()
    $form.WindowState = 'Normal'
    $form.Activate()
}

function Show-Page($p) {
    foreach ($x in @($pgMain, $pgWelcome, $pgProgress, $pgDone)) { $x.Visible = ($x -eq $p) }
}

function Show-Balloon([string]$text, [string]$kind = 'Info') {
    try { $notify.ShowBalloonTip(4000, 'Улучшенный запрет', $text, [System.Windows.Forms.ToolTipIcon]::$kind) } catch {}
}

function Set-Busy([bool]$b) {
    $script:busy = $b
    $progress.Visible = $b
    foreach ($c in @($btnToggle, $btnCheck, $btnAuto, $chkYt, $chkDc, $chkTgAll, $chkGames, $lnkTgConnect, $btnSite, $txtSite,
                     $cmbStrat, $btnApply, $btnFull, $btnPing, $btnTgUpd, $chkDns, $lnkUpd, $chkUpd)) { $c.Enabled = -not $b }
    foreach ($m in @($miOn, $miOff, $miCheck)) { $m.Enabled = -not $b }
    if ($b) {
        $notify.Icon = $icoBusy
        $btnToggle.BackColor = $cGray
    }
}

function Refresh-Status([switch]$Full) {
    $s = Get-Settings
    $st = Get-ZapretState
    $running = $st.ServiceRunning -or $st.ProcessRunning
    $title = Get-StrategyTitle $s.strategy
    $tgOn = Test-TelegramOn $s

    if (-not $script:busy) {
        if ($st.ServiceRunning) {
            $lblStatus.Text = '●  Обход работает'
            $lblStatus.ForeColor = $cGreen
            if ($script:summary) { $lblSub.Text = $script:summary }
            else { $lblSub.Text = 'Включается сам при запуске компьютера  ·  {0}' -f $(if ($st.Installed) { $st.Installed } else { $title }) }
        } elseif ($st.ProcessRunning) {
            $lblStatus.Text = '●  Работает (вручную)'
            $lblStatus.ForeColor = $cAmber
            $lblSub.Text = 'Запущен из general*.bat. Нажмите «Выключить», затем «Включить», чтобы управлять отсюда.'
        } else {
            $lblStatus.Text = '●  Обход выключен'
            $lblStatus.ForeColor = $cRed
            $lblSub.Text = $(if ($s.strategy) { 'Нажмите «Включить обход»' } else { 'Нажмите «Включить обход» — программа сама подберёт способ' })
        }
        if ($running) {
            $btnToggle.Text = 'Выключить обход'
            $btnToggle.BackColor = $cGray
            $notify.Icon = $icoOn
        } else {
            $btnToggle.Text = 'Включить обход'
            $btnToggle.BackColor = $cGreen
            $notify.Icon = $icoOff
        }
        $miOn.Visible = -not $running
        $miOff.Visible = $running
        $tip = 'Улучшенный запрет: ' + $(if ($running) { 'работает' } else { 'выключен' })
        if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }
        $notify.Text = $tip

        if ($null -ne $script:lastRunning -and $script:lastRunning -and -not $running -and $s.wantedOn) {
            Show-Balloon 'Обход остановился. Если включён сторож, он скоро поднимет его сам.' 'Warning'
        }
        $script:lastRunning = $running

        # строка про Telegram (одна галочка: сайты + прокси)
        $lblTgInfo.Visible = $tgOn
        $lnkTgConnect.Visible = $tgOn
        if ($tgOn) {
            if (Test-TgRunning) { $lblTgInfo.Text = '●  Прокси для Telegram работает'; $lblTgInfo.ForeColor = $cGreen }
            elseif ($s.tgProxy) { $lblTgInfo.Text = '●  Прокси для Telegram не запущен'; $lblTgInfo.ForeColor = $cRed }
            else { $lblTgInfo.Text = '●  Прокси для Telegram выключен'; $lblTgInfo.ForeColor = $cGray }
            $lnkTgConnect.Text = $(if ($s.tgProxy -and -not $s.tgLinked) { 'Подключить Telegram' } elseif ($s.tgProxy) { 'Подключить ещё раз' } else { 'Включить прокси' })
        }
    }

    if ($Full) {
        $script:loading = $true
        $chkYt.Checked = [bool]$s.checkYouTube
        $chkDc.Checked = [bool]$s.checkDiscord
        $chkTgAll.Checked = $tgOn
        $chkGames.Checked = [bool]$s.games
        $i = [array]::IndexOf($script:stratFiles, [string]$s.strategy)
        if ($i -ge 0) { $cmbStrat.SelectedIndex = $i } elseif ($cmbStrat.Items.Count) { $cmbStrat.SelectedIndex = 0 }
        $chkWd.Checked = [bool]$s.watchdog -and (Test-WatchdogRegistered)
        $v = [int]$s.watchdogMinutes
        if ($v -lt 5) { $v = 5 }; if ($v -gt 240) { $v = 240 }
        $nudWd.Value = $v
        $chkTray.Checked = Test-TrayAutostart
        $chkUpd.Checked = [bool]$s.autoUpdate -and (Test-AutoUpdateRegistered)
        $chkDns.Checked = [bool]$s.dnsSecure
        $lv = Get-ZapretVersion
        $form.Text = 'Улучшенный запрет  ·  zapret ' + $lv
        $lblSetVer.Text = 'Сборка zapret-discord-youtube {0} (Flowseal). Стратегия: {1}' -f $lv, $title
        if ($s.latestKnown -and (Compare-ZapretVersion $s.latestKnown $lv) -gt 0) {
            $lnkUpd.Text = 'Обновить до ' + $s.latestKnown
        } else { $lnkUpd.Text = 'Проверить сейчас' }
        $script:loading = $false
    }
}

# ---------- фоновые действия ----------
function Start-Task([string]$action, [string]$arg, [string]$title) {
    if ($script:busy) { return }
    $script:outFile = Join-Path $env:TEMP ('zapret-task-{0}.log' -f [guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($script:outFile, '')
    $script:outPos = 0
    $script:partial = ''
    $script:decoder = [System.Text.Encoding]::UTF8.GetDecoder()
    $script:taskTitle = $title
    $script:taskAction = $action
    $script:result = ''
    $script:failedSites = ''
    $script:why = ''
    $script:preflight = @()
    if ($action -in @('check', 'on', 'apply', 'autopick', 'firstrun')) { $script:summary = '' }
    if ($txtLog.TextLength -gt 0) { $txtLog.AppendText("`r`n") }
    $txtLog.AppendText(('— {0} ({1}) —' -f $title, (Get-Date -Format 'HH:mm')) + "`r`n")
    if (-not $script:wizard) {
        $lblStatus.Text = '●  ' + $title + '...'
        $lblStatus.ForeColor = $cAmber
    }
    $a = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Action {1} -Out "{2}"' -f (Join-Path $PSScriptRoot 'task.ps1'), $action, $script:outFile
    if ($arg) { $a += ' -Arg "{0}"' -f ($arg -replace '"', '') }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = $a
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    Set-Busy $true
    try { $script:taskProc = [System.Diagnostics.Process]::Start($psi) }
    catch { Add-LogLine ('Не удалось запустить: ' + $_.Exception.Message); Finish-Task $false }
}

# служебные строки ##... из task.ps1 / autopick.ps1
function Read-ServiceLine([string]$line) {
    $body = $line.Substring(2)
    $sp = $body.IndexOf(' ')
    $key = $body; $val = ''
    if ($sp -gt 0) { $key = $body.Substring(0, $sp); $val = $body.Substring($sp + 1).Trim() }
    switch ($key) {
        'PROGRESS' {
            $n = @($val -split '\s+')
            if ($n.Count -ge 2) {
                $a = 0; $b = 1
                [void][int]::TryParse($n[0], [ref]$a); [void][int]::TryParse($n[1], [ref]$b)
                if ($b -lt 1) { $b = 1 }
                $barP.Value = [math]::Min(100, [int](100 * $a / $b))
                $left = [math]::Max(0, $b - $a)
                $lblP2.Text = $(if ($a -ge $b) { 'Проверка закончена, включаю…' } else { 'Проверено {0} из {1}. Обычно хватает первых нескольких.' -f $a, $b })
                if (-not $script:wizard) { $lblStatus.Text = '●  Подбираю: {0} из {1}' -f $a, $b }
            }
        }
        'RESULT'    { $script:result = $val }
        'FAILED'    { $script:failedSites = $val }
        'SUMMARY'   { $script:summary = $val }
        'PREFLIGHT' { $script:preflight += $val }
        'WHY'       { $script:why = ($val -replace '\s*\(.*$', '') }   # в окне — только понятная часть, исходный текст в журнале
    }
}

function Read-TaskOutput {
    if (-not $script:outFile -or -not (Test-Path -LiteralPath $script:outFile)) { return $null }
    $done = $null
    try {
        $fs = New-Object System.IO.FileStream($script:outFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            if ($fs.Length -gt $script:outPos) {
                [void]$fs.Seek($script:outPos, [System.IO.SeekOrigin]::Begin)
                $buf = New-Object byte[] ($fs.Length - $script:outPos)
                $n = $fs.Read($buf, 0, $buf.Length)
                $script:outPos += $n
                $chars = New-Object char[] ($n + 4)
                $cn = $script:decoder.GetChars($buf, 0, $n, $chars, 0)
                $text = $script:partial + (New-Object string($chars, 0, $cn))
                $text = $text.Replace([string][char]0xFEFF, '')
                $parts = $text -split "`r?`n"
                $script:partial = $parts[-1]
                for ($i = 0; $i -lt $parts.Count - 1; $i++) {
                    $line = $parts[$i]
                    if ($line.StartsWith('##DONE')) { $done = ($line -match 'ok') }
                    elseif ($line.StartsWith('##')) { Read-ServiceLine $line }
                    else { Add-LogLine $line }
                }
            }
        } finally { $fs.Dispose() }
    } catch {}
    return $done
}

function Finish-Task([bool]$ok) {
    Set-Busy $false
    try { Remove-Item -LiteralPath $script:outFile -Force -ErrorAction SilentlyContinue } catch {}
    $script:outFile = $null
    $script:taskProc = $null
    $script:lastRunning = $null
    Refresh-Status -Full
    if ($script:wizard) {
        Show-Result $ok
        if (-not $form.Visible -or $form.Opacity -eq 0) {
            if ($script:result -eq 'ok' -or $script:result -eq 'partial') { Show-Balloon 'Готово! Обход работает.' } else { Show-Balloon 'Настройка не закончена — откройте окно программы.' 'Warning' }
        }
        return
    }
    if ($script:taskAction -in @('autopick', 'on') -and $script:result -and $script:result -notin @('ok', 'partial')) {
        # подбор не удался — показываем понятный экран, как в мастере
        Show-Result $ok
    }
    if (-not $form.Visible) {
        if ($ok) { Show-Balloon ('Готово: ' + $script:taskTitle) } else { Show-Balloon ('Не получилось: ' + $script:taskTitle + '. Подробности — в окне.') 'Warning' }
    }
}

# ---------- мастер первого запуска ----------
function Get-WizardArg([switch]$Force) {
    $w = @()
    if ($wYt.Checked) { $w += 'youtube' }
    if ($wDc.Checked) { $w += 'discord' }
    if ($wTg.Checked) { $w += 'telegram' }
    if ($wGames.Checked) { $w += 'games' }
    if ($wWd.Checked) { $w += 'watchdog' }
    if ($wUpd.Checked) { $w += 'update' }
    if ($wTray.Checked) { $w += 'tray' }
    if ($Force) { $w += 'force' }
    return ($w -join ',')
}

function Start-Wizard([switch]$Force) {
    if (-not $wYt.Checked -and -not $wDc.Checked) { $wYt.Checked = $true; $wDc.Checked = $true }
    $script:wizard = $true
    $txtWiz.Text = ''
    $barP.Value = 0
    $lblP1.Text = 'Ищу рабочий способ…'
    $lblP2.Text = 'Проверяю компьютер…'
    Show-Page $pgProgress
    Start-Task 'firstrun' (Get-WizardArg -Force:$Force) 'Первая настройка'
}

function Start-Repick([string]$mode) {
    # подбор из главного окна — с тем же экраном хода работы, что и в мастере
    $script:wizard = $true
    $txtWiz.Text = ''
    $barP.Value = 0
    $lblP1.Text = $(if ($mode -eq 'fast') { 'Ищу рабочий способ…' } else { 'Проверяю все стратегии…' })
    $lblP2.Text = 'Начинаю…'
    Show-Page $pgProgress
    Start-Task 'autopick' $mode 'Подбираю стратегию'
}

$script:doneAction1 = $null
$script:doneAction2 = $null
$script:doneAction3 = $null

function Set-Done([string]$title, $color, [string]$big, [string]$text, [string]$b1, $a1, [string]$b2, $a2, [string]$l3 = '', $a3 = $null) {
    $lblD1.Text = $title; $lblD1.ForeColor = $color
    $lblD2.Text = $big; $lblD2.Visible = [bool]$big
    $lblD3.Text = $text
    $btnD1.Text = $b1; $btnD1.BackColor = $(if ($color -eq $cGreen) { $cGreen } else { [System.Drawing.Color]::FromArgb(9, 105, 218) })
    $script:doneAction1 = $a1
    $btnD2.Text = $b2; $btnD2.Visible = [bool]$b2
    $script:doneAction2 = $a2
    $lnkD3.Text = $l3; $lnkD3.Visible = [bool]$l3
    $script:doneAction3 = $a3
    Show-Page $pgDone
}

$goMain = { $script:wizard = $false; Show-Page $pgMain; Refresh-Status -Full }

function Show-Result([bool]$ok) {
    $script:wizard = $false
    $s = Get-Settings
    $r = $script:result
    if (-not $r) {
        if ($ok -and (Get-ZapretState).ServiceRunning) { $r = 'ok' } elseif ($ok) { $r = 'unknown' } else { $r = 'error' }
    }
    $open = $(if ($s.checkYouTube) { 'Открыть YouTube' } else { 'Открыть Discord' })
    $openAct = { if ((Get-Settings).checkYouTube) { Start-Process 'https://www.youtube.com/' } else { Start-Process 'https://discord.com/app' } }
    $tgAct = { & $goMain; $chkTgAll.Checked = $true }
    switch ($r) {
        'ok' {
            $l3 = ''; $a3 = $null
            if (-not (Test-TelegramOn $s)) { $l3 = 'Telegram тоже тормозит? Включить прокси для Telegram'; $a3 = $tgAct }
            Set-Done 'Готово! Обход работает' $cGreen $script:summary `
                'Обход включается сам при запуске компьютера. Окно можно закрыть: зелёный щит у часов значит, что всё работает.' `
                $open $openAct 'Закрыть' $goMain $l3 $a3
        }
        'partial' {
            $t = 'Не открылось: {0}.' -f $script:failedSites
            $t += "`n`nЕсли это важно, попробуйте полный подбор: он проверит все стратегии (около 5 минут). Если не открывается Telegram — включите для него прокси."
            Set-Done 'Обход работает, но не всё' $cAmber $script:summary $t 'Полный подбор' { Start-Repick 'full' } 'Закрыть' $goMain
        }
        'nointernet' {
            Set-Done 'Нет интернета' $cRed '' 'Не открываются даже обычные сайты. Проверьте Wi-Fi или кабель и нажмите «Проверить снова».' `
                'Проверить снова' { if ((Get-Settings).strategy) { Start-Repick 'fast' } else { Start-Wizard } } 'Закрыть' $goMain
        }
        'conflict' {
            $list = ($script:preflight | ForEach-Object { $_ -replace '^conflict ', 'другой обходчик: ' -replace '^vpn ', 'VPN: ' }) -join "`n"
            Set-Done 'Мешает другая программа' $cAmber '' `
                ("Сейчас работает:`n{0}`n`nВыключите её, иначе программа подберёт неверный способ. Потом нажмите «Проверить снова»." -f $list) `
                'Проверить снова' { Start-Wizard } 'Продолжить всё равно' { Start-Wizard -Force }
        }
        { $_ -in @('nofiles', 'nostart') -and $script:why -and $script:why -notmatch 'антивирус|не найден файл' } {
            Set-Done 'Сетевой фильтр не запускается' $cRed '' `
                ("Причина: {0}.`n`nПерезагрузите компьютер и попробуйте ещё раз. Если не поможет, нажмите «Собрать отчёт» и отправьте файл тому, кто дал вам программу." -f $script:why) `
                'Попробовать ещё раз' { if ((Get-Settings).strategy) { Start-Repick 'fast' } else { Start-Wizard } } 'Собрать отчёт' { & $goMain; Start-Task 'report' '' 'Собираю отчёт' }
        }
        { $_ -in @('nofiles', 'nostart') } {
            Set-Done 'Антивирус мешает обходу' $cRed '' `
                "Антивирус удалил или заблокировал сетевой фильтр (winws/winws2, WinDivert). Это ложная тревога: такие программы всегда так выглядят для антивируса.`n`nДобавьте папку программы в исключения антивируса и установите программу заново." `
                'Открыть папку' { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $RealRoot) } 'Проверить снова' { if ((Get-Settings).strategy) { Start-Repick 'fast' } else { Start-Wizard } }
        }
        'unsupported' {
            Set-Done 'Этот компьютер не подходит' $cRed '' ("{0}`n`nДля обхода на таком компьютере нужен VPN." -f $script:why) 'Понятно' $goMain '' $null
        }
        'nobypass' {
            Set-Done 'Сейчас всё открывается и без обхода' $cGreen '' `
                'Похоже, у вашего провайдера сейчас нет блокировок. Когда что-то перестанет открываться, нажмите «Включить обход» — программа сама подберёт способ.' `
                'Понятно' $goMain '' $null
        }
        'nothing' {
            Set-Done 'Не нашлось рабочего способа' $cRed '' `
                "Ни одна стратегия не помогла у вашего провайдера. Попробуйте позже или после обновления программы.`n`nОтчёт о проверке можно скопировать и отправить тому, кто дал вам программу." `
                'Попробовать ещё раз' { Start-Repick 'full' } 'Скопировать отчёт' {
                    try { [System.Windows.Forms.Clipboard]::SetText(([IO.File]::ReadAllText($LastPickFile))); Show-Balloon 'Отчёт скопирован.' } catch {}
                }
        }
        'servicefail' {
            $t = 'Чаще всего помогает перезагрузка компьютера. После неё откройте программу снова.'
            if ($script:why) { $t = ("Причина: {0}.`n`n" -f $script:why) + $t + ' Если не поможет, нажмите «Собрать отчёт» и отправьте файл тому, кто дал вам программу.' }
            Set-Done 'Не получилось включить обход' $cRed '' $t `
                'Попробовать ещё раз' { Start-Repick 'fast' } 'Собрать отчёт' { & $goMain; Start-Task 'report' '' 'Собираю отчёт' }
        }
        'busy' {
            Set-Done 'Подбор уже идёт' $cAmber '' 'Сейчас стратегию уже подбирает сторож. Подождите пару минут и откройте окно снова.' 'Понятно' $goMain '' $null
        }
        default {
            Set-Done 'Что-то пошло не так' $cRed '' 'Подробности — в журнале ниже на главном экране. Можно попробовать ещё раз.' `
                'Попробовать ещё раз' { if ((Get-Settings).strategy) { Start-Repick 'fast' } else { Start-Wizard } } 'Закрыть' $goMain
        }
    }
}

# ---------- обработчики: главная ----------
$btnToggle.Add_Click({
    $st = Get-ZapretState
    if ($st.ServiceRunning -or $st.ProcessRunning) { Start-Task 'off' '' 'Выключаю обход' }
    elseif (-not (Get-Settings).strategy) { Start-Repick 'fast' }
    else { Start-Task 'on' '' 'Включаю обход' }
})
$btnAuto.Add_Click({ Start-Repick 'fast' })
$btnCheck.Add_Click({ Start-Task 'check' '' 'Проверяю сайты' })
$lblPing.Add_Click({ Start-Task 'ping' '' 'Проверяю пинг' })
$btnMore.Add_Click({ Refresh-Status -Full; [void]$frmSet.ShowDialog($form) })

$checkGroupsChanged = {
    if ($script:loading) { return }
    if (-not $chkYt.Checked -and -not $chkDc.Checked) {
        $script:loading = $true; $this.Checked = $true; $script:loading = $false
        Add-LogLine 'Нужно оставить хотя бы YouTube или Discord: по ним программа понимает, работает ли обход.'
        return
    }
    $g = @(); if ($chkYt.Checked) { $g += 'youtube' }; if ($chkDc.Checked) { $g += 'discord' }
    Start-Task 'checkgroups' ($g -join ',') 'Сохраняю'
}
$chkYt.Add_CheckedChanged($checkGroupsChanged)
$chkDc.Add_CheckedChanged($checkGroupsChanged)

$chkGames.Add_CheckedChanged({
    if ($script:loading) { return }
    Start-Task 'games' $(if ($chkGames.Checked) { '1' } else { '0' }) $(if ($chkGames.Checked) { 'Включаю обход для игр' } else { 'Выключаю обход для игр' })
})

$chkTgAll.Add_CheckedChanged({
    if ($script:loading) { return }
    if (-not $chkTgAll.Checked) {
        $s1 = Get-Settings
        if ($s1.tgLinked) {
            $r = [System.Windows.Forms.MessageBox]::Show(
                "Выключить Telegram?`n`nПрокси прописан в самом Telegram: после выключения откройте в Telegram Настройки → Продвинутые → Тип соединения и выберите «Без прокси», иначе он не подключится.",
                'Telegram', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { $script:loading = $true; $chkTgAll.Checked = $true; $script:loading = $false; return }
        }
    }
    Start-Task 'tgall' $(if ($chkTgAll.Checked) { '1' } else { '0' }) $(if ($chkTgAll.Checked) { 'Включаю Telegram' } else { 'Выключаю Telegram' })
})
$lnkTgConnect.Add_LinkClicked({
    $s1 = Get-Settings
    if ($s1.tgProxy) { Start-Task 'tglink' '' 'Подключаю Telegram' } else { Start-Task 'tgall' '1' 'Включаю Telegram' }
})

$addSite = {
    $t = $txtSite.Text.Trim()
    if (-not $t) { return }
    $txtSite.Text = ''
    Start-Task 'addsite' $t ('Добавляю сайт ' + $t)
}
$btnSite.Add_Click($addSite)
$txtSite.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq 'Enter') { $e.SuppressKeyPress = $true; & $addSite } })

$lnkJournal.Add_LinkClicked({
    if (-not (Test-Path -LiteralPath $LogFile)) { [IO.File]::WriteAllText($LogFile, '') }
    Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $LogFile)
})
$lnkFolder.Add_LinkClicked({ Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $RealRoot) })
$lnkHelp.Add_LinkClicked({
    $p = Join-Path $RealRoot 'ПРОЧТИ МЕНЯ.txt'
    if (Test-Path -LiteralPath $p) { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $p) }
})

# ---------- обработчики: мастер ----------
$lnkWMore.Add_LinkClicked({
    $pnlWMore.Visible = -not $pnlWMore.Visible
    $lnkWMore.Text = $(if ($pnlWMore.Visible) { 'Что ещё включится ▴' } else { 'Что ещё включится ▾' })
})
$btnStart.Add_Click({ Start-Wizard })
$lnkWSkip.Add_LinkClicked({
    $script:wizard = $false
    Show-Page $pgMain
    Refresh-Status -Full
    [void]$frmSet.ShowDialog($form)
})
$lnkPDetails.Add_LinkClicked({
    $txtWiz.Visible = -not $txtWiz.Visible
    $lnkPDetails.Text = $(if ($txtWiz.Visible) { 'Подробности ▴' } else { 'Подробности ▾' })
})
$btnD1.Add_Click({ if ($script:doneAction1) { & $script:doneAction1 } })
$btnD2.Add_Click({ if ($script:doneAction2) { & $script:doneAction2 } })
$lnkD3.Add_LinkClicked({ if ($script:doneAction3) { & $script:doneAction3 } })

# ---------- обработчики: настройки ----------
$btnSetClose.Add_Click({ $frmSet.Close() })
$btnApply.Add_Click({
    $i = $cmbStrat.SelectedIndex
    if ($i -lt 0) { return }
    $frmSet.Close()
    Start-Task 'apply' $script:stratFiles[$i] ('Включаю стратегию ' + (Get-StrategyTitle $script:stratFiles[$i]))
})
$btnFull.Add_Click({
    $frmSet.Close()
    Start-Repick 'full'
})
$btnPing.Add_Click({ $frmSet.Close(); Start-Task 'ping' '' 'Проверяю пинг' })
$btnTgUpd.Add_Click({ $frmSet.Close(); Start-Task 'tgupdate' '' 'Обновляю прокси для Telegram' })
$lnkOld.Add_LinkClicked({ Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "{0}"' -f (Join-Path $RealRoot 'service.bat')) -WorkingDirectory $RealRoot })
$lnkLastPick.Add_LinkClicked({
    if (Test-Path -LiteralPath $LastPickFile) { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $LastPickFile) }
})
$lnkUpd.Add_LinkClicked({ $frmSet.Close(); Start-Task 'update' '' 'Обновляю запрет' })
$lnkReport.Add_LinkClicked({ $frmSet.Close(); Start-Task 'report' '' 'Собираю отчёт' })
$chkDns.Add_CheckedChanged({
    if ($script:loading) { return }
    $frmSet.Close()
    Start-Task 'dns' $(if ($chkDns.Checked) { '1' } else { '0' }) $(if ($chkDns.Checked) { 'Включаю защищённый DNS' } else { 'Выключаю защищённый DNS' })
})

function Apply-Watchdog {
    $s = Get-Settings
    try {
        if ($chkWd.Checked) {
            $m = [int]$nudWd.Value
            Register-Watchdog $m
            $s.watchdog = $true; $s.watchdogMinutes = $m; $s.watchdogState = ''
            Save-Settings $s
            Write-Log ('Сторож включён, проверка каждые {0} мин' -f $m)
            Add-LogLine ('Сторож включён: проверка каждые {0} мин и после включения компьютера.' -f $m)
        } else {
            Unregister-Watchdog
            $s.watchdog = $false; Save-Settings $s
            Write-Log 'Сторож выключен'
            Add-LogLine 'Сторож выключен.'
        }
    } catch {
        Add-LogLine ('Не получилось настроить сторожа: ' + $_.Exception.Message)
        $script:loading = $true; $chkWd.Checked = -not $chkWd.Checked; $script:loading = $false
    }
}
$chkWd.Add_CheckedChanged({ if (-not $script:loading) { Apply-Watchdog } })
$nudWd.Add_ValueChanged({ if (-not $script:loading -and $chkWd.Checked) { Apply-Watchdog } })

$chkUpd.Add_CheckedChanged({
    if ($script:loading) { return }
    $s1 = Get-Settings
    try {
        if ($chkUpd.Checked) {
            Register-AutoUpdate
            $s1.autoUpdate = $true; Save-Settings $s1
            Write-Log 'Автообновление запрета включено'
            Add-LogLine 'Автообновление включено: раз в день и после включения компьютера. Ваши настройки и списки сохраняются.'
        } else {
            Unregister-AutoUpdate
            $s1.autoUpdate = $false; Save-Settings $s1
            Write-Log 'Автообновление запрета выключено'
            Add-LogLine 'Автообновление выключено.'
        }
    } catch {
        Add-LogLine ('Не получилось: ' + $_.Exception.Message)
        $script:loading = $true; $chkUpd.Checked = -not $chkUpd.Checked; $script:loading = $false
    }
})

$chkTray.Add_CheckedChanged({
    if ($script:loading) { return }
    try {
        if ($chkTray.Checked) { Register-TrayAutostart; Add-LogLine 'Значок у часов будет появляться при входе в Windows.' }
        else { Unregister-TrayAutostart; Add-LogLine 'Значок у часов при входе в Windows отключён.' }
    } catch {
        Add-LogLine ('Не получилось: ' + $_.Exception.Message)
        $script:loading = $true; $chkTray.Checked = -not $chkTray.Checked; $script:loading = $false
    }
})

# ---------- обработчики: значок у часов ----------
$miOpen.Add_Click({ Show-Main })
$notify.Add_MouseDoubleClick({ Show-Main })
$notify.Add_BalloonTipClicked({ Show-Main })
$miOn.Add_Click({ if ((Get-Settings).strategy) { Start-Task 'on' '' 'Включаю обход' } else { Show-Main; Start-Repick 'fast' } })
$miOff.Add_Click({ Start-Task 'off' '' 'Выключаю обход' })
$miCheck.Add_Click({ Show-Main; Start-Task 'check' '' 'Проверяю сайты' })

$miExit.Add_Click({
    $script:exiting = $true
    $notify.Visible = $false
    $form.Close()
})

$form.Add_FormClosing({
    param($sender, $e)
    if (-not $script:exiting -and $e.CloseReason -eq 'UserClosing') {
        $e.Cancel = $true
        $form.Hide()
        if (-not $script:hintShown) {
            $msg = $(if ($script:busy) { 'Работа продолжается у часов — покажу уведомление, когда закончу.' } else { 'Приложение свернулось к часам. Обход продолжает работать. Выйти — правый клик по значку → «Выход».' })
            Show-Balloon $msg
            $script:hintShown = $true
        }
    }
})
$form.Add_FormClosed({
    $notify.Visible = $false
    $notify.Dispose()
    $timer.Stop()
})

# ---------- таймер ----------
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 500
$timer.Add_Tick({
    if ($script:showEvt.WaitOne(0)) { Show-Main }
    if ($script:busy) {
        $done = Read-TaskOutput
        if ($null -ne $done) { Finish-Task $done; return }
        if ($script:taskProc -and $script:taskProc.HasExited) {
            Start-Sleep -Milliseconds 200
            $done = Read-TaskOutput
            if ($null -eq $done) { Add-LogLine 'Фоновая операция завершилась без ответа.'; $done = $false }
            Finish-Task $done
        }
        return
    }
    $script:tick++
    if ($script:tick % 6 -eq 0 -and $pgMain.Visible) { Refresh-Status }
    if ($script:updCheckProc -and $script:updCheckProc.HasExited) {
        $code = $script:updCheckProc.ExitCode
        $script:updCheckProc = $null
        Refresh-Status -Full
        if ($code -eq 10) {
            $sx = Get-Settings
            Add-LogLine ('Вышла новая версия запрета: {0}. Обновить — в «Настройках».' -f $sx.latestKnown)
            if (-not $sx.autoUpdate) { Show-Balloon ('Вышла новая версия запрета: {0}' -f $sx.latestKnown) }
        }
    }
    if ($script:livePing -and $script:livePing.IsCompleted) { Update-LivePing $false }
    if ($script:tick % 10 -eq 1) { Update-LivePing $true }
    if ($script:tick % 10 -eq 5) {
        $now = Get-AppStamp
        if ($now -ne $script:appStamp) {
            Start-Sleep -Milliseconds 1500   # даём файлам дописаться
            $script:appStamp = Get-AppStamp
            Write-Log 'Приложение обновилось — перезапускаю окно'
            Restart-App
            return
        }
    }
})

$form.Add_Shown({
    if ($Tray) { $form.Hide() }
    $timer.Start()
})

# ---------- старт ----------
Refresh-Status -Full
$s0 = Get-Settings
if (-not $s0.strategy -and -not $s0.firstSetupDone) {
    $wTg.Checked = (Test-TelegramOn $s0)
    $wGames.Checked = [bool]$s0.games
    Show-Page $pgWelcome
} else {
    Show-Page $pgMain
    if (Test-Path -LiteralPath $LogFile) {
        Add-LogLine 'Последние события:'
        Get-Content -LiteralPath $LogFile -Encoding UTF8 -Tail 5 | ForEach-Object { Add-LogLine ('  ' + $_) }
    }
}

# донастройка установки, сделанной прежней версией (сторож после сна, автоперезапуск службы, защита папки) — тихо в фоне
try {
    if (Test-InstallNeedsRepair) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Action repair -Out "{1}"' -f (Join-Path $PSScriptRoot 'task.ps1'), (Join-Path $env:TEMP 'zapret-repair.log')
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        [void][System.Diagnostics.Process]::Start($psi)
    }
} catch {}

# тихая проверка новой версии при запуске (не чаще раза в 12 часов)
$script:updCheckProc = $null
try {
    $need = $true
    if ($s0.lastUpdateCheck) {
        try { $need = ((Get-Date) - [datetime]::Parse($s0.lastUpdateCheck, $null, [Globalization.DateTimeStyles]::RoundtripKind)).TotalHours -ge 12 } catch {}
    }
    if ($need) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -CheckOnly -Quiet' -f (Join-Path $PSScriptRoot 'update.ps1')
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $script:updCheckProc = [System.Diagnostics.Process]::Start($psi)
    }
} catch {}

if ($Tray) {
    $form.Opacity = 0
    $form.ShowInTaskbar = $false
}
[System.Windows.Forms.Application]::Run($form)
try { $script:mutex.ReleaseMutex() } catch {}
