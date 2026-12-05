// Окно программы: главный экран, мастер первого запуска (выбор → подбор → итог), настройки и значок у часов.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Net.NetworkInformation;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ZapretImproved
{
    class MainForm : Form
    {
        const int W = 480, H = 600;
        static int S(int v) { return Theme.S(v); }

        readonly EventWaitHandle showEvt;
        bool allowShow;

        // страницы
        Panel pgMain, pgWelcome, pgProgress, pgDone, pgSettings, pgMore, pgHistory;

        // главный экран
        Card card;
        Label lblCap, lblBig, lblSub, lblPing;
        Switch swMain;
        Tile tYt, tDc, tTg, tGames;
        FlatButton btnCheck, btnRepick, btnGear, btnSite;
        Card siteBox, logCard;
        TextBox txtSite, txtLog;
        LinkLabel lnkJournal, lnkHistory, lnkReport, lnkTg;
        HistoryChart hChart;
        Label hSummary;
        Label lblChecked;

        // мастер
        Tile wYt, wDc, wTg, wGames;
        CheckRow wWd, wUpd, wTray, wAv;
        FlatButton btnStart;
        LinkLabel lnkSkip;

        // ход подбора
        Label pTitle, pText, pCount, pHint;
        Bar pBar;
        Label[] pNames = new Label[3], pDetails = new Label[3];
        LinkLabel pMore;
        TextBox pLog;
        Card pCard;

        // итог
        ResultIcon dIcon;
        Label dTitle, dBig, dText, dExtraText;
        Card dExtra;
        FlatButton dExtraBtn, dBtn1, dBtn2;
        Action dAct1, dAct2, dActExtra;

        // настройки
        Switch sWd, sTray, sUpd, sDns;
        LinkLabel sWdSub, sUpdSub, sUpdNotes, sOld, sFolder, sHelp, sWs, sOther;
        FlatButton sBack, sStrat, sApply, sFull, sPing, sTgUpd, sReport, sLastPick, sAv;
        Label sVer;
        LinkLabel sMore, sShare;

        // ещё настройки и свои списки сайтов
        Switch mVpn, mNet, mNotices, mStats;
        LinkLabel mNetSub;
        FlatButton mBack, mSave;
        TextBox mGen, mExcl;
        Label mHint, mStatsSub;
        List<string> strategies = new List<string>();
        string pickedStrategy = "";
        int wdMinutes = 10;

        // значок у часов
        NotifyIcon notify;
        ContextMenuStrip trayMenu;
        ToolStripLabel tHead, tSub;
        ToolStripMenuItem tOpen, tToggle, tPause, tCheck, tRepick, tOpenSite, tExit;
        Icon icoOn, icoOff, icoBusy, icoApp;

        ToolTip tips;
        System.Windows.Forms.Timer timer;

        // состояние
        bool busy, wizard, exiting, hintShown, lastRunningKnown, lastRunning;
        string outFile;
        long outPos;
        string partial = "";
        Decoder decoder;
        Process taskProc, updCheckProc, appCheckProc;
        string taskTitle = "", taskAction = "";
        bool taskFromSettings;
        string result = "", failedSites = "", why = "", summary = "", dnsHint = "", verdict = "";
        DateTime summaryTime;
        List<string> preflight = new List<string>();
        List<string[]> pickRows = new List<string[]>();
        int tick;
        Ping pinger;
        Task<PingReply> pingTask;
        string pingText = "";
        Color pingColor = Theme.Sub;
        DateTime exeStamp;
        string zapretVersion = "?";
        DateTime lastNotice = DateTime.Now, lastAutoTime;
        string lastAutoAct = "", taskOkBalloon;
        bool taskAuto, quietFinish;
        string exportPath = "";   // действие запустила сама программа (пауза/VPN) — при ошибке страницу не меняем

        public MainForm(bool tray, EventWaitHandle show)
        {
            showEvt = show;
            allowShow = !tray;

            Text = "Улучшенный запрет";
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(S(W), S(H));
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Theme.Bg;
            ForeColor = Theme.Text;
            Font = Theme.F(14);
            KeyPreview = true;

            icoApp = LoadAppIcon();
            icoOn = ShieldIcon(Theme.Accent);
            icoOff = ShieldIcon(Theme.Red);
            icoBusy = ShieldIcon(Theme.Amber);
            Icon = icoApp ?? icoOn;
            tips = new ToolTip();

            BuildMain();
            BuildWelcome();
            BuildProgress();
            BuildDone();
            BuildSettings();
            BuildMore();
            BuildHistory();
            BuildTray();

            try { exeStamp = File.GetLastWriteTimeUtc(Application.ExecutablePath); } catch { }

            RefreshStatus(true);
            Settings s0 = Settings.Load();
            if (s0.Strategy.Length == 0 && !s0.B("firstSetupDone", false))
            {
                SetTile(wTg, s0.TelegramOn, true);
                SetTile(wGames, s0.B("games", false), true);
                ShowPage(pgWelcome);
            }
            else
            {
                ShowPage(pgMain);
                string[] tail = Log.Tail(5);
                if (tail.Length > 0)
                {
                    AddLog("Последние события:");
                    foreach (string l in tail) AddLog("  " + l);
                }
            }

            // донастройка установки и ссылка C:\zapret-improved — тихо в фоне
            try { Sys.RunScript(Paths.TaskScript, "-Action startup -Out \"" + Path.Combine(Path.GetTempPath(), "zapret-startup.log") + "\""); } catch { }

            // тихая проверка новой версии (не чаще раза в 12 часов)
            try
            {
                DateTime? last = s0.Date("lastUpdateCheck");
                if (!last.HasValue || (DateTime.Now - last.Value).TotalHours >= 12)
                    updCheckProc = Sys.RunScript(Path.Combine(Paths.Improved, "update.ps1"), "-CheckOnly -Quiet");
            }
            catch { }
            // и новой версии самой программы
            try
            {
                DateTime? last = s0.Date("appUpdateCheck");
                if ((!last.HasValue || (DateTime.Now - last.Value).TotalHours >= 12) && File.Exists(Path.Combine(Paths.Improved, "app-update.ps1")))
                    appCheckProc = Sys.RunScript(Path.Combine(Paths.Improved, "app-update.ps1"), "-CheckOnly -Quiet");
            }
            catch { }

            timer = new System.Windows.Forms.Timer();
            timer.Interval = 500;
            timer.Tick += OnTick;
            timer.Start();
        }

        // ---------- создание элементов ----------
        Panel NewPage()
        {
            Panel p = new Panel();
            p.Location = Point.Empty;
            p.Size = new Size(S(W), S(H));
            p.BackColor = Theme.Bg;
            p.Visible = false;
            Controls.Add(p);
            return p;
        }

        static Label Lbl(Control parent, int x, int y, int w, int h, string text, Font f, Color c)
        {
            Label l = new Label();
            l.AutoSize = false;
            l.Location = new Point(S(x), S(y));
            l.Size = new Size(S(w), S(h));
            l.Text = text;
            l.Font = f;
            l.ForeColor = c;
            l.BackColor = parent.BackColor;
            l.UseMnemonic = false;
            parent.Controls.Add(l);
            return l;
        }

        static LinkLabel Link(Control parent, int x, int y, int w, int h, string text, float px)
        {
            LinkLabel l = new LinkLabel();
            l.AutoSize = false;
            l.Location = new Point(S(x), S(y));
            l.Size = new Size(S(w), S(h));
            l.Text = text;
            l.Font = Theme.F(px);
            l.BackColor = parent.BackColor;
            l.LinkColor = Theme.Link;
            l.ActiveLinkColor = Theme.LinkHover;
            l.VisitedLinkColor = Theme.Link;
            l.DisabledLinkColor = Theme.Muted;
            l.ForeColor = Theme.Sub;
            l.LinkBehavior = LinkBehavior.HoverUnderline;
            l.UseMnemonic = false;
            parent.Controls.Add(l);
            return l;
        }

        static T Place<T>(Control parent, T c, int x, int y, int w, int h) where T : Control
        {
            c.Location = new Point(S(x), S(y));
            c.Size = new Size(S(w), S(h));
            parent.Controls.Add(c);
            return c;
        }

        static FlatButton Btn(Control parent, int x, int y, int w, int h, string text, float px)
        {
            FlatButton b = new FlatButton();
            b.Text = text;
            b.Font = Theme.F(px);
            return Place(parent, b, x, y, w, h);
        }

        static Card NewCard(Control parent, int x, int y, int w, int h)
        {
            Card c = new Card();
            c.BackColor = Theme.Panel;
            return Place(parent, c, x, y, w, h);
        }

        TextBox LogBox(Card parent, int x, int y, int w, int h)
        {
            TextBox t = new TextBox();
            t.Multiline = true;
            t.ReadOnly = true;
            t.BorderStyle = BorderStyle.None;
            t.ScrollBars = ScrollBars.Vertical;
            t.BackColor = Theme.Panel;
            t.ForeColor = Theme.Sub;
            t.Font = new Font("Consolas", 8.5f);
            t.TabStop = false;
            Place(parent, t, x, y, w, h);
            t.HandleCreated += delegate { Theme.DarkScroll(t); };
            return t;
        }

        void BuildMain()
        {
            pgMain = NewPage();
            card = NewCard(pgMain, 20, 12, 440, 112);
            card.Radius = 14;
            lblCap = Lbl(card, 22, 16, 290, 20, "Обход", Theme.F(13), Theme.Sub);
            lblBig = Lbl(card, 20, 36, 290, 44, "…", Theme.FB(30), Theme.Text);
            lblSub = Lbl(card, 22, 80, 200, 20, "", Theme.F(13), Theme.Sub);
            lblSub.AutoSize = true;
            lblPing = Lbl(card, 200, 80, 120, 20, "", Theme.F(13), Theme.Sub);
            lblPing.AutoSize = true;
            lblPing.Cursor = Cursors.Hand;
            lblPing.Click += delegate { StartTask("ping", "", "Проверяю пинг"); };
            tips.SetToolTip(lblPing, "Пинг до DNS Яндекса (77.88.8.8), обновляется каждые 5 секунд. Нажмите — подробная проверка.");
            swMain = Place(card, new Switch(), 326, 30, 92, 52);
            swMain.AccessibleName = "Обход";
            swMain.Click += delegate { OnMainSwitch(); };

            Lbl(pgMain, 20, 140, 300, 18, "Для чего обход", Theme.F(13), Theme.Sub);
            tYt = TileAt(pgMain, 20, 162, "YouTube");
            tDc = TileAt(pgMain, 245, 162, "Discord и голос");
            tTg = TileAt(pgMain, 20, 248, "Telegram");
            tGames = TileAt(pgMain, 245, 248, "Игры");
            tYt.Click += delegate { OnGroupTile(tYt); };
            tDc.Click += delegate { OnGroupTile(tDc); };
            tTg.Click += delegate { OnTelegramTile(); };
            tGames.Click += delegate
            {
                if (busy) return;
                Settings s = Settings.Load();
                string a = PickGames(s.S("gameList"), s.B("games", false));
                if (a == null) return;
                StartTask("gamelist", a, a.Length > 0 ? "Включаю обход для игр" : "Выключаю обход для игр");
            };
            tips.SetToolTip(tYt, "Подбор и сторож будут следить, чтобы открывался YouTube");
            tips.SetToolTip(tDc, "Подбор и сторож будут следить, чтобы открывался Discord (голосовые каналы обходятся всегда)");
            tips.SetToolTip(tTg, "Обход для сайтов Telegram и прокси прямо на этом компьютере для приложения Telegram Desktop");
            tips.SetToolTip(tGames, "Выбрать свои игры: обход для игровых серверов и проверка, что сервер именно этой игры отвечает");

            btnCheck = Btn(pgMain, 20, 340, 188, 44, "Проверить", 14);
            btnRepick = Btn(pgMain, 218, 340, 188, 44, "Подобрать заново", 14);
            btnGear = Btn(pgMain, 416, 340, 44, 44, "", 14);
            btnGear.Glyph = Glyph.Gear;
            btnGear.AccessibleName = "Настройки";
            btnCheck.Click += delegate { StartTask("check", "", "Проверяю сайты"); };
            btnRepick.Click += delegate { StartRepick("fast"); };
            btnGear.Click += delegate { OpenSettings(); };
            tips.SetToolTip(btnCheck, "Проверяет YouTube, Discord и другие сайты и объясняет простыми словами, что мешает");
            tips.SetToolTip(btnRepick, "Ищет рабочий способ заново: сначала проверенные стратегии, остановится на первой, где открывается всё");
            tips.SetToolTip(btnGear, "Настройки");

            siteBox = NewCard(pgMain, 20, 400, 334, 40);
            siteBox.Fill = Theme.Bg; siteBox.BackColor = Theme.Bg; siteBox.BorderColor = Theme.Border; siteBox.Radius = 10;
            txtSite = new TextBox();
            txtSite.BorderStyle = BorderStyle.None;
            txtSite.BackColor = Theme.Bg;
            txtSite.ForeColor = Theme.Text;
            txtSite.Font = Theme.F(14);
            Place(siteBox, txtSite, 12, 10, 312, 22);
            txtSite.HandleCreated += delegate { Theme.Cue(txtSite, "Сайт не открывается? Введите адрес"); };
            txtSite.KeyDown += delegate (object o, KeyEventArgs e) { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; AddSite(); } };
            siteBox.Click += delegate { txtSite.Focus(); };
            btnSite = FlatButton.Outline("Проверить");
            Place(pgMain, btnSite, 362, 400, 98, 40);
            btnSite.Click += delegate { AddSite(); };
            tips.SetToolTip(btnSite, "Проверит сайт с обходом и без и сделает, что поможет: добавит в список обхода, в исключения или подскажет, что нужен VPN");

            logCard = NewCard(pgMain, 20, 454, 440, 100);
            logCard.Radius = 10;
            txtLog = LogBox(logCard, 12, 8, 420, 84);

            lnkJournal = Link(pgMain, 20, 566, 60, 20, "Журнал", 13);
            lnkJournal.AutoSize = true;
            lnkJournal.LinkClicked += delegate { OpenJournal(); };
            lnkHistory = Link(pgMain, 80, 566, 70, 20, "История", 13);
            lnkHistory.AutoSize = true;
            lnkHistory.LinkClicked += delegate { OpenHistory(); };
            tips.SetToolTip(lnkHistory, "Когда обход работал, а когда нет — за неделю");
            lnkReport = Link(pgMain, 88, 566, 110, 20, "Собрать отчёт", 13);
            lnkReport.AutoSize = true;
            lnkReport.LinkClicked += delegate { OpenReport(); };
            lnkTg = Link(pgMain, 204, 566, 140, 20, "Подключить Telegram", 13);
            lnkTg.AutoSize = true;
            lnkTg.LinkClicked += delegate
            {
                if (Settings.Load().B("tgProxy", false)) StartTask("tglink", "", "Подключаю Telegram");
                else StartTask("tgall", "1", "Включаю Telegram");
            };
            lblChecked = Lbl(pgMain, 300, 566, 160, 20, "", Theme.F(13), Theme.Muted);
            lblChecked.TextAlign = ContentAlignment.TopRight;
        }

        Tile TileAt(Control parent, int x, int y, string title)
        {
            Tile t = new Tile();
            t.Text = title;
            t.AccessibleName = title;
            t.AccessibleRole = AccessibleRole.CheckButton;
            return Place(parent, t, x, y, 215, 76);
        }

        void BuildWelcome()
        {
            pgWelcome = NewPage();
            Lbl(pgWelcome, 22, 14, 436, 40, "Настроим обход", Theme.FB(28), Theme.Text);
            Lbl(pgWelcome, 24, 58, 432, 44, "Отметьте, что у вас тормозит или не открывается. Программа сама найдёт рабочий способ, обычно за минуту.", Theme.F(14), Theme.Sub);
            wYt = TileAt(pgWelcome, 24, 112, "YouTube");
            wDc = TileAt(pgWelcome, 245, 112, "Discord и голос");
            wTg = TileAt(pgWelcome, 24, 198, "Telegram");
            wGames = TileAt(pgWelcome, 245, 198, "Игры");
            foreach (Tile t in new Tile[] { wYt, wDc, wTg, wGames }) t.Size = new Size(S(211), S(76));
            SetTile(wYt, true, true);
            SetTile(wDc, true, true);
            SetTile(wTg, false, true);
            SetTile(wGames, false, true);
            foreach (Tile t in new Tile[] { wYt, wDc, wTg })
            {
                Tile tt = t;
                tt.Click += delegate { SetTile(tt, !tt.On, true); };
            }
            wGames.Click += delegate
            {
                Settings s = Settings.Load();
                string a = PickGames(s.S("gameList"), wGames.On);
                if (a == null) return;
                Dictionary<string, object> ch = new Dictionary<string, object>();
                ch["gameList"] = a == "-" ? "" : a;
                Settings.Save(ch);
                SetTile(wGames, a.Length > 0, true);
            };
            tips.SetToolTip(wTg, "Включит прокси прямо на компьютере: Telegram попросит нажать «Подключиться»");
            tips.SetToolTip(wGames, "Выберите свои игры: программа будет проверять их серверы и подберёт способ, с которым они работают");

            Card more = NewCard(pgWelcome, 24, 290, 432, 158);
            Lbl(more, 16, 12, 400, 18, "Ещё включится", Theme.F(13), Theme.Sub);
            wWd = Place(more, new CheckRow(), 16, 36, 404, 26);
            wWd.Text = "Сторож: сам чинит обход, если он перестал работать";
            wUpd = Place(more, new CheckRow(), 16, 64, 404, 26);
            wUpd.Text = "Обновления раз в день";
            wTray = Place(more, new CheckRow(), 16, 92, 404, 26);
            wTray.Text = "Значок у часов";
            wAv = Place(more, new CheckRow(), 16, 120, 404, 26);
            wAv.Text = "Исключение в Защитнике Windows, чтобы он не удалял обход";
            tips.SetToolTip(wAv, "Защитник иногда по ошибке удаляет сетевой фильтр. Папка программы попадёт в его исключения.");

            btnStart = FlatButton.Primary("Начать");
            Place(pgWelcome, btnStart, 24, 498, 432, 52);
            btnStart.Click += delegate { StartWizard(false); };
            const string skipText = "Настроить вручную", importText = "Перенести с другого компьютера";
            lnkSkip = Link(pgWelcome, 24, 560, 432, 22, skipText + " · " + importText, 13);
            lnkSkip.AutoSize = true;
            lnkSkip.Left = (S(W) - lnkSkip.PreferredWidth) / 2;
            lnkSkip.Links.Clear();
            lnkSkip.Links.Add(0, skipText.Length, "skip");
            lnkSkip.Links.Add(skipText.Length + 3, importText.Length, "import");
            tips.SetToolTip(lnkSkip, "Перенести — загрузить файл «мои настройки», сохранённый на старом компьютере");
            lnkSkip.LinkClicked += delegate (object o, LinkLabelLinkClickedEventArgs e)
            {
                if ((string)e.Link.LinkData == "import") { ImportSettings(); return; }
                wizard = false; ShowPage(pgMain); RefreshStatus(true); OpenSettings();
            };
        }

        void BuildProgress()
        {
            pgProgress = NewPage();
            pTitle = Lbl(pgProgress, 22, 30, 436, 40, "Ищу рабочий способ", Theme.FB(28), Theme.Text);
            pText = Lbl(pgProgress, 24, 76, 432, 64, "Интернет может пропадать на пару секунд — это нормально. Окно можно свернуть: значок у часов скажет, когда всё будет готово.", Theme.F(14), Theme.Sub);
            pCard = NewCard(pgProgress, 24, 150, 432, 176);
            pCard.Radius = 14;
            pCount = Lbl(pCard, 18, 16, 210, 30, "Проверяю компьютер…", Theme.FB(20), Theme.Text);
            pHint = Lbl(pCard, 228, 24, 186, 20, "", Theme.F(13), Theme.Sub);
            pHint.TextAlign = ContentAlignment.TopRight;
            pBar = Place(pCard, new Bar(), 20, 56, 392, 8);
            pBar.Fill = Theme.Amber;
            for (int i = 0; i < 3; i++)
            {
                pNames[i] = Lbl(pCard, 20, 80 + i * 28, 150, 22, "", Theme.F(13), Theme.Sub);
                pDetails[i] = Lbl(pCard, 172, 80 + i * 28, 244, 22, "", Theme.F(13), Theme.Text);
            }
            pMore = Link(pgProgress, 26, 336, 200, 20, "Подробности ▾", 13);
            pLog = null;
            Card logC = NewCard(pgProgress, 24, 360, 432, 150);
            logC.Radius = 10;
            logC.Visible = false;
            pLog = LogBox(logC, 12, 8, 412, 134);
            pMore.LinkClicked += delegate
            {
                logC.Visible = !logC.Visible;
                pMore.Text = logC.Visible ? "Подробности ▴" : "Подробности ▾";
            };
            FlatButton hide = Btn(pgProgress, 24, 534, 432, 44, "Свернуть к часам", 14);
            hide.Click += delegate { HideToTray(); };
        }

        void BuildDone()
        {
            pgDone = NewPage();
            dIcon = Place(pgDone, new ResultIcon(), 24, 36, 64, 64);
            dTitle = Lbl(pgDone, 22, 114, 436, 40, "", Theme.FB(28), Theme.Text);
            dBig = Lbl(pgDone, 24, 160, 432, 24, "", Theme.F(16), Theme.Accent);
            dText = Lbl(pgDone, 24, 190, 432, 100, "", Theme.F(14), Theme.Sub);
            dExtra = NewCard(pgDone, 24, 300, 432, 64);
            dExtraText = Lbl(dExtra, 16, 0, 220, 64, "", Theme.F(14), Theme.Text);
            dExtraText.TextAlign = ContentAlignment.MiddleLeft;
            dExtraBtn = FlatButton.Outline("");
            dExtraBtn.BorderColor = Theme.SwitchOff;
            dExtraBtn.Font = Theme.F(13);
            dExtraBtn.Radius = 8;
            Place(dExtra, dExtraBtn, 236, 14, 180, 36);
            dExtraBtn.Click += delegate { if (dActExtra != null) dActExtra(); };
            dBtn1 = FlatButton.Primary("");
            Place(pgDone, dBtn1, 24, 480, 432, 52);
            dBtn2 = Btn(pgDone, 24, 540, 432, 44, "", 14);
            dBtn1.Click += delegate { if (dAct1 != null) dAct1(); };
            dBtn2.Click += delegate { if (dAct2 != null) dAct2(); };
        }

        Switch SettingRow(Card parent, int y, int h, string title, bool sep, out Label titleLbl)
        {
            titleLbl = Lbl(parent, 16, h > 50 ? y + 8 : y + 14, 330, 20, title, Theme.F(14), Theme.Text);
            Switch sw = Place(parent, new Switch(), 380, y + (h - 24) / 2, 44, 24);
            sw.AccessibleName = title;
            if (sep)
            {
                Panel line = new Panel();
                line.BackColor = Theme.Sep;
                Place(parent, line, 0, y + h - 1, 440, 1);
            }
            return sw;
        }

        void BuildSettings()
        {
            pgSettings = NewPage();
            sBack = Btn(pgSettings, 8, 4, 40, 40, "", 14);
            sBack.Fill = Color.Transparent; sBack.Glyph = Glyph.Back; sBack.ForeColor = Theme.Icon;
            sBack.AccessibleName = "Назад";
            sBack.Click += delegate { ShowPage(pgMain); RefreshStatus(false); };
            Lbl(pgSettings, 54, 12, 300, 24, "Настройки", Theme.FB(15), Theme.Text);

            Lbl(pgSettings, 20, 52, 260, 18, "Работа без меня", Theme.F(13), Theme.Sub);
            sMore = Link(pgSettings, 280, 52, 180, 18, "Ещё настройки ›", 13);
            sMore.TextAlign = ContentAlignment.TopRight;
            sMore.LinkClicked += delegate { OpenMore(); };
            tips.SetToolTip(sMore, "Пауза на время VPN, свой способ для каждой сети, уведомления, свои сайты и исключения");
            Card c = NewCard(pgSettings, 20, 74, 440, 210);
            Label t;
            sWd = SettingRow(c, 0, 54, "Сторож", true, out t);
            sWdSub = Link(c, 16, 30, 350, 18, "", 12);
            sWdSub.LinkClicked += delegate { PickWatchdogInterval(); };
            sTray = SettingRow(c, 54, 48, "Значок у часов при входе в Windows", true, out t);
            sUpd = SettingRow(c, 102, 54, "Обновляться раз в день", true, out t);
            sUpdSub = Link(c, 16, 132, 258, 18, "Проверить сейчас", 12);
            sUpdSub.LinkClicked += delegate { StartTask("update", "", "Обновляю"); };
            sUpdNotes = Link(c, 280, 132, 110, 18, "Что нового", 11);
            sUpdNotes.TextAlign = ContentAlignment.TopRight;
            sUpdNotes.LinkClicked += delegate { ShowUpdateNotes(); };
            sDns = SettingRow(c, 156, 54, "Защищённый DNS", false, out t);
            Lbl(c, 16, 186, 350, 18, "если провайдер подменяет адреса сайтов", Theme.F(12), Theme.Sub);
            tips.SetToolTip(sWd, "Тихо проверяет сайты; если обход упал — поднимает, если перестало открываться — сам чинит");
            tips.SetToolTip(sUpd, "Раз в день проверяет новые версии программы и сборки Flowseal и ставит их. Если что-то пойдёт не так — вернёт прежнюю.");
            tips.SetToolTip(sDns, "DNS Cloudflare и Google с шифрованием (в Windows 11). При выключении вернутся прежние настройки.");
            tips.SetToolTip(sTray, "Окно будет стартовать свёрнутым к часам. Сам обход включается и без него.");

            sWd.Click += delegate
            {
                bool on = !sWd.Checked;
                sWd.Checked = on;
                StartTask("watchdog", on ? wdMinutes.ToString() : "0", on ? "Включаю сторожа" : "Выключаю сторожа", true);
            };
            sTray.Click += delegate
            {
                bool on = !sTray.Checked;
                sTray.Checked = on;
                StartTask("tray", on ? "1" : "0", on ? "Включаю значок у часов" : "Выключаю значок у часов", true);
            };
            sUpd.Click += delegate
            {
                bool on = !sUpd.Checked;
                sUpd.Checked = on;
                StartTask("autoupdate", on ? "1" : "0", on ? "Включаю автообновление" : "Выключаю автообновление", true);
            };
            sDns.Click += delegate
            {
                bool on = !sDns.Checked;
                StartTask("dns", on ? "1" : "0", on ? "Включаю защищённый DNS" : "Выключаю защищённый DNS");
            };

            Lbl(pgSettings, 20, 300, 230, 18, "Стратегия (для опытных)", Theme.F(13), Theme.Sub);
            sShare = Link(pgSettings, 250, 300, 210, 18, "", 13);
            sShare.TextAlign = ContentAlignment.TopRight;
            sShare.Text = "Поделиться · Вставить код";
            sShare.Links.Clear();
            sShare.Links.Add(0, "Поделиться".Length, "share");
            sShare.Links.Add("Поделиться · ".Length, "Вставить код".Length, "paste");
            sShare.LinkClicked += delegate (object o, LinkLabelLinkClickedEventArgs e)
            {
                if ((string)e.Link.LinkData == "share") ShareCode(); else PasteCode();
            };
            tips.SetToolTip(sShare, "Код «стратегия + настройки»: если у друга тот же провайдер, ему не нужен подбор");
            sStrat = FlatButton.Outline("");
            sStrat.LeftText = true; sStrat.Glyph = Glyph.Chevron; sStrat.Fill = Theme.Panel; sStrat.FillHover = Theme.Btn;
            sStrat.AccessibleName = "Стратегия";
            Place(pgSettings, sStrat, 20, 322, 330, 40);
            sStrat.Click += delegate { PickStrategy(); };
            sApply = Btn(pgSettings, 358, 322, 102, 40, "Применить", 14);
            sApply.Click += delegate
            {
                if (pickedStrategy.Length == 0) return;
                StartTask("apply", pickedStrategy, "Включаю стратегию " + Sys.StrategyShort(pickedStrategy));
            };
            sFull = FlatButton.Outline("Полный подбор (~5 мин)");
            Place(pgSettings, sFull, 20, 370, 216, 40);
            tips.SetToolTip(sFull, "Проверить все стратегии и выбрать лучшую");
            sFull.Click += delegate { StartRepick("full"); };

            Lbl(pgSettings, 20, 426, 220, 18, "Инструменты", Theme.F(13), Theme.Sub);
            sWs = Link(pgSettings, 250, 426, 210, 18, "YouTube WS: авто", 12);
            sWs.TextAlign = ContentAlignment.TopRight;
            sWs.LinkClicked += delegate { CycleYoutubeWs(); };
            tips.SetToolTip(sWs, "Отдельный режим для загрузки видео YouTube в Zapret 2.0. Нажмите, чтобы переключить: авто → усиленный → выключено.");
            sPing = Btn(pgSettings, 20, 448, 216, 40, "Проверить пинг", 13);
            sTgUpd = Btn(pgSettings, 244, 448, 216, 40, "Обновить прокси Telegram", 13);
            sReport = Btn(pgSettings, 20, 496, 216, 40, "Собрать отчёт", 13);
            sLastPick = Btn(pgSettings, 244, 370, 216, 40, "Итог последнего подбора", 13);
            sAv = Btn(pgSettings, 244, 496, 216, 40, "Исправить обход", 13);
            sAv.Click += delegate { StartTask("repair", "", "Исправляю обход"); };
            tips.SetToolTip(sAv, "Очистит остатки службы и драйвера, вернёт отсутствующие файлы и сначала попробует прежнюю рабочую стратегию");
            sPing.Click += delegate { StartTask("ping", "", "Проверяю пинг"); };
            sTgUpd.Click += delegate { StartTask("tgupdate", "", "Обновляю прокси для Telegram"); };
            sReport.Click += delegate { OpenReport(); };
            sLastPick.Click += delegate
            {
                if (File.Exists(Paths.LastPickFile)) Sys.OpenWith("notepad.exe", "\"" + Paths.LastPickFile + "\"");
                else MessageBox.Show(this, "Подбор ещё не запускался.", "Улучшенный запрет", MessageBoxButtons.OK, MessageBoxIcon.Information);
            };
            tips.SetToolTip(sReport, "Файл на рабочий стол: журнал, итог подбора, сведения о Windows. Паролей в нём нет.");

            sOther = Link(pgSettings, 20, 544, 440, 18, "Найдена другая копия программы", 12);
            sOther.LinkClicked += delegate { ShowOtherInstall(); };
            sOther.Visible = false;
            sOld = Link(pgSettings, 20, 566, 150, 20, "Старое меню Flowseal", 13);
            sOld.LinkClicked += delegate { Sys.OpenWith("cmd.exe", "/c \"" + Path.Combine(Paths.Root, "service.bat") + "\""); };
            sFolder = Link(pgSettings, 174, 566, 50, 20, "Папка", 13);
            sFolder.LinkClicked += delegate { Sys.OpenWith("explorer.exe", "\"" + Paths.Root + "\""); };
            sHelp = Link(pgSettings, 228, 566, 96, 20, "Прочти меня", 13);
            sHelp.LinkClicked += delegate
            {
                string p = Path.Combine(Paths.Root, "ПРОЧТИ МЕНЯ.txt");
                if (File.Exists(p)) Sys.OpenWith("notepad.exe", "\"" + p + "\"");
            };
            sOld.AutoSize = sFolder.AutoSize = sHelp.AutoSize = true;
            sFolder.Left = sOld.Left + sOld.PreferredWidth + S(16);
            sHelp.Left = sFolder.Left + sFolder.PreferredWidth + S(16);
            sVer = Lbl(pgSettings, 340, 566, 120, 20, "", Theme.F(12), Theme.Muted);
            sVer.TextAlign = ContentAlignment.TopRight;
        }

        void BuildMore()
        {
            pgMore = NewPage();
            mBack = Btn(pgMore, 8, 4, 40, 40, "", 14);
            mBack.Fill = Color.Transparent; mBack.Glyph = Glyph.Back; mBack.ForeColor = Theme.Icon;
            mBack.AccessibleName = "Назад";
            mBack.Click += delegate { OpenSettings(); };
            Lbl(pgMore, 54, 12, 300, 24, "Ещё настройки", Theme.FB(15), Theme.Text);

            Lbl(pgMore, 20, 52, 300, 18, "Само, без меня", Theme.F(13), Theme.Sub);
            Card c = NewCard(pgMore, 20, 74, 440, 216);
            Label t;
            mVpn = SettingRow(c, 0, 54, "Пауза, пока включён VPN", true, out t);
            Lbl(c, 16, 30, 350, 18, "обход сам встанет на паузу и вернётся после VPN", Theme.F(12), Theme.Sub);
            mNet = SettingRow(c, 54, 54, "Свой способ для каждой сети", true, out t);
            mNetSub = Link(c, 16, 84, 350, 18, "", 12);
            mNetSub.LinkClicked += delegate { ForgetNetworks(); };
            mNotices = SettingRow(c, 108, 54, "Уведомления у часов", true, out t);
            Lbl(c, 16, 138, 350, 18, "коротко, когда сторож что-то починил", Theme.F(12), Theme.Sub);
            mStats = SettingRow(c, 162, 54, "Помогать другим с подбором", false, out t);
            mStatsSub = Lbl(c, 16, 192, 350, 18, "", Theme.F(12), Theme.Sub);
            tips.SetToolTip(mStats, "Программа сообщает серверу, какая стратегия у вас заработала. Провайдера и регион сервер видит сам, ваш адрес не хранит. Новым людям с тем же провайдером подбор сначала проверит то, что работает у других.");
            mStats.Click += delegate { mStats.Checked = !mStats.Checked; SaveOpt("shareStats", mStats.Checked); };
            tips.SetToolTip(mVpn, "Включили рабочий VPN — обход сам выключится, выключили VPN — вернётся. Без ошибок и красных надписей.");
            tips.SetToolTip(mNet, "Дома, на даче и через телефон работают разные способы. Программа запомнит их и будет переключаться сама, без нового подбора.");
            tips.SetToolTip(mNotices, "Например: «YouTube перестал открываться, подбираю новый способ… готово»");
            mVpn.Click += delegate { mVpn.Checked = !mVpn.Checked; SaveOpt("vpnPause", mVpn.Checked); };
            mNet.Click += delegate { mNet.Checked = !mNet.Checked; SaveOpt("netRemember", mNet.Checked); };
            mNotices.Click += delegate { mNotices.Checked = !mNotices.Checked; SaveOpt("notices", mNotices.Checked); };

            Lbl(pgMore, 20, 304, 300, 18, "Мои сайты", Theme.F(13), Theme.Sub);
            Card l = NewCard(pgMore, 20, 326, 440, 186);
            Lbl(l, 16, 10, 196, 18, "Пускать через обход", Theme.F(13), Theme.Text);
            Lbl(l, 228, 10, 196, 18, "Не трогать (исключения)", Theme.F(13), Theme.Text);
            mGen = SiteListBox(l, 16, 34);
            mExcl = SiteListBox(l, 228, 34);
            Lbl(l, 16, 160, 410, 18, "по одному сайту в строке, например rutracker.org", Theme.F(12), Theme.Sub);
            tips.SetToolTip(mGen, "Сайты, которые не открываются без обхода, а в общем списке их нет");
            tips.SetToolTip(mExcl, "Сайты, которые ломаются из-за обхода: банки, Госуслуги, игры с античитом. Обход их не будет трогать.");
            mSave = Btn(pgMore, 20, 524, 216, 40, "Сохранить списки", 13);
            mSave.Click += delegate { SaveLists(); };
            mHint = Lbl(pgMore, 248, 526, 212, 40, "обход перезапустится на пару секунд", Theme.F(12), Theme.Muted);

            const string a = "Новый компьютер: ", b = "сохранить настройки в файл", c2 = "загрузить из файла";
            LinkLabel mMove = Link(pgMore, 20, 574, 440, 20, a + b + " · " + c2, 13);
            mMove.Links.Clear();
            mMove.Links.Add(a.Length, b.Length, "export");
            mMove.Links.Add(a.Length + b.Length + 3, c2.Length, "import");
            tips.SetToolTip(mMove, "Стратегия, галочки, свои сайты и запомненные сети — в один файл. На новом компьютере загрузите его, и всё будет как здесь.");
            mMove.LinkClicked += delegate (object o, LinkLabelLinkClickedEventArgs e)
            {
                if ((string)e.Link.LinkData == "export") ExportSettings(); else ImportSettings();
            };
        }

        void CycleYoutubeWs()
        {
            if (busy) return;
            string mode = Settings.Load().S("youtubeWs");
            string next = mode == "auto" || mode.Length == 0 ? "ws-fake" : mode == "ws-fake" ? "disabled" : "auto";
            StartTask("youtubews", next, "Меняю YouTube WS", true);
        }

        void ShowUpdateNotes()
        {
            Settings s = Settings.Load();
            StringBuilder text = new StringBuilder();
            string app = s.S("appReleaseNotes"), zap = s.S("zapretReleaseNotes");
            if (app.Length > 0) text.Append("Программа ").Append(Program.Version).Append(":\n").Append(app);
            if (zap.Length > 0)
            {
                if (text.Length > 0) text.Append("\n\n");
                text.Append("Zapret ").Append(zapretVersion).Append(":\n").Append(zap);
            }
            if (text.Length == 0) text.Append("Описание появится после следующей проверки обновлений.");
            string shown = text.ToString();
            if (shown.Length > 7000) shown = shown.Substring(0, 7000) + "\n\n…";
            MessageBox.Show(this, shown, "Что нового", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }

        void ShowOtherInstall()
        {
            string all = Settings.Load().S("otherInstalls");
            if (all.Length == 0) return;
            string other = all.Split('|')[0];
            DialogResult r = MessageBox.Show(this,
                "Найдена другая копия:\n" + other + "\n\nПеренести из неё стратегию, выбранные сайты и свои списки в эту копию?\n\nСтарая папка не удаляется. Да — перенести, Нет — оставить текущие настройки.",
                "Другая копия программы", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
            if (r == DialogResult.Yes) StartTask("migrate", other, "Переношу настройки другой копии", true);
            else if (r == DialogResult.No) StartTask("dismissother", "", "Оставляю эту копию", true);
        }

        // ---------- перенос на другой компьютер ----------
        void ExportSettings()
        {
            if (busy) return;
            using (SaveFileDialog d = new SaveFileDialog())
            {
                d.Title = "Сохранить мои настройки";
                d.Filter = "Настройки «Улучшенного запрета» (*.json)|*.json";
                d.FileName = "Улучшенный запрет - мои настройки.json";
                d.InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                if (d.ShowDialog(this) != DialogResult.OK) return;
                exportPath = d.FileName;
                StartTask("exportcfg", d.FileName, "Сохраняю настройки в файл", true);
            }
        }

        void ImportSettings()
        {
            if (busy) return;
            using (OpenFileDialog d = new OpenFileDialog())
            {
                d.Title = "Загрузить мои настройки";
                d.Filter = "Настройки «Улучшенного запрета» (*.json)|*.json|Все файлы|*.*";
                d.InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                if (d.ShowDialog(this) != DialogResult.OK) return;
                if (pgWelcome.Visible) { wizard = false; ShowPage(pgMain); }
                StartTask("importcfg", d.FileName, "Переношу настройки");
            }
        }

        TextBox SiteListBox(Card parent, int x, int y)
        {
            Card box = NewCard(parent, x, y, 196, 120);
            box.Fill = Theme.Bg; box.BackColor = Theme.Bg; box.BorderColor = Theme.Border; box.Radius = 8;
            TextBox t = new TextBox();
            t.Multiline = true;
            t.AcceptsReturn = true;
            t.WordWrap = false;
            t.ScrollBars = ScrollBars.Vertical;
            t.BorderStyle = BorderStyle.None;
            t.BackColor = Theme.Bg;
            t.ForeColor = Theme.Text;
            t.Font = Theme.F(13);
            Place(box, t, 8, 6, 182, 108);
            t.HandleCreated += delegate { Theme.DarkScroll(t); };
            t.TextChanged += delegate { if (mHint != null && pgMore.Visible) { mHint.Text = "обход перезапустится на пару секунд"; mHint.ForeColor = Theme.Muted; } };
            box.Click += delegate { t.Focus(); };
            return t;
        }

        void OpenMore()
        {
            Settings s = Settings.Load();
            mVpn.Checked = s.B("vpnPause", false);
            mNet.Checked = s.B("netRemember", true);
            mNotices.Checked = s.B("notices", true);
            ServiceCfg.Load();
            mStats.Checked = s.B("shareStats", true);
            mStats.Enabled = ServiceCfg.Url.Length > 0;
            mStatsSub.Text = mStats.Enabled ? "анонимно: только какая стратегия заработала" : "заработает, когда у программы появится сервер";
            UpdateNetSub(s);
            LoadLists();
            ShowPage(pgMore);
            mBack.Focus();
        }

        void UpdateNetSub(Settings s)
        {
            int n = NetStrategies.Load(s).Count;
            mNetSub.Links.Clear();
            if (n == 0) mNetSub.Text = "запомнит рабочий способ дома, на даче, через телефон";
            else
            {
                string a = "запомнено сетей: " + n + " · ";
                mNetSub.Text = a + "забыть";
                mNetSub.Links.Add(a.Length, "забыть".Length);
            }
        }

        void ForgetNetworks()
        {
            Dictionary<string, object> ch = new Dictionary<string, object>();
            ch["netStrategies"] = "";
            Settings.Save(ch);
            Log.Write("Забыты стратегии для сетей");
            UpdateNetSub(Settings.Load());
        }

        static void SaveOpt(string key, bool on)
        {
            Dictionary<string, object> ch = new Dictionary<string, object>();
            ch[key] = on;
            Settings.Save(ch);
        }

        static string ReadUserList(string name)
        {
            StringBuilder b = new StringBuilder();
            try
            {
                string p = Path.Combine(Path.Combine(Paths.Root, "lists"), name);
                if (!File.Exists(p)) return "";
                foreach (string l in File.ReadAllLines(p, Encoding.UTF8))
                {
                    string x = l.Trim().TrimStart('\uFEFF');
                    if (x.Length == 0 || x.StartsWith("#") || x == "domain.example.abc") continue;
                    b.Append(x).Append("\r\n");
                }
            }
            catch { }
            return b.ToString();
        }

        void LoadLists()
        {
            mGen.Text = ReadUserList("list-general-user.txt");
            mExcl.Text = ReadUserList("list-exclude-user.txt");
            mHint.Text = "обход перезапустится на пару секунд";
            mHint.ForeColor = Theme.Muted;
        }

        void SaveLists()
        {
            if (busy) return;
            try
            {
                string dir = Path.Combine(Path.GetTempPath(), "zapret-lists-" + Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(dir);
                File.WriteAllText(Path.Combine(dir, "general.txt"), mGen.Text, new UTF8Encoding(false));
                File.WriteAllText(Path.Combine(dir, "exclude.txt"), mExcl.Text, new UTF8Encoding(false));
                mHint.Text = "сохраняю…";
                mHint.ForeColor = Theme.Muted;
                StartTask("lists", dir, "Сохраняю мои сайты", true);
            }
            catch (Exception ex) { mHint.Text = "Не получилось: " + ex.Message; mHint.ForeColor = Theme.Red; }
        }

        // Раз в 5 секунд: уведомления от сторожа и пауза (вернуть по времени, поставить/снять из-за VPN)
        void AutoTick()
        {
            Settings s = Settings.Load();
            DateTime nt;
            string nx;
            if (Notice.Read(s, out nt, out nx) && nt > lastNotice)
            {
                lastNotice = nt;
                AddLog(nx);
                if (s.B("notices", true)) Balloon(nx, ToolTipIcon.Info);
            }
            if (wizard || busy) return;
            bool vpnUp = Net.VpnUp();
            PauseLogic.ClearOverride(s, vpnUp);
            string act = PauseLogic.Needed(s, vpnUp, 0);
            if (act == null) return;
            // не получилось — не повторяем каждые 5 секунд
            if (act == lastAutoAct && (DateTime.Now - lastAutoTime).TotalSeconds < 90) return;
            lastAutoAct = act;
            lastAutoTime = DateTime.Now;
            if (act == "vpnpause")
            {
                StartTask("vpnpause", "", "Включён VPN: ставлю обход на паузу", true);
                taskAuto = true;
                taskOkBalloon = "Включён VPN — обход на паузе. Вернётся сам, когда VPN выключат.";
            }
            else
            {
                bool vpn = PauseLogic.Reason(s) == "vpn";
                StartTask("resume", "", vpn ? "VPN выключен: возвращаю обход" : "Пауза закончилась: возвращаю обход", true);
                taskAuto = true;
                taskOkBalloon = vpn ? "VPN выключен — обход снова работает." : "Пауза закончилась — обход снова работает.";
            }
        }

        // ---------- код «поделиться способом» ----------
        void ShareCode()
        {
            Settings s = Settings.Load();
            if (s.Strategy.Length == 0)
            {
                MessageBox.Show(this, "Сначала включите обход: делиться пока нечем.", "Поделиться способом", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["v"] = 1;
            d["s"] = s.Strategy;
            d["y"] = s.B("checkYouTube", true) ? 1 : 0;
            d["d"] = s.B("checkDiscord", true) ? 1 : 0;
            d["g"] = s.B("games", false) ? 1 : 0;
            d["n"] = s.B("dnsSecure", false) ? 1 : 0;
            string json = new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(d);
            string code = "ZAPRET-" + Convert.ToBase64String(Encoding.UTF8.GetBytes(json)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
            try { Clipboard.SetText(code); } catch { }
            MessageBox.Show(this,
                "Код скопирован:\n\n" + code + "\n\nОтправьте его другу. Если у него тот же провайдер, подбор не понадобится: " +
                "пусть откроет Настройки → «Вставить код». В коде только стратегия и галочки, ничего личного.",
                "Поделиться способом", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }

        void PasteCode()
        {
            if (busy) return;
            string clip = "";
            try { if (Clipboard.ContainsText()) clip = Clipboard.GetText(); } catch { }
            if (!clip.Contains("ZAPRET-")) clip = "";
            string code = AskText("Вставить код", "Вставьте код, который прислал друг (начинается с ZAPRET-):", clip.Trim());
            if (string.IsNullOrEmpty(code)) return;
            StartTask("sharecode", code.Trim(), "Включаю способ от друга");
        }

        // ---------- отчёт ----------
        static string ReportText() { return ServiceCfg.Url.Length > 0 ? "Отправить отчёт" : "Собрать отчёт"; }

        void OpenReport()
        {
            if (busy) return;
            ServiceCfg.Load();
            if (ServiceCfg.Url.Length == 0) { StartTask("report", "", "Собираю отчёт"); return; }
            string name, comment;
            if (!AskReport(Settings.Load().S("reportName"), out name, out comment)) return;
            try
            {
                Dictionary<string, object> d = new Dictionary<string, object>();
                d["name"] = name; d["comment"] = comment;
                string f = Path.Combine(Path.GetTempPath(), "zapret-report-" + Guid.NewGuid().ToString("N") + ".json");
                File.WriteAllText(f, new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(d), new UTF8Encoding(false));
                StartTask("report", f, "Отправляю отчёт " + ServiceCfg.To);
                taskOkBalloon = "Отчёт отправлен " + ServiceCfg.To + ".";
            }
            catch (Exception ex) { AddLog("Не удалось начать: " + ex.Message); }
        }

        bool AskReport(string name0, out string name, out string comment)
        {
            name = ""; comment = "";
            using (Form f = new Form())
            {
                f.Text = "Отправить отчёт " + ServiceCfg.To;
                f.FormBorderStyle = FormBorderStyle.FixedDialog;
                f.MaximizeBox = f.MinimizeBox = false;
                f.ShowInTaskbar = false;
                f.StartPosition = FormStartPosition.CenterParent;
                f.AutoScaleMode = AutoScaleMode.None;
                f.ClientSize = new Size(S(420), S(300));
                f.BackColor = Theme.Bg;
                f.ForeColor = Theme.Text;
                f.Font = Theme.F(13);
                f.HandleCreated += delegate { Theme.DarkTitle(f.Handle); };
                Lbl(f, 16, 12, 388, 36, "В отчёте журнал, настройки и проверка сайтов. Паролей, имён ваших сетей и адресов в нём нет.", Theme.F(12), Theme.Sub);
                Lbl(f, 16, 54, 388, 18, "Как вас зовут (чтобы было понятно, от кого)", Theme.F(13), Theme.Text);
                Card nb = NewCard(f, 16, 76, 388, 34);
                nb.Fill = Theme.Bg; nb.BackColor = Theme.Bg; nb.BorderColor = Theme.Border; nb.Radius = 8;
                TextBox tn = new TextBox();
                tn.BorderStyle = BorderStyle.None; tn.BackColor = Theme.Bg; tn.ForeColor = Theme.Text; tn.Font = Theme.F(13);
                tn.MaxLength = 60;
                tn.Text = name0;
                Place(nb, tn, 10, 8, 368, 20);
                Lbl(f, 16, 122, 388, 18, "Что не работает? (можно коротко)", Theme.F(13), Theme.Text);
                Card cb = NewCard(f, 16, 144, 388, 96);
                cb.Fill = Theme.Bg; cb.BackColor = Theme.Bg; cb.BorderColor = Theme.Border; cb.Radius = 8;
                TextBox tc = new TextBox();
                tc.Multiline = true; tc.AcceptsReturn = true; tc.ScrollBars = ScrollBars.Vertical;
                tc.BorderStyle = BorderStyle.None; tc.BackColor = Theme.Bg; tc.ForeColor = Theme.Text; tc.Font = Theme.F(13);
                tc.MaxLength = 1500;
                Place(cb, tc, 10, 6, 370, 84);
                tc.HandleCreated += delegate { Theme.DarkScroll(tc); };
                FlatButton ok = FlatButton.Primary("Отправить");
                Place(f, ok, 196, 254, 104, 34);
                FlatButton no = Btn(f, 308, 254, 96, 34, "Отмена", 13);
                ok.Click += delegate { f.DialogResult = DialogResult.OK; f.Close(); };
                no.Click += delegate { f.DialogResult = DialogResult.Cancel; f.Close(); };
                f.Shown += delegate { if (tn.Text.Length > 0) tc.Focus(); else tn.Focus(); };
                if (f.ShowDialog(this) != DialogResult.OK) return false;
                name = tn.Text.Trim();
                comment = tc.Text.Trim();
                return true;
            }
        }

        // Маленькое окно с одним полем ввода
        string AskText(string title, string prompt, string initial)
        {
            using (Form f = new Form())
            {
                f.Text = title;
                f.FormBorderStyle = FormBorderStyle.FixedDialog;
                f.MaximizeBox = f.MinimizeBox = false;
                f.ShowInTaskbar = false;
                f.StartPosition = FormStartPosition.CenterParent;
                f.AutoScaleMode = AutoScaleMode.None;
                f.ClientSize = new Size(S(420), S(150));
                f.BackColor = Theme.Bg;
                f.ForeColor = Theme.Text;
                f.Font = Theme.F(13);
                f.HandleCreated += delegate { Theme.DarkTitle(f.Handle); };
                Lbl(f, 16, 14, 388, 40, prompt, Theme.F(13), Theme.Sub);
                Card box = NewCard(f, 16, 56, 388, 36);
                box.Fill = Theme.Bg; box.BackColor = Theme.Bg; box.BorderColor = Theme.Border; box.Radius = 8;
                TextBox t = new TextBox();
                t.BorderStyle = BorderStyle.None;
                t.BackColor = Theme.Bg;
                t.ForeColor = Theme.Text;
                t.Font = Theme.F(13);
                t.Text = initial;
                Place(box, t, 10, 9, 368, 20);
                FlatButton ok = FlatButton.Primary("Применить");
                Place(f, ok, 196, 104, 104, 34);
                FlatButton no = Btn(f, 308, 104, 96, 34, "Отмена", 13);
                ok.Click += delegate { f.DialogResult = DialogResult.OK; f.Close(); };
                no.Click += delegate { f.DialogResult = DialogResult.Cancel; f.Close(); };
                f.AcceptButton = null;
                t.KeyDown += delegate (object o, KeyEventArgs e)
                {
                    if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; f.DialogResult = DialogResult.OK; f.Close(); }
                    else if (e.KeyCode == Keys.Escape) { e.SuppressKeyPress = true; f.DialogResult = DialogResult.Cancel; f.Close(); }
                };
                return f.ShowDialog(this) == DialogResult.OK ? t.Text : null;
            }
        }

        // ---------- игры по названиям ----------
        static List<string> SplitGames(string list)
        {
            List<string> r = new List<string>();
            foreach (string g in list.Split(',')) if (g.Trim().Length > 0) r.Add(g.Trim());
            return r;
        }

        void GamesSub(Settings s, Dictionary<string, string> sum)
        {
            List<string> games = SplitGames(s.S("gameList"));
            games.RemoveAll(delegate (string g) { return !Paths.GameNames().Contains(g); });
            if (games.Count == 0) { tGames.Sub = "● все порты"; tGames.SubColor = Theme.Accent; return; }
            List<string> bad = new List<string>();
            foreach (string g in games) { string v; if (sum.TryGetValue(g, out v) && v != "✓") bad.Add(g); }
            if (bad.Count > 0) { tGames.Sub = bad.Count == 1 ? "● не отвечает " + bad[0] : "● не отвечают игры: " + bad.Count; tGames.SubColor = Theme.Red; return; }
            tGames.Sub = "● " + (games.Count <= 2 ? string.Join(", ", games.ToArray()) : games[0] + " и ещё " + (games.Count - 1));
            tGames.SubColor = Theme.Accent;
        }

        // Выбор игр. Возвращает список через запятую, «-» — обход для игр без конкретных игр, "" — выключить, null — отмена.
        string PickGames(string current, bool on)
        {
            List<string> names = Paths.GameNames();
            List<string> cur = SplitGames(current);
            using (Form f = new Form())
            {
                int rowH = 30, top = 62;
                int h = top + (names.Count + 1) * rowH + 96;
                f.Text = "Игры";
                f.FormBorderStyle = FormBorderStyle.FixedDialog;
                f.MaximizeBox = f.MinimizeBox = false;
                f.ShowInTaskbar = false;
                f.StartPosition = FormStartPosition.CenterParent;
                f.AutoScaleMode = AutoScaleMode.None;
                f.ClientSize = new Size(S(420), S(h));
                f.BackColor = Theme.Bg;
                f.ForeColor = Theme.Text;
                f.Font = Theme.F(13);
                f.HandleCreated += delegate { Theme.DarkTitle(f.Handle); };
                Lbl(f, 16, 12, 388, 44, "Отметьте, во что играете. Программа включит обход для игр и будет проверять, что отвечают серверы именно этих игр.", Theme.F(13), Theme.Sub);
                List<CheckRow> rows = new List<CheckRow>();
                int y = top;
                foreach (string n in names)
                {
                    CheckRow r = Place(f, new CheckRow(), 16, y, 388, 26);
                    r.Text = n;
                    r.Checked = on && cur.Contains(n);
                    rows.Add(r);
                    y += rowH;
                }
                CheckRow other = Place(f, new CheckRow(), 16, y, 388, 26);
                other.Text = "Другая игра (просто обход для всех игр)";
                other.Checked = on && cur.Count == 0;
                y += rowH;
                Lbl(f, 16, y + 4, 388, 36, "Сами матчи идут по своим портам — их проверить нельзя, поэтому проверяются вход и сайты игры.", Theme.F(12), Theme.Muted);
                FlatButton ok = FlatButton.Primary("Применить");
                Place(f, ok, 196, h - 46, 104, 34);
                FlatButton no = Btn(f, 308, h - 46, 96, 34, "Отмена", 13);
                ok.Click += delegate { f.DialogResult = DialogResult.OK; f.Close(); };
                no.Click += delegate { f.DialogResult = DialogResult.Cancel; f.Close(); };
                f.KeyPreview = true;
                f.KeyDown += delegate (object o, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) { f.DialogResult = DialogResult.Cancel; f.Close(); } };
                if (f.ShowDialog(this) != DialogResult.OK) return null;
                List<string> sel = new List<string>();
                for (int i = 0; i < rows.Count; i++) if (rows[i].Checked) sel.Add(names[i]);
                if (sel.Count > 0) return string.Join(",", sel.ToArray());
                return other.Checked ? "-" : "";
            }
        }

        // ---------- итог проверки ----------
        void ShowVerdict()
        {
            int bar = verdict.IndexOf('|');
            string code = bar > 0 ? verdict.Substring(0, bar) : verdict;
            string text = bar > 0 ? verdict.Substring(bar + 1) : "";
            Action repick = delegate { GoMain(); StartRepick("fast"); };
            switch (code)
            {
                case "ok": case "okoff": case "okvpn":
                    taskOkBalloon = text;
                    if (dnsHint.Length > 0 && Visible) OfferDns();   // Telegram и др.: провайдер подменяет адреса
                    return;   // всё в порядке — остаёмся на главном экране
                case "nofiles": SetDone("bad", "Антивирус удалил файлы обхода", null, text, "Вернуть файлы", delegate { GoMain(); StartTask("antivirus", "", "Возвращаю файлы обхода"); }, "Закрыть", GoMain, null, null, null); break;
                case "paused": SetDone("warn", "Обход на паузе", null, text, "Продолжить", delegate { GoMain(); StartTask("resume", "", "Снимаю паузу"); }, "Закрыть", GoMain, null, null, null); break;
                case "stopped": case "off": SetDone("warn", "Обход выключен", null, text, "Включить обход", delegate { GoMain(); StartTask("on", "", "Включаю обход"); }, "Закрыть", GoMain, null, null, null); break;
                case "repick": SetDone("bad", "Нужен другой способ обхода", null, text, "Подобрать заново", repick, "Закрыть", GoMain, null, null, null); break;
                case "slow": SetDone("warn", "YouTube тормозит", null, text, "Подобрать быстрее", repick, "Закрыть", GoMain, null, null, null); break;
                case "dns": SetDone("warn", DnsText, null, text, "Включить защищённый DNS", EnableDns, "Закрыть", GoMain, null, null, null); break;
                case "vpn": SetDone("warn", "Мешает VPN", null, text, "Понятно", GoMain, null, null, null, null, null); break;
                case "ip": SetDone("bad", "Заблокирован сам сервер", null, text, "Понятно", GoMain, null, null, null, null, null); break;
                case "conflict": SetDone("bad", "Мешает другая программа", null, text, "Понятно", GoMain, null, null, null, null, null); break;
                case "nointernet": SetDone("bad", "Нет интернета", null, text, "Понятно", GoMain, null, null, null, null, null); break;
                case "slownet": SetDone("warn", "Медленный интернет", null, text, "Понятно", GoMain, null, null, null, null, null); break;
                default: SetDone("bad", "Этот компьютер не подходит", null, text, "Понятно", GoMain, null, null, null, null, null); break;
            }
            if (!Visible) Balloon(text, ToolTipIcon.Warning);
            quietFinish = true;
        }

        // ---------- история за неделю ----------
        void BuildHistory()
        {
            pgHistory = NewPage();
            FlatButton back = Btn(pgHistory, 8, 4, 40, 40, "", 14);
            back.Fill = Color.Transparent; back.Glyph = Glyph.Back; back.ForeColor = Theme.Icon;
            back.AccessibleName = "Назад";
            back.Click += delegate { ShowPage(pgMain); RefreshStatus(false); };
            Lbl(pgHistory, 54, 12, 300, 24, "История за неделю", Theme.FB(15), Theme.Text);
            Lbl(pgHistory, 20, 52, 440, 18, "Каждая клетка — час. Записывает сторож, когда проверяет обход.", Theme.F(13), Theme.Sub);
            Card c = NewCard(pgHistory, 20, 78, 440, 300);
            hChart = Place(c, new HistoryChart(), 12, 10, 416, 280);
            hSummary = Lbl(pgHistory, 20, 392, 440, 160, "", Theme.F(14), Theme.Text);
        }

        void OpenHistory()
        {
            Settings s = Settings.Load();
            List<KeyValuePair<DateTime, string>> data = History.Load(DateTime.Today.AddDays(-6));
            hChart.SetData(data);
            hSummary.Text = HistoryChart.Summary(data, s.B("watchdog", false) && Sys.TaskExists(Paths.WatchdogTask));
            ShowPage(pgHistory);
        }

        void BuildTray()
        {
            trayMenu = Menus.New();
            tHead = new ToolStripLabel("Улучшенный запрет");
            tHead.Font = Theme.FB(14);
            tHead.ForeColor = Theme.Text;
            tHead.Padding = new Padding(S(4), S(6), 0, 0);
            tSub = new ToolStripLabel("");
            tSub.Font = Theme.F(12);
            tSub.ForeColor = Theme.Sub;
            tSub.Padding = new Padding(S(4), 0, 0, S(6));
            trayMenu.Items.Add(tHead);
            trayMenu.Items.Add(tSub);
            trayMenu.Items.Add(new ToolStripSeparator());
            tOpen = Menus.Item(trayMenu, "Открыть окно", delegate { ShowMain(); });
            tToggle = Menus.Item(trayMenu, "Выключить обход", delegate { OnTrayToggle(); });
            tPause = Menus.Item(trayMenu, "Пауза на 30 минут", delegate { OnTrayPause(); });
            tCheck = Menus.Item(trayMenu, "Проверить", delegate { ShowMain(); StartTask("check", "", "Проверяю сайты"); });
            tRepick = Menus.Item(trayMenu, "Подобрать заново", delegate { ShowMain(); StartRepick("fast"); });
            tOpenSite = Menus.Item(trayMenu, "Открыть YouTube", delegate { OpenSite(); });
            trayMenu.Items.Add(new ToolStripSeparator());
            tExit = Menus.Item(trayMenu, "Выход (обход продолжит работать)", delegate { ExitApp(); });

            notify = new NotifyIcon();
            notify.Icon = icoOff;
            notify.Text = "Улучшенный запрет";
            notify.ContextMenuStrip = trayMenu;
            notify.Visible = true;
            notify.MouseClick += delegate (object o, MouseEventArgs e) { if (e.Button == MouseButtons.Left) ShowMain(); };
            notify.BalloonTipClicked += delegate { ShowMain(); };
        }

        // ---------- значки ----------
        static Icon LoadAppIcon()
        {
            try
            {
                string p = Path.Combine(Paths.Improved, "app.ico");
                if (File.Exists(p)) return new Icon(p);
                return Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            }
            catch { return null; }
        }

        // Щит в цвет состояния (как на макете), для значка у часов
        static Icon ShieldIcon(Color c)
        {
            int n = Math.Max(16, SystemInformation.SmallIconSize.Width);
            using (Bitmap bmp = new Bitmap(n, n))
            {
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.Clear(Color.Transparent);
                    float k = n / 24f;
                    using (GraphicsPath p = new GraphicsPath())
                    {
                        p.AddLine(12 * k, 1.5f * k, 20.5f * k, 5f * k);
                        p.AddLine(20.5f * k, 5f * k, 20.5f * k, 12f * k);
                        p.AddBezier(20.5f * k, 12f * k, 20.5f * k, 17f * k, 17f * k, 20.5f * k, 12f * k, 22.5f * k);
                        p.AddBezier(12f * k, 22.5f * k, 7f * k, 20.5f * k, 3.5f * k, 17f * k, 3.5f * k, 12f * k);
                        p.AddLine(3.5f * k, 12f * k, 3.5f * k, 5f * k);
                        p.CloseFigure();
                        using (SolidBrush b = new SolidBrush(c)) g.FillPath(b, p);
                        using (Pen pen = new Pen(Color.FromArgb(0x1B, 0x1D, 0x22), Math.Max(1f, 1.4f * k))) g.DrawPath(pen, p);
                    }
                }
                IntPtr h = bmp.GetHicon();
                return Icon.FromHandle(h);
            }
        }

        // ---------- окно ----------
        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            Theme.DarkTitle(Handle);
        }

        protected override void SetVisibleCore(bool value)
        {
            if (!allowShow)
            {
                value = false;
                if (!IsHandleCreated) CreateHandle();
            }
            base.SetVisibleCore(value);
        }

        void ShowMain()
        {
            allowShow = true;
            ShowInTaskbar = true;
            Show();
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            Activate();
            BringToFront();
        }

        void HideToTray()
        {
            Hide();
            if (!hintShown)
            {
                Balloon(busy ? "Работа продолжается у часов — покажу уведомление, когда закончу."
                             : "Программа свернулась к часам. Обход продолжает работать. Выйти — правый клик по значку → «Выход».", ToolTipIcon.Info);
                hintShown = true;
            }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (!exiting && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                HideToTray();
                return;
            }
            base.OnFormClosing(e);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            try { timer.Stop(); } catch { }
            try { notify.Visible = false; notify.Dispose(); } catch { }
            base.OnFormClosed(e);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape && pgSettings.Visible) { ShowPage(pgMain); RefreshStatus(false); e.Handled = true; }
            else if (e.KeyCode == Keys.Escape && pgMore.Visible) { OpenSettings(); e.Handled = true; }
            else if (e.KeyCode == Keys.Escape && pgHistory.Visible) { ShowPage(pgMain); RefreshStatus(false); e.Handled = true; }
            base.OnKeyDown(e);
        }

        void ExitApp()
        {
            // на паузе и без сторожа вернуть обход будет некому — возвращаем сразу
            try
            {
                Settings s = Settings.Load();
                if (PauseLogic.Reason(s).Length > 0 && !(s.B("watchdog", false) && Sys.TaskExists(Paths.WatchdogTask)))
                    Sys.RunScript(Paths.TaskScript, "-Action resume -Out \"" + Path.Combine(Path.GetTempPath(), "zapret-resume.log") + "\"");
            }
            catch { }
            exiting = true;
            notify.Visible = false;
            Close();
        }

        void Balloon(string text, ToolTipIcon kind)
        {
            try { notify.ShowBalloonTip(4000, "Улучшенный запрет", text, kind); } catch { }
        }

        void ShowPage(Panel p)
        {
            foreach (Panel x in new Panel[] { pgMain, pgWelcome, pgProgress, pgDone, pgSettings, pgMore, pgHistory }) x.Visible = x == p;
        }

        void OpenSettings()
        {
            RefreshStatus(true);
            ShowPage(pgSettings);
            sBack.Focus();
        }

        void AddLog(string t)
        {
            txtLog.AppendText(t + "\r\n");
            if (wizard) pLog.AppendText(t + "\r\n");
        }

        void OpenJournal()
        {
            try { if (!File.Exists(Paths.LogFile)) File.WriteAllText(Paths.LogFile, ""); } catch { }
            Sys.OpenWith("notepad.exe", "\"" + Paths.LogFile + "\"");
        }

        void OpenSite()
        {
            Sys.Open(Settings.Load().B("checkYouTube", true) ? "https://www.youtube.com/" : "https://discord.com/app");
        }

        static void SetTile(Tile t, bool on, bool wizardTile)
        {
            t.On = on;
            t.Selected = wizardTile && on;
            t.AccessibleDescription = on ? "включено" : "выключено";
            if (wizardTile)
            {
                if (on) { t.Sub = "✓ выбрано"; t.SubColor = Theme.Accent; }
                else
                {
                    t.SubColor = Theme.Sub;
                    t.Sub = t.Text == "Telegram" ? "с прокси на этом ПК" : t.Text == "Игры" ? "все игровые порты" : "нажмите, чтобы выбрать";
                }
            }
        }

        // ---------- состояние ----------
        void SetBusy(bool b)
        {
            busy = b;
            foreach (Control c in new Control[] { swMain, tYt, tDc, tTg, tGames, btnCheck, btnRepick, btnSite, txtSite, lnkReport, lnkTg,
                                                  sWd, sTray, sUpd, sDns, sWdSub, sUpdSub, sUpdNotes, sWs, sOther, sStrat, sApply, sFull, sPing, sTgUpd, sReport, sAv, lblPing, mSave, sShare })
                c.Enabled = !b;
            foreach (ToolStripItem m in new ToolStripItem[] { tToggle, tPause, tCheck, tRepick }) m.Enabled = !b;
            if (b)
            {
                notify.Icon = icoBusy;
                swMain.OnColor = Theme.Amber;
            }
        }

        Dictionary<string, string> ParseSummary()
        {
            // «YouTube ✓  ·  Discord 2/3  ·  Telegram ✗»
            Dictionary<string, string> r = new Dictionary<string, string>();
            if (summary.Length == 0) return r;
            foreach (string part in summary.Split('·'))
            {
                string x = part.Trim();
                Match m = Regex.Match(x, "^(.+?)\\s+(✓|✗|\\d+/\\d+)$");
                if (m.Success) r[m.Groups[1].Value] = m.Groups[2].Value;
            }
            return r;
        }

        void GroupSub(Tile t, string group, Dictionary<string, string> sum, string fallback)
        {
            string v;
            if (sum.TryGetValue(group, out v))
            {
                if (v == "✓") { t.Sub = "● открывается"; t.SubColor = Theme.Accent; }
                else if (v == "✗") { t.Sub = "● не открывается"; t.SubColor = Theme.Red; }
                else { t.Sub = "● открывается " + v.Replace("/", " из "); t.SubColor = Theme.Amber; }
            }
            else { t.Sub = fallback; t.SubColor = Theme.Accent; }
        }

        void RefreshStatus(bool full)
        {
            Settings s = Settings.Load();
            ZapretState st = ZapretState.Get();
            bool running = st.Running;
            bool tgOn = s.TelegramOn;
            bool tgRunning = Sys.ProcessExists(Paths.TgProcName);
            string pauseReason = PauseLogic.Reason(s);
            bool paused = pauseReason.Length > 0 && s.B("wantedOn", false) && !running;
            DateTime? pausedUntil = s.Date("pausedUntil");

            if (!busy)
            {
                lblCap.Text = "Обход";
                lblCap.ForeColor = Theme.Sub;
                if (st.ServiceRunning)
                {
                    lblBig.Text = "Включён"; lblBig.ForeColor = Theme.Text;
                    tips.SetToolTip(lblSub, null);
                    lblSub.Text = "Стратегия " + Sys.StrategyShort(st.Installed.Length > 0 ? st.Installed : s.Strategy);
                }
                else if (st.ProcessRunning)
                {
                    lblBig.Text = "Вручную"; lblBig.ForeColor = Theme.Amber;
                    lblSub.Text = "Запущен из general*.bat";
                    tips.SetToolTip(lblSub, "Нажмите переключатель, чтобы выключить, затем включите снова — тогда обходом можно управлять отсюда.");
                }
                else if (s.B("driverStuck", false))
                {
                    lblBig.Text = "Нужна перезагрузка"; lblBig.ForeColor = Theme.Amber;
                    lblSub.Text = "Драйвер занят · после неё нажмите «Исправить обход»";
                    tips.SetToolTip(lblSub, "Автоподбор остановлен: при занятом драйвере ни одна стратегия не запустится.");
                }
                else if (paused)
                {
                    lblBig.Text = "На паузе"; lblBig.ForeColor = Theme.Amber;
                    tips.SetToolTip(lblSub, "Включить сейчас — переключателем или «Продолжить» в значке у часов");
                    lblSub.Text = pauseReason == "vpn" ? "Пока включён VPN" : pausedUntil.HasValue ? "До " + pausedUntil.Value.ToString("HH:mm") : "Вернётся сам";
                }
                else
                {
                    lblBig.Text = "Выключен"; lblBig.ForeColor = Theme.Text;
                    tips.SetToolTip(lblSub, null);
                    lblSub.Text = s.Strategy.Length > 0 ? "Включите переключателем" : "Включите — способ подберётся сам";
                }
                swMain.Checked = running;
                swMain.OnColor = st.ServiceRunning ? Theme.Accent : Theme.Amber;
                swMain.AccessibleDescription = running ? "включён" : "выключен";
                notify.Icon = running ? icoOn : paused ? icoBusy : icoOff;
                tToggle.Text = running ? "Выключить обход" : "Включить обход";
                tHead.Text = running ? "Обход работает" : paused ? "Обход на паузе" : "Обход выключен";
                tPause.Visible = running || paused;
                tPause.Text = !paused ? "Пауза на 30 минут"
                    : pauseReason == "timer" && pausedUntil.HasValue ? "Продолжить (пауза до " + pausedUntil.Value.ToString("HH:mm") + ")" : "Продолжить";

                if (lastRunningKnown && lastRunning && !running && s.B("wantedOn", false) && pauseReason.Length == 0)
                    Balloon("Обход остановился. Если включён сторож, он скоро поднимет его сам.", ToolTipIcon.Warning);
                lastRunning = running;
                lastRunningKnown = true;
                if (!running) summary = "";

                Dictionary<string, string> sum = ParseSummary();
                tYt.On = s.B("checkYouTube", true);
                tDc.On = s.B("checkDiscord", true);
                tTg.On = tgOn;
                tGames.On = s.B("games", false);
                if (tYt.On)
                {
                    GroupSub(tYt, "YouTube", sum, running ? "● следим" : "● выбрано");
                    // скорость с последней проверки (если она была сегодня и YouTube открывался)
                    string v;
                    DateTime? at = s.Date("ytSpeedAt");
                    int kbs = s.I("ytSpeed", -1);
                    if (running && kbs >= 0 && s.S("ytSpeedFor") == s.Strategy && at.HasValue && (DateTime.Now - at.Value).TotalHours < 12 && (!sum.TryGetValue("YouTube", out v) || v == "✓"))
                    {
                        if (kbs >= 700) { tYt.Sub = "● быстро"; tYt.SubColor = Theme.Accent; }
                        else if (kbs >= 250) { tYt.Sub = "● средне"; tYt.SubColor = Theme.Mix(Theme.Accent, Theme.Amber, 0.5f); }
                        else { tYt.Sub = "● открывается, но медленно"; tYt.SubColor = Theme.Amber; }
                    }
                }
                if (tDc.On) GroupSub(tDc, "Discord", sum, running ? "● следим" : "● выбрано");
                if (tTg.On)
                {
                    // приложение Telegram работает через прокси, поэтому сайты Telegram тут не показатель
                    if (s.B("tgProxy", false) && !tgRunning) { tTg.Sub = "● прокси не запущен"; tTg.SubColor = Theme.Red; }
                    else if (s.B("tgProxy", false)) { tTg.Sub = "● прокси работает"; tTg.SubColor = Theme.Accent; }
                    else GroupSub(tTg, "Telegram", sum, "● включено");
                }
                if (tGames.On) GamesSub(s, sum);
                foreach (Tile t in new Tile[] { tYt, tDc, tTg, tGames })
                    if (!t.On) { t.Sub = "выключено · нажмите"; t.SubColor = Theme.Sub; }

                string tray = "";
                List<string> gameNames = Paths.GameNames();
                foreach (KeyValuePair<string, string> kv in sum) if (!gameNames.Contains(kv.Key)) tray += (tray.Length > 0 ? " · " : "") + kv.Key + " " + (kv.Value == "✓" || kv.Value == "✗" ? kv.Value : kv.Value);
                tSub.Text = tray.Length > 0 ? tray : (running ? "Стратегия " + Sys.StrategyShort(st.Installed.Length > 0 ? st.Installed : s.Strategy) : "Нажмите «Включить обход»");
                string tip = "Улучшенный запрет: " + (running ? "работает" : paused ? "на паузе" : "выключен");
                notify.Text = tip.Length > 63 ? tip.Substring(0, 63) : tip;

                bool tgProxy = s.B("tgProxy", false);
                showTgLink = tgOn && (!tgProxy || !s.B("tgLinked", false) || !tgRunning);
                lnkTg.Text = !tgProxy ? "Включить прокси" : !tgRunning ? "Запустить прокси" : "Подключить Telegram";
                UpdateCheckedLabel();
                PlacePing();
            }

            if (full)
            {
                zapretVersion = Sys.ZapretVersion();
                strategies = Sys.Strategies();
                pickedStrategy = s.Strategy.Length > 0 ? s.Strategy : (strategies.Count > 0 ? strategies[0] : "");
                sStrat.Text = pickedStrategy.Length > 0 ? Sys.StrategyShort(pickedStrategy) + (pickedStrategy == s.Strategy ? " (сейчас)" : "") : "(нет стратегий)";
                wdMinutes = Math.Max(5, Math.Min(240, s.I("watchdogMinutes", 10)));
                sWd.Checked = s.B("watchdog", false) && Sys.TaskExists(Paths.WatchdogTask);
                sWdSub.Text = "проверка каждые " + wdMinutes + " мин, после сна и смены сети";
                sWdSub.LinkArea = new LinkArea(9, ("каждые " + wdMinutes + " мин").Length);
                sTray.Checked = Sys.TaskExists(Paths.TrayTask);
                sUpd.Checked = s.B("autoUpdate", false) && Sys.TaskExists(Paths.UpdateTask);
                sDns.Checked = s.B("dnsSecure", false);
                string latest = s.S("latestKnown");
                string appLatest = s.S("appLatestKnown");
                bool appNew = appLatest.Length > 0 && Sys.CompareVersion(appLatest, Program.Version) > 0;
                bool zapNew = latest.Length > 0 && Sys.CompareVersion(latest, zapretVersion) > 0;
                string upd = appNew && zapNew ? "Обновить программу и Zapret"
                    : appNew ? "Программа " + Program.Version + " → " + appLatest
                    : zapNew ? "Zapret " + zapretVersion + " → " + latest : "Проверить сейчас";
                sUpdSub.Text = upd;
                sUpdSub.LinkArea = new LinkArea(0, upd.Length);
                sUpdNotes.Visible = s.S("appReleaseNotes").Length > 0 || s.S("zapretReleaseNotes").Length > 0;
                tips.SetToolTip(sUpdSub, "Программа " + Program.Version + " · Zapret " + zapretVersion + ". Нажмите, чтобы проверить и установить обновления.");
                string ws = s.S("youtubeWs");
                sWs.Text = ws == "ws-fake" ? "YouTube WS: усиленный" : ws == "disabled" ? "YouTube WS: выключен" : "YouTube WS: авто";
                sOther.Visible = s.S("otherInstalls").Length > 0;
                sVer.Text = "Запрет " + zapretVersion;
                tips.SetToolTip(sVer, "Сборка zapret-discord-youtube " + zapretVersion + " (Flowseal) · программа «Улучшенный запрет» " + Program.Version);
                tOpenSite.Text = s.B("checkYouTube", true) ? "Открыть YouTube" : "Открыть Discord";
                ServiceCfg.Load();
                lnkReport.Text = sReport.Text = ReportText();
                tips.SetToolTip(sReport, ServiceCfg.Url.Length > 0 ? "Отправит " + ServiceCfg.To + " журнал, итог подбора и сведения о Windows. Паролей и имён ваших сетей в нём нет."
                                                                   : "Файл на рабочий стол: журнал, итог подбора, сведения о Windows. Паролей в нём нет.");
                UpdateCheckedLabel();
            }
        }

        bool showTgLink;

        // нижняя строка: ссылки слева, «Проверено N мин назад» справа (прячется, если не помещается)
        void PlaceFooter()
        {
            int gap = S(16);
            lnkHistory.Left = lnkJournal.Left + lnkJournal.PreferredWidth + gap;
            lnkReport.Left = lnkHistory.Left + lnkHistory.PreferredWidth + gap;
            lnkTg.Left = lnkReport.Left + lnkReport.PreferredWidth + gap;
            lnkTg.Visible = showTgLink;
            int used = showTgLink ? lnkTg.Left + lnkTg.PreferredWidth : lnkReport.Left + lnkReport.PreferredWidth;
            int need = TextRenderer.MeasureText(lblChecked.Text, lblChecked.Font).Width;
            lblChecked.Visible = used + gap + need <= S(460);
        }

        void UpdateCheckedLabel()
        {
            if (summary.Length > 0)
            {
                int m = (int)(DateTime.Now - summaryTime).TotalMinutes;
                lblChecked.Text = m < 1 ? "Проверено только что" : "Проверено " + m + " мин назад";
            }
            else lblChecked.Text = "Запрет " + zapretVersion;
            PlaceFooter();
        }

        void PlacePing()
        {
            lblPing.Text = pingText.Length > 0 ? " · " + pingText : "";
            lblPing.ForeColor = pingColor;
            lblPing.Left = lblSub.Right;
            lblPing.Visible = pingText.Length > 0 && lblSub.Right + lblPing.Width < swMain.Left - S(8);
        }

        // ---------- фоновые действия (improved\task.ps1) ----------
        void StartTask(string action, string arg, string title) { StartTask(action, arg, title, false); }

        void StartTask(string action, string arg, string title, bool fromSettings)
        {
            if (busy) return;
            try
            {
                outFile = Path.Combine(Path.GetTempPath(), "zapret-task-" + Guid.NewGuid().ToString("N") + ".log");
                File.WriteAllText(outFile, "");
            }
            catch (Exception ex) { AddLog("Не удалось начать: " + ex.Message); return; }
            outPos = 0;
            partial = "";
            decoder = new UTF8Encoding(false).GetDecoder();
            taskTitle = title;
            taskAction = action;
            taskFromSettings = fromSettings;
            taskOkBalloon = null;
            taskAuto = false;
            quietFinish = false;
            result = ""; failedSites = ""; why = ""; dnsHint = ""; verdict = "";
            preflight.Clear();
            if (action == "check" || action == "on" || action == "apply" || action == "sharecode" || action == "autopick" || action == "firstrun" || action == "importcfg") summary = "";
            if (!fromSettings && !wizard && !pgMain.Visible) ShowPage(pgMain);
            if (txtLog.TextLength > 0) txtLog.AppendText("\r\n");
            txtLog.AppendText("— " + title + " (" + DateTime.Now.ToString("HH:mm") + ") —\r\n");
            if (!wizard)
            {
                lblCap.Text = "● " + title + "…";
                lblCap.ForeColor = Theme.Amber;
            }
            string a = "-Action " + action + " -Out \"" + outFile + "\"";
            if (!string.IsNullOrEmpty(arg)) a += " -Arg \"" + arg.Replace("\"", "") + "\"";
            SetBusy(true);
            try { taskProc = Sys.RunScript(Paths.TaskScript, a); }
            catch (Exception ex) { AddLog("Не удалось запустить: " + ex.Message); FinishTask(false); }
        }

        void ReadServiceLine(string line)
        {
            string body = line.Substring(2);
            int sp = body.IndexOf(' ');
            string key = body, val = "";
            if (sp > 0) { key = body.Substring(0, sp); val = body.Substring(sp + 1).Trim(); }
            switch (key)
            {
                case "PROGRESS":
                    string[] n = val.Split(new char[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                    if (n.Length >= 2)
                    {
                        int a = 0, b = 1;
                        int.TryParse(n[0], out a); int.TryParse(n[1], out b);
                        if (b < 1) b = 1;
                        pBar.Value = Math.Min(100, 100 * a / b);
                        if (a >= b) { pCount.Text = "Проверено " + b + " из " + b; pHint.Text = "включаю…"; }
                        else { pCount.Text = "Проверено " + a + " из " + b; pHint.Text = "обычно хватает нескольких"; }
                        if (!wizard) lblCap.Text = "● Подбираю: " + a + " из " + b;
                    }
                    break;
                case "RESULT": result = val; break;
                case "FAILED": failedSites = val; break;
                case "SUMMARY": summary = val; summaryTime = DateTime.Now; break;
                case "PREFLIGHT": preflight.Add(val); break;
                case "DNSHINT": dnsHint = val; break;
                case "VERDICT": verdict = val; break;
                case "WHY": why = Regex.Replace(val, "\\s*\\(.*$", ""); break;   // в окне — только понятная часть
            }
        }

        // строки автоподбора «[ 3/20] general (ALT12)      3 из 8   (YouTube 2/3, Discord 1/3)»
        void ParsePickLine(string line)
        {
            Match m = Regex.Match(line.Trim(), "^\\[[^\\]]+\\]\\s+(.+?[^\\d\\s])\\s*(не запустилась.*|\\d+ из \\d+.*)$");
            if (!m.Success) return;
            string name = Sys.StrategyShort(m.Groups[1].Value.Trim());
            string res = m.Groups[2].Value.Trim();
            Match d = Regex.Match(res, "\\((.+)\\)\\s*$");
            if (res.StartsWith("не запустилась")) res = "не запустилась";
            else if (d.Success) res = d.Groups[1].Value.Replace(", ", " · ");
            pickRows.Add(new string[] { name, res });
            while (pickRows.Count > 3) pickRows.RemoveAt(0);
            for (int i = 0; i < 3; i++)
            {
                pNames[i].Text = i < pickRows.Count ? pickRows[i][0] : "";
                pDetails[i].Text = i < pickRows.Count ? pickRows[i][1] : "";
                pDetails[i].ForeColor = i < pickRows.Count && pickRows[i][1] == "не запустилась" ? Theme.Sub : Theme.Text;
            }
        }

        // null — ещё идёт; true/false — закончилось (##DONE ok|fail)
        bool? ReadTaskOutput()
        {
            if (outFile == null || !File.Exists(outFile)) return null;
            bool? done = null;
            try
            {
                using (FileStream fs = new FileStream(outFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    if (fs.Length <= outPos) return null;
                    fs.Seek(outPos, SeekOrigin.Begin);
                    byte[] buf = new byte[fs.Length - outPos];
                    int n = fs.Read(buf, 0, buf.Length);
                    outPos += n;
                    char[] chars = new char[n + 4];
                    int cn = decoder.GetChars(buf, 0, n, chars, 0);
                    string text = (partial + new string(chars, 0, cn)).Replace("\uFEFF", "");
                    string[] parts = text.Replace("\r\n", "\n").Split('\n');
                    partial = parts[parts.Length - 1];
                    for (int i = 0; i < parts.Length - 1; i++)
                    {
                        string line = parts[i].TrimEnd('\r');
                        if (line.StartsWith("##DONE")) done = line.Contains("ok");
                        else if (line.StartsWith("##")) ReadServiceLine(line);
                        else
                        {
                            AddLog(line);
                            if (wizard) ParsePickLine(line);
                        }
                    }
                }
            }
            catch { }
            return done;
        }

        void FinishTask(bool ok)
        {
            SetBusy(false);
            try { if (outFile != null) File.Delete(outFile); } catch { }
            outFile = null;
            taskProc = null;
            lastRunningKnown = false;
            RefreshStatus(true);
            if (wizard)
            {
                ShowResult(ok);
                if (!Visible)
                {
                    if (result == "ok" || result == "partial") Balloon("Готово! Обход работает.", ToolTipIcon.Info);
                    else Balloon("Настройка не закончена — откройте окно программы.", ToolTipIcon.Warning);
                }
                return;
            }
            if ((taskAction == "autopick" || taskAction == "on" || taskAction == "apply" || taskAction == "sharecode" || taskAction == "importcfg" || taskAction == "repair") && result.Length > 0 && result != "ok" && result != "partial")
                ShowResult(ok);   // не получилось — понятный экран, как в мастере
            else if (taskFromSettings && !ok && !taskAuto) ShowPage(pgMain);   // ошибка переключателя — видна в журнале на главном экране
            else if (taskAction == "check" && verdict.Length > 0) ShowVerdict();
            else if ((taskAction == "site" || taskAction == "sharecode" || taskAction == "importcfg") && dnsHint.Length > 0 && Visible) OfferDns();
            // файл с первого экрана не подошёл — возвращаемся на первый экран
            if (taskAction == "importcfg" && !ok && !Settings.Load().B("firstSetupDone", false)) ShowPage(pgWelcome);
            if (taskAction == "exportcfg" && Visible)
            {
                if (ok) MessageBox.Show(this, "Настройки сохранены в файл:\n" + exportPath + "\n\nПеренесите его на новый компьютер (флешкой, в мессенджере), установите там программу и нажмите «Перенести с другого компьютера» на первом экране или «загрузить из файла» в «Ещё настройках».", "Перенос настроек", MessageBoxButtons.OK, MessageBoxIcon.Information);
                else MessageBox.Show(this, "Не получилось сохранить файл — подробности в журнале на главном экране.", "Перенос настроек", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            if (taskAction == "lists")
            {
                if (ok && pgMore.Visible) LoadLists();
                mHint.Text = ok ? "Сохранено ✓" : "Не получилось — подробности в журнале на главном экране";
                mHint.ForeColor = ok ? Theme.Accent : Theme.Red;
            }
            if (!Visible && !quietFinish)
            {
                if (ok && taskOkBalloon != null) Balloon(taskOkBalloon, ToolTipIcon.Info);
                else if (ok) Balloon("Готово: " + taskTitle, ToolTipIcon.Info);
                else Balloon("Не получилось: " + taskTitle + ". Подробности — в окне.", ToolTipIcon.Warning);
            }
        }

        // ---------- мастер и подбор ----------
        string WizardArg(bool force)
        {
            List<string> w = new List<string>();
            if (wYt.On) w.Add("youtube");
            if (wDc.On) w.Add("discord");
            if (wTg.On) w.Add("telegram");
            if (wGames.On) w.Add("games");
            if (wWd.Checked) w.Add("watchdog");
            if (wUpd.Checked) w.Add("update");
            if (wTray.Checked) w.Add("tray");
            if (wAv.Checked) w.Add("defender");
            if (force) w.Add("force");
            return string.Join(",", w.ToArray());
        }

        void ResetProgress(string title)
        {
            pLog.Text = "";
            pBar.Value = 0;
            pickRows.Clear();
            for (int i = 0; i < 3; i++) { pNames[i].Text = ""; pDetails[i].Text = ""; }
            pTitle.Text = title;
            pCount.Text = "Начинаю…";
            pHint.Text = "";
        }

        void StartWizard(bool force)
        {
            if (!wYt.On && !wDc.On) { SetTile(wYt, true, true); SetTile(wDc, true, true); }
            wizard = true;
            ResetProgress("Ищу рабочий способ");
            pCount.Text = "Проверяю компьютер…";
            ShowPage(pgProgress);
            StartTask("firstrun", WizardArg(force), "Первая настройка");
        }

        void StartRepick(string mode)
        {
            if (busy) return;
            wizard = true;
            ResetProgress(mode == "fast" ? "Ищу рабочий способ" : "Проверяю все стратегии");
            ShowPage(pgProgress);
            StartTask("autopick", mode, "Подбираю стратегию");
        }

        void Retry()
        {
            if (Settings.Load().Strategy.Length > 0) StartRepick("fast"); else StartWizard(false);
        }

        void GoMain()
        {
            wizard = false;
            ShowPage(pgMain);
            RefreshStatus(true);
        }

        void SetDone(string kind, string title, string big, string text, string b1, Action a1, string b2, Action a2, string extraText, string extraBtn, Action extraAct)
        {
            int width = S(432);
            dIcon.Kind = kind; dIcon.Invalidate();
            int y = S(36) + S(64) + S(14);
            dTitle.Text = title;
            dTitle.Height = TextRenderer.MeasureText(title, dTitle.Font, new Size(width, 0), TextFormatFlags.WordBreak).Height + S(2);
            dTitle.Top = y; y += dTitle.Height + S(8);
            bool hasBig = !string.IsNullOrEmpty(big);
            dBig.Visible = hasBig;
            if (hasBig) { dBig.Text = big; dBig.Top = y; y += dBig.Height + S(8); }
            dText.Text = text;
            dText.Height = TextRenderer.MeasureText(text, dText.Font, new Size(width, 0), TextFormatFlags.WordBreak).Height + S(4);
            dText.Top = y; y += dText.Height + S(18);
            bool hasExtra = !string.IsNullOrEmpty(extraText);
            dExtra.Visible = hasExtra;
            if (hasExtra) { dExtraText.Text = extraText; dExtraBtn.Text = extraBtn; dActExtra = extraAct; dExtra.Top = y; }
            dBtn1.Text = b1; dAct1 = a1;
            bool hasB2 = !string.IsNullOrEmpty(b2);
            dBtn2.Visible = hasB2;
            dBtn2.Text = b2 ?? ""; dAct2 = a2;
            dBtn1.Top = hasB2 ? S(480) : S(532);
            ShowPage(pgDone);
            dBtn1.Focus();
        }

        // провайдер подменяет адреса сайтов — это лечит не обход, а защищённый DNS
        const string DnsText = "Провайдер подменяет адреса сайтов";

        void EnableDns()
        {
            GoMain();
            StartTask("dns", "1", "Включаю защищённый DNS");
        }

        void OfferDns()
        {
            DialogResult r = MessageBox.Show(this,
                DnsText + " (" + dnsHint + "). Обход тут не поможет, поможет защищённый DNS: Cloudflare и Google, в Windows 11 — с шифрованием.\n\n" +
                "Включить его? Выключить можно в настройках, тогда вернутся прежние.",
                "Улучшенный запрет", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (r == DialogResult.Yes) EnableDns();
        }

        void ShowResult(bool ok)
        {
            wizard = false;
            Settings s = Settings.Load();
            string r = result;
            if (r.Length == 0)
            {
                if (ok && ZapretState.Get().ServiceRunning) r = "ok"; else if (ok) r = "unknown"; else r = "error";
            }
            string open = s.B("checkYouTube", true) ? "Открыть YouTube" : "Открыть Discord";
            Action report = delegate { GoMain(); OpenReport(); };
            bool why2 = why.Length > 0 && !Regex.IsMatch(why, "антивирус|не найден файл", RegexOptions.IgnoreCase);
            switch (r)
            {
                case "ok":
                    if (dnsHint.Length > 0)
                        SetDone("ok", "Готово! Обход работает", summary,
                            "Обход включается сам при запуске компьютера. Окно можно закрыть: зелёный щит у часов значит, что всё работает.",
                            open, OpenSite, "Закрыть", GoMain, DnsText, "Включить DNS", EnableDns);
                    else if (!s.TelegramOn)
                        SetDone("ok", "Готово! Обход работает", summary,
                            "Обход включается сам при запуске компьютера. Окно можно закрыть: зелёный щит у часов значит, что всё работает.",
                            open, OpenSite, "Закрыть", GoMain, "Telegram тоже тормозит?", "Включить для Telegram",
                            delegate { GoMain(); StartTask("tgall", "1", "Включаю Telegram"); });
                    else
                        SetDone("ok", "Готово! Обход работает", summary,
                            "Обход включается сам при запуске компьютера. Окно можно закрыть: зелёный щит у часов значит, что всё работает.",
                            open, OpenSite, "Закрыть", GoMain, null, null, null);
                    break;
                case "partial":
                    if (dnsHint.Length > 0)
                        SetDone("warn", "Обход работает, но не всё", summary,
                            "Не открылось: " + failedSites + ".\n\nПохоже, провайдер подменяет адреса сайтов (" + dnsHint + "): это лечит не подбор, а защищённый DNS.",
                            "Включить защищённый DNS", EnableDns, "Закрыть", GoMain, null, null, null);
                    else
                        SetDone("warn", "Обход работает, но не всё", summary,
                            "Не открылось: " + failedSites + ".\n\nЕсли это важно, попробуйте полный подбор: он проверит все стратегии (около 5 минут).",
                            "Полный подбор", delegate { StartRepick("full"); }, "Закрыть", GoMain, null, null, null);
                    break;
                case "nointernet":
                    SetDone("bad", "Нет интернета", null, "Не открываются даже обычные сайты. Проверьте Wi-Fi или кабель и нажмите «Проверить снова».",
                        "Проверить снова", Retry, "Закрыть", GoMain, null, null, null);
                    break;
                case "conflict":
                    List<string> list = new List<string>();
                    foreach (string p in preflight)
                        list.Add(Regex.Replace(Regex.Replace(p, "^conflict ", "другой обходчик: "), "^vpn ", "VPN: "));
                    SetDone("warn", "Мешает другая программа", null,
                        "Сейчас работает:\n" + string.Join("\n", list.ToArray()) + "\n\nВыключите её, иначе программа подберёт неверный способ. Потом нажмите «Проверить снова».",
                        "Проверить снова", delegate { StartWizard(false); }, "Продолжить всё равно", delegate { StartWizard(true); }, null, null, null);
                    break;
                case "driver":
                    SetDone("warn", "Нужна перезагрузка Windows", null,
                        "Драйвер WinDivert занят после прежнего запуска. Перебирать стратегии бесполезно: ни одна не запустится.\n\nПерезагрузите компьютер, затем нажмите «Исправить обход» — программа вернёт прежнюю рабочую стратегию.",
                        "Исправить обход", delegate { GoMain(); StartTask("repair", "", "Исправляю обход"); }, "Закрыть", GoMain, null, null, null);
                    break;
                case "nofiles":
                case "nostart":
                    if (why2)
                        SetDone("bad", "Сетевой фильтр не запускается", null,
                            "Причина: " + why + ".\n\nПерезагрузите компьютер и попробуйте ещё раз. Если не поможет, нажмите «Собрать отчёт» и отправьте файл тому, кто дал вам программу.",
                            "Попробовать ещё раз", Retry, ReportText(), report, null, null, null);
                    else
                        SetDone("bad", "Антивирус мешает обходу", null,
                            "Антивирус удалил или заблокировал сетевой фильтр (winws/winws2, WinDivert). Это ложная тревога: такие программы всегда так выглядят для антивируса.\n\nНажмите «Вернуть файлы»: программа добавит свою папку в исключения Защитника Windows, скачает удалённые файлы с GitHub с проверкой и снова включит обход. Если у вас другой антивирус, она подскажет, где добавить исключение.",
                            "Вернуть файлы", delegate { GoMain(); StartTask("antivirus", "", "Возвращаю файлы обхода"); }, "Открыть папку", delegate { Sys.OpenWith("explorer.exe", "\"" + Paths.Root + "\""); }, null, null, null);
                    break;
                case "unsupported":
                    SetDone("bad", "Этот компьютер не подходит", null, why + "\n\nДля обхода на таком компьютере нужен VPN.", "Понятно", GoMain, null, null, null, null, null);
                    break;
                case "nobypass":
                    SetDone("ok", "Сейчас всё открывается и без обхода", null,
                        "Похоже, у вашего провайдера сейчас нет блокировок. Когда что-то перестанет открываться, включите обход — программа сама подберёт способ.",
                        "Понятно", GoMain, null, null, null, null, null);
                    break;
                case "nothing":
                    SetDone("bad", "Не нашлось рабочего способа", null,
                        "Ни одна стратегия не помогла у вашего провайдера. Попробуйте позже или после обновления программы.\n\nОтчёт о проверке можно скопировать и отправить тому, кто дал вам программу.",
                        "Попробовать ещё раз", delegate { StartRepick("full"); }, "Скопировать отчёт", delegate
                        {
                            try { Clipboard.SetText(File.ReadAllText(Paths.LastPickFile, Encoding.UTF8)); Balloon("Отчёт скопирован.", ToolTipIcon.Info); } catch { }
                        }, null, null, null);
                    break;
                case "servicefail":
                    string t = "Чаще всего помогает перезагрузка компьютера. После неё откройте программу снова.";
                    if (why.Length > 0) t = "Причина: " + why + ".\n\n" + t + " Если не поможет, нажмите «Собрать отчёт» и отправьте файл тому, кто дал вам программу.";
                    SetDone("bad", "Не получилось включить обход", null, t, "Попробовать ещё раз", delegate { StartRepick("fast"); }, ReportText(), report, null, null, null);
                    break;
                case "busy":
                    SetDone("warn", "Подбор уже идёт", null, "Сейчас стратегию уже подбирает сторож. Подождите пару минут и откройте окно снова.", "Понятно", GoMain, null, null, null, null, null);
                    break;
                default:
                    SetDone("bad", "Что-то пошло не так", null, "Подробности — в журнале на главном экране. Можно попробовать ещё раз.",
                        "Попробовать ещё раз", Retry, "Закрыть", GoMain, null, null, null);
                    break;
            }
        }

        // ---------- обработчики ----------
        void OnMainSwitch()
        {
            if (busy) return;
            ZapretState st = ZapretState.Get();
            if (st.Running) StartTask("off", "", "Выключаю обход");
            else if (Settings.Load().Strategy.Length == 0) StartRepick("fast");
            else StartTask("on", "", "Включаю обход");
        }

        void OnTrayToggle()
        {
            if (busy) return;
            if (ZapretState.Get().Running) StartTask("off", "", "Выключаю обход");
            else if (Settings.Load().Strategy.Length > 0) StartTask("on", "", "Включаю обход");
            else { ShowMain(); StartRepick("fast"); }
        }

        void OnTrayPause()
        {
            if (busy) return;
            Settings s = Settings.Load();
            if (!s.B("wantedOn", false)) { OnTrayToggle(); return; }
            if (PauseLogic.Reason(s).Length > 0 && !ZapretState.Get().Running)
            {
                StartTask("resume", "", "Снимаю паузу", true);
                taskOkBalloon = "Обход снова работает.";
            }
            else if (ZapretState.Get().Running)
            {
                StartTask("pause", "30", "Пауза на 30 минут", true);
                taskOkBalloon = "Обход на паузе на 30 минут, потом включится сам. Вернуть раньше — «Продолжить» в этом меню.";
            }
        }

        void OnGroupTile(Tile t)
        {
            bool yt = tYt.On, dc = tDc.On;
            if (t == tYt) yt = !yt; else dc = !dc;
            if (!yt && !dc)
            {
                AddLog("Нужно оставить хотя бы YouTube или Discord: по ним программа понимает, работает ли обход.");
                return;
            }
            List<string> g = new List<string>();
            if (yt) g.Add("youtube");
            if (dc) g.Add("discord");
            t.On = !t.On;
            StartTask("checkgroups", string.Join(",", g.ToArray()), "Сохраняю");
        }

        void OnTelegramTile()
        {
            bool on = !tTg.On;
            if (!on && Settings.Load().B("tgLinked", false))
            {
                DialogResult r = MessageBox.Show(this,
                    "Выключить Telegram?\n\nПрокси прописан в самом Telegram: после выключения откройте в Telegram Настройки → Продвинутые → Тип соединения и выберите «Без прокси», иначе он не подключится.",
                    "Telegram", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                if (r != DialogResult.Yes) return;
            }
            StartTask("tgall", on ? "1" : "0", on ? "Включаю Telegram" : "Выключаю Telegram");
        }

        void AddSite()
        {
            string t = txtSite.Text.Trim();
            if (t.Length == 0 || busy) return;
            txtSite.Text = "";
            StartTask("site", t, "Проверяю сайт " + t);
        }

        void PickStrategy()
        {
            ContextMenuStrip m = Menus.New();
            string cur = Settings.Load().Strategy;
            foreach (string f in strategies)
            {
                string ff = f;
                ToolStripMenuItem i = Menus.Item(m, Sys.StrategyShort(f) + (f == cur ? "  (сейчас)" : ""), delegate
                {
                    pickedStrategy = ff;
                    sStrat.Text = Sys.StrategyShort(ff) + (ff == cur ? " (сейчас)" : "");
                });
                i.Checked = f == pickedStrategy;
            }
            m.ShowImageMargin = true;
            m.MaximumSize = new Size(S(360), S(420));
            m.Closed += delegate { BeginInvoke((MethodInvoker)delegate { m.Dispose(); }); };
            m.Show(sStrat, new Point(0, sStrat.Height));
        }

        void PickWatchdogInterval()
        {
            ContextMenuStrip m = Menus.New();
            foreach (int v in new int[] { 5, 10, 15, 30, 60, 120, 240 })
            {
                int vv = v;
                ToolStripMenuItem i = Menus.Item(m, "каждые " + v + " мин", delegate
                {
                    wdMinutes = vv;
                    if (sWd.Checked) StartTask("watchdog", vv.ToString(), "Меняю интервал сторожа", true);
                    else { sWd.Checked = true; StartTask("watchdog", vv.ToString(), "Включаю сторожа", true); }
                });
                i.Checked = v == wdMinutes;
            }
            m.ShowImageMargin = true;
            m.Closed += delegate { BeginInvoke((MethodInvoker)delegate { m.Dispose(); }); };
            m.Show(sWdSub, new Point(0, sWdSub.Height));
        }

        // ---------- таймер ----------
        void OnTick(object sender, EventArgs e)
        {
            if (showEvt.WaitOne(0)) ShowMain();
            if (busy)
            {
                bool? done = ReadTaskOutput();
                if (done.HasValue) { FinishTask(done.Value); return; }
                bool exited = true;
                try { exited = taskProc == null || taskProc.HasExited; } catch { }
                if (exited)
                {
                    Thread.Sleep(200);
                    done = ReadTaskOutput();
                    if (!done.HasValue) { AddLog("Фоновая операция завершилась без ответа."); done = false; }
                    FinishTask(done.Value);
                }
                return;
            }
            tick++;
            if (tick % 6 == 0 && pgMain.Visible && Visible) RefreshStatus(false);
            else if (tick % 20 == 0) RefreshStatus(false);   // свёрнуто к часам — реже
            if (tick % 10 == 3) { AutoTick(); if (busy) return; }

            if (updCheckProc != null)
            {
                bool ex = false;
                int code = 0;
                try { ex = updCheckProc.HasExited; if (ex) code = updCheckProc.ExitCode; } catch { ex = true; }
                if (ex)
                {
                    updCheckProc = null;
                    RefreshStatus(true);
                    if (code == 10)
                    {
                        Settings sx = Settings.Load();
                        AddLog("Вышла новая версия запрета: " + sx.S("latestKnown") + ". Обновить — в настройках.");
                        if (!sx.B("autoUpdate", false)) Balloon("Вышла новая версия запрета: " + sx.S("latestKnown"), ToolTipIcon.Info);
                    }
                }
            }

            if (appCheckProc != null)
            {
                bool ex = false;
                int code = 0;
                try { ex = appCheckProc.HasExited; if (ex) code = appCheckProc.ExitCode; } catch { ex = true; }
                if (ex)
                {
                    appCheckProc = null;
                    RefreshStatus(true);
                    if (code == 10)
                    {
                        Settings sx = Settings.Load();
                        bool auto = sx.B("autoUpdate", false);
                        AddLog("Вышла новая версия программы: " + sx.S("appLatestKnown") + (auto ? ". Поставлю её сам ночью или нажмите «Обновить» в настройках." : ". Обновить — в настройках."));
                        if (!auto) Balloon("Вышла новая версия программы: " + sx.S("appLatestKnown"), ToolTipIcon.Info);
                    }
                }
            }

            if (pingTask != null && pingTask.IsCompleted) FinishPing();
            if (tick % 10 == 1 && pingTask == null && Visible && WindowState != FormWindowState.Minimized && pgMain.Visible)
            {
                try
                {
                    pinger = new Ping();
                    pingTask = pinger.SendPingAsync(Paths.LivePingHost, 2000);
                }
                catch { pingTask = null; }
            }

            if (tick % 10 == 5) CheckExeUpdated();
        }

        void FinishPing()
        {
            string txt = "нет ответа";
            Color col = Theme.Red;
            try
            {
                if (pingTask.Status == TaskStatus.RanToCompletion && pingTask.Result.Status == IPStatus.Success)
                {
                    long ms = pingTask.Result.RoundtripTime;
                    txt = "пинг " + ms + " мс";
                    col = ms <= 50 ? Theme.Accent : ms <= 100 ? Theme.Mix(Theme.Accent, Theme.Amber, 0.4f) : ms <= 200 ? Theme.Amber : Theme.Red;
                }
                else txt = "пинг: нет ответа";
            }
            catch { }
            try { pinger.Dispose(); } catch { }
            pinger = null;
            pingTask = null;
            pingText = txt;
            pingColor = col;
            PlacePing();
        }

        // Программу переустановили поверх (новый .exe) — перезапускаемся сами
        void CheckExeUpdated()
        {
            try
            {
                DateTime now = File.GetLastWriteTimeUtc(Application.ExecutablePath);
                if (now == exeStamp || exeStamp == DateTime.MinValue) return;
                if (busy) return;   // идёт действие (например, само обновление) — перезапустимся, когда оно закончится
                Thread.Sleep(1500);
                Log.Write("Программа обновилась — перезапускаю окно");
                exiting = true;
                notify.Visible = false;
                Program.ReleaseInstance();
                ProcessStartInfo psi = new ProcessStartInfo(Application.ExecutablePath, Visible ? "" : "/tray");
                psi.UseShellExecute = false;
                psi.WorkingDirectory = Paths.Root;
                Process.Start(psi);
                Close();
            }
            catch { }
        }
    }

    // Неделя по часам: строка — день (сегодня сверху), клетка — час
    class HistoryChart : Control
    {
        Dictionary<DateTime, string[]> days = new Dictionary<DateTime, string[]>();

        public HistoryChart()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Panel;
        }

        // Итог часа: были сбои и час ими кончился (или их больше) — fail; сбои, но починили — fixed
        static Dictionary<DateTime, string[]> ByHour(List<KeyValuePair<DateTime, string>> data)
        {
            Dictionary<DateTime, List<string>> raw = new Dictionary<DateTime, List<string>>();
            foreach (KeyValuePair<DateTime, string> kv in data)
            {
                DateTime h = new DateTime(kv.Key.Year, kv.Key.Month, kv.Key.Day, kv.Key.Hour, 0, 0);
                if (!raw.ContainsKey(h)) raw[h] = new List<string>();
                raw[h].Add(kv.Value);
            }
            Dictionary<DateTime, string[]> r = new Dictionary<DateTime, string[]>();
            foreach (KeyValuePair<DateTime, List<string>> kv in raw)
            {
                List<string> l = kv.Value;
                int bad = 0, good = 0;
                foreach (string x in l) { if (x == "fail" || x == "down") bad++; if (x == "ok") good++; }
                string last = l[l.Count - 1];
                string st;
                if (bad > 0) st = (last == "fail" || last == "down" || bad > good) ? "fail" : "fixed";
                else if (good > 0) st = "ok";
                else if (l.Contains("offline")) st = "offline";
                else if (l.Contains("pause")) st = "pause";
                else st = "off";
                DateTime d = kv.Key.Date;
                if (!r.ContainsKey(d)) r[d] = new string[24];
                r[d][kv.Key.Hour] = st;
            }
            return r;
        }

        public void SetData(List<KeyValuePair<DateTime, string>> data)
        {
            days = ByHour(data);
            Invalidate();
        }

        static Color ColorOf(string st)
        {
            switch (st)
            {
                case "ok": return Theme.Accent;
                case "fixed": return Theme.Amber;
                case "fail": return Theme.Red;
                case "offline": return Theme.Muted;
                case "pause": case "off": return Theme.SwitchOff;
                default: return Theme.Sep;
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            int labelW = Theme.S(74), top = Theme.S(22), rowH = Theme.S(28), cellH = Theme.S(18), gap = Theme.S(2);
            float cellW = (Width - labelW) / 24f;
            using (Font small = Theme.F(11))
            using (Font f = Theme.F(12))
            using (SolidBrush sub = new SolidBrush(Theme.Sub))
            using (SolidBrush text = new SolidBrush(Theme.Text))
            {
                foreach (int h in new int[] { 0, 6, 12, 18 })
                    g.DrawString(h.ToString("00") + ":00", small, sub, labelW + h * cellW - Theme.S(2), 0);
                string[] wd = { "Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб" };
                for (int i = 0; i < 7; i++)
                {
                    DateTime d = DateTime.Today.AddDays(-i);
                    float y = top + i * rowH;
                    string name = i == 0 ? "Сегодня" : i == 1 ? "Вчера" : wd[(int)d.DayOfWeek] + " " + d.ToString("dd.MM");
                    g.DrawString(name, f, i == 0 ? text : sub, 0, y + Theme.S(1));
                    string[] row;
                    days.TryGetValue(d, out row);
                    for (int h = 0; h < 24; h++)
                    {
                        if (i == 0 && h > DateTime.Now.Hour) break;
                        string st = row != null ? row[h] : null;
                        using (SolidBrush b = new SolidBrush(ColorOf(st)))
                            g.FillRectangle(b, labelW + h * cellW, y, cellW - gap, cellH);
                    }
                }
                // подписи цветов
                float ly = top + 7 * rowH + Theme.S(6);
                float lx = 0;
                string[][] legend = { new string[] { "ok", "работал" }, new string[] { "fixed", "сбой, сторож починил" }, new string[] { "fail", "не работал" },
                                      new string[] { "offline", "нет интернета" }, new string[] { "off", "выключен" } };
                foreach (string[] it in legend)
                {
                    using (SolidBrush b = new SolidBrush(ColorOf(it[0]))) g.FillRectangle(b, lx, ly + Theme.S(3), Theme.S(10), Theme.S(10));
                    g.DrawString(it[1], small, sub, lx + Theme.S(13), ly);
                    lx += Theme.S(13) + g.MeasureString(it[1], small).Width + Theme.S(8);
                    if (lx > Width - Theme.S(90)) { lx = 0; ly += Theme.S(18); }
                }
            }
        }

        // Понятный вывод: когда чаще всего не работало
        public static string Summary(List<KeyValuePair<DateTime, string>> data, bool watchdogOn)
        {
            if (data.Count == 0)
                return watchdogOn ? "Пока нет данных: сторож только начал записывать. Загляните сюда через день-два."
                                  : "История записывается сторожем, а он сейчас выключен. Включите его в настройках — и через день-два здесь будет видно, когда обход работал.";
            Dictionary<DateTime, string[]> days = ByHour(data);
            int ok = 0, fixd = 0, fail = 0, offline = 0;
            int[] byHour = new int[24];
            foreach (KeyValuePair<DateTime, string[]> kv in days)
                for (int h = 0; h < 24; h++)
                {
                    string st = kv.Value[h];
                    if (st == "ok") ok++;
                    else if (st == "fixed") { fixd++; byHour[h]++; }
                    else if (st == "fail") { fail++; byHour[h]++; }
                    else if (st == "offline") offline++;
                }
            StringBuilder b = new StringBuilder();
            if (fail + fixd == 0) b.Append("За это время обход ни разу не ломался.");
            else
            {
                b.Append("Часов со сбоями: " + (fail + fixd) + " из " + (ok + fail + fixd));
                if (fixd > 0) b.Append(", из них " + fixd + " сторож починил сам");
                b.Append(".");
                int best = 0, bestH = 0;
                for (int h = 0; h < 24; h++)
                {
                    int sum = byHour[h] + byHour[(h + 1) % 24] + byHour[(h + 2) % 24];
                    if (sum > best) { best = sum; bestH = h; }
                }
                if (fail + fixd >= 3 && best * 10 >= (fail + fixd) * 6)
                    b.Append(" Чаще всего — с " + bestH + " до " + ((bestH + 3) % 24) + " ч. Если так каждый день, дело в провайдере: в это время он сильнее ограничивает, компьютер тут ни при чём.");
                else if (fail > 0)
                    b.Append(" Сбои в разное время. Если сторож не справляется, нажмите «Проверить» на главном экране.");
            }
            if (offline > 0) b.Append(" Интернета не было вовсе: " + offline + " ч.");
            if (!watchdogOn) b.Append(" Сторож сейчас выключен, поэтому новые часы не записываются.");
            return b.ToString();
        }
    }
}
