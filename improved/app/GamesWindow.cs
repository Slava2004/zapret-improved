using System;
using System.IO;
using System.Drawing;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ZapretImproved
{
    // Рабочая компоновка для проверки функций до выбора дизайна.
    internal sealed class GamesWindow : Form
    {
        readonly GameMonitor monitor;
        ListBox library;
        TextBox filter, ip;
        ComboBox policy, site, sessions;
        Label title, file, info, probe, advice, values, error;
        CheckBox favorites;
        Button scan, star, test, apply, bind;
        Panel plot;
        GameProfile Current { get { return library.SelectedItem as GameProfile; } }
        GameSession example;
        GameSession Selected { get { return sessions.SelectedIndex <= 0 ? example : sessions.SelectedItem as GameSession; } }
        bool loading;

        T Put<T>(T c, int x,int y,int width,int height,string text) where T:Control
        {
            c.Font = Theme.F(13);
            c.SetBounds(Theme.S(x),Theme.S(y),Theme.S(width),Theme.S(height));
            c.Text = text; c.BackColor = c is Label ? Theme.Bg : Theme.Panel; c.ForeColor = Theme.Text;
            var combo = c as ComboBox;
            if (combo != null) { combo.DropDownStyle = ComboBoxStyle.DropDownList; combo.FlatStyle = FlatStyle.Flat; }
            var b = c as Button;
            if (b != null) { b.FlatStyle = FlatStyle.Flat; b.FlatAppearance.BorderColor = Theme.Border; }
            var label = c as Label;
            if (label != null) label.AutoEllipsis = true;
            Controls.Add(c);
            return c;
        }

        public GamesWindow(GameMonitor model)
        {
            monitor = model;
            Text = "Игры • Запрет";
            AutoScaleMode = AutoScaleMode.None;
            StartPosition = FormStartPosition.CenterParent;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            ClientSize = new Size(Theme.S(780),Theme.S(600));
            BackColor = Theme.Bg;
            HandleCreated += delegate { Theme.DarkTitle(Handle); };
            Put(new Label(),16,14,230,30,"Мои игры").Font = Theme.FB(19);
            filter = Put(new TextBox(),16,52,224,26,"");
            filter.AccessibleName = "Поиск игр";
            filter.HandleCreated += delegate { Theme.Cue(filter,"Поиск по библиотеке"); };
            favorites = Put(new CheckBox(),16,84,224,28,"Только избранные");
            library = Put(new ListBox {IntegralHeight=false},16,120,224,330,"");
            library.AccessibleName = "Игры";
            var menu = new ContextMenuStrip();
            menu.Items.Add("Убрать из библиотеки", null, delegate {
                GameProfile g = Current;
                if (g == null || monitor.Active.ContainsKey(g)) return;
                if (MessageBox.Show(this, "Удалить профиль и историю «" + g.Name + "»? Файлы игры останутся на компьютере.",
                    "Убрать из библиотеки", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                    MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
                monitor.Games.Remove(g);
                monitor.Save();
                Rebuild(null);
            });
            library.ContextMenuStrip = menu;
            library.MouseDown += delegate(object sender, MouseEventArgs e) {
                if (e.Button == MouseButtons.Right) library.SelectedIndex = library.IndexFromPoint(e.Location);
            };
            scan = Put(new Button(),16,460,224,34,"Найти установленные");
            Put(new Button(),16,503,224,34,"Добавить EXE").Click += delegate { Pick(null); };
            error = Put(new Label(),16,546,224,49,"");
            error.ForeColor = Theme.Amber;
            title = Put(new Label(),258,14,360,32,""); title.Font = Theme.FB(18);
            star = Put(new Button(),624,10,140,33,"В избранное");
            file = Put(new Label(),258,52,365,37,"");
            bind = Put(new Button(),624,50,140,32,"Выбрать EXE");
            Put(new Label(),258,94,260,20,"При запуске игры").ForeColor = Theme.Sub;
            Put(new Label(),528,94,235,20,"IPv4 сервера • необязательно").ForeColor = Theme.Sub;
            policy = Put(new ComboBox(),258,116,260,28,"");
            policy.Items.AddRange(new string[]{"Не изменять","Только диагностика","Пауза на время игры","Пауза и диагностика"});
            ip = Put(new TextBox(),528,116,236,28,""); ip.AccessibleName="IPv4 сервера игры";
            site = Put(new ComboBox(),258,151,260,28,"");
            site.Items.Add("Без проверки сайта");
            foreach (string name in Paths.GameNames()) site.Items.Add(name);
            site.AccessibleName = "Сервис для проверки";
            apply = Put(new Button(),528,149,236,31,"Сохранить профиль");
            info = Put(new Label(),258,188,506,46,"Пауза затрагивает весь обход. Диагностика отправляет ICMP-пробы шлюзу, 77.88.8.8 и указанному IPv4. Сайт проверяется вручную.");
            info.ForeColor = Theme.Sub;
            sessions = Put(new ComboBox(),258,236,310,30,"");
            sessions.AccessibleName = "Выбор сессии";
            test = Put(new Button(),578,232,186,34,"Проверить сейчас");
            values = Put(new Label(),258,278,506,94,"");
            plot = Put(new Panel(),258,375,506,76,"");
            plot.Paint += Chart;
            probe = Put(new Label(),258,460,506,56,"");
            advice = Put(new Label(),258,518,506,72,"");
            advice.ForeColor = Theme.Link;
            filter.TextChanged += delegate { Rebuild(Current); };
            favorites.CheckedChanged += delegate { Rebuild(Current); };
            library.SelectedIndexChanged += delegate { if (!loading) SelectGame(); };
            sessions.SelectedIndexChanged += delegate { if (!loading) Display(); };
            scan.Click += delegate { scan.Enabled=false; monitor.Scan(); };
            bind.Click += delegate { Pick(Current); };
            star.Click += delegate { var g = Current; if (g != null) { g.Favorite = !g.Favorite; monitor.Save(); Rebuild(g); } };
            apply.Click += delegate { SaveProfile(); };
            test.Click += delegate { CheckNow(); };
            monitor.Changed += RefreshData;
            FormClosed += delegate { monitor.Changed -= RefreshData; };
            Rebuild(null);
        }

        void Rebuild(GameProfile selected)
        {
            loading = true;
            library.Items.Clear();
            foreach (var g in monitor.Games.Where(g => (!favorites.Checked || g.Favorite)
                && g.Name.IndexOf(filter.Text,StringComparison.OrdinalIgnoreCase)>=0)
                .OrderByDescending(g=>g.Favorite).ThenBy(g=>g.Name)) library.Items.Add(g);
            if (selected != null) library.SelectedItem = selected;
            if (library.SelectedIndex < 0 && library.Items.Count > 0) library.SelectedIndex = 0;
            loading = false;
            SelectGame();
        }

        void Pick(GameProfile game)
        {
            using (var d = new OpenFileDialog { Filter = "Приложения Windows|*.exe", CheckFileExists = true })
            {
                if (game != null && Directory.Exists(game.Folder)) d.InitialDirectory = game.Folder;
                if (d.ShowDialog(this) != DialogResult.OK) return;
                if (!d.FileName.EndsWith(".exe",StringComparison.OrdinalIgnoreCase) || d.FileName.StartsWith(@"\\"))
                { error.Text = "Выберите локальный EXE."; return; }
                var existing = monitor.Games.FirstOrDefault(x=>String.Equals(x.Exe,d.FileName,StringComparison.OrdinalIgnoreCase));
                if (existing != null) game = existing;
                else
                {
                    if (game == null)
                    {
                        game = new GameProfile { Name = Path.GetFileNameWithoutExtension(d.FileName), Source = "Вручную" };
                        monitor.Games.Add(game);
                    }
                    game.Exe = d.FileName;
                    game.Folder = Path.GetDirectoryName(d.FileName);
                    game.Mode = 0;
                    monitor.Save();
                }
                filter.Clear(); favorites.Checked=false; Rebuild(game);
            }
        }

        void SelectGame()
        {
            GameProfile g = Current;
            error.Text = monitor.Error;
            example = null;
            foreach (Control c in new Control[]{bind,star,apply,test,ip,policy,site,sessions}) c.Enabled = g != null;
            if (g != null && monitor.Active.ContainsKey(g)) apply.Enabled = bind.Enabled = false;
            title.Text = g == null ? "Выберите или добавьте игру" : g.Name;
            file.Text = g == null ? "Нажмите «Найти установленные» или добавьте файл игры вручную." :
                g.Source + "  ·  " + (g.Exe.Length == 0 ? "Укажите EXE для автостарта профиля" : Path.GetFileName(g.Exe));
            star.Text = g!=null && g.Favorite ? "★ В избранном" : "В избранное";
            ip.Text = g == null ? "" : g.Server;
            policy.SelectedIndex = g == null ? 0 : g.Mode;
            int group = g == null ? 0 : site.Items.IndexOf(g.Group);
            site.SelectedIndex = Math.Max(0,group);
            FillSessions(null);
        }

        void FillSessions(GameSession keep)
        {
            loading=true;
            sessions.Items.Clear();
            sessions.Items.Add("Ручная проверка");
            if (Current != null) foreach (var s in Current.History) sessions.Items.Add(s);
            sessions.SelectedIndex = keep != null && sessions.Items.Contains(keep) ? sessions.Items.IndexOf(keep) :
                sessions.Items.Count>1 && example==null ? 1 : 0;
            loading=false;
            Display();
        }

        void RefreshData()
        {
            if (IsDisposed) return;
            if (!scan.Enabled && !monitor.Scanning)
            {
                scan.Enabled=true;
                Rebuild(Current);
            }
            if (Current == null) return;
            var g = Current;
            bool active = monitor.Active.ContainsKey(g);
            title.Text = (active ? "● " : "") + g.Name;
            apply.Enabled = bind.Enabled = !active;
            if (sessions.Items.Count!=g.History.Count+1 || (g.History.Count>0 && sessions.Items[1]!=g.History[0]))
                FillSessions(Selected);
            else Display();
        }

        bool SaveProfile()
        {
            var g=Current;
            if (g==null || monitor.Active.ContainsKey(g)) return false;
            if (!GameProbe.ValidAddress(ip.Text.Trim())) { error.Text="Укажите один IPv4 или оставьте поле пустым."; return false; }
            if (policy.SelectedIndex>0 && !File.Exists(g.Exe)) { error.Text="Сначала выберите EXE игры."; return false; }
            g.Server=ip.Text.Trim();
            g.Mode=policy.SelectedIndex;
            g.Group=site.SelectedIndex>0 ? site.Text : "";
            monitor.Save();
            error.Text=monitor.Error.Length==0 ? "Профиль сохранён" : monitor.Error;
            return monitor.Error.Length==0;
        }

        async void CheckNow()
        {
            var g=Current;
            if (g==null) return;
            var address = ip.Text.Trim();
            if (!GameProbe.ValidAddress(address)) { error.Text="Проверьте адрес сервера."; return; }
            string group = site.SelectedIndex>0 ? site.Text : "";
            var sample=new GameSession{Server=address, Gateway=GameProbe.Router()};
            example=sample; sessions.SelectedIndex=0;
            test.Enabled=false;
            try
            {
                var service = Task.Run(()=>GameProbe.Service(group));
                for (int i=0;i<6;i++)
                {
                    var r=await Task.Run(()=>GameProbe.Sample(sample.Gateway,address));
                    if (IsDisposed || sample!=example) return;
                    GameMonitor.Record(sample,r);
                    sample.Seconds=(int)(DateTime.Now-sample.Started).TotalSeconds;
                    Display();
                    if (i<5) await Task.Delay(1000);
                }
                sample.Site=await service;
                if (IsDisposed || sample!=example) return;
                Display();
            }
            catch { if (!IsDisposed) error.Text="Проверка прервана."; }
            finally { if (!IsDisposed && example==sample) test.Enabled=true; }
        }

        void Display()
        {
            var s=Selected;
            if (s==null)
            {
                values.Text = "Данных пока нет. Выберите игру и нажмите «Проверить сейчас».";
                probe.Text = advice.Text = "";
            }
            else
            {
                values.Text="Среднее / пик  ·  джиттер  ·  без ответа  ·  серии пропусков\n"+
                    "Шлюз     "+s.Local.Summary()+"\nВнешний узел     "+s.External.Summary()+
                    "\nСервер игры     "+s.Match.Summary();
                probe.Text=(s.Server=="" ? "График до 77.88.8.8" : "График до "+s.Server)+"  ·  "+
                    s.Seconds+" с  ·  "+s.Site+"\nСерия — от трёх пропусков после ответа. HTTP не проверяет вход.";
                advice.Text=s.Advice();
            }
            plot.Invalidate();
        }

        void Chart(object sender, PaintEventArgs e)
        {
            var s=Selected;
            if (s==null) return;
            var a=(s.Server=="" ? s.External : s.Match).Trend;
            if (a.Count==0) return;
            float peak=Math.Max(1,a.Max()), step=plot.Width/(float)Math.Max(12,a.Count);
            using (var yes = new SolidBrush(Theme.Accent))
            using (var no = new SolidBrush(Theme.Amber))
            for(int i=0;i<a.Count;i++)
            {
                float h = a[i]<0 ? 6 : 2+(plot.Height-6)*a[i]/peak;
                e.Graphics.FillRectangle(a[i]<0 ? no : yes, i*step, plot.Height-h, Math.Max(1,step-2),h);
            }
        }
    }
}
