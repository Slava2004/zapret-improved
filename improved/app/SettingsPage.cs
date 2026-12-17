using System;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace ZapretImproved
{
    partial class MainForm
    {
        readonly Panel[] settingsPages = new Panel[5];
        readonly FlatButton[] settingsNav = new FlatButton[5];
        Label currentStrategy, watchSummary;
        Card updateCard;

        void SelectSettings(int index)
        {
            for (int i = 0; i < settingsPages.Length; i++)
            {
                bool selected = i == index;
                settingsPages[i].Visible = selected;
                FlatButton b = settingsNav[i];
                b.Fill = selected ? Theme.AccentDim : Theme.Panel;
                b.FillHover = selected ? Theme.AccentDim : Theme.Btn;
                b.ForeColor = selected ? Theme.Accent : Theme.Sub;
                b.Invalidate();
            }
            if (index == 0 || index == 3)
            {
                updateCard.Top = S(index == 0 ? 318 : 214);
                updateCard.Parent = settingsPages[index];
            }
        }

        Card SettingsCard(int page, int y, int height, string title)
        {
            Card card = NewCard(settingsPages[page], 0, y, 552, height);
            card.Radius = 17;
            if (title != "")
                Lbl(card, 18, 12, 280, 24, title, Theme.FB(16), Theme.Text);
            return card;
        }

        Switch SettingRow(Card card, int y, string title, string hint, bool line)
        {
            if (line) Place(card, new Panel { BackColor = Theme.Sep }, 20, y, 512, 1);
            Lbl(card, 18, y + 6, 444, 20, title, Theme.F(14), Theme.Text);
            if (hint != "")
                Lbl(card, 18, y + 26, 444, 18, hint, Theme.F(12), Theme.Sub);
            return Place(card, new Switch { AccessibleName = title }, 488, y + 13, 44, 24);
        }

        static FlatButton SettingsAction(Card card, int x, int y, int w, string text)
        {
            var b = FlatButton.Primary(text);
            b.Font = Theme.FB(13);
            return Place(card, b, x, y, w, 38);
        }

        void BuildSettings()
        {
            pgSettings = NewPage();
            pgSettings.Left = 0;
            pgSettings.Width = S(780);
            sBack = Btn(pgSettings, 12, 7, 40, 40, "", 14);
            sBack.Fill = Color.Transparent; sBack.Glyph = Glyph.Back; sBack.ForeColor = Theme.Icon;
            sBack.AccessibleName = "Назад";
            sBack.Click += delegate { ShowPage(pgMain); RefreshStatus(false); };
            Lbl(pgSettings, 56, 13, 300, 30, "Настройки", Theme.FB(20), Theme.Text);
            Card menu = NewCard(pgSettings, 16, 56, 182, 252);
            menu.Radius = 17;
            string[] names = { "Основные", "Сеть", "Стратегия", "Инструменты", "Перенос" };
            string[] icons = { "\uE713", "\uE774", "\uE9E9", "\uE90F", "\uE838" };
            for (int i = 0; i < names.Length; i++)
            {
                int index = i;
                FlatButton b = settingsNav[i] = Btn(menu, 8, 10 + 47*i, 166, 44, names[i], 14);
                b.LeadingIcon = icons[i];
                b.LeftText = true;
                b.Click += delegate { SelectSettings(index); };
                settingsPages[i] = Place(pgSettings, new Panel { BackColor = Theme.Bg, Visible = false }, 212, 56, 552, 490);
            }

            Card hero = SettingsCard(0, 0, 94, "");
            hero.Fill = hero.BackColor = Theme.AccentDim;
            Lbl(hero, 18, 10, 320, 18, "Текущая стратегия", Theme.F(12), Theme.Sub);
            currentStrategy = Lbl(hero, 17, 29, 320, 30, "", Theme.FB(20), Theme.Text);
            currentStrategy.AutoEllipsis = true;
            watchSummary = Lbl(hero, 18, 61, 320, 20, "", Theme.F(13), Theme.Sub);
            SettingsAction(hero, 350, 28, 182, "Выбрать стратегию").Click += delegate {
                SelectSettings(2);
                sStrat.Focus();
            };
            Card c = SettingsCard(0, 106, 200, "Автоматизация");
            sWdSub = Link(c, 330, 15, 202, 20, "", 13);
            sWdSub.TextAlign = ContentAlignment.TopRight;
            tips.SetToolTip(sWdSub, "Выбор интервала включает сторожа");
            sWdSub.LinkClicked += delegate { PickWatchdogInterval(); };
            sWd = SettingRow(c, 40, "Сторож", "Проверять связь после сна и смены сети", false);
            sTray = SettingRow(c, 90, "Запускать вместе с Windows", "Сворачивать в область уведомлений", true);
            mNotices = SettingRow(c, 140, "Уведомления", "Сообщать о восстановлении связи", true);

            c = updateCard = SettingsCard(0, 318, 148, "Обновления");
            sUpd = SettingRow(c, 39, "Автообновление", "Проверять и устанавливать раз в сутки", false);
            sUpdSub = Link(c, 18, 105, 350, 22, "Версии и восстановление", 13);
            sUpdSub.LinkClicked += delegate { OpenSystemPage(); };
            sUpdNotes = Link(c, 382, 105, 150, 22, "Что нового", 13);
            sUpdNotes.TextAlign = ContentAlignment.TopRight;
            sUpdNotes.LinkClicked += delegate { ShowUpdateNotes(); };

            c = SettingsCard(1, 0, 206, "Сеть");
            sDns = SettingRow(c, 44, "Защищённый DNS", "Если провайдер подменяет адреса сайтов", false);
            mVpn = SettingRow(c, 94, "Пауза при VPN", "Возобновлять работу после отключения VPN", true);
            mNet = SettingRow(c, 144, "Запоминать сети", "", true);
            mNetSub = Link(c, 18, 170, 444, 20, "", 12);
            mNetSub.LinkClicked += delegate { ForgetNetworks(); };
            Card l = SettingsCard(1, 218, 264, "Мои сайты");
            Lbl(l, 260, 16, 270, 20, "По одному домену в строке", Theme.F(12), Theme.Sub).TextAlign = ContentAlignment.TopRight;
            Lbl(l, 18, 48, 246, 20, "Через обход", Theme.F(13), Theme.Text);
            Lbl(l, 282, 48, 246, 20, "Исключения", Theme.F(13), Theme.Text);
            mGen = SiteListBox(l, 20, 72);
            mGen.AccessibleName = "Через обход";
            mExcl = SiteListBox(l, 284, 72);
            mExcl.AccessibleName = "Исключения";
            tips.SetToolTip(mGen, "Сайты, которые не открываются без обхода, а в общем списке их нет");
            tips.SetToolTip(mExcl, "Сайты, которые ломаются из-за обхода: банки, Госуслуги, игры с античитом. Обход их не будет трогать.");
            mSave = SettingsAction(l, 20, 208, 182, "Сохранить списки");
            mSave.Click += delegate { SaveLists(); };
            mHint = Lbl(l, 216, 207, 316, 40, "", Theme.F(12), Theme.Sub);
            mHint.TextAlign = ContentAlignment.MiddleLeft;

            c = SettingsCard(2, 0, 160, "Стратегия");
            sShare = Link(c, 18, 115, 480, 24, "", 13);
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
            Place(c, sStrat, 20, 54, 368, 40);
            sStrat.Click += delegate { PickStrategy(); };
            sApply = SettingsAction(c, 400, 55, 132, "Применить");
            sApply.Click += delegate
            {
                if (pickedStrategy.Length == 0) return;
                StartTask("apply", pickedStrategy, "Включаю стратегию " + Sys.StrategyShort(pickedStrategy));
            };
            sFull = FlatButton.Outline("Полный подбор (~5 мин)");
            Card pick = SettingsCard(2, 172, 120, "Автоподбор");
            Place(pick, sFull, 20, 54, 250, 44);
            tips.SetToolTip(sFull, "Проверить все стратегии и выбрать лучшую");
            sFull.Click += delegate { StartRepick("full"); };
            sLastPick = Btn(pick, 282, 54, 250, 44, "Итог последнего подбора", 13);
            sWs = Link(c, 310, 16, 222, 22, "YouTube WS: авто", 13);
            sWs.TextAlign = ContentAlignment.TopRight;
            sWs.LinkClicked += delegate { CycleYoutubeWs(); };
            tips.SetToolTip(sWs, "Отдельный режим для загрузки видео YouTube в Zapret 2.0. Нажмите, чтобы переключить: авто → усиленный → выключено.");

            c = SettingsCard(3, 0, 202, "Инструменты");
            sPing = Btn(c, 20, 54, 250, 56, "Проверить пинг", 14);
            sTgUpd = Btn(c, 282, 54, 250, 56, "Обновить прокси Telegram", 14);
            sReport = Btn(c, 20, 122, 250, 56, "Собрать отчёт", 14);
            sAv = Btn(c, 282, 122, 250, 56, "Исправить обход", 14);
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

            c = SettingsCard(4, 0, 206, "Данные и перенос");
            Lbl(c, 18, 44, 510, 22, "Стратегия, настройки, свои сайты и запомненные сети", Theme.F(13), Theme.Sub);
            Btn(c, 20, 80, 250, 40, "Сохранить в файл", 14).Click += delegate { ExportSettings(); };
            Btn(c, 282, 80, 250, 40, "Загрузить из файла", 14).Click += delegate { ImportSettings(); };
            mStats = SettingRow(c, 142, "Помогать другим с подбором", "", true);
            mStatsSub = Lbl(c, 18, 168, 444, 20, "", Theme.F(12), Theme.Sub);
            tips.SetToolTip(mStats, "Программа сообщает серверу, какая стратегия у вас заработала. Провайдера и регион сервер видит сам, ваш адрес не хранит. Новым людям с тем же провайдером подбор сначала проверит то, что работает у других.");
            mStats.Click += delegate { mStats.Checked = !mStats.Checked; SaveOpt("shareStats", mStats.Checked); };
            tips.SetToolTip(mVpn, "Включили рабочий VPN — обход сам выключится, выключили VPN — вернётся. Без ошибок и красных надписей.");
            tips.SetToolTip(mNet, "Дома, на даче и через телефон работают разные способы. Программа запомнит их и будет переключаться сама, без нового подбора.");
            tips.SetToolTip(mNotices, "Например: «YouTube перестал открываться, подбираю новый способ… готово»");
            mVpn.Click += delegate { mVpn.Checked = !mVpn.Checked; SaveOpt("vpnPause", mVpn.Checked); };
            mNet.Click += delegate { mNet.Checked = !mNet.Checked; SaveOpt("netRemember", mNet.Checked); };
            mNotices.Click += delegate { mNotices.Checked = !mNotices.Checked; SaveOpt("notices", mNotices.Checked); };
            sOld = Link(settingsPages[4], 18, 226, 300, 24, "Старое меню Flowseal", 13);
            sOld.LinkClicked += delegate { Sys.OpenWith("cmd.exe", "/c \"" + Path.Combine(Paths.Root, "service.bat") + "\""); };
            sOther = Link(pgSettings, 222, 563, 346, 22, "Найдена другая копия программы", 13);
            sOther.LinkClicked += delegate { ShowOtherInstall(); };
            sOther.Visible = false;
            sFolder = Link(pgSettings, 20, 563, 76, 22, "Папка", 13);
            sFolder.LinkClicked += delegate { Sys.OpenWith("explorer.exe", "\"" + Paths.Root + "\""); };
            sHelp = Link(pgSettings, 104, 563, 102, 22, "Справка", 13);
            sHelp.LinkClicked += delegate
            {
                string p = Path.Combine(Paths.Root, "ПРОЧТИ МЕНЯ.txt");
                if (File.Exists(p)) Sys.OpenWith("notepad.exe", "\"" + p + "\"");
            };
            sVer = Lbl(pgSettings, 584, 563, 176, 22, "", Theme.F(12), Theme.Muted);
            sVer.TextAlign = ContentAlignment.TopRight;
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
            SelectSettings(0);
        }
    }
}
