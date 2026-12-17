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
    // История по часам: строка — день (сегодня сверху), клетка — час
    class HistoryChart : Control
    {
        Dictionary<DateTime, string[]> days = new Dictionary<DateTime, string[]>();

        public HistoryChart()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Panel;
        }

        internal static string Hour(List<string> samples)
        {
            bool failed = false, partial = false, ok = false;
            string last = null;
            foreach (string value in samples)
            {
                if (value == "fail" || value == "down") failed = true;
                else if (value == "partial") partial = true;
                else if (value == "ok") ok = true;
                else continue;
                last = value;
            }
            if (failed) return last == "ok" ? "fixed" : "fail";
            if (partial) return "partial";
            if (ok) return "ok";
            if (samples.Contains("offline")) return "offline";
            if (samples.Contains("pause") || samples.Contains("off")) return "off";
            return null;
        }
        int period = 7;
        internal static Dictionary<DateTime, string[]> ByHour(List<KeyValuePair<DateTime, string>> data)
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
                string st = Hour(l);
                DateTime d = kv.Key.Date;
                if (!r.ContainsKey(d)) r[d] = new string[24];
                r[d][kv.Key.Hour] = st;
            }
            return r;
        }

        public void SetData(int count, List<KeyValuePair<DateTime, string>> data)
        {
            period = count;
            days = ByHour(data);
            Invalidate();
        }

        static Color ColorOf(string st)
        {
            switch (st)
            {
                case "ok": return Theme.Accent;
                case "partial": return Theme.Amber;
                case "fixed": return Theme.Link;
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
            if (period == 30) { rowH = Theme.S(7); cellH = Theme.S(5); }
            float cellW = (Width - labelW) / 24f;
            using (Font small = Theme.F(11))
            using (Font f = Theme.F(12))
            using (SolidBrush sub = new SolidBrush(Theme.Sub))
            using (SolidBrush text = new SolidBrush(Theme.Text))
            {
                foreach (int h in new int[] { 0, 6, 12, 18 })
                    g.DrawString(h.ToString("00") + ":00", small, sub, labelW + h * cellW - Theme.S(2), 0);
                string[] wd = { "Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб" };
                for (int i = 0; i < period; i++)
                {
                    DateTime d = DateTime.Today.AddDays(-i);
                    float y = top + i * rowH;
                    string name = i == 0 ? "Сегодня" : i == 1 ? "Вчера" : wd[(int)d.DayOfWeek] + " " + d.ToString("dd.MM");
                    if (period != 30 || i % 5 == 0) g.DrawString(name, f, i == 0 ? text : sub, 0, y + Theme.S(1));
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
                float ly = top + period * rowH + Theme.S(6);
                float lx = 0;
                string[][] legend = { new string[] { "ok", "работал" }, new string[] { "fixed", "восстановлено" }, new string[] { "partial", "частично" }, new string[] { "fail", "не работал" },
                                      new string[] { "offline", "нет интернета" }, new string[] { "off", "пауза / выкл." } };
                foreach (string[] it in legend)
                {
                    using (SolidBrush b = new SolidBrush(ColorOf(it[0]))) g.FillRectangle(b, lx, ly + Theme.S(3), Theme.S(10), Theme.S(10));
                    g.DrawString(it[1], small, sub, lx + Theme.S(13), ly);
                    lx += Theme.S(13) + g.MeasureString(it[1], small).Width + Theme.S(8);
                    if (lx > Width - Theme.S(120)) { lx = 0; ly += Theme.S(18); }
                }
            }
        }

        internal static string Summary(List<KeyValuePair<DateTime, string>> data, bool enabled)
        {
            int ok = 0, fail = 0, partial = 0, offline = 0, recovered = 0;
            bool pending = false;
            DateTime? last = null;
            foreach (KeyValuePair<DateTime, string> entry in data)
            {
                switch (entry.Value)
                {
                    case "ok":
                        ok++;
                        if (pending) recovered++;
                        pending = false;
                        last = entry.Key;
                        break;
                    case "partial": partial++; break;
                    case "fail": case "down": fail++; pending = true; break;
                    case "offline": offline++; break;
                    default: pending = false; break;
                }
            }
            int total = ok + fail + partial;
            if (total == 0) return "Нет проверок доступности за этот период.\n" +
                (enabled ? "Проверок без интернета: " + offline : "Сторож выключен.");
            return String.Format("Полностью успешно  {0:0.#}%   ·   {1} из {2}\n\nЧастично  {3}     Сбоев  {4}     Восстановлений  {5}\nБез интернета  {6} (в процент не входит)\n\nПоследний успех  {7}",
                100.0 * ok / total, ok, total, partial, fail, recovered, offline,
                last.HasValue ? last.Value.ToString("dd.MM  HH:mm") : "нет данных");
        }
    }
}
