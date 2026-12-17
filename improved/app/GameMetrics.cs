using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Threading.Tasks;
using System.IO;

namespace ZapretImproved
{
    internal sealed class GameMeasure
    {
        public int Count { get; set; }
        public int Replies { get; set; }
        public int Peak { get; set; }
        public long Sum { get; set; }
        public long Diff { get; set; }
        public int Pairs { get; set; }
        public int Gaps { get; set; }
        public int Last { get; set; }
        public int Misses { get; set; }
        public List<int> Trend { get; set; }

        public GameMeasure() { Trend = new List<int>(); Last = -1; }
        public void Record(int ms)
        {
            Count++;
            Trend.Add(ms);
            if (Trend.Count > 120) Trend.RemoveAt(0);
            if (ms < 0)
            {
                if (++Misses == 3 && Replies > 0) Gaps++;
            }
            else
            {
                Misses = 0;
                Replies++;
                Peak = Math.Max(Peak,ms);
                Sum += ms;
                if (Last >= 0) { Diff += Math.Abs(Last-ms); Pairs++; }
            }
            Last = ms;
        }

        public string Summary()
        {
            if (Count == 0) return "нет данных";
            if (Replies == 0) return "нет ICMP-ответов · " + Count + " проб";
            return String.Format("{0:0.#} / {1} мс     {2}     {3:0.#}%     {4}",
                Sum/(double)Replies, Peak, Pairs > 0 ? (Diff/(double)Pairs).ToString("0.#") + " мс" : "—",
                100.0*(Count-Replies)/Count,Gaps);
        }
    }

    internal sealed class GameSession
    {
        public DateTime Started { get; set; }
        public int Seconds { get; set; }
        public string Server { get; set; }
        public string Gateway { get; set; }
        public string Site { get; set; }
        public GameMeasure Local { get; set; }
        public GameMeasure External { get; set; }
        public GameMeasure Match { get; set; }

        public GameSession()
        {
            Started = DateTime.Now;
            Local = new GameMeasure(); External = new GameMeasure(); Match = new GameMeasure();
            Server = Gateway = Site = "";
        }

        public string Advice()
        {
            if (External.Count == 0) return "Измерения отключены или ещё не начались.";
            if (Local.Replies > 0 && Local.Misses >= 3 && External.Misses >= 3)
                return "Ответы пропали и у шлюза, и снаружи. Проверьте Wi-Fi или кабель.";
            if (External.Misses >= 3 && Local.Last >= 0)
                return "Шлюз отвечает, внешний узел молчит. Проверьте интернет и повторите тест.";
            if (Match.Count > 0 && Match.Replies == 0)
                return "Узел игры может не отвечать на ICMP. Доступность матча неизвестна.";
            if (Local.Count > 0 && Local.Replies == 0)
                return "Шлюз не ответил на ICMP. По этому тесту нельзя судить о локальной сети.";
            if (Match.Misses >= 3 && External.Last >= 0)
                return "Пропали ответы от узла игры. Сравните с сетевой статистикой внутри игры.";
            if (External.Replies == 0) return "Пока нет внешних ответов.";
            if (External.Replies < External.Count || Match.Replies < Match.Count || Local.Replies < Local.Count)
                return "Не все пробы получили ответ. Сравните пропуски на разных узлах.";
            return Server == "" ? "Адрес сервера не указан. Измеряется только ваше соединение." :
                "Узлы отвечают. ICMP не проверяет вход в матч.";
        }

        public override string ToString()
        {
            return Started.ToString("dd.MM.yyyy  HH:mm") + "   ·   " +
                TimeSpan.FromSeconds(Seconds).ToString(@"hh\:mm\:ss");
        }
    }

    internal static class GameProbe
    {
        public static string Router()
        {
            try
            {
                var ips = NetworkInterface.GetAllNetworkInterfaces()
                    .Where(n => n.OperationalStatus == OperationalStatus.Up &&
                        (n.NetworkInterfaceType == NetworkInterfaceType.Ethernet ||
                         n.NetworkInterfaceType == NetworkInterfaceType.Wireless80211))
                    .SelectMany(n => n.GetIPProperties().GatewayAddresses)
                    .Select(g => g.Address).Where(a => a.AddressFamily == AddressFamily.InterNetwork && !a.Equals(IPAddress.Any))
                    .Distinct().ToList();
                return ips.Count == 1 ? ips[0].ToString() : "";
            }
            catch { return ""; }
        }

        public static bool ValidAddress(string text)
        {
            IPAddress ip;
            if (text == "") return true;
            if (!IPAddress.TryParse(text,out ip) || ip.AddressFamily != AddressFamily.InterNetwork
                || ip.ToString() != text || IPAddress.IsLoopback(ip)) return false;
            byte[] b = ip.GetAddressBytes();
            return b[0] > 0 && b[0] < 224 && b[3] != 255 && !(b[0] == 169 && b[1] == 254);
        }

        static int Probe(string ip)
        {
            try
            {
                using (var ping = new Ping())
                {
                    var r = ping.Send(IPAddress.Parse(ip), 1000);
                    if (r.Status == IPStatus.Success) return (int)r.RoundtripTime;
                }
            }
            catch (Exception) { }
            return -1;
        }

        public const string Reference = "77.88.8.8";
        public static int[] Sample(string gateway, string server)
        {
            var values = new int[] { -1,-1,-1 };
            string[] ips = {gateway,Reference,server};
            Parallel.For(0,3,i => { if (!String.IsNullOrEmpty(ips[i]) && ValidAddress(ips[i])) values[i] = Probe(ips[i]); });
            return values;
        }

        // Проверка веб-узла вручную, без передачи учётных данных и без входа в аккаунт.
        public static string Service(string group)
        {
            try
            {
                foreach (string line in File.ReadAllLines(Paths.GamesFile))
                {
                    string[] parts = line.Split('|');
                    Uri url;
                    if (parts.Length < 3 || parts[0].Trim() != group ||
                        !Uri.TryCreate(parts[2].Trim(), UriKind.Absolute, out url) ||
                        url.Scheme != "https" || url.UserInfo.Length != 0 || !url.IsDefaultPort) continue;
                    var req = (HttpWebRequest)WebRequest.Create(url);
                    req.Method = "HEAD"; req.Timeout = 5000; req.AllowAutoRedirect = false;
                    try
                    {
                        using (var response = (HttpWebResponse)req.GetResponse())
                            return url.Host + " · HTTP " + (int)response.StatusCode;
                    }
                    catch (WebException ex)
                    {
                        using (var r = ex.Response as HttpWebResponse)
                            return url.Host + (r == null ? " · нет ответа" : " · HTTP " + (int)r.StatusCode);
                    }
                }
            }
            catch (Exception) { return "Не удалось проверить сайт"; }
            return "Для этой игры сайт не выбран";
        }

        public static bool Running(string exe)
        {
            if (String.IsNullOrEmpty(exe)) return false;
            bool found = false;
            foreach (Process p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(exe)))
            using (p)
            {
                try { if (String.Equals(p.MainModule.FileName,exe,StringComparison.OrdinalIgnoreCase)) found = true; }
                catch (Exception) { }
            }
            return found;
        }
    }
}
