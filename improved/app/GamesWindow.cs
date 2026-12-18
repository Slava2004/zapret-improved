using System;
using System.IO;
using System.Drawing;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ZapretImproved
{
    internal sealed class GamesWindow : Form
    {
        readonly GameMonitor monitor;
        internal readonly Button PortsButton;
        readonly Label portsStatus;
        internal event Action LibraryChanged;

        internal void SetPorts(string status, bool failed, bool busy)
        {
            portsStatus.Text = "Общий режим игровых портов · " + status;
            portsStatus.ForeColor = failed ? Theme.Red : Theme.Sub;
            PortsButton.Enabled = !busy;
        }

        internal void FocusGame(GameProfile game)
        {
            if (!monitor.Games.Contains(game)) return;
            filter.Clear();
            favorites.Checked = false;
            Rebuild(game);
            ShowProfile(false);
        }
        readonly GameCard[] cards=new GameCard[3];
        readonly Label[,] cells=new Label[3,5];
        readonly Label[] addresses=new Label[3];
        System.Collections.Generic.List<GameProfile> games;
        Button prev,next,profile,remove;
        Label graphTitle,graphInfo,last,empty;
        Control[] editors,detailControls;
        int offset;
        bool editing;
        TextBox filter, ip;
        ComboBox policy, site;
        Button sessions;
        GameSession historyChoice;
        Label title, file, info, probe, advice, error;
        CheckBox favorites;
        Button scan, star, test, apply, bind;
        Panel plot;
        GameProfile Current { get; set; }
        GameSession example;
        GameSession Selected { get { return historyChoice ?? example; } }


        T Put<T>(T c, int x,int y,int width,int height,string text) where T:Control
        {
            c.Font = Theme.F(13);
            c.SetBounds(Theme.S(x),Theme.S(y),Theme.S(width),Theme.S(height));
            c.Text = text; c.BackColor = c is Label ? Theme.Bg : Theme.Panel; c.ForeColor = Theme.Text;
            var combo = c as ComboBox;
            if (combo != null) { combo.DropDownStyle = ComboBoxStyle.DropDownList; combo.FlatStyle = FlatStyle.Flat; }
            var b = c as Button;
            if (b != null) { b.FlatStyle = FlatStyle.Flat; b.FlatAppearance.BorderColor = Theme.Border; b.UseVisualStyleBackColor=false; }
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
            Put(new Label(),16,13,136,32,"Мои игры").Font = Theme.FB(21);
            filter = Put(new TextBox(),156,17,173,26,"");
            filter.AccessibleName = "Поиск игр";
            filter.HandleCreated += delegate { Theme.Cue(filter,"Поиск игр"); };
            favorites = Put(new CheckBox(),339,12,119,32,"Избранное");
            favorites.BackColor=Theme.Bg;
            scan = Put(new Button(),466,10,106,34,"Найти игры");
            Put(new Button(),580,10,96,34,"+  EXE").Click += delegate { Pick(null); };
            prev=Put(new Button(),684,10,36,34,"‹");
            next=Put(new Button(),728,10,36,34,"›");
            prev.AccessibleName="Предыдущие игры";
            next.AccessibleName="Следующие игры";
            prev.Click+=delegate { Choose(Math.Max(0,offset-3)); };
            next.Click+=delegate { Choose(offset+3); };
            for(int i=0;i<3;i++)
            {
                int index=i;
                cards[i]=Put(new GameCard(),16+253*i,56,242,128,"");
                cards[i].Click+=delegate { Choose(offset+index); };
            }
            empty = Put(new Label(),16,56,748,128,"");
            empty.TextAlign=ContentAlignment.MiddleCenter;
            title = Put(new Label(),16,199,258,33,""); title.Font=Theme.FB(18);
            star=Put(new Button(),278,195,40,34,"☆");
            star.AccessibleName="Избранное";
            sessions=Put(new Button(),331,195,205,34,"");
            sessions.AccessibleName="Сессия";
            profile=Put(new Button(),546,195,96,34,"Профиль");
            profile.Click+=delegate { ShowProfile(!editing); };
            test=Put(new Button(),652,195,112,34,"Проверить");
            test.BackColor=Theme.Accent;
            test.ForeColor=Theme.OnAccent;
            var metrics=Put(new Card { Radius=17 },16,241,478,218,"");
            var graph=Put(new Card { Radius=17 },506,241,258,218,"");
            detailControls=new Control[]{metrics,graph};
            Caption(metrics,14,12,440,23,"Диагностика соединения",15,true);
            string[] headings={"Узел","Среднее","Пик","Джиттер","Пропуски"};
            int[] x={14,163,240,300,382,465};
            for(int j=0;j<5;j++)
            {
                var h=Caption(metrics,x[j],41,x[j+1]-x[j],19,headings[j],12,false);
                if (j>0) h.TextAlign=ContentAlignment.MiddleRight;
                for(int i=0;i<3;i++)
                {
                    cells[i,j]=Caption(metrics,x[j],64+i*49,x[j+1]-x[j],24,"—",13,true);
                    if (j>0) cells[i,j].TextAlign=ContentAlignment.MiddleRight;
                }
            }
            for(int i=0;i<3;i++) addresses[i]=Caption(metrics,14,86+i*49,445,18,"",12,false);
            graphTitle=Caption(graph,14,12,230,24,"Пинг",15,true);
            last=Caption(graph,12,38,227,40,"—",26,true);
            last.ForeColor=Theme.Accent;
            plot=new Panel{BackColor=Theme.Panel};
            plot.SetBounds(Theme.S(15),Theme.S(85),Theme.S(228),Theme.S(76));
            graph.Controls.Add(plot);
            plot.Paint+=Chart;
            graphInfo=Caption(graph,14,167,230,47,"",12,false);
            int before=Controls.Count;
            file = Put(new Label(),20,250,450,31,"");
            bind = Put(new Button(),472,244,138,32,"Выбрать EXE");
            remove = Put(new Button(),620,244,144,32,"Убрать игру");
            remove.Click += delegate { RemoveGame(); };
            Put(new Label(),20,295,226,20,"При запуске игры");
            Put(new Label(),270,295,234,20,"IPv4 сервера (необязательно)");
            Put(new Label(),520,295,230,20,"Сайт для проверки");
            policy = Put(new ComboBox(),20,321,234,28,"");
            policy.Items.AddRange(new string[]{"Не изменять","Только диагностика","Пауза на время игры","Пауза и диагностика"});
            ip = Put(new TextBox(),270,321,234,28,""); ip.AccessibleName="IPv4 сервера игры";
            site = Put(new ComboBox(),520,321,244,28,"");
            site.Items.Add("Без проверки сайта");
            foreach (string name in Paths.GameNames()) site.Items.Add(name);
            site.AccessibleName = "Сервис для проверки";
            apply = Put(new Button(),520,397,244,37,"Сохранить профиль");
            info = Put(new Label(),20,369,482,88,"Пауза затрагивает весь обход. При диагностике ICMP-пробы идут до шлюза, 77.88.8.8 и заданного сервера. Сайт проверяется вручную. Ответ сайта не подтверждает вход в игру.");
            info.ForeColor=Theme.Sub;
            editors=Controls.Cast<Control>().Skip(before).ToArray();
            probe=Put(new Label(),17,464,746,21,"");
            advice=Put(new Label(),17,486,746,40,"");
            advice.Font=Theme.FB(14);
            advice.ForeColor=Theme.Link;
            error=Put(new Label(),17,527,746,22,"");
            error.ForeColor=Theme.Amber;
            portsStatus=Put(new Label(),17,554,554,36,"");
            portsStatus.TextAlign=ContentAlignment.MiddleLeft;
            portsStatus.UseMnemonic=false;
            PortsButton=Put(new Button(),580,554,184,34,"Порты и сайты…");
            filter.TextChanged+=delegate { Rebuild(Current); };
            favorites.CheckedChanged+=delegate { Rebuild(Current); };
            sessions.Click += delegate { PickSession(); };
            scan.Click += delegate { scan.Enabled=false; monitor.Scan(); };
            bind.Click += delegate { Pick(Current); };
            star.Click += delegate { var g = Current; if (g != null) { g.Favorite = !g.Favorite; monitor.Save(); Rebuild(g); } };
            apply.Click += delegate { if(SaveProfile()) { ShowProfile(false); example=null; FillSessions(null); } };
            test.Click += delegate { CheckNow(); };
            monitor.Changed += RefreshData;
            FormClosed += delegate { monitor.Changed -= RefreshData; };
            Rebuild(null);
        }

        Label Caption(Control parent,int x,int y,int w,int h,string text,int size,bool bold)
        {
            var c=new Label {Text=text,AutoEllipsis=true,BackColor=Theme.Panel,UseMnemonic=false,
                Font=bold ? Theme.FB(size) : Theme.F(size),ForeColor=bold ? Theme.Text : Theme.Sub};
            c.SetBounds(Theme.S(x),Theme.S(y),Theme.S(w),Theme.S(h));
            parent.Controls.Add(c);
            return c;
        }

        void RemoveGame()
        {
            GameProfile g=Current;
            if(g==null || monitor.Active.ContainsKey(g)) return;
            if(MessageBox.Show(this,"Удалить профиль и историю «"+g.Name+"»? Файлы игры останутся на компьютере.",
                "Убрать из библиотеки",MessageBoxButtons.YesNo,MessageBoxIcon.Question,
                MessageBoxDefaultButton.Button2)!=DialogResult.Yes) return;
            monitor.Games.Remove(g);
            monitor.Save();
            Rebuild(null);
        }

        void ShowProfile(bool show)
        {
            editing=show;
            foreach(var c in editors) c.Visible=show;
            foreach(var c in detailControls) c.Visible=!show;
            profile.Text=show ? "Назад" : "Профиль";
        }

        void Rebuild(GameProfile selected)
        {
            games=monitor.OrderedGames().Where(g=>(!favorites.Checked || g.Favorite)
                && g.Name.IndexOf(filter.Text,StringComparison.OrdinalIgnoreCase)>=0)
                .ToList();
            if (LibraryChanged != null) LibraryChanged();
            Choose(Math.Max(0,games.IndexOf(selected)));
        }

        void UpdateCards()
        {
            for(int i=0;i<3;i++)
            {
                var game=offset+i<games.Count ? games[offset+i] : null;
                cards[i].Bind(game,game!=null && game==Current,game!=null && monitor.Active.ContainsKey(game));
            }
            prev.Enabled=offset>0;
            next.Enabled=offset+3<games.Count;
            empty.Visible=games.Count==0;
            empty.Text=monitor.Games.Count==0 ? "Нажмите «Найти игры» или добавьте EXE вручную." : "Ничего не найдено. Измените поиск или фильтр избранного.";
        }

        void Choose(int index)
        {
            if(index<0 || (index>=games.Count && games.Count>0)) return;
            var target=games.Count==0 ? null : games[index];
            offset=index/3*3;
            bool same=target!=null && target==Current;
            Current=target;
            UpdateCards();
            if(!same) SelectGame();
            else error.Text=monitor.Error;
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
                filter.Clear(); favorites.Checked=false; Rebuild(game); SelectGame(); ShowProfile(true);
            }
        }

        void SelectGame()
        {
            GameProfile g = Current;
            error.Text = monitor.Error;
            example = null;
            ShowProfile(false);
            foreach (Control c in new Control[]{profile,remove,bind,star,apply,test,ip,policy,site,sessions}) c.Enabled = g != null;
            if (g != null && monitor.Active.ContainsKey(g)) remove.Enabled = apply.Enabled = bind.Enabled = false;
            title.Text = g == null ? "Выберите или добавьте игру" : g.Name;
            file.Text = g == null ? "Нажмите «Найти установленные» или добавьте файл игры вручную." :
                g.Source + "  ·  " + (g.Exe.Length == 0 ? "Укажите EXE для автостарта профиля" : Path.GetFileName(g.Exe));
            star.Text = g!=null && g.Favorite ? "★" : "☆";
            ip.Text = g == null ? "" : g.Server;
            policy.SelectedIndex = g == null ? 0 : g.Mode;
            int group = g == null ? 0 : site.Items.IndexOf(g.Group);
            site.SelectedIndex = Math.Max(0,group);
            FillSessions(null);
        }

        void PickSession()
        {
            if (Current==null) return;
            var menu=new ContextMenuStrip();
            menu.Items.Add("Ручная проверка",null,delegate { historyChoice=null; Display(); });
            foreach(var session in Current.History)
            {
                var item=session;
                menu.Items.Add(item.ToString(),null,delegate { historyChoice=item; Display(); });
            }
            menu.Closed+=delegate { BeginInvoke((MethodInvoker)delegate { menu.Dispose(); }); };
            menu.Show(sessions,new Point(0,sessions.Height));
        }

        void FillSessions(GameSession keep)
        {
            historyChoice=Current==null ? null : Current.History.Contains(keep) ? keep :
                example==null ? Current.History.FirstOrDefault() : null;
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
            UpdateCards();
            if (Current == null) return;
            var g = Current;
            bool active = monitor.Active.ContainsKey(g);
            title.Text = (active ? "● " : "") + g.Name;
            remove.Enabled = apply.Enabled = bind.Enabled = !active;
            if (historyChoice!=null && !g.History.Contains(historyChoice)) FillSessions(null);
            else if (active && Selected==null) FillSessions(monitor.Active[g]);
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
            ShowProfile(false);
            example=sample; historyChoice=null; Display();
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
            sessions.Text=historyChoice==null ? "Ручная проверка  ▾" :
                (Current!=null && monitor.Active.ContainsKey(Current) && monitor.Active[Current]==s ?
                "Сейчас в игре" : s.Started.ToString("dd.MM   HH:mm"))+"    ▾";
            string[] nodes={"Шлюз","Внешний узел","Игровой сервер"};
            var measures=s==null ? null : new[]{s.Local,s.External,s.Match};
            string[] hosts=s==null ? null : new[]{s.Gateway,GameProbe.Reference,s.Server};
            for(int i=0;i<3;i++)
            {
                var m=s==null ? null : measures[i];
                cells[i,0].Text=nodes[i];
                bool ok=m!=null && m.Replies>0;
                cells[i,1].Text=ok ? (m.Sum/(double)m.Replies).ToString("0.#")+" мс" : "—";
                cells[i,2].Text=ok ? m.Peak+" мс" : "—";
                cells[i,3].Text=ok && m.Pairs>0 ? (m.Diff/(double)m.Pairs).ToString("0.#")+" мс" : "—";
                cells[i,4].Text=ok ? (100.0*(m.Count-m.Replies)/m.Count).ToString("0.#")+"%" : "—";
                cells[i,4].ForeColor=ok ? (m.Count==m.Replies ? Theme.Accent : Theme.Amber) : Theme.Sub;
                addresses[i].Text=s==null ? "" : hosts[i]=="" ? (i==0 ? "Шлюз не определён" : "IPv4 не указан в профиле") :
                    hosts[i]+"  ·  "+(m.Count==0 ? "нет проб" : !ok ? "нет ответов ICMP" : "ответов "+m.Replies+" из "+m.Count);
            }
            var series=s==null ? null : s.Server=="" ? s.External : s.Match;
            graphTitle.Text=s==null || s.Server=="" ? "Пинг до внешнего узла" : "Пинг до сервера игры";
            last.Text=series==null || series.Last<0 ? "—" : series.Last+" мс";
            graphInfo.Text=s==null ? "Нет данных" : "Последних проб: "+series.Trend.Count+"\nСерий пропусков: "+series.Gaps;
            probe.Text=s==null ? "Веб-сервис  ·  Нет результата" : "Веб-сервис  ·  "+
                (s.Site.Length==0 ? "не проверен" : s.Site)+"     •     "+TimeSpan.FromSeconds(s.Seconds).ToString(@"hh\:mm\:ss");
            advice.Text=s==null ? "Выбор игры не меняет обход. Для диагностики нажмите «Проверить»." : s.Advice();
            if(s!=null && s.Match.Replies>0 && s.Match.Replies<s.Match.Count &&
                s.Local.Replies>0 && s.Local.Replies==s.Local.Count && s.External.Replies>0 && s.External.Replies==s.External.Count)
                advice.Text="Пропуски только до узла игры. Сравните с показателями в матче — сервер может ограничивать ответы ICMP.";
            if(s!=null && s.Server!="" && s.Match.Count>0 && s.Match.Replies==0) last.Text="Нет ответа";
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
                e.Graphics.FillRectangle(a[i]<0 ? no : yes, i*step, plot.Height-h, Math.Max(1,step-1),h);
            }
        }
    }
}
