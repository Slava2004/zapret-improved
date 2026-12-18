using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace ZapretImproved
{
    sealed class PowerButton : DrawnControl
    {
        public bool Checked;
        public Color OnColor;
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Prep(e);
            Color tone = !Enabled ? Theme.Amber : Checked ? OnColor : Theme.Muted;
            g.ScaleTransform(Width / 160f, Height / 160f);
            using (var halo = new SolidBrush(Theme.Mix(Theme.Panel, tone, hover ? .18f : .09f)))
                g.FillEllipse(halo, 1, 1, 158, 158);
            using (var ring = new Pen(tone, pressed ? 13 : 10))
                g.DrawEllipse(ring, 15, 15, 130, 130);
            using (var center = new SolidBrush(pressed ? Theme.Btn : Theme.Panel))
                g.FillEllipse(center, 21, 21, 118, 118);
            using (var pen = new Pen(tone, 4))
            {
                pen.StartCap = pen.EndCap = LineCap.Round;
                g.DrawArc(pen, 58, 60, 44, 44, -54, 288);
                g.DrawLine(pen, 80, 55, 80, 80);
            }
            g.ResetTransform();
            FocusRing(g, Width / 2f - 2);
        }
    }

    sealed class ServiceRow : Tile
    {
        public int Index;
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Prep(e);
            if (hover && Enabled) g.Clear(Theme.Btn);
            int size = Theme.S(26);
            Color color = new Color[] { Color.FromArgb(224,51,62), Color.FromArgb(89,101,227),
                Color.FromArgb(32,153,214), Theme.Link }[Index];
            g.TranslateTransform(Theme.S(4), (Height - size) / 2);
            g.ScaleTransform(size / 26f, size / 26f);
            using (var path = Theme.Round(new RectangleF(0,0,26,26), 8))
            using (var fill = new SolidBrush(On ? color : Theme.Muted)) g.FillPath(fill, path);
            if (Index == 0) g.FillPolygon(Brushes.White, new Point[] { new Point(10,7), new Point(10,19), new Point(19,13) });
            if (Index == 1)
            {
                g.FillEllipse(Brushes.White, 5, 6, 16, 14);
                using (var b = new SolidBrush(On ? color : Theme.Muted))
                { g.FillEllipse(b, 9, 11, 3, 4); g.FillEllipse(b, 14, 11, 3, 4); }
            }
            if (Index == 2) g.FillPolygon(Brushes.White, new Point[] { new Point(4,12), new Point(22,5), new Point(18,21), new Point(12,16), new Point(18,10), new Point(10,14) });
            if (Index == 3)
            {
                using (var p = new Pen(Brushes.White, 2)) { g.DrawLine(p,6,13,12,13); g.DrawLine(p,9,10,9,16); }
                g.FillEllipse(Brushes.White,15,13,3,3); g.FillEllipse(Brushes.White,18,10,3,3);
            }
            g.ResetTransform();
            var flags = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
            TextRenderer.DrawText(g, Text, TitleFont, new Rectangle(Theme.S(38),0,Theme.S(125),Height), Theme.Text, flags);
            TextRenderer.DrawText(g, Sub, SubFont, new Rectangle(Theme.S(163),0,Width-Theme.S(167),Height), SubColor, flags | TextFormatFlags.Right);
            FocusRing(g, Theme.S(8));
        }
    }

    sealed class WeekStrip : Control
    {
        // Четыре шестичасовых интервала в каждом календарном дне.
        internal readonly int[] Levels = new int[28];
        public void UpdateData(List<KeyValuePair<DateTime,string>> data, DateTime first)
        {
            Array.Clear(Levels, 0, Levels.Length);
            foreach (var sample in data)
            {
                int i = (sample.Key.Date - first.Date).Days * 4 + sample.Key.Hour / 6;
                if (i < 0 || i >= Levels.Length) continue;
                int level = sample.Value == "ok" ? 1 : sample.Value == "partial" ? 2 :
                    sample.Value == "fail" || sample.Value == "down" ? 3 : 0;
                Levels[i] = Math.Max(Levels[i], level);
            }
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            float step = Width / 28f;
            for (int i = 0; i < 28; i++)
            {
                int v = Levels[i];
                float height = Height * (v == 3 ? .45f : v == 2 ? .72f : 1f);
                using (var b = new SolidBrush(v == 1 ? Theme.Accent : v == 2 ? Theme.Amber : v == 3 ? Theme.Red : Theme.Sep))
                    e.Graphics.FillRectangle(b, step * i, Height - height, step - Theme.S(i % 4 == 3 ? 5 : 2), height);
            }
        }
    }

    partial class MainForm
    {
        FlatButton pauseButton, systemButton;
        Label networkLabel, weekRate, weekCount;
        WeekStrip weekStrip;

        static Label CenterLabel(Control parent, int y, int h, string text, Font font, Color color)
        {
            Label label = Lbl(parent, 12, y, 298, h, text, font, color);
            label.TextAlign = ContentAlignment.MiddleCenter;
            label.AutoEllipsis = true;
            return label;
        }

        ServiceRow Row(Card parent, int index, string title)
        {
            var row = new ServiceRow { Text = title, Index = index, AccessibleName = title, AccessibleRole = AccessibleRole.CheckButton };
            return Place(parent, row, 14, 53 + index * 39, 384, 38);
        }

        bool gameSiteFailure;

        void ShowServiceHealth()
        {
            var issues = new List<string>();
            foreach (Tile row in new Tile[] { tYt, tDc, tTg })
            {
                row.AccessibleDescription = row.Sub;
                if (row.On && (row.SubColor == Theme.Red || row.SubColor == Theme.Amber))
                    issues.Add(row == tDc ? "Discord" : row.Text);
            }
            if (gameSiteFailure) issues.Add("Сайты игр");
            if (issues.Count == 0) return;
            lblBig.Text = issues.Count == 1 ? "Сбой · " + issues[0] : "Частичный сбой";
            lblBig.ForeColor = Theme.Amber;
            swMain.OnColor = Theme.Amber;
            swMain.Invalidate();
        }

        void BuildDashboard()
        {
            pgMain = NewPage();
            pgMain.Left = 0;
            pgMain.Width = S(780);
            var active = Btn(pgMain, 16, 9, 99, 36, "Обзор", 14);
            active.Fill = active.FillHover = Theme.AccentDim;
            active.ForeColor = Theme.Accent;
            active.Click += delegate { RefreshStatus(true); };
            var history = Btn(pgMain, 121, 9, 104, 36, "История", 14);
            history.Click += delegate { OpenHistory(); };
            systemButton = Btn(pgMain, 231, 9, 104, 36, "Система", 14);
            systemButton.Click += delegate { OpenSystemPage(); };
            btnGear = Btn(pgMain, 341, 9, 118, 36, "Настройки", 14);
            btnGear.Click += delegate { OpenSettings(); };
            history.Fill = systemButton.Fill = btnGear.Fill = Color.Transparent;
            var gamesNav = Btn(pgMain, 465, 9, 94, 36, "Игры", 14);
            gamesNav.Fill = Color.Transparent;
            gamesNav.Click += delegate { OpenGames(); };
            lblPing = Lbl(pgMain, 566, 16, 198, 24, "", Theme.F(13), Theme.Sub);
            lblPing.TextAlign = ContentAlignment.MiddleRight;
            lblPing.Cursor = Cursors.Hand;
            lblPing.Click += delegate { StartTask("ping", "", "Проверяю пинг"); };
            tips.SetToolTip(lblPing, "Пинг до DNS Яндекса. Нажмите для подробной проверки.");

            card = NewCard(pgMain, 16, 56, 322, 386);
            card.Radius = 17;
            lblCap = CenterLabel(card, 13, 30, "Управление обходом", Theme.FB(14), Theme.Sub);
            swMain = Place(card, new PowerButton(), 81, 49, 160, 160);
            swMain.AccessibleRole = AccessibleRole.PushButton;
            swMain.Click += delegate { OnMainSwitch(); };
            networkLabel = CenterLabel(card, 215, 22, "", Theme.F(13), Theme.Sub);
            lblBig = CenterLabel(card, 237, 42, "…", Theme.FB(25), Theme.Text);
            lblSub = CenterLabel(card, 279, 42, "", Theme.F(13), Theme.Sub);
            pauseButton = Btn(card, 48, 330, 226, 38, "Пауза на 30 минут", 14);
            pauseButton.Click += delegate { OnTrayPause(); };

            Card services = NewCard(pgMain, 352, 56, 412, 218);
            services.Radius = 17;
            Lbl(services, 18, 19, 183, 24, "Сервисы", Theme.FB(16), Theme.Text);
            btnCheck = Place(services, FlatButton.Primary("Проверить"), 266, 10, 130, 36);
            btnCheck.Font = Theme.FB(13);
            tYt = Row(services, 0, "YouTube");
            tDc = Row(services, 1, "Discord и голос");
            tTg = Row(services, 2, "Telegram");
            tGames = Row(services, 3, "Игры");
            tGames.AccessibleRole = AccessibleRole.ButtonMenu;

            Card stats = NewCard(pgMain, 352, 286, 412, 110);
            stats.Radius = 17;
            Lbl(stats, 18, 11, 180, 23, "За 7 дней", Theme.FB(15), Theme.Text);
            var link = Link(stats, 267, 13, 128, 22, "Вся история →", 13);
            link.TextAlign = ContentAlignment.TopRight;
            link.LinkClicked += delegate { OpenHistory(); };
            weekRate = Lbl(stats, 16, 35, 136, 38, "—", Theme.FB(26), Theme.Text);
            weekCount = Lbl(stats, 154, 43, 242, 28, "", Theme.F(13), Theme.Sub);
            weekCount.TextAlign = ContentAlignment.MiddleRight;
            weekStrip = Place(stats, new WeekStrip(), 19, 79, 378, 17);
            weekStrip.BackColor = Theme.Panel;
            tips.SetToolTip(weekStrip, "Каждая полоска — 6 часов. Берётся худшая проверка. Зелёный — успех, оранжевый — частично, красный — сбой, серый — нет проверок.");
            btnRepick = Btn(pgMain, 352, 405, 412, 37, "Подобрать заново", 14);
        }
    }
}
