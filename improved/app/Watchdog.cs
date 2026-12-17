// Сторож без PowerShell. Планировщик запускает «Улучшенный запрет.exe /watchdog» раз в N минут от имени системы.
// Обычный случай — «всё работает» — проверяется здесь, за пару секунд и без запуска PowerShell.
// Если служба упала или сайты не открываются, дальше действует прежний watchdog.ps1
// (перепроверка, перезапуск обхода, бережный автоподбор) — его логика не менялась.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace ZapretImproved
{
    class SiteTarget
    {
        public string Group, Name, Url;
    }

    class SiteResult
    {
        public SiteTarget T;
        public bool Ok;
        public string Kind = "dpi";
    }

    static class SiteTester
    {
        public const int CapBytes = 128 * 1024;
        static readonly byte[] Marker = Encoding.ASCII.GetBytes("@@ZW@@");

        public static List<SiteTarget> Targets(ICollection<string> groups)
        {
            List<SiteTarget> list = new List<SiteTarget>();
            try
            {
                foreach (string l in File.ReadAllLines(Paths.TargetsFile, Encoding.UTF8))
                {
                    string t = l.Trim();
                    if (t.Length == 0 || t.StartsWith("#")) continue;
                    string[] p = t.Split('|');
                    if (p.Length < 3) continue;
                    string g = p[0].Trim().TrimStart('﻿');
                    if (groups != null && !groups.Contains(g)) continue;
                    SiteTarget x = new SiteTarget();
                    x.Group = g; x.Name = p[1].Trim(); x.Url = p[2].Trim();
                    list.Add(x);
                }
            }
            catch { }
            return list;
        }

        class Job
        {
            public SiteTarget T;
            public Process P;
            public long Total;
            public byte[] Tail = new byte[0];
            public bool Capped, Finished;
            public Thread Reader;
        }

        // Те же правила, что Test-Targets в common.ps1: «открылось» = пришло 128 КБ или страница целиком.
        public static List<SiteResult> Test(List<SiteTarget> targets, int maxTime)
        {
            string curl = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "System32\\curl.exe");
            List<Job> jobs = new List<Job>();
            foreach (SiteTarget t in targets)
            {
                Job j = new Job();
                j.T = t;
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = curl;
                    psi.Arguments = "-s -L --ssl-no-revoke --connect-timeout 5 --max-time " + maxTime +
                        " -A \"Mozilla/5.0 (Windows NT 10.0; Win64; x64)\" -w \"\\n@@ZW@@%{http_code} %{size_download} %{time_total} %{time_connect} %{remote_ip}\" \"" + t.Url + "\"";
                    psi.UseShellExecute = false;
                    psi.RedirectStandardOutput = true;
                    psi.RedirectStandardError = true;
                    psi.CreateNoWindow = true;
                    j.P = Process.Start(psi);
                    j.P.ErrorDataReceived += delegate { };
                    j.P.BeginErrorReadLine();
                    Job jj = j;
                    j.Reader = new Thread(delegate () { ReadAll(jj); });
                    j.Reader.IsBackground = true;
                    j.Reader.Start();
                }
                catch { j.Finished = true; }
                jobs.Add(j);
            }
            DateTime deadline = DateTime.UtcNow.AddSeconds(maxTime + 5);
            foreach (Job j in jobs)
            {
                if (j.Reader == null) continue;
                int left = (int)Math.Max(0, (deadline - DateTime.UtcNow).TotalMilliseconds);
                j.Reader.Join(left);
            }
            List<SiteResult> res = new List<SiteResult>();
            foreach (Job j in jobs)
            {
                int code = -1;
                string text = "";
                lock (j)
                {
                    if (j.P != null)
                    {
                        if (!j.Finished) { try { j.P.Kill(); } catch { } code = 28; }
                        else if (j.Capped) code = 0;
                        else { try { j.P.WaitForExit(2000); code = j.P.ExitCode; } catch { } }
                        try { j.P.Dispose(); } catch { }
                    }
                    if (!j.Capped && j.Tail.Length > 0)
                    {
                        int pos = -1;
                        for (int k = j.Tail.Length - Marker.Length; k >= 0 && pos < 0; k--)
                        {
                            bool m = true;
                            for (int q = 0; q < Marker.Length; q++) if (j.Tail[k + q] != Marker[q]) { m = false; break; }
                            if (m) pos = k;
                        }
                        if (pos >= 0) text = Encoding.ASCII.GetString(j.Tail, pos + Marker.Length, j.Tail.Length - pos - Marker.Length);
                    }
                }
                string[] parts = text.Trim().Split(new char[] { ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                string http = "000";
                double conn = 0;
                string ip = "";
                if (j.Capped) { http = "200"; conn = 0.001; }
                else
                {
                    if (parts.Length >= 3) http = parts[0];
                    if (parts.Length >= 4) double.TryParse(parts[3], NumberStyles.Float, CultureInfo.InvariantCulture, out conn);
                    if (parts.Length >= 5) ip = parts[4];
                }
                SiteResult r = new SiteResult();
                r.T = j.T;
                r.Kind = FailKind(code == 0 && http != "000", code, conn, ip);
                r.Ok = r.Kind == "ok";
                res.Add(r);
            }
            return res;
        }

        static void ReadAll(Job j)
        {
            byte[] buf = new byte[16384];
            try
            {
                Stream s = j.P.StandardOutput.BaseStream;
                while (true)
                {
                    int n = s.Read(buf, 0, buf.Length);
                    if (n <= 0) break;
                    lock (j)
                    {
                        j.Total += n;
                        j.Tail = JoinTail(j.Tail, buf, n, 600);
                        if (j.Total >= CapBytes)
                        {
                            j.Capped = true;
                            try { j.P.Kill(); } catch { }
                            break;
                        }
                    }
                }
            }
            catch { }
            lock (j) j.Finished = true;
        }

        static byte[] JoinTail(byte[] tail, byte[] buf, int n, int max)
        {
            int fromBuf = Math.Min(n, max);
            int fromTail = Math.Min(tail.Length, max - fromBuf);
            byte[] r = new byte[fromTail + fromBuf];
            if (fromTail > 0) Array.Copy(tail, tail.Length - fromTail, r, 0, fromTail);
            Array.Copy(buf, n - fromBuf, r, fromTail, fromBuf);
            return r;
        }

        static bool FakeIp(string ip)
        {
            if (string.IsNullOrEmpty(ip)) return false;
            return System.Text.RegularExpressions.Regex.IsMatch(ip, "^(0\\.|127\\.|10\\.|192\\.168\\.|172\\.(1[6-9]|2\\d|3[01])\\.|::1$|::$)");
        }

        static string FailKind(bool ok, int code, double conn, string ip)
        {
            if (ok) return FakeIp(ip) ? "dns" : "ok";
            if (code == 6) return "dns";
            if (FakeIp(ip)) return "dns";
            if (conn <= 0 && (code == 7 || code == 28)) return "ip";
            return "dpi";
        }
    }

    // Лимитное подключение (мобильный интернет, раздача с телефона) — через Network List Manager.
    static class Metered
    {
        [ComImport, Guid("DCB00008-570F-4A9B-8D69-199FDBA5723B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface INetworkCostManager
        {
            void GetCost(out uint pCost, IntPtr pDestIPAddr);
            void GetDataPlanStatus(IntPtr pDataPlanStatus, IntPtr pDestIPAddr);
            void SetDestinationAddresses(uint length, IntPtr pDestIPAddrList, [MarshalAs(UnmanagedType.VariantBool)] bool bAppend);
        }

        [ComImport, Guid("DCB00C01-570F-4A9B-8D69-199FDBA5723B")]
        class NetworkListManager { }

        public static bool IsMetered()
        {
            object o = null;
            try
            {
                o = new NetworkListManager();
                INetworkCostManager m = (INetworkCostManager)o;
                uint cost;
                m.GetCost(out cost, IntPtr.Zero);
                // FIXED 0x2, VARIABLE 0x4, OVERDATALIMIT 0x10000, APPROACHINGDATALIMIT 0x80000
                return (cost & (0x2u | 0x4u | 0x10000u | 0x80000u)) != 0;
            }
            catch { return false; }
            finally { if (o != null) try { Marshal.ReleaseComObject(o); } catch { } }
        }
    }

    static class Watchdog
    {
        public static int Run()
        {
            try
            {
                Settings s = Settings.Load();
                if (!s.B("watchdog", false)) return 0;
                if (!s.B("wantedOn", false) || s.Strategy.Length == 0) { History.Add("off"); return 0; }
                if (NamedLock.IsHeld("autopick")) return 0;

                // 0. Пауза: пора вернуть обход или поставить на паузу из-за VPN? (обычно это делает окно,
                //    сторож — если окно закрыто; поэтому даём окну пару минут форы)
                bool vpnUp = Net.VpnUp();
                PauseLogic.ClearOverride(s, vpnUp);
                string act = PauseLogic.Needed(s, vpnUp, 2);
                if (act != null)
                {
                    if (act == "vpnpause") History.Add("pause");
                    return RunTask(act, "notice");
                }
                if (PauseLogic.Reason(s).Length > 0) { History.Add("pause"); return 0; }

                // 0а. Сменилась сеть — может, в ней уже работала другая стратегия
                string sig = Net.Signature();
                if (sig.Length > 0 && sig != s.S("netSig"))
                {
                    Dictionary<string, object> ns = new Dictionary<string, object>();
                    ns["netSig"] = sig;
                    Settings.Save(ns);
                    string before = s.Strategy;
                    RunScript("-NetChange");
                    s = Settings.Load();
                    if (s.Strategy != before) return 0;   // включена другая стратегия — проверим в следующий раз
                }

                // 1. Служба упала — поднимает watchdog.ps1 (с записью в журнал и перепроверкой)
                ZapretState st = ZapretState.Get();
                if (!st.ServiceRunning) { History.Add("down"); return RunScript(""); }

                // 2. Интернет вообще есть?
                List<SiteResult> b = SiteTester.Test(SiteTester.Targets(new string[] { "Интернет" }), 8);
                bool any = false;
                foreach (SiteResult r in b) if (r.Ok) any = true;
                if (!any)
                {
                    SetState(s, "offline", "Сторож: нет интернета — проверка пропущена");
                    History.Add("offline");
                    return 0;
                }

                // 2а. Лимитный интернет: сайты не чаще раза в 30 минут
                if (Metered.IsMetered())
                {
                    DateTime? last = s.Date("lastSiteCheck");
                    if (last.HasValue && (DateTime.Now - last.Value).TotalMinutes < 30) return 0;
                }
                Dictionary<string, object> ch = new Dictionary<string, object>();
                ch["lastSiteCheck"] = DateTime.Now.ToString("o");
                Settings.Save(ch);

                // 3. Открывается ли то, ради чего включён обход (Telegram не учитываем — его режут по IP)
                List<string> groups = new List<string>();
                if (s.B("checkYouTube", true)) groups.Add("YouTube");
                if (s.B("checkDiscord", true)) groups.Add("Discord");
                if (groups.Count == 0) { groups.Add("YouTube"); groups.Add("Discord"); }
                List<SiteResult> key = SiteTester.Test(SiteTester.Targets(groups), 10);
                if (key.Count == 0) { History.Add("unknown"); return 0; }
                bool failed = false;
                foreach (SiteResult r in key) if (!r.Ok) failed = true;
                if (!failed)
                {
                    if (s.I("repickBackoff", 60) != 60)
                    {
                        Dictionary<string, object> c2 = new Dictionary<string, object>();
                        c2["repickBackoff"] = 60;
                        Settings.Save(c2);
                    }
                    SetState(s, "ok", "Сторож: всё открывается");
                    History.Add("ok", key);
                    NetStrategies.Remember(s, s.S("netName"), s.Strategy);
                    return 0;
                }

                // Что-то не открывается: перепроверка, перезапуск и подбор — в watchdog.ps1.
                // То, что не открывалось и при подборе ни с одной стратегией, в историю сбоем не пишем.
                List<string> known = new List<string>();
                foreach (string k in s.S("lastPickFailed").Split(',')) if (k.Trim().Length > 0) known.Add(k.Trim());
                bool fresh = false;
                foreach (SiteResult r in key) if (!r.Ok && !known.Contains(r.T.Name)) fresh = true;
                History.Add(fresh ? "fail" : "partial", key);
                return RunScript("-FailedCheck");
            }
            catch (Exception ex)
            {
                Log.Write("Сторож: ошибка — " + ex.Message);
                return 1;
            }
        }

        static void SetState(Settings s, string state, string msg)
        {
            if (s.S("watchdogState") == state) return;
            Log.Write(msg);
            Dictionary<string, object> ch = new Dictionary<string, object>();
            ch["watchdogState"] = state;
            Settings.Save(ch);
        }

        static int RunTask(string action, string arg)
        {
            string outFile = Path.Combine(Path.GetTempPath(), "zapret-watchdog-" + action + ".log");
            try
            {
                Process p = Sys.RunScript(Paths.TaskScript, "-Action " + action + " -Arg " + arg + " -Out \"" + outFile + "\"");
                p.WaitForExit();
                return p.ExitCode;
            }
            catch (Exception ex)
            {
                Log.Write("Сторож: не удалось запустить task.ps1 — " + ex.Message);
                return 1;
            }
            finally { try { File.Delete(outFile); } catch { } }
        }

        static int RunScript(string args)
        {
            try
            {
                Process p = Sys.RunScript(Path.Combine(Paths.Improved, "watchdog.ps1"), args);
                p.WaitForExit();
                return p.ExitCode;
            }
            catch (Exception ex)
            {
                Log.Write("Сторож: не удалось запустить watchdog.ps1 — " + ex.Message);
                return 1;
            }
        }
    }
}
