using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace ZapretImproved
{
    partial class MainForm
    {
        // Отдельный конструктор только для тестов. Без трея, служб, сети и фоновых задач.
        MainForm()
        {
            AutoScaleMode = AutoScaleMode.None;
            tips = new ToolTip();
            BuildMain();
            BuildHistory();
            BuildSystemPage();
            BuildSettings();
        }

        internal static void TestLayout(string output)
        {
            foreach (float scale in new float[] { 1, 1.25f, 1.5f })
            {
                Theme.Scale = scale;
                using (var window = new MainForm())
                    window.RenderTest(output);
            }
        }

        void RenderTest(string output)
        {
            Controls.Remove(pgSettings);
            using (pgSettings)
            {
                pgSettings.Visible = true;
                pgSettings.CreateControl();
                currentStrategy.Text = "FAKE TLS AUTO";
                watchSummary.Text = "Проверка каждые 10 мин";
                sStrat.Text = "FAKE TLS AUTO (сейчас)";
                sWdSub.Text = "Интервал · 10 мин ▾";
                sUpdSub.Text = "Обновления и восстановление";
                sUpdNotes.Visible = sOther.Visible = true;
                sVer.Text = "Запрет 2.0.0";
                sTray.Checked = sWd.Checked = sUpd.Checked = mNotices.Checked = mNet.Checked = true;
                mNetSub.Text = "Сохранять отдельную стратегию для каждой сети";
                mStatsSub.Text = "Недоступно без сервера статистики";
                mGen.Text = "example.org";
                mHint.Text = "Обход перезапустится на пару секунд";
                for (int i = 0; i <= settingsPages.Length; i++)
                {
                    int n = i % settingsPages.Length;
                    SelectSettings(n);
                    for (int j = 0; j < settingsPages.Length; j++)
                        if (settingsPages[j].Visible != (j == n))
                            throw new Exception("Wrong settings panel");
                    if (!settingsPages[n].Visible || mGen.Text != "example.org" ||
                        ((n == 0 || n == 3) && (!sUpdNotes.Visible || sUpdNotes.Bounds.IntersectsWith(sUpd.Bounds))))
                        throw new Exception("Settings navigation or layout");
                    using (var bmp = new Bitmap(pgSettings.Width, pgSettings.Height))
                    {
                        pgSettings.DrawToBitmap(bmp, pgSettings.ClientRectangle);
                        bmp.Save(Path.Combine(output, "settings-" + n + "-" + S(100) + ".png"));
                    }
                }
            }
            var first = DateTime.Today.AddDays(-6);
            var samples = new List<KeyValuePair<DateTime,string>>();
            for (int i = 0; i < 28; i++)
                samples.Add(new KeyValuePair<DateTime,string>(first.AddHours(6*i), i==7 ? "partial" : i==17 ? "fail" : "ok"));
            weekStrip.UpdateData(samples, first);
            if (weekStrip.Levels[7]!=2 || weekStrip.Levels[17]!=3 || weekStrip.Levels[27]!=1)
                throw new Exception("Incorrect interval");
            swMain.Checked = true;
            swMain.OnColor = Theme.Accent;
            lblBig.Text = "Включён";
            lblSub.Text = "Стратегия 4";
            lblPing.Text = "Пинг  28 мс";
            networkLabel.Text = "Домашний Wi-Fi";
            weekRate.Text = "92,9%";
            weekCount.Text = "Успешно 26 из 28";
            tYt.On = tDc.On = tTg.On = true;
            tYt.Sub = "● открывается";
            tDc.Sub = "● не открывается";
            tTg.Sub = "● прокси работает";
            gamesMonitor = new GameMonitor(new List<GameProfile>());
            UpdateGamesRow();
            if (tGames.On || !tGames.Sub.Contains("Добавить")) throw new Exception("Empty library");
            gamesMonitor.Games.Add(new GameProfile { Name = "BLACK SOULS" });
            gamesMonitor.Games.Add(new GameProfile { Name = "BLACK SOULS II" });
            gamesMonitor.Games.Add(new GameProfile { Name = "Deadlock", Favorite = true });
            UpdateGamesRow();
            using (var menu = GameShortcuts())
                if (menu.Items.Count != 5 || !menu.Items[2].Text.Contains("Deadlock") ||
                    !tGames.Sub.Contains("Deadlock") || !tGames.On)
                    throw new Exception("Dashboard library order");
            tYt.SubColor = tTg.SubColor = Theme.Accent;
            tDc.SubColor = Theme.Red;
            tGames.SubColor = Theme.Sub;
            ShowServiceHealth();
            if (lblBig.Text != "Сбой · Discord") throw new Exception("Service status");
            string sample = Path.Combine(output, "example.json");
            File.WriteAllText(sample, @"{""schema"":1,""general"":[""first.test""],""exclude"":[],""settings"":{""notices"":true,""checkYouTube"":true,""checkDiscord"":true,""netRemember"":false,""vpnPause"":true}}");
            files = new string[] { sample };
            copies.Items.Add("Снимок перед изменением списков");
            copies.SelectedIndex = 0;
            if (!PreviewCopy()) throw new Exception("Snapshot preview");
            appInfo.Text = VersionInfo("Приложение", "3.2.0", "", null);
            engineInfo.Text = VersionInfo("Zapret", "2.0.0", "", null);
            proxyInfo.Text = "Прокси Telegram   ·   включён в настройках";
            lblChecked.Text = "Проверено 2 мин назад";
            txtLog.Text = "Проверка завершена.\r\nDiscord не ответил.";
            PlaceFooter();
            hChart.SetData(7, samples);
            hSummary.Text = HistoryChart.Summary(samples,true);
            foreach (Panel page in new Panel[] {pgMain,pgHistory,pgSystem})
            {
                Controls.Remove(page);
                page.Visible = true;
                page.CreateControl();
                using (page)
                using (Bitmap bmp = new Bitmap(page.Width,page.Height))
                {
                    page.DrawToBitmap(bmp, page.ClientRectangle);
                    foreach (Control c in page.Controls)
                        if (c.Visible && !page.ClientRectangle.Contains(c.Bounds))
                            throw new Exception("Outside page: " + c.Text);
                    string name = page == pgMain ? "dashboard" : page == pgHistory ? "history" : "system";
                    bmp.Save(Path.Combine(output, name + (int)(Theme.Scale*100) + ".png"));
                    if (page == pgMain)
                    {
                        tDc.Sub = "● открывается";
                        tDc.SubColor = swMain.OnColor = Theme.Accent;
                        lblBig.Text = "Включён";
                        lblBig.ForeColor = Theme.Text;
                        txtLog.Text = "Проверка завершена.\r\nВсе выбранные сервисы доступны.";
                        page.DrawToBitmap(bmp, page.ClientRectangle);
                        bmp.Save(Path.Combine(output, "online" + (int)(Theme.Scale*100) + ".png"));
                    }
                }
            }
            tips.Dispose();
        }
    }
}
