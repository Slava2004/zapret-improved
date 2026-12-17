// Тёмная тема окна (вариант Б) и простые нарисованные элементы: кнопка, переключатель, плитка, полоса хода.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace ZapretImproved
{
    static class Theme
    {
        public static readonly Color Bg = Color.FromArgb(0x1B, 0x1D, 0x22);
        public static readonly Color Panel = Color.FromArgb(0x24, 0x27, 0x2E);
        public static readonly Color Border = Color.FromArgb(0x3A, 0x3E, 0x47);
        public static readonly Color Sep = Color.FromArgb(0x2E, 0x31, 0x39);
        public static readonly Color Btn = Color.FromArgb(0x33, 0x36, 0x3E);
        public static readonly Color BtnHover = Color.FromArgb(0x3D, 0x41, 0x4A);
        public static readonly Color Text = Color.FromArgb(0xF2, 0xF3, 0xF5);
        public static readonly Color Sub = Color.FromArgb(0xA9, 0xAF, 0xBA);
        public static readonly Color Muted = Color.FromArgb(0x8C, 0x93, 0xA0);
        public static readonly Color Icon = Color.FromArgb(0xC9, 0xCD, 0xD4);
        public static readonly Color Accent = Color.FromArgb(0x4C, 0xC3, 0x8A);
        public static readonly Color AccentHover = Color.FromArgb(0x5E, 0xD0, 0x99);
        public static readonly Color AccentDim = Color.FromArgb(0x1F, 0x3A, 0x2C);
        public static readonly Color Amber = Color.FromArgb(0xF0, 0xA0, 0x4B);
        public static readonly Color AmberDim = Color.FromArgb(0x3D, 0x2E, 0x1C);
        public static readonly Color Red = Color.FromArgb(0xEF, 0x6B, 0x6B);
        public static readonly Color RedDim = Color.FromArgb(0x40, 0x22, 0x24);
        public static readonly Color OnAccent = Color.FromArgb(0x0F, 0x1A, 0x14);
        public static readonly Color Link = Color.FromArgb(0x9C, 0xC3, 0xFF);
        public static readonly Color LinkHover = Color.FromArgb(0xC4, 0xDB, 0xFF);
        public static readonly Color SwitchOff = Color.FromArgb(0x4A, 0x4F, 0x5A);

        static readonly bool Light;
        static Theme()
        {
            try
            {
                Light = Convert.ToInt32(Microsoft.Win32.Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "AppsUseLightTheme", 0)) == 1;
            }
            catch { }
            if (!Light) return;
            Bg = Color.FromArgb(242, 245, 249);
            Panel = Color.White;
            Border = Color.FromArgb(199, 209, 222);
            Sep = Color.FromArgb(231, 236, 243);
            Btn = Color.FromArgb(222, 231, 242);
            BtnHover = Color.FromArgb(206, 219, 236);
            Text = Color.FromArgb(22, 33, 47);
            Sub = Icon = Color.FromArgb(66, 81, 103);
            Muted = Color.FromArgb(93, 108, 128);
            Accent = Color.FromArgb(0, 115, 82);
            AccentHover = Color.FromArgb(0, 94, 68);
            AccentDim = Color.FromArgb(218, 245, 231);
            OnAccent = Color.White;
            Amber = Color.FromArgb(156, 80, 0);
            AmberDim = Color.FromArgb(255, 237, 208);
            Red = Color.FromArgb(182, 38, 52);
            RedDim = Color.FromArgb(255, 228, 230);
            Link = Color.FromArgb(28, 91, 179);
            LinkHover = Color.FromArgb(13, 61, 133);
            SwitchOff = Color.FromArgb(157, 170, 186);
        }

        public static float Scale = 1f;
        public static int S(int v) { return (int)Math.Round(v * Scale); }
        public static float Sf(float v) { return v * Scale; }

        static string family;
        static string Family
        {
            get
            {
                if (family == null)
                {
                    family = "Segoe UI";
                    try
                    {
                        using (InstalledFontCollection c = new InstalledFontCollection())
                            foreach (FontFamily f in c.Families)
                                if (f.Name == "Segoe UI Variable Text") { family = f.Name; break; }
                    }
                    catch { }
                }
                return family;
            }
        }

        // размеры — в пикселях макета (96 dpi); шрифт следует масштабу панели
        public static Font F(float px) { return new Font(Family, px * Scale, FontStyle.Regular, GraphicsUnit.Pixel); }
        public static Font FB(float px)
        {
            try
            {
                Font f = new Font("Segoe UI Semibold", px * Scale, FontStyle.Regular, GraphicsUnit.Pixel);
                if (f.Name == "Segoe UI Semibold") return f;
                f.Dispose();
            }
            catch { }
            return new Font(Family, px * Scale, FontStyle.Bold, GraphicsUnit.Pixel);
        }

        public static GraphicsPath Round(RectangleF r, float rad)
        {
            GraphicsPath p = new GraphicsPath();
            float d = Math.Min(rad * 2, Math.Min(r.Width, r.Height));
            if (d <= 0.5f) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static Color Mix(Color a, Color b, float t)
        {
            return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
        }

        [DllImport("dwmapi.dll")]
        static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        static extern int SetWindowTheme(IntPtr hwnd, string app, string idList);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wp, string lp);

        // тёмный заголовок окна (Windows 10 1809+ и Windows 11)
        public static void DarkTitle(IntPtr h)
        {
            try
            {
                int on = Light ? 0 : 1;
                if (DwmSetWindowAttribute(h, 20, ref on, 4) != 0) DwmSetWindowAttribute(h, 19, ref on, 4);
                int cap = ColorTranslator.ToWin32(Bg);
                DwmSetWindowAttribute(h, 35, ref cap, 4);   // цвет заголовка (Windows 11)
            }
            catch { }
        }

        // тёмная полоса прокрутки у поля журнала
        public static void DarkScroll(Control c)
        {
            if (Light) return;
            try { SetWindowTheme(c.Handle, "DarkMode_Explorer", null); } catch { }
        }

        public static void Cue(TextBox t, string text)
        {
            try { SendMessage(t.Handle, 0x1501, (IntPtr)1, text); } catch { }
        }
    }

    // Основа для нарисованных элементов: двойная буферизация, наведение, нажатие, фокус с клавиатуры.
    class DrawnControl : Control
    {
        protected bool hover, pressed;

        public DrawnControl()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint |
                     ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor | ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            TabStop = true;
            ForeColor = Theme.Text;
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; pressed = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { pressed = true; Focus(); Invalidate(); } base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { pressed = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }

        protected override bool IsInputKey(Keys k) { return k == Keys.Space || k == Keys.Enter || base.IsInputKey(k); }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if ((e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) && Enabled) { e.Handled = true; OnClick(EventArgs.Empty); }
            base.OnKeyDown(e);
        }

        protected Graphics Prep(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            Color pb = Parent != null ? Parent.BackColor : Theme.Bg;
            using (SolidBrush b = new SolidBrush(pb)) g.FillRectangle(b, ClientRectangle);
            return g;
        }

        protected void FocusRing(Graphics g, float rad)
        {
            if (!Focused || !ShowFocusCues) return;
            RectangleF r = new RectangleF(1, 1, Width - 3, Height - 3);
            using (GraphicsPath p = Theme.Round(r, rad))
            using (Pen pen = new Pen(Theme.Link, Theme.Sf(1.5f)))
                g.DrawPath(pen, p);
        }

        protected static Color Dim(Color c, bool enabled) { return enabled ? c : Theme.Mix(c, Theme.Bg, 0.55f); }
    }

    enum Glyph { None, Gear, Back, Chevron }

    class FlatButton : DrawnControl
    {
        public Color Fill = Theme.Btn;
        public Color FillHover = Theme.BtnHover;
        public Color BorderColor = Color.Empty;
        public int Radius = 10;
        public bool LeftText;
        public string LeadingIcon;
        public Glyph Glyph = Glyph.None;

        public FlatButton() { Font = Theme.F(14); }

        public static FlatButton Primary(string text)
        {
            FlatButton b = new FlatButton();
            b.Text = text;
            b.Fill = Theme.Accent; b.FillHover = Theme.AccentHover; b.ForeColor = Theme.OnAccent;
            b.Radius = 12;
            b.Font = Theme.FB(17);
            return b;
        }

        public static FlatButton Outline(string text)
        {
            FlatButton b = new FlatButton();
            b.Text = text;
            b.Fill = Color.Transparent; b.FillHover = Theme.Btn; b.BorderColor = Theme.Border;
            return b;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Prep(e);
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Color f = (hover || pressed) && Enabled ? FillHover : Fill;
            if (pressed) f = Theme.Mix(f, Color.Black, 0.12f);
            float rad = Theme.Sf(Radius);
            using (GraphicsPath p = Theme.Round(r, rad))
            {
                if (f.A > 0) using (SolidBrush b = new SolidBrush(Dim(f, Enabled))) g.FillPath(b, p);
                if (BorderColor != Color.Empty) using (Pen pen = new Pen(Dim(BorderColor, Enabled))) g.DrawPath(pen, p);
            }
            Color fc = Dim(ForeColor, Enabled);
            if (Glyph == Glyph.Gear || Glyph == Glyph.Back) DrawGlyph(g, fc);
            else
            {
                Rectangle tr = ClientRectangle;
                TextFormatFlags fl = TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
                if (LeftText) { tr = new Rectangle(Theme.S(12), 0, Width - Theme.S(Glyph == Glyph.Chevron ? 36 : 20), Height); fl |= TextFormatFlags.Left; }
                else fl |= TextFormatFlags.HorizontalCenter;
                if (LeadingIcon != null)
                {
                    using (var icon = new Font("Segoe MDL2 Assets", Theme.Sf(16), FontStyle.Regular, GraphicsUnit.Pixel))
                        TextRenderer.DrawText(g, LeadingIcon, icon, new Rectangle(Theme.S(10), 0, Theme.S(24), Height), fc,
                            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
                    tr.X += Theme.S(29);
                    tr.Width -= Theme.S(29);
                }
                TextRenderer.DrawText(g, Text, Font, tr, fc, fl);
                if (Glyph == Glyph.Chevron)
                {
                    float cx = Width - Theme.Sf(18), cy = Height / 2f, s = Theme.Sf(4);
                    using (Pen pen = new Pen(fc, Theme.Sf(1.6f)))
                        g.DrawLines(pen, new PointF[] { new PointF(cx - s, cy - s / 2), new PointF(cx, cy + s / 2), new PointF(cx + s, cy - s / 2) });
                }
            }
            FocusRing(g, rad);
        }

        void DrawGlyph(Graphics g, Color c)
        {
            float cx = Width / 2f, cy = Height / 2f;
            using (Pen pen = new Pen(c, Theme.Sf(1.8f)))
            {
                pen.StartCap = pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                if (Glyph == Glyph.Back)
                {
                    float s = Theme.Sf(6);
                    g.DrawLines(pen, new PointF[] { new PointF(cx + s / 2, cy - s), new PointF(cx - s / 2, cy), new PointF(cx + s / 2, cy + s) });
                    return;
                }
                // шестерёнка: кольцо и 8 зубцов
                float r1 = Theme.Sf(6.2f), r2 = Theme.Sf(8.6f), rc = Theme.Sf(2.6f);
                g.DrawEllipse(pen, cx - r1, cy - r1, r1 * 2, r1 * 2);
                g.DrawEllipse(pen, cx - rc, cy - rc, rc * 2, rc * 2);
                for (int i = 0; i < 8; i++)
                {
                    double a = i * Math.PI / 4;
                    g.DrawLine(pen, cx + (float)Math.Cos(a) * r1, cy + (float)Math.Sin(a) * r1, cx + (float)Math.Cos(a) * r2, cy + (float)Math.Sin(a) * r2);
                }
            }
        }
    }

    // Переключатель. Сам не переключается: что делать по нажатию, решает окно.
    class Switch : DrawnControl
    {
        bool on;
        public Color OnColor = Theme.Accent;
        public bool Checked { get { return on; } set { if (on != value) { on = value; Invalidate(); } } }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Prep(e);
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            float rad = r.Height / 2;
            Color track = on ? OnColor : Theme.SwitchOff;
            if (hover && Enabled) track = Theme.Mix(track, Color.White, 0.08f);
            using (GraphicsPath p = Theme.Round(r, rad))
            using (SolidBrush b = new SolidBrush(Dim(track, Enabled)))
                g.FillPath(b, p);
            float pad = r.Height * 0.125f;
            float k = r.Height - pad * 2;
            float x = on ? r.Right - pad - k : r.X + pad;
            using (SolidBrush b = new SolidBrush(Dim(on ? Theme.OnAccent : Theme.Icon, Enabled)))
                g.FillEllipse(b, x, r.Y + pad, k, k);
            FocusRing(g, rad);
        }
    }

    // Плитка «для чего обход»: включено — сплошная рамка, выключено — пунктир. Selected — рамка цвета акцента (мастер).
    class Tile : DrawnControl
    {
        bool on;
        string sub = "";
        Color subColor = Theme.Sub;
        public bool Selected;
        public Font TitleFont = Theme.FB(15);
        public Font SubFont = Theme.F(12);

        public bool On { get { return on; } set { on = value; Invalidate(); } }
        public string Sub { get { return sub; } set { sub = value ?? ""; Invalidate(); } }
        public Color SubColor { get { return subColor; } set { subColor = value; Invalidate(); } }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Prep(e);
            float rad = Theme.Sf(12);
            if (on)
            {
                float w = Selected ? Theme.Sf(2) : 1;
                RectangleF r = new RectangleF(w / 2, w / 2, Width - w - 0.5f, Height - w - 0.5f);
                using (GraphicsPath p = Theme.Round(r, rad))
                {
                    using (SolidBrush b = new SolidBrush(hover && Enabled ? Theme.Mix(Theme.Panel, Color.White, 0.04f) : Theme.Panel)) g.FillPath(b, p);
                    using (Pen pen = new Pen(Dim(Selected ? Theme.Accent : Theme.Border, Enabled), w)) g.DrawPath(pen, p);
                }
            }
            else
            {
                RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
                using (GraphicsPath p = Theme.Round(r, rad))
                {
                    if (hover && Enabled) using (SolidBrush b = new SolidBrush(Theme.Mix(Theme.Bg, Color.White, 0.03f))) g.FillPath(b, p);
                    using (Pen pen = new Pen(Dim(Theme.SwitchOff, Enabled)))
                    {
                        pen.DashPattern = new float[] { 3, 3 };
                        g.DrawPath(pen, p);
                    }
                }
            }
            int px = Theme.S(14), py = Theme.S(11);
            TextRenderer.DrawText(g, Text, TitleFont, new Rectangle(px, py, Width - px * 2, Height / 2), Dim(Theme.Text, Enabled),
                TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            TextRenderer.DrawText(g, sub, SubFont, new Rectangle(px, Height / 2, Width - px * 2, Height / 2 - py + Theme.S(2)), Dim(subColor, Enabled),
                TextFormatFlags.Left | TextFormatFlags.Bottom | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            FocusRing(g, rad);
        }
    }

    // Галочка с подписью (мастер: «Ещё включится»)
    class CheckRow : DrawnControl
    {
        bool on = true;
        public bool Checked { get { return on; } set { on = value; Invalidate(); } }

        public CheckRow() { Font = Theme.F(14); }

        protected override void OnClick(EventArgs e) { on = !on; Invalidate(); base.OnClick(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Prep(e);
            float s = Theme.Sf(18), y = (Height - s) / 2;
            RectangleF r = new RectangleF(0.5f, y, s, s);
            using (GraphicsPath p = Theme.Round(r, Theme.Sf(4)))
            {
                if (on) using (SolidBrush b = new SolidBrush(Theme.Accent)) g.FillPath(b, p);
                else using (Pen pen = new Pen(hover ? Theme.Icon : Theme.Muted, Theme.Sf(1.4f))) g.DrawPath(pen, p);
            }
            if (on)
                using (Pen pen = new Pen(Theme.OnAccent, Theme.Sf(2)))
                {
                    pen.StartCap = pen.EndCap = LineCap.Round;
                    g.DrawLines(pen, new PointF[] { new PointF(r.X + s * 0.24f, y + s * 0.52f), new PointF(r.X + s * 0.43f, y + s * 0.7f), new PointF(r.X + s * 0.77f, y + s * 0.3f) });
                }
            int tx = Theme.S(28);
            TextRenderer.DrawText(g, Text, Font, new Rectangle(tx, 0, Width - tx, Height), Theme.Text,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            if (Focused && ShowFocusCues)
                using (Pen pen = new Pen(Theme.Link)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        }
    }

    class Bar : Control
    {
        int value;
        public Color Fill = Theme.Accent;
        public int Value { get { return value; } set { this.value = Math.Max(0, Math.Min(100, value)); Invalidate(); } }

        public Bar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (SolidBrush b = new SolidBrush(Parent != null ? Parent.BackColor : Theme.Panel)) g.FillRectangle(b, ClientRectangle);
            RectangleF r = new RectangleF(0, 0, Width - 0.5f, Height - 0.5f);
            using (GraphicsPath p = Theme.Round(r, Height / 2f))
            using (SolidBrush b = new SolidBrush(Theme.Btn)) g.FillPath(b, p);
            if (value > 0)
            {
                RectangleF f = new RectangleF(0, 0, Math.Max(Height, (Width - 0.5f) * value / 100f), Height - 0.5f);
                using (GraphicsPath p = Theme.Round(f, Height / 2f))
                using (SolidBrush b = new SolidBrush(Fill)) g.FillPath(b, p);
            }
        }
    }

    // Скруглённая панель (карточка). Рисует свой фон; дочерние элементы получают её цвет фона.
    class Card : Panel
    {
        public Color Fill = Theme.Panel;
        public Color BorderColor = Color.Empty;
        public int Radius = 12;

        public Card()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Panel;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (SolidBrush b = new SolidBrush(Parent != null ? Parent.BackColor : Theme.Bg)) g.FillRectangle(b, ClientRectangle);
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            using (GraphicsPath p = Theme.Round(r, Theme.Sf(Radius)))
            {
                using (SolidBrush b = new SolidBrush(Fill)) g.FillPath(b, p);
                if (BorderColor != Color.Empty) using (Pen pen = new Pen(BorderColor)) g.DrawPath(pen, p);
            }
        }
    }

    // Значок результата: круг с галочкой, восклицательным знаком или крестиком
    class ResultIcon : Control
    {
        public string Kind = "ok";   // ok | warn | bad

        public ResultIcon()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (SolidBrush b = new SolidBrush(Parent != null ? Parent.BackColor : Theme.Bg)) g.FillRectangle(b, ClientRectangle);
            Color fg = Kind == "ok" ? Theme.Accent : Kind == "warn" ? Theme.Amber : Theme.Red;
            Color bg = Kind == "ok" ? Theme.AccentDim : Kind == "warn" ? Theme.AmberDim : Theme.RedDim;
            using (SolidBrush b = new SolidBrush(bg)) g.FillEllipse(b, 0, 0, Width - 1, Height - 1);
            float w = Width, h = Height;
            using (Pen pen = new Pen(fg, Theme.Sf(3)))
            {
                pen.StartCap = pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                if (Kind == "ok")
                    g.DrawLines(pen, new PointF[] { new PointF(w * 0.3f, h * 0.52f), new PointF(w * 0.45f, h * 0.66f), new PointF(w * 0.71f, h * 0.36f) });
                else if (Kind == "warn")
                {
                    g.DrawLine(pen, w / 2, h * 0.3f, w / 2, h * 0.56f);
                    using (SolidBrush b = new SolidBrush(fg)) g.FillEllipse(b, w / 2 - Theme.Sf(2.2f), h * 0.67f, Theme.Sf(4.4f), Theme.Sf(4.4f));
                }
                else
                {
                    g.DrawLine(pen, w * 0.36f, h * 0.36f, w * 0.64f, h * 0.64f);
                    g.DrawLine(pen, w * 0.64f, h * 0.36f, w * 0.36f, h * 0.64f);
                }
            }
        }
    }

    // Цвета тёмного меню (у часов, выбор стратегии и интервала)
    class DarkMenuColors : ProfessionalColorTable
    {
        public override Color ToolStripDropDownBackground { get { return Theme.Panel; } }
        public override Color MenuBorder { get { return Theme.Border; } }
        public override Color MenuItemBorder { get { return Theme.Btn; } }
        public override Color MenuItemSelected { get { return Theme.Btn; } }
        public override Color MenuItemSelectedGradientBegin { get { return Theme.Btn; } }
        public override Color MenuItemSelectedGradientEnd { get { return Theme.Btn; } }
        public override Color MenuItemPressedGradientBegin { get { return Theme.Btn; } }
        public override Color MenuItemPressedGradientEnd { get { return Theme.Btn; } }
        public override Color ImageMarginGradientBegin { get { return Theme.Panel; } }
        public override Color ImageMarginGradientMiddle { get { return Theme.Panel; } }
        public override Color ImageMarginGradientEnd { get { return Theme.Panel; } }
        public override Color SeparatorDark { get { return Theme.Sep; } }
        public override Color SeparatorLight { get { return Theme.Panel; } }
        public override Color CheckBackground { get { return Theme.AccentDim; } }
        public override Color CheckSelectedBackground { get { return Theme.AccentDim; } }
        public override Color CheckPressedBackground { get { return Theme.AccentDim; } }
    }

    class DarkMenuRenderer : ToolStripProfessionalRenderer
    {
        public DarkMenuRenderer() : base(new DarkMenuColors()) { RoundedEdges = false; }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            if (e.Item is ToolStripMenuItem) e.TextColor = e.Item.Enabled ? Theme.Text : Theme.Muted;
            base.OnRenderItemText(e);
        }

        protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = e.ImageRectangle;
            using (Pen pen = new Pen(Theme.Accent, Theme.Sf(2)))
            {
                pen.StartCap = pen.EndCap = LineCap.Round;
                g.DrawLines(pen, new PointF[] {
                    new PointF(r.X + r.Width * 0.2f, r.Y + r.Height * 0.52f),
                    new PointF(r.X + r.Width * 0.42f, r.Y + r.Height * 0.72f),
                    new PointF(r.X + r.Width * 0.8f, r.Y + r.Height * 0.3f) });
            }
        }
    }

    static class Menus
    {
        public static ContextMenuStrip New()
        {
            ContextMenuStrip m = new ContextMenuStrip();
            m.Renderer = new DarkMenuRenderer();
            m.BackColor = Theme.Panel;
            m.ForeColor = Theme.Text;
            m.Font = Theme.F(14);
            m.ShowImageMargin = false;
            return m;
        }

        public static ToolStripMenuItem Item(ContextMenuStrip m, string text, EventHandler click)
        {
            ToolStripMenuItem i = new ToolStripMenuItem(text);
            i.ForeColor = Theme.Text;
            i.Padding = new Padding(0, Theme.S(3), 0, Theme.S(3));
            if (click != null) i.Click += click;
            m.Items.Add(i);
            return i;
        }
    }
}
