using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ZapretImproved
{
    internal sealed class GameMonitor
    {
        public readonly List<GameProfile> Games;
        public readonly Dictionary<GameProfile, GameSession> Active = new Dictionary<GameProfile,GameSession>();
        public event Action Changed;
        public string Error = "";
        public bool Ready, Scanning;
        bool polling, readOnly;
        DateTime lastSave;

        internal GameMonitor(List<GameProfile> data) { Games = data; Ready = true; }

        public GameMonitor()
        {
            try { Games = GameLibrary.Load(GameLibrary.Store); }
            catch
            {
                Games = new List<GameProfile>();
                Error = "Не удалось прочитать профили. Файл сохранён без изменений.";
                readOnly = true;
            }
        }

        public IEnumerable<GameProfile> OrderedGames()
        {
            return Games.OrderByDescending(g => g.Favorite).ThenBy(g => g.Name);
        }

        public void Save()
        {
            if (readOnly) return;
            try { GameLibrary.Save(GameLibrary.Store, Games); Error = ""; lastSave = DateTime.Now; }
            catch { Error = "Не удалось сохранить игровые профили."; }
        }

        public async void Scan()
        {
            if (Scanning || readOnly) { if (Changed != null) Changed(); return; }
            Scanning = true;
            try
            {
                var found = await Task.Run(() => GameLibrary.Discover());
                foreach (var g in found)
                    if (!Games.Any(old => String.Equals(old.Folder,g.Folder,StringComparison.OrdinalIgnoreCase)
                        || (g.Exe.Length > 0 && String.Equals(old.Exe,g.Exe,StringComparison.OrdinalIgnoreCase)))) Games.Add(g);
                Save();
            }
            catch { Error = "Не удалось прочитать библиотеку игр."; }
            finally { Scanning = false; if (Changed != null) Changed(); }
        }

        internal static void Record(GameSession s, int[] sample)
        {
            if (s.Gateway.Length > 0) s.Local.Record(sample[0]);
            s.External.Record(sample[1]);
            if (s.Server.Length > 0) s.Match.Record(sample[2]);
        }

        public bool WantsPause { get { return Active.Keys.Any(g => (g.Mode & 2) != 0); } }

        public async void Poll()
        {
            if (polling) return;
            if (Active.Count == 0 && !Games.Any(g => g.Mode > 0)) { Ready = true; return; }
            polling = true;
            try
            {
                var configured = Games.Where(g => g.Mode > 0 && g.Exe.Length > 0).ToDictionary(g=>g,g=>g.Exe);
                var running = await Task.Run(() => configured.Where(pair => GameProbe.Running(pair.Value)).Select(pair=>pair.Key).ToList());
                running.RemoveAll(g => !Games.Contains(g) || g.Mode == 0 || g.Exe != configured[g]);
                bool changed = false;
                DateTime now = DateTime.Now;
                foreach (var entry in Active)
                    entry.Value.Seconds = Math.Max(0,(int)(now-entry.Value.Started).TotalSeconds);
                foreach (var game in Active.Keys.Except(running).ToList())
                {
                    Active.Remove(game);
                    changed = true;
                }
                foreach (var game in running)
                {
                    if (Active.ContainsKey(game)) continue;
                    var session = new GameSession { Server = game.Server, Gateway = GameProbe.Router() };
                    Active.Add(game,session);
                    game.History.Insert(0,session);
                    if (game.History.Count > 20) game.History.RemoveRange(20,game.History.Count-20);
                    changed = true;
                }
                Ready = true;
                if (changed) Save();
                foreach (var session in Active.Where(k => (k.Key.Mode & 1) != 0).Select(k=>k.Value).ToList())
                {
                    int[] sample = await Task.Run(() => GameProbe.Sample(session.Gateway,session.Server));
                    Record(session,sample);
                }
                if (Active.Count > 0 && (now-lastSave).TotalSeconds >= 60) Save();
                if (Changed != null) Changed();
            }
            catch { Error = "Не удалось обновить состояние игр."; }
            finally { polling = false; }
        }
    }

    partial class MainForm
    {
        GameMonitor gamesMonitor;
        GamesWindow gamesWindow;
        bool pauseRequested;
        DateTime retryGamePause;

        void UpdateGamesRow()
        {
            var first = gamesMonitor.OrderedGames().FirstOrDefault();
            int count = gamesMonitor.Games.Count;
            tGames.On = count > 0;
            tGames.SubColor = Theme.Sub;
            tGames.Sub = count == 0 ? "Добавить игру ›" :
                first.Name + (count > 1 ? " и ещё " + (count-1) : "") + " ›";
            tGames.AccessibleDescription = tGames.Sub;
        }

        ContextMenuStrip GameShortcuts()
        {
            var menu = Menus.New();
            Menus.Item(menu, "Открыть библиотеку", delegate { OpenGames(); });
            menu.Items.Add(new ToolStripSeparator());
            foreach (var game in gamesMonitor.OrderedGames())
            {
                var target = game;
                var name = game.ToString();
                if (name.Length > 48) name = name.Substring(0, 47) + "…";
                var item = Menus.Item(menu, name.Replace("&", "&&"), delegate { OpenGames(target); });
                item.ToolTipText = game.Name + " · " + game.Source;
            }
            return menu;
        }

        void ShowGameShortcuts()
        {
            if (gamesMonitor.Games.Count == 0) { OpenGames(); return; }
            var menu = GameShortcuts();
            menu.Closed += delegate { BeginInvoke((MethodInvoker)delegate { menu.Dispose(); }); };
            menu.Show(tGames, new System.Drawing.Point(0, tGames.Height));
        }

        void OpenGames(GameProfile selected = null)
        {
            if (gamesMonitor == null) return;
            if (gamesWindow == null || gamesWindow.IsDisposed)
            {
                gamesWindow = new GamesWindow(gamesMonitor);
                gamesWindow.PortsButton.Click += delegate { ChangeGamePorts(); };
                gamesWindow.LibraryChanged += UpdateGamesRow;
                gamesWindow.Show(this);
            }
            else { gamesWindow.Show(); gamesWindow.WindowState = FormWindowState.Normal; gamesWindow.Activate(); }
            if (selected != null) gamesWindow.FocusGame(selected);
            UpdateGamePorts(Settings.Load(), ParseSummary());
        }

        internal static string GameAction(bool playing, bool requested, string reason, bool enabled, bool vpn)
        {
            if (reason == "game") return playing ? null : vpn ? "vpnpause" : "resume";
            return playing && !requested && reason == "" && enabled && !vpn ? "gamepause" : null;
        }

        bool UpdateGamePause(Settings settings, bool vpn)
        {
            if (gamesMonitor == null || !gamesMonitor.Ready) return false;
            bool playing = gamesMonitor.WantsPause;
            string reason = PauseLogic.Reason(settings);
            if (!playing) pauseRequested = false;
            if (playing && reason == "game")
            {
                pauseRequested = true;
                DateTime? until = settings.Date("pausedUntil");
                if (!until.HasValue || until.Value < DateTime.Now.AddMinutes(2))
                    Settings.Save(new Dictionary<string,object> { { "pausedUntil", DateTime.Now.AddMinutes(3).ToString("o") } });
                return true;
            }
            string act = GameAction(playing, pauseRequested, reason,
                settings.B("wantedOn",false) && settings.Strategy.Length > 0,
                vpn && settings.B("vpnPause",false) && !settings.B("vpnOverride",false));
            if (act == null) return false;
            if (DateTime.Now < retryGamePause) return true;
            if (act == "gamepause")
            {
                if (!ZapretState.Get().ServiceRunning) return false;
                pauseRequested = true;
            }
            retryGamePause = DateTime.Now.AddSeconds(4);
            StartTask(act,"game",act == "gamepause" ? "Игровая пауза" :
                act == "vpnpause" ? "Пауза при VPN" : "Игра закрыта, продолжаю работу",true);
            taskAuto = true;
            return true;
        }
    }
}
