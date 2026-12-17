using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace ZapretImproved
{
    internal sealed class GameCard : DrawnControl
    {
        public GameProfile Game;
        public bool Active, Selected;

        public void Bind(GameProfile game, bool selected, bool active)
        {
            Game = game;
            Selected = selected;
            Active = active;
            Visible = game != null;
            if (game != null)
            {
                AccessibleName = game.Name + " · " + game.Source;
                AccessibleDescription = (selected ? "Выбрано. " : "") + (active ? "Идёт сессия" : "");
                AccessibleRole = AccessibleRole.PushButton;
            }
            Invalidate();
        }

        static void Shape(Graphics g, Color color, params int[] coords)
        {
            Point[] points = new Point[coords.Length/2];
            for (int i=0; i<points.Length; i++) points[i] = new Point(coords[2*i], coords[2*i+1]);
            using (var brush = new SolidBrush(color)) g.FillPolygon(brush, points);
        }

        // Локальные иллюстрации для игр без загруженных обложек.
        static void Landscape(Graphics g, int kind)
        {
            Color[] sky = { Color.FromArgb(245,145,73), Color.FromArgb(144,75,151), Color.FromArgb(40,147,202) };
            Color[] baseColor = { Color.FromArgb(84,42,46), Color.FromArgb(48,29,79), Color.FromArgb(11,63,90) };
            using (var b = new LinearGradientBrush(new Point(0,0), new Point(0,134), sky[kind], baseColor[kind]))
                g.FillRectangle(b,0,0,244,131);
            using (var sun = new SolidBrush(new Color[]{Color.PeachPuff,Color.LightPink,Color.PaleTurquoise}[kind]))
                g.FillEllipse(sun,139,14,55,55);
            Shape(g,Color.FromArgb(110,baseColor[kind]),0,69,55,25,103,71,143,45,177,71,228,22,244,35,244,120,0,120);
            Color front = baseColor[kind];
            if (kind==0)
            {
                Shape(g,front,0,43,33,43,33,57,79,57,79,36,98,36,98,72,137,72,137,47,218,47,218,28,244,28,244,119,0,119);
                using (var b = new SolidBrush(sky[0])) { g.FillEllipse(b,159,56,35,37); g.FillRectangle(b,159,74,35,24); }
            }
            else if (kind==1)
            {
                Shape(g,front,0,40,44,68,124,84,143,37,151,53,163,14,173,54,183,35,196,81,244,44,244,120,0,120);
                Shape(g,Color.Salmon,157,63,163,46,170,63,163,83);
            }
            else
            {
                Shape(g,front,0,49,100,92,177,72,244,55,244,124,0,124);
                for (int i=0; i<6; i++)
                {
                    int x=137+i*19, y=82-i*3;
                    Shape(g,front,x-15,y,x,y-25-(i%3)*12,x+15,y);
                }
                Shape(g,Color.LightSkyBlue,108,115,174,88,157,81,184,74,168,81,193,90,152,115);
            }
            using (var shade = new LinearGradientBrush(new Point(0,44),new Point(0,137),
                Color.FromArgb(0,8,15,28),Color.FromArgb(248,8,15,28))) g.FillRectangle(shade,0,44,244,84);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g=Prep(e);
            if(Game==null) return;
            float radius=Theme.Sf(17);
            var rect=new RectangleF(1.5f,1.5f,Width-3,Height-3);
            using(var path=Theme.Round(rect,radius))
            {
                var old=g.Save();
                g.SetClip(path);
                g.ScaleTransform(Width/244f,Height/128f);
                string name=Game.Name.ToLowerInvariant();
                int kind=name.Contains("counter-strike") ? 0 : name.Contains("dota") ? 1 :
                    name.Contains("fortnite") ? 2 : (Game.Name.GetHashCode() & 0x7fffffff)%3;
                Landscape(g,kind);
                if (Selected)
                {
                    g.FillEllipse(Brushes.White,205,12,24,24);
                    using(var pen=new Pen(Color.FromArgb(10,98,76),2.6f))
                        g.DrawLines(pen,new Point[]{new Point(211,24),new Point(216,29),new Point(224,19)});
                }
                g.Restore(old);
                using (var pen = new Pen(Selected ? Theme.Accent : hover ? Theme.Link : Theme.Border,Selected ? Theme.Sf(2.5f) : 1))
                    g.DrawPath(pen,path);
            }
            var flags=TextFormatFlags.SingleLine|TextFormatFlags.EndEllipsis|TextFormatFlags.NoPrefix|TextFormatFlags.VerticalCenter;
            using (Font title=Theme.FB(19))
            using (Font detail=Theme.F(13))
            {
                TextRenderer.DrawText(g, Game.Name,title,new Rectangle(Theme.S(12),Theme.S(65),Width-Theme.S(24),Theme.S(30)),Color.White,flags);
                TextRenderer.DrawText(g,(Game.Favorite ? "★  " : "")+Game.Source+(Active ? "  ·  В игре" : ""),detail,
                    new Rectangle(Theme.S(13),Theme.S(92),Width-Theme.S(26),Theme.S(24)),Color.White,flags);
            }
            FocusRing(g,radius);
        }
    }
}
