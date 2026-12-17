// «Улучшенный запрет» — общие вещи для окна и сторожа: пути, настройки, журнал, блокировки, состояние обхода.
// Всё, что меняет систему (служба, задачи Планировщика, DNS, прокси), по-прежнему делают скрипты PowerShell
// (improved\task.ps1 и др.). Здесь — только чтение состояния и запись нескольких полей настроек для сторожа.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace ZapretImproved
{
    static class Paths
    {
        public static readonly string Root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        public static readonly string Improved = Path.Combine(Root, "improved");
        public static readonly string SettingsFile = Path.Combine(Improved, "settings.json");
        public static readonly string LogFile = Path.Combine(Improved, "journal.log");
        public static readonly string LastPickFile = Path.Combine(Improved, "last-autopick.txt");
        public static readonly string TargetsFile = Path.Combine(Improved, "targets.txt");
        public static readonly string HistoryFile = Path.Combine(Improved, "history.log");
        public static readonly string GamesFile = Path.Combine(Improved, "games.txt");

        // игры для выбора: первая колонка games.txt, по порядку
        public static List<string> GameNames()
        {
            List<string> r = new List<string>();
            try
            {
                foreach (string l in File.ReadAllLines(GamesFile, Encoding.UTF8))
                {
                    string t = l.Trim();
                    if (t.Length == 0 || t.StartsWith("#") || t.IndexOf('|') < 0) continue;
                    string g = t.Substring(0, t.IndexOf('|')).Trim();
                    if (g.Length > 0 && g.IndexOf(',') < 0 && !r.Contains(g)) r.Add(g);
                }
            }
            catch { }
            return r;
        }
        public static readonly string TaskScript = Path.Combine(Improved, "task.ps1");
        public static readonly string ServiceName = "zapret";
        public static readonly string WatchdogTask = "Zapret Watchdog (улучшенный запрет)";
        public static readonly string UpdateTask = "Zapret AutoUpdate (улучшенный запрет)";
        public static readonly string TrayTask = "Улучшенный запрет (значок у часов)";
        public static readonly string LaunchTask = "Улучшенный запрет (окно)";
        public static readonly string LivePingHost = "77.88.8.8";
        public static readonly string TgProcName = "TgWsProxy_windows";

        public static string PowerShell
        {
            get
            {
                string p = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell\\v1.0\\powershell.exe");
                return File.Exists(p) ? p : "powershell.exe";
            }
        }
    }

    // Блокировки, общие со скриптами: Global\ZapretImproved-<имя>. Mutex освобождается сам, если процесс упал.
    static class NamedLock
    {
        public static Mutex Enter(string name, int ms)
        {
            Mutex m = null;
            string full = "Global\\ZapretImproved-" + name;
            try
            {
                bool created;
                // созданную нами блокировку смогут открыть и сторож (SYSTEM), и окно (администратор)
                MutexSecurity sec = new MutexSecurity();
                sec.AddAccessRule(new MutexAccessRule(new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null), MutexRights.FullControl, AccessControlType.Allow));
                sec.AddAccessRule(new MutexAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null), MutexRights.FullControl, AccessControlType.Allow));
                m = new Mutex(false, full, out created, sec);
            }
            catch
            {
                try { m = Mutex.OpenExisting(full, MutexRights.Synchronize | MutexRights.Modify); }
                catch { return null; }
            }
            try
            {
                if (m.WaitOne(ms)) return m;
            }
            catch (AbandonedMutexException) { return m; }   // прежний владелец упал — блокировка наша
            catch { }
            try { m.Dispose(); } catch { }
            return null;
        }

        public static void Exit(Mutex m)
        {
            if (m == null) return;
            try { m.ReleaseMutex(); } catch { }
            try { m.Dispose(); } catch { }
        }

        public static bool IsHeld(string name)
        {
            Mutex m = Enter(name, 0);
            if (m != null) { Exit(m); return false; }
            return true;
        }
    }

    static class Log
    {
        public static void Write(string msg)
        {
            string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + msg + "\r\n";
            Mutex l = NamedLock.Enter("log", 2000);
            try
            {
                FileInfo fi = new FileInfo(Paths.LogFile);
                if (fi.Exists && fi.Length > 300 * 1024)
                {
                    string[] all = File.ReadAllLines(Paths.LogFile, Encoding.UTF8);
                    int from = Math.Max(0, all.Length - 1000);
                    string[] tail = new string[all.Length - from];
                    Array.Copy(all, from, tail, 0, tail.Length);
                    File.WriteAllLines(Paths.LogFile, tail, new UTF8Encoding(true));
                }
                File.AppendAllText(Paths.LogFile, line, new UTF8Encoding(!File.Exists(Paths.LogFile)));
            }
            catch { }
            finally { NamedLock.Exit(l); }
        }

        public static string[] Tail(int n)
        {
            try
            {
                if (!File.Exists(Paths.LogFile)) return new string[0];
                string[] all;
                using (FileStream fs = new FileStream(Paths.LogFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (StreamReader r = new StreamReader(fs, Encoding.UTF8))
                    all = r.ReadToEnd().Replace("\r", "").Split('\n');
                List<string> res = new List<string>();
                for (int i = all.Length - 1; i >= 0 && res.Count < n; i--)
                    if (all[i].Trim().Length > 0) res.Insert(0, all[i]);
                return res.ToArray();
            }
            catch { return new string[0]; }
        }
    }

    // Настройки (improved\settings.json). Те же правила, что в common.ps1: чтение с запасным .bak,
    // запись через временный файл под общей блокировкой, и пишутся только изменённые поля.
    class Settings
    {
        Dictionary<string, object> d;

        Settings(Dictionary<string, object> v) { d = v; }

        static Dictionary<string, object> ReadFile()
        {
            foreach (string f in new string[] { Paths.SettingsFile, Paths.SettingsFile + ".bak" })
            {
                try
                {
                    if (!File.Exists(f)) continue;
                    string text;
                    using (FileStream fs = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (StreamReader r = new StreamReader(fs, Encoding.UTF8, true))
                        text = r.ReadToEnd();
                    Dictionary<string, object> j = new JavaScriptSerializer().DeserializeObject(text) as Dictionary<string, object>;
                    if (j != null && j.Count > 0) return j;
                }
                catch { }
            }
            return null;
        }

        public static Settings Load()
        {
            Dictionary<string, object> j = ReadFile();
            return new Settings(j ?? new Dictionary<string, object>());
        }

        public bool Has(string k) { return d.ContainsKey(k) && d[k] != null; }

        public string S(string k)
        {
            object v;
            if (!d.TryGetValue(k, out v) || v == null) return "";
            if (v is bool) return (bool)v ? "True" : "False";
            return Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture);
        }

        public bool B(string k, bool def)
        {
            object v;
            if (!d.TryGetValue(k, out v) || v == null) return def;
            if (v is bool) return (bool)v;
            string s = Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture).Trim();
            if (s == "1" || s.Equals("true", StringComparison.OrdinalIgnoreCase)) return true;
            if (s == "0" || s == "" || s.Equals("false", StringComparison.OrdinalIgnoreCase)) return false;
            return def;
        }

        public int I(string k, int def)
        {
            object v;
            if (!d.TryGetValue(k, out v) || v == null) return def;
            try { return Convert.ToInt32(v, System.Globalization.CultureInfo.InvariantCulture); } catch { return def; }
        }

        public DateTime? Date(string k)
        {
            string s = S(k);
            if (s.Length == 0) return null;
            DateTime t;
            if (DateTime.TryParse(s, System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.RoundtripKind, out t))
                return t.Kind == DateTimeKind.Utc ? t.ToLocalTime() : t;
            return null;
        }

        // Удобные поля
        public string Strategy { get { return S("strategy"); } }
        public bool TelegramOn { get { return B("tgProxy", false) || B("telegram", true); } }

        // Записать только эти поля поверх свежего файла.
        public static void Save(Dictionary<string, object> changes)
        {
            Mutex l = NamedLock.Enter("settings", 8000);
            try
            {
                Dictionary<string, object> cur = ReadFile() ?? new Dictionary<string, object>();
                foreach (KeyValuePair<string, object> kv in changes) cur[kv.Key] = kv.Value;
                string json = new JavaScriptSerializer().Serialize(cur);
                string tmp = Paths.SettingsFile + ".tmp";
                File.WriteAllText(tmp, json, new UTF8Encoding(true));
                for (int i = 1; i <= 5; i++)
                {
                    try
                    {
                        if (File.Exists(Paths.SettingsFile)) File.Replace(tmp, Paths.SettingsFile, Paths.SettingsFile + ".bak");
                        else File.Move(tmp, Paths.SettingsFile);
                        return;
                    }
                    catch
                    {
                        if (i < 5) Thread.Sleep(150 * i);
                        else
                        {
                            File.Copy(tmp, Paths.SettingsFile, true);
                            try { File.Delete(tmp); } catch { }
                        }
                    }
                }
            }
            catch (Exception ex) { Log.Write("Не удалось сохранить настройки: " + ex.Message); }
            finally { NamedLock.Exit(l); }
        }
    }

    class ZapretState
    {
        public bool ServiceExists;
        public bool ServiceRunning;
        public bool ProcessRunning;
        public string Installed = "";

        public bool Running { get { return ServiceRunning || ProcessRunning; } }

        public static ZapretState Get()
        {
            ZapretState z = new ZapretState();
            try
            {
                using (ServiceController sc = new ServiceController(Paths.ServiceName))
                {
                    ServiceControllerStatus st = sc.Status;   // бросит исключение, если службы нет
                    z.ServiceExists = true;
                    z.ServiceRunning = st == ServiceControllerStatus.Running;
                }
            }
            catch { }
            z.ProcessRunning = Sys.ProcessExists("winws") || Sys.ProcessExists("winws2");
            try
            {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey("SYSTEM\\CurrentControlSet\\Services\\" + Paths.ServiceName))
                {
                    if (k != null)
                    {
                        object v = k.GetValue("zapret-discord-youtube");
                        if (v != null) z.Installed = v.ToString();
                    }
                }
            }
            catch { }
            return z;
        }
    }

    static class Sys
    {
        public static bool IsAdmin()
        {
            try { return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator); }
            catch { return false; }
        }

        public static bool ProcessExists(string name)
        {
            Process[] ps = null;
            try { ps = Process.GetProcessesByName(name); return ps.Length > 0; }
            catch { return false; }
            finally { if (ps != null) foreach (Process p in ps) p.Dispose(); }
        }

        // Есть ли задача Планировщика (через COM, без запуска schtasks).
        public static bool TaskExists(string name)
        {
            try
            {
                Type t = Type.GetTypeFromProgID("Schedule.Service");
                object svc = Activator.CreateInstance(t);
                try
                {
                    t.InvokeMember("Connect", BindingFlags.InvokeMethod, null, svc, new object[0]);
                    object folder = t.InvokeMember("GetFolder", BindingFlags.InvokeMethod, null, svc, new object[] { "\\" });
                    object task = folder.GetType().InvokeMember("GetTask", BindingFlags.InvokeMethod, null, folder, new object[] { name });
                    return task != null;
                }
                finally { try { System.Runtime.InteropServices.Marshal.FinalReleaseComObject(svc); } catch { } }
            }
            catch { return false; }
        }

        public static string ZapretVersion()
        {
            try
            {
                string p = Path.Combine(Paths.Root, "service.bat");
                foreach (string line in File.ReadAllLines(p, Encoding.Default))
                {
                    Match m = Regex.Match(line, "set \"LOCAL_VERSION=([^\"]+)\"", RegexOptions.IgnoreCase);
                    if (m.Success) return m.Groups[1].Value.Trim();
                }
            }
            catch { }
            return "?";
        }

        // >0, если a новее b (1.10.3, 1.9.7b)
        public static int CompareVersion(string a, string b)
        {
            Match ma = Regex.Match(a ?? "", "^(\\d+(?:\\.\\d+)*)([a-z]?)$");
            Match mb = Regex.Match(b ?? "", "^(\\d+(?:\\.\\d+)*)([a-z]?)$");
            string[] na = ma.Success ? ma.Groups[1].Value.Split('.') : new string[] { "0" };
            string[] nb = mb.Success ? mb.Groups[1].Value.Split('.') : new string[] { "0" };
            int len = Math.Max(na.Length, nb.Length);
            for (int i = 0; i < len; i++)
            {
                int x = 0, y = 0;
                if (i < na.Length) int.TryParse(na[i], out x);
                if (i < nb.Length) int.TryParse(nb[i], out y);
                if (x != y) return Math.Sign(x - y);
            }
            return Math.Sign(string.CompareOrdinal(ma.Success ? ma.Groups[2].Value : "", mb.Success ? mb.Groups[2].Value : ""));
        }

        // Стратегии general*.bat в том же порядке, что в common.ps1 (general.bat первой, числа по значению)
        public static List<string> Strategies()
        {
            List<string> r = new List<string>();
            try
            {
                foreach (string f in Directory.GetFiles(Paths.Root, "general*.bat")) r.Add(Path.GetFileName(f));
            }
            catch { }
            r.Sort(delegate (string x, string y)
            {
                return string.Compare(SortKey(x), SortKey(y), StringComparison.CurrentCultureIgnoreCase);
            });
            return r;
        }

        static string SortKey(string n)
        {
            if (n.Equals("general.bat", StringComparison.OrdinalIgnoreCase)) return "0";
            return "1" + Regex.Replace(n, "\\d+", delegate (Match m) { return m.Value.PadLeft(8, '0'); });
        }

        public static string StrategyTitle(string bat)
        {
            if (string.IsNullOrEmpty(bat)) return "(не выбрана)";
            return Path.GetFileNameWithoutExtension(bat);
        }

        // Короткое имя для окна: «general (SIMPLE FAKE)» → «SIMPLE FAKE»
        public static string StrategyShort(string bat)
        {
            if (bat == null) bat = "";
            // сборная: «general (ALT12).bat+general (SIMPLE FAKE).bat» или её название из реестра службы
            string[] parts = bat.Contains("+ YouTube из ") ? Regex.Split(bat, "\\s*\\+ YouTube из\\s*") : bat.Split('+');
            if (parts.Length >= 2) return StrategyShort(parts[0]) + " + YouTube: " + StrategyShort(parts[1]);
            string t = StrategyTitle(bat);
            Match m = Regex.Match(t, "^general\\s*\\((.+)\\)$", RegexOptions.IgnoreCase);
            if (m.Success) return m.Groups[1].Value;
            return t;
        }

        // Скрытый запуск PowerShell-скрипта
        public static Process RunScript(string script, string args)
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = Paths.PowerShell;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"" + (string.IsNullOrEmpty(args) ? "" : " " + args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = Paths.Root;
            return Process.Start(psi);
        }

        public static void Open(string target)
        {
            try { Process.Start(target); } catch { }
        }

        public static void OpenWith(string exe, string args)
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(exe, args);
                psi.WorkingDirectory = Paths.Root;
                Process.Start(psi);
            }
            catch { }
        }
    }

    // Сеть: включён ли VPN и «отпечаток» сети (по нему сторож замечает, что компьютер перешёл в другую сеть).
    static class Net
    {
        static readonly Regex VpnRx = new Regex("WireGuard|Wintun|TAP-Windows|OpenVPN|AmneziaWG|Outline|NordLynx|Hiddify|sing-?box|sing-tun|WARP|Windscribe|VPN", RegexOptions.IgnoreCase);

        static bool IsVpn(NetworkInterface n)
        {
            return VpnRx.IsMatch(n.Name + " " + n.Description);
        }

        [System.Runtime.InteropServices.DllImport("iphlpapi.dll")]
        static extern int SendARP(uint destIp, uint srcIp, byte[] mac, ref int len);

        static string GatewayMac(string ip)
        {
            try
            {
                byte[] a = System.Net.IPAddress.Parse(ip).GetAddressBytes();
                byte[] mac = new byte[6];
                int len = mac.Length;
                if (SendARP(BitConverter.ToUInt32(a, 0), 0, mac, ref len) != 0 || len < 6) return "";
                return BitConverter.ToString(mac, 0, 6);
            }
            catch { return ""; }
        }

        public static bool VpnUp()
        {
            try
            {
                foreach (NetworkInterface n in NetworkInterface.GetAllNetworkInterfaces())
                    if (n.OperationalStatus == OperationalStatus.Up && IsVpn(n)) return true;
            }
            catch { }
            return false;
        }

        // Шлюзы, DHCP и DNS-суффикс обычных (не VPN) подключений с выходом в сеть
        public static string Signature()
        {
            List<string> parts = new List<string>();
            try
            {
                foreach (NetworkInterface n in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (n.OperationalStatus != OperationalStatus.Up || IsVpn(n)) continue;
                    if (n.NetworkInterfaceType == NetworkInterfaceType.Loopback || n.NetworkInterfaceType == NetworkInterfaceType.Tunnel) continue;
                    IPInterfaceProperties ip = n.GetIPProperties();
                    List<string> gw = new List<string>();
                    foreach (GatewayIPAddressInformation g in ip.GatewayAddresses)
                        if (g.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork && !g.Address.Equals(System.Net.IPAddress.Any))
                            gw.Add(g.Address.ToString());
                    if (gw.Count == 0) continue;
                    List<string> dhcp = new List<string>();
                    try { foreach (System.Net.IPAddress a in ip.DhcpServerAddresses) dhcp.Add(a.ToString()); } catch { }
                    gw.Sort(); dhcp.Sort();
                    // у разных роутеров часто один адрес (192.168.0.1), но разное «железо» — добавляем MAC шлюза
                    List<string> macs = new List<string>();
                    foreach (string g in gw) macs.Add(GatewayMac(g));
                    parts.Add(n.Name + "|" + string.Join(",", gw.ToArray()) + "|" + string.Join(",", macs.ToArray()) + "|" + string.Join(",", dhcp.ToArray()) + "|" + ip.DnsSuffix);
                }
            }
            catch { }
            parts.Sort(StringComparer.Ordinal);
            return string.Join(";", parts.ToArray());
        }
    }

    // Пауза обхода: из значка у часов (на время) или пока включён VPN. Решает, что пора сделать,
    // а делает task.ps1 (окно запускает его само, сторож — если окно закрыто).
    static class PauseLogic
    {
        public static string Reason(Settings s) { return s.S("pauseReason"); }

        // null — ничего; "resume" — вернуть обход; "vpnpause" — поставить на паузу из-за VPN
        public static string Needed(Settings s, bool vpnUp, int graceMinutes)
        {
            if (!s.B("wantedOn", false) || s.Strategy.Length == 0) return null;
            string r = Reason(s);
            bool vpnPause = s.B("vpnPause", false);
            if (r == "timer" || r == "game")
            {
                DateTime? u = s.Date("pausedUntil");
                if (u.HasValue && DateTime.Now < u.Value.AddMinutes(graceMinutes)) return null;
                return vpnPause && vpnUp && !s.B("vpnOverride", false) ? "vpnpause" : "resume";
            }
            if (r == "vpn") return !vpnPause || !vpnUp ? "resume" : null;
            bool keepOn = s.B("vpnOverride", false);   // включили вручную при VPN — не мешаем
            if (r.Length == 0 && vpnPause && vpnUp && !keepOn) return "vpnpause";
            return null;
        }

        // VPN выключили — «включили вручную при VPN» больше не действует
        public static void ClearOverride(Settings s, bool vpnUp)
        {
            if (vpnUp || !s.B("vpnOverride", false)) return;
            Dictionary<string, object> ch = new Dictionary<string, object>();
            ch["vpnOverride"] = false;
            Settings.Save(ch);
        }
    }

    // Последнее уведомление от сторожа: «время|текст»
    static class Notice
    {
        public static bool Read(Settings s, out DateTime time, out string text)
        {
            time = DateTime.MinValue; text = "";
            string v = s.S("notice");
            int bar = v.IndexOf('|');
            if (bar <= 0) return false;
            DateTime t;
            if (!DateTime.TryParse(v.Substring(0, bar), System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.RoundtripKind, out t)) return false;
            time = t.Kind == DateTimeKind.Utc ? t.ToLocalTime() : t;
            text = v.Substring(bar + 1);
            return text.Length > 0;
        }
    }

    // Какая стратегия работала в какой сети (JSON в настройках: имя сети → стратегия, новые первыми)
    static class NetStrategies
    {
        public static List<KeyValuePair<string, string>> Load(Settings s)
        {
            List<KeyValuePair<string, string>> r = new List<KeyValuePair<string, string>>();
            try
            {
                string j = s.S("netStrategies");
                if (j.Length == 0) return r;
                Dictionary<string, object> d = new JavaScriptSerializer().DeserializeObject(j) as Dictionary<string, object>;
                if (d != null) foreach (KeyValuePair<string, object> kv in d) r.Add(new KeyValuePair<string, string>(kv.Key, Convert.ToString(kv.Value)));
            }
            catch { }
            return r;
        }

        public static void Remember(Settings s, string net, string strategy)
        {
            if (net.Length == 0 || strategy.Length == 0 || !s.B("netRemember", true)) return;
            List<KeyValuePair<string, string>> all = Load(s);
            if (all.Count > 0 && all[0].Key == net && all[0].Value == strategy) return;
            foreach (KeyValuePair<string, string> kv in all) if (kv.Key == net && kv.Value == strategy) return;
            Dictionary<string, string> d = new Dictionary<string, string>();
            d[net] = strategy;
            foreach (KeyValuePair<string, string> kv in all) if (kv.Key != net && d.Count < 10) d[kv.Key] = kv.Value;
            Dictionary<string, object> ch = new Dictionary<string, object>();
            ch["netStrategies"] = new JavaScriptSerializer().Serialize(d);
            Settings.Save(ch);
            Log.Write("Запомнил: в сети «" + net + "» работает " + Sys.StrategyShort(strategy));
        }
    }

    // Сервер программы (improved\\service.txt): отправка отчёта автору и общая статистика
    static class ServiceCfg
    {
        public static string Url = "", To = "автору программы";

        public static void Load()
        {
            Url = ""; To = "автору программы";
            try
            {
                string p = Path.Combine(Paths.Improved, "service.txt");
                if (!File.Exists(p)) return;
                foreach (string l in File.ReadAllLines(p, Encoding.UTF8))
                {
                    string t = l.Trim().TrimStart('\uFEFF');
                    Match m = Regex.Match(t, "^url\\s*=\\s*(https://[A-Za-z0-9.-]+(/\\S*)?)$");
                    if (m.Success) Url = m.Groups[1].Value.TrimEnd('/');
                    m = Regex.Match(t, "^to\\s*=\\s*(.+)$");
                    if (m.Success) To = m.Groups[1].Value.Trim();
                }
            }
            catch { }
        }
    }

    // История за 30 дней: сторож при каждом запуске дописывает строку «2026-10-13T21:40 ok».
    // Состояния: ok — всё открывалось; fail — не открывалось (дальше чинит watchdog.ps1);
    // down — обход упал (сторож поднял); offline — нет интернета; pause — пауза; off — обход выключен.
    static class History
    {
        internal static string GroupState(List<SiteResult> results, string group)
        {
            int good = 0, count = 0;
            foreach (SiteResult item in results)
            {
                if (item.T.Group != group) continue;
                count++;
                if (item.Ok) good++;
            }
            return count == 0 ? "-" : good == count ? "ok" : good == 0 ? "fail" : "partial";
        }

        public static void Add(string state, List<SiteResult> results = null)
        {
            try
            {
                if (results != null) state += " " + GroupState(results, "YouTube") + " " + GroupState(results, "Discord");
                File.AppendAllText(Paths.HistoryFile, DateTime.Now.ToString("yyyy-MM-ddTHH:mm", System.Globalization.CultureInfo.InvariantCulture) + " " + state + "\r\n", Encoding.ASCII);
                if (new FileInfo(Paths.HistoryFile).Length > 512 * 1024)
                {
                    List<string> keep = new List<string>();
                    DateTime from = DateTime.Now.AddDays(-31);
                    foreach (KeyValuePair<DateTime, string> kv in Load(from, -1)) keep.Add(kv.Key.ToString("yyyy-MM-ddTHH:mm", System.Globalization.CultureInfo.InvariantCulture) + " " + kv.Value);
                    if (keep.Count > 0) File.WriteAllLines(Paths.HistoryFile, keep.ToArray(), Encoding.ASCII);
                }
            }
            catch { }
        }

        public static List<KeyValuePair<DateTime, string>> Load(DateTime from, int column = 1)
        {
            List<KeyValuePair<DateTime, string>> r = new List<KeyValuePair<DateTime, string>>();
            try
            {
                if (!File.Exists(Paths.HistoryFile)) return r;
                string[] lines;
                using (FileStream fs = new FileStream(Paths.HistoryFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (StreamReader sr = new StreamReader(fs, Encoding.ASCII))
                    lines = sr.ReadToEnd().Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                foreach (string l in lines)
                {
                    string[] p = l.Trim().Split(' ');
                    if (p.Length < 2) continue;
                    DateTime t;
                    if (!DateTime.TryParseExact(p[0], "yyyy-MM-ddTHH:mm", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out t)) continue;
                    if (t < from || t > DateTime.Now || column >= p.Length) continue;
                    string value = column < 0 ? l.Substring(17) : p[column];
                    if (value != "-") r.Add(new KeyValuePair<DateTime, string>(t, value));
                }
            }
            catch { }
            return r;
        }
    }
}
