using System;
using System.Drawing;
using System.IO;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace ZapretImproved
{
    partial class MainForm
    {
        Panel pgSystem;
        Label appInfo, engineInfo, proxyInfo, copyInfo;
        ComboBox copies;

        void BuildSystemPage()
        {
            pgSystem = NewPage();
            FlatButton back = Btn(pgSystem, 8, 4, 40, 40, "", 14);
            back.Fill = Color.Transparent;
            back.Glyph = Glyph.Back;
            back.ForeColor = Theme.Icon;
            back.AccessibleName = "К обзору";
            back.Click += delegate { CloseSystemPage(); };
            Lbl(pgSystem, 54, 12, 380, 26, "Обновления и восстановление", Theme.FB(16), Theme.Text);
            Card info = NewCard(pgSystem, 20, 58, 440, 158);
            appInfo = Lbl(info, 16, 12, 408, 46, "", Theme.F(14), Theme.Text);
            engineInfo = Lbl(info, 16, 64, 408, 46, "", Theme.F(14), Theme.Text);
            proxyInfo = Lbl(info, 16, 118, 408, 24, "", Theme.F(14), Theme.Sub);
            Btn(pgSystem, 20, 228, 286, 40, "Проверить и установить обновления", 13)
                .Click += delegate { StartTask("update", "", "Обновляю"); };
            Btn(pgSystem, 316, 228, 144, 40, "Что нового", 13)
                .Click += delegate { ShowUpdateNotes(); };
            Btn(pgSystem, 20, 276, 440, 38, "Обновить прокси Telegram", 13)
                .Click += delegate { StartTask("tgupdate", "", "Обновляю прокси"); };
            Lbl(pgSystem, 20, 334, 440, 26, "Последние пять снимков", Theme.FB(15), Theme.Text);
            copies = Place(pgSystem, new ComboBox(), 20, 368, 440, 32);
            copies.DropDownStyle = ComboBoxStyle.DropDownList;
            copies.Font = Theme.F(14);
            copies.BackColor = Theme.Panel;
            copies.ForeColor = Theme.Text;
            copies.FlatStyle = FlatStyle.Flat;
            copies.AccessibleName = "Снимок настроек";
            copies.SelectedIndexChanged += delegate { PreviewCopy(); };
            copyInfo = Lbl(pgSystem, 20, 408, 440, 112, "", Theme.F(13), Theme.Sub);
            restoreButton = Btn(pgSystem, 20, 534, 440, 44, "Восстановить списки и параметры", 14);
            restoreButton.Click += delegate {
                if (busy || copies.SelectedIndex < 0 || !PreviewCopy()) return;
                if (MessageBox.Show(this, copyInfo.Text + "\n\nЗаменить эти параметры и оба списка сайтов? Текущее состояние сохранится отдельно. Обход может перезапуститься.",
                    "Восстановление", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                    MessageBoxDefaultButton.Button2) == DialogResult.Yes)
                    StartTask("restorecopy", Path.GetFileName(files[copies.SelectedIndex]), "Восстанавливаю настройки");
            };
        }

        FlatButton restoreButton;
        string[] files;
        class Snapshot
        {
            public int schema { get; set; }
            public string reason { get; set; }
            public string[] general { get; set; }
            public string[] exclude { get; set; }
            public System.Collections.Generic.Dictionary<string, bool> settings { get; set; }
        }

        static string Flag(bool value) { return value ? "да" : "нет"; }
        bool PreviewCopy()
        {
            restoreButton.Enabled = false;
            if (copies.SelectedIndex < 0) return false;
            try
            {
                string json = File.ReadAllText(files[copies.SelectedIndex]);
                Snapshot c = new JavaScriptSerializer().Deserialize<Snapshot>(json);
                if (c.schema != 1) throw new InvalidDataException();
                var f = c.settings;
                copyInfo.Text = String.Format("Сайтов через обход  {0}     Исключений  {1}\nYouTube  {2}     Discord  {3}     Пауза с VPN  {4}\nЗапоминать сети  {5}     Уведомления  {6}\n\nВерсии программ и системные настройки сохранятся.",
                    c.general.Length, c.exclude.Length, Flag(f["checkYouTube"]), Flag(f["checkDiscord"]),
                    Flag(f["vpnPause"]), Flag(f["netRemember"]), Flag(f["notices"]));
                restoreButton.Enabled = true;
                return true;
            }
            catch { copyInfo.Text = "Не удалось прочитать снимок. Выберите другой."; return false; }
        }

        static string VersionInfo(string title, string installed, string latest, DateTime? check)
        {
            string next = latest.Length > 0 && Sys.CompareVersion(latest, installed) > 0 ? "   →   " + latest : "";
            return title + "   " + installed + next + "\n" +
                (check.HasValue ? "Проверено  " + check.Value.ToString("dd.MM.yyyy  HH:mm") : "Нет данных о проверке");
        }

        bool systemFromSettings;

        void CloseSystemPage()
        {
            ShowPage(systemFromSettings ? pgSettings : pgMain);
            RefreshStatus(false);
            if (systemFromSettings) sUpdSub.Focus();
        }

        void OpenSystemPage()
        {
            if (busy) return;
            Settings s = Settings.Load();
            appInfo.Text = VersionInfo("Приложение", Program.Version, s.S("appLatestKnown"), s.Date("appUpdateCheck"));
            engineInfo.Text = VersionInfo("Zapret", Sys.ZapretVersion(), s.S("latestKnown"), s.Date("lastUpdateCheck"));
            proxyInfo.Text = "Прокси Telegram   ·   " + (s.B("tgProxy", false) ? "включён в настройках" : "выключен");
            copies.Items.Clear();
            restoreButton.Enabled = false;
            copyInfo.Text = "Снимков пока нет. Они создаются перед сохранением списков, импортом и ручным обновлением.";
            try
            {
                string dir = Path.Combine(Paths.Root, "settings-history");
                files = Directory.Exists(dir) ? Directory.GetFiles(dir, "*.json") : new string[0];
                files = Array.FindAll(files, x => Regex.IsMatch(Path.GetFileName(x), @"^\d{8}-\d{6}-\d{7}\.json$"));
                Array.Sort(files, StringComparer.Ordinal);
                Array.Reverse(files);
                foreach (string file in files)
                    copies.Items.Add(File.GetLastWriteTime(file).ToString("dd MMMM yyyy   ·   HH:mm:ss"));
                if (files.Length > 0) copies.SelectedIndex = 0;
            }
            catch { copyInfo.Text = "Не удалось открыть папку снимков."; }
            systemFromSettings = pgSettings.Visible;
            ShowPage(pgSystem);
        }
    }
}
