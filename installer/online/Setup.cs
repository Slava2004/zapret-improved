// Онлайн-установщик «Улучшенного запрета» (zapret-improved-setup.exe).
// Маленький файл с постоянной ссылкой: сам скачивает с GitHub свежую сборку запрета (Flowseal)
// и свежую версию программы, сверяет их контрольные суммы, раскладывает в папку и запускает настройку.
// Его не нужно пересобирать к каждой версии: он всегда берёт последнюю.
// Сборка: installer\online\build.bat (встроенным в Windows компилятором) или mcs на Linux.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Улучшенный запрет — установка")]
[assembly: AssemblyProduct("Улучшенный запрет")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace ZapretSetup
{
    static class Program
    {
        public const string AppName = "Улучшенный запрет";
        public const string AppRepo = "Slava2004/zapret-improved";
        public const string AppAsset = "zapret-improved-update.zip";
        public const string ZapretRepo = "Flowseal/zapret-discord-youtube";
        public const string UninstKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\ZapretImproved";
        public const string InnoKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\{6B0E4C2A-7F1D-4B8E-9C33-2A5D7E1F9A10}_is1";
        public const string Junction = @"C:\zapret-improved";

        [STAThread]
        static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool uninstall = args.Length > 0 && args[0].Equals("/uninstall", StringComparison.OrdinalIgnoreCase);
            if (!IsAdmin())
            {
                // права администратора нужны: служба обхода, сетевой фильтр, папка в Program Files
                try
                {
                    ProcessStartInfo p = new ProcessStartInfo(Application.ExecutablePath, Quote(args));
                    p.Verb = "runas";
                    p.UseShellExecute = true;
                    Process.Start(p);
                }
                catch { }
                return 0;
            }
            if (uninstall) return Uninstaller.Run(args.Length > 1 ? args[1] : null);
            Application.Run(new SetupForm());
            return 0;
        }

        static string Quote(string[] args)
        {
            StringBuilder b = new StringBuilder();
            foreach (string a in args) b.Append(b.Length > 0 ? " " : "").Append('"').Append(a).Append('"');
            return b.ToString();
        }

        public static bool IsAdmin()
        {
            try { return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator); }
            catch { return false; }
        }

        public static string DefaultDir()
        {
            string pf = Environment.GetEnvironmentVariable("ProgramW6432");
            if (string.IsNullOrEmpty(pf)) pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            return Path.Combine(pf, AppName);
        }

        // уже стоит (этим установщиком, прежним установщиком Inno Setup или распакованным архивом через ссылку C:\zapret-improved)
        public static string FindInstalled()
        {
            foreach (string key in new string[] { UninstKey, InnoKey })
            {
                try
                {
                    using (RegistryKey k = Registry.LocalMachine.OpenSubKey(key))
                    {
                        string loc = k == null ? null : k.GetValue("InstallLocation") as string;
                        if (!string.IsNullOrEmpty(loc) && File.Exists(Path.Combine(loc.TrimEnd('\\'), @"improved\common.ps1"))) return loc.TrimEnd('\\');
                    }
                }
                catch { }
            }
            try
            {
                if (File.Exists(Path.Combine(Junction, @"improved\common.ps1")))
                {
                    // C:\zapret-improved — ссылка на настоящую папку; саму ссылку папкой программы не считаем
                    string target = ResolveJunction(Junction);
                    if (!string.IsNullOrEmpty(target) && File.Exists(Path.Combine(target, @"improved\common.ps1"))) return target.TrimEnd('\\');
                }
            }
            catch { }
            string def = DefaultDir();
            if (File.Exists(Path.Combine(def, @"improved\common.ps1"))) return def;
            return null;
        }

        static string ResolveJunction(string path)
        {
            try
            {
                string o = Run(PsExe(), "-NoProfile -Command \"[Console]::OutputEncoding=[Text.Encoding]::UTF8; [string](Get-Item -LiteralPath '" + path + "').Target\"", 30000, Encoding.UTF8);
                o = o.Trim();
                if (o.StartsWith(@"\\?\")) o = o.Substring(4);
                return o.Length > 0 ? o : null;
            }
            catch { return null; }
        }

        public static string PsExe() { return Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"); }

        public static string Run(string exe, string args, int timeoutMs, Encoding enc)
        {
            ProcessStartInfo p = new ProcessStartInfo(exe, args);
            p.UseShellExecute = false;
            p.CreateNoWindow = true;
            p.RedirectStandardOutput = true;
            p.StandardOutputEncoding = enc;
            using (Process pr = Process.Start(p))
            {
                string o = pr.StandardOutput.ReadToEnd();
                pr.WaitForExit(timeoutMs);
                return o;
            }
        }

        public static int RunWait(string exe, string args, int timeoutMs)
        {
            ProcessStartInfo p = new ProcessStartInfo(exe, args);
            p.UseShellExecute = false;
            p.CreateNoWindow = true;
            using (Process pr = Process.Start(p))
            {
                if (!pr.WaitForExit(timeoutMs)) { try { pr.Kill(); } catch { } return -1; }
                return pr.ExitCode;
            }
        }

        public static int RunPs(string args, int timeoutMs)
        {
            return RunWait(PsExe(), "-NoProfile -ExecutionPolicy Bypass " + args, timeoutMs);
        }

        // ARM и 32-битная Windows: сетевой фильтр WinDivert там не работает
        public static string Unsupported()
        {
            string a = (Environment.GetEnvironmentVariable("PROCESSOR_ARCHITEW6432") ?? Environment.GetEnvironmentVariable("PROCESSOR_ARCHITECTURE") ?? "").ToUpperInvariant();
            if (a == "ARM64") return "Это компьютер на процессоре ARM (например, Snapdragon). Сетевой фильтр WinDivert, на котором держится обход, на таких компьютерах не работает.";
            if (!Environment.Is64BitOperatingSystem) return "Это 32-битная Windows. Обходу нужна 64-битная Windows 10 или 11.";
            if (!File.Exists(Path.Combine(Environment.SystemDirectory, "curl.exe"))) return "Windows слишком старая: нет встроенной программы curl. Обновите Windows 10 до версии 1803 или новее.";
            return null;
        }
    }

    // ---------- скачивание с GitHub с проверкой SHA-256 ----------
    class Asset { public string Url, Sha256, Name, Tag; public long Size; }

    static class GitHub
    {
        static GitHub()
        {
            try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; } catch { }   // TLS 1.2
        }

        static HttpWebRequest Req(string url)
        {
            HttpWebRequest r = (HttpWebRequest)WebRequest.Create(url);
            r.UserAgent = "zapret-improved-setup";
            r.Timeout = 30000;
            r.ReadWriteTimeout = 60000;
            r.AllowAutoRedirect = true;
            return r;
        }

        public static Asset Latest(string repo, Func<string, bool> pick)
        {
            string json;
            HttpWebRequest r = Req("https://api.github.com/repos/" + repo + "/releases/latest");
            r.Accept = "application/vnd.github+json";
            try
            {
                using (WebResponse resp = r.GetResponse())
                using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8)) json = sr.ReadToEnd();
            }
            catch (WebException ex)
            {
                HttpWebResponse h = ex.Response as HttpWebResponse;
                if (h != null && (int)h.StatusCode == 403) throw new Exception("GitHub временно ограничил запросы с вашего адреса. Попробуйте через час.");
                throw new Exception("не удалось связаться с GitHub (" + ex.Message + "). Проверьте интернет.");
            }
            Dictionary<string, object> rel = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(json);
            ArrayList assets = rel["assets"] as ArrayList;
            if (assets != null)
            {
                foreach (object o in assets)
                {
                    Dictionary<string, object> a = o as Dictionary<string, object>;
                    string name = a["name"] as string;
                    if (name == null || !pick(name)) continue;
                    string digest = a.ContainsKey("digest") ? a["digest"] as string : null;
                    if (string.IsNullOrEmpty(digest) || !digest.StartsWith("sha256:") || digest.Length != 71)
                        throw new Exception("GitHub не сообщил контрольную сумму файла " + name + " — без неё ставить его небезопасно.");
                    Asset r2 = new Asset();
                    r2.Name = name;
                    r2.Url = a["browser_download_url"] as string;
                    r2.Sha256 = digest.Substring(7).ToLowerInvariant();
                    r2.Size = Convert.ToInt64(a["size"]);
                    r2.Tag = rel["tag_name"] as string;
                    return r2;
                }
            }
            throw new Exception("в последнем выпуске " + repo + " нет нужного файла.");
        }

        public static void Download(Asset a, string dest, Action<long, long> progress)
        {
            using (WebResponse resp = Req(a.Url).GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (FileStream f = File.Create(dest))
            {
                byte[] buf = new byte[65536];
                long got = 0;
                int n;
                while ((n = s.Read(buf, 0, buf.Length)) > 0)
                {
                    f.Write(buf, 0, n);
                    got += n;
                    if (progress != null) progress(got, a.Size);
                }
            }
            string h;
            using (FileStream f = File.OpenRead(dest))
            using (SHA256 sha = SHA256.Create()) h = BitConverter.ToString(sha.ComputeHash(f)).Replace("-", "").ToLowerInvariant();
            if (h != a.Sha256)
            {
                try { File.Delete(dest); } catch { }
                throw new Exception("скачанный файл " + a.Name + " не совпал с оригиналом на GitHub — возможно, его подменили по дороге. Ничего не установлено.");
            }
        }
    }

    // ---------- окно установки ----------
    class SetupForm : Form
    {
        static readonly Color Bg = Color.FromArgb(30, 31, 34), Text1 = Color.FromArgb(235, 236, 240),
            Sub = Color.FromArgb(160, 164, 172), Accent = Color.FromArgb(76, 194, 120), Red = Color.FromArgb(240, 100, 100);
        Label lblHead, lblInfo, lblDir, lblStatus;
        LinkLabel lnkDir;
        CheckBox chkAv;
        Button btnGo;
        ProgressBar bar;
        string dir;
        string existing;
        bool working, done;

        public SetupForm()
        {
            Text = Program.AppName + " — установка";
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96f, 96f);
            ClientSize = new Size(480, 330);
            BackColor = Bg;
            ForeColor = Text1;
            Font = new Font("Segoe UI", 10f);

            existing = Program.FindInstalled();
            dir = existing ?? Program.DefaultDir();

            lblHead = Add(new Label(), 24, 18, 432, 36);
            lblHead.Font = new Font("Segoe UI Semibold", 17f);
            lblHead.Text = existing != null ? "Обновить «" + Program.AppName + "»" : "Установить «" + Program.AppName + "»";
            lblInfo = Add(new Label(), 24, 60, 432, 64);
            lblInfo.ForeColor = Sub;
            lblInfo.Text = existing != null
                ? "Программа уже установлена. Установщик скачает свежие версии и заменит файлы, ваши настройки и списки останутся."
                : "Обход блокировок YouTube, Discord и Telegram. Установщик скачает с GitHub свежую сборку запрета и программу (около 5 МБ) и всё настроит сам.";
            lblDir = Add(new Label(), 24, 130, 360, 40);
            lblDir.ForeColor = Sub;
            lblDir.Font = new Font("Segoe UI", 9f);
            lblDir.Text = "Папка: " + dir;
            lnkDir = Add(new LinkLabel(), 390, 130, 70, 20);
            lnkDir.Text = "Изменить";
            lnkDir.TextAlign = ContentAlignment.TopRight;
            lnkDir.LinkColor = Accent; lnkDir.ActiveLinkColor = Accent;
            lnkDir.Visible = existing == null;
            lnkDir.LinkClicked += delegate { ChooseDir(); };
            chkAv = Add(new CheckBox(), 24, 176, 432, 44);
            chkAv.Text = "Добавить папку в исключения Защитника Windows (иначе он может по ошибке удалить сетевой фильтр)";
            chkAv.Checked = true;
            chkAv.ForeColor = Text1;
            bar = Add(new ProgressBar(), 24, 232, 432, 8);
            bar.Visible = false;
            lblStatus = Add(new Label(), 24, 246, 432, 22);
            lblStatus.ForeColor = Sub;
            lblStatus.Font = new Font("Segoe UI", 9f);
            btnGo = Add(new Button(), 24, 272, 432, 42);
            btnGo.Text = existing != null ? "Обновить" : "Установить";
            btnGo.FlatStyle = FlatStyle.Flat;
            btnGo.FlatAppearance.BorderSize = 0;
            btnGo.BackColor = Accent;
            btnGo.ForeColor = Color.FromArgb(20, 22, 24);
            btnGo.Font = new Font("Segoe UI Semibold", 11f);
            btnGo.Click += delegate { if (done) Close(); else Start(); };
            AcceptButton = btnGo;

            string why = Program.Unsupported();
            if (why != null)
            {
                lblInfo.Text = why;
                lblInfo.ForeColor = Red;
                btnGo.Text = "Закрыть";
                done = true;
                chkAv.Enabled = false; lnkDir.Visible = false;
            }
        }

        T Add<T>(T c, int x, int y, int w, int h) where T : Control
        {
            c.Location = new Point(x, y);
            c.Size = new Size(w, h);
            Controls.Add(c);
            return c;
        }

        void ChooseDir()
        {
            using (FolderBrowserDialog d = new FolderBrowserDialog())
            {
                d.Description = "Куда установить программу. Лучше отдельная папка: в ней не должно быть других файлов.";
                if (d.ShowDialog(this) != DialogResult.OK) return;
                string p = d.SelectedPath;
                // всегда отдельная папка «Улучшенный запрет» внутри выбранной: при удалении стирается только она
                if (!File.Exists(Path.Combine(p, @"improved\common.ps1"))) p = Path.Combine(p, Program.AppName);
                dir = p;
                lblDir.Text = "Папка: " + dir;
            }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (working)
            {
                e.Cancel = true;
                MessageBox.Show(this, "Подождите, установка ещё идёт.", Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            base.OnFormClosing(e);
        }

        void Say(string t) { BeginInvoke((Action)delegate { lblStatus.ForeColor = Sub; lblStatus.Text = t; }); }
        void Bar(int pct) { BeginInvoke((Action)delegate { bar.Value = Math.Max(0, Math.Min(100, pct)); }); }

        void Start()
        {
            working = true;
            btnGo.Enabled = false;
            chkAv.Enabled = false;
            lnkDir.Visible = false;
            bar.Visible = true;
            bool av = chkAv.Checked;
            Thread t = new Thread(delegate ()
            {
                string err = null;
                try { Install(av); }
                catch (Exception ex) { err = ex.Message; }
                BeginInvoke((Action)delegate { Finish(err); });
            });
            t.IsBackground = true;
            t.Start();
        }

        void Finish(string err)
        {
            working = false;
            btnGo.Enabled = true;
            if (err == null)
            {
                bar.Value = 100;
                lblStatus.ForeColor = Accent;
                lblStatus.Text = "Готово! Программа открывается.";
                btnGo.Text = "Закрыть";
                done = true;
                string exe = Path.Combine(dir, Program.AppName + ".exe");
                try
                {
                    // через Проводник — программа откроется от имени того, кто сидит за компьютером, а не администратора
                    if (File.Exists(exe)) Process.Start(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), "\"" + exe + "\"");
                    else lblStatus.Text = "Готово. Откройте программу ярлыком «" + Program.AppName + "» на рабочем столе.";
                }
                catch { }
                System.Windows.Forms.Timer close = new System.Windows.Forms.Timer();
                close.Interval = 4000;
                close.Tick += delegate { close.Stop(); Close(); };
                close.Start();
            }
            else
            {
                lblStatus.ForeColor = Red;
                lblStatus.Text = "Не получилось.";
                btnGo.Text = "Попробовать ещё раз";
                MessageBox.Show(this, "Установка не удалась: " + err, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }

        void Install(bool av)
        {
            // 1. Исключение в Защитнике — до того, как появятся файлы обхода
            if (av)
            {
                Say("Добавляю папку в исключения Защитника Windows...");
                Program.RunPs("-Command \"try { Add-MpPreference -ExclusionPath @('" + dir.Replace("'", "''") + "', '" + Program.Junction + "') -ErrorAction Stop } catch {}\"", 60000);
            }
            Bar(5);
            if (existing != null) UpdateExisting(); else FreshInstall();
            // «Приложения Windows» → удалить
            RegisterUninstall();
            Bar(100);
        }

        // Уже установлено: обновляет сама программа (improved\update.ps1) — с резервной копией и откатом,
        // сохраняя настройки, свои списки и стратегию
        void UpdateExisting()
        {
            Say("Обновляю программу и запрет (до нескольких минут)...");
            Bar(20);
            int code = Program.RunPs("-File \"" + Path.Combine(dir, @"improved\update.ps1") + "\" -Quiet", 900000);
            if (code == 3) throw new Exception("сейчас идёт подбор стратегии. Подождите пару минут и нажмите «Попробовать ещё раз».");
            if (code != 0) throw new Exception("обновление не прошло (код " + code + "). Подробности — в журнале программы: Настройки → «Журнал».");
        }

        void FreshInstall()
        {
            string tmp = Path.Combine(Path.GetTempPath(), "zapret-improved-setup");
            try { if (Directory.Exists(tmp)) Directory.Delete(tmp, true); } catch { }
            Directory.CreateDirectory(tmp);
            try
            {
                // 2. Что качать
                Say("Узнаю у GitHub последние версии...");
                Asset zap = GitHub.Latest(Program.ZapretRepo, delegate (string n) { return n.StartsWith("zapret-discord-youtube-") && n.EndsWith(".zip"); });
                Asset app = GitHub.Latest(Program.AppRepo, delegate (string n) { return n == Program.AppAsset; });
                long total = zap.Size + app.Size;
                Bar(10);

                // 3. Скачать и сверить
                string zapZip = Path.Combine(tmp, "zapret.zip"), appZip = Path.Combine(tmp, "app.zip");
                Say("Скачиваю запрет " + zap.Tag + "...");
                GitHub.Download(zap, zapZip, delegate (long got, long size) { Bar(10 + (int)(60.0 * got / Math.Max(1, total))); });
                Say("Скачиваю программу " + app.Tag + "...");
                GitHub.Download(app, appZip, delegate (long got, long size) { Bar(10 + (int)(60.0 * (zap.Size + got) / Math.Max(1, total))); });
                Say("Файлы совпадают с оригиналами на GitHub (SHA-256).");
                Bar(72);

                // 4. Распаковать во временную папку и только потом класть на место
                string stage = Path.Combine(tmp, "x");
                Extract(zapZip, ZapretPrefix(zapZip), stage);
                Extract(appZip, "", stage);
                string engine = File.Exists(Path.Combine(stage, @"bin\winws2.exe")) ? "winws2.exe" : "winws.exe";
                if (!File.Exists(Path.Combine(stage, @"bin\" + engine)) || !File.Exists(Path.Combine(stage, @"improved\setup.ps1")))
                    throw new Exception("в скачанных архивах не хватает файлов.");
                if (engine == "winws2.exe" && !File.Exists(Path.Combine(stage, @"lua\zapret-lib.lua")))
                    throw new Exception("в архиве запрета нет файлов lua для winws2.");

                // прошлая попытка могла успеть включить обход — он держит файлы
                Say("Раскладываю файлы...");
                StopRunning();
                CopyTree(stage, dir);
                Bar(84);

                // 5. Настройка: собрать окно программы, ярлыки, запуск без вопросов Windows
                Say("Настраиваю программу (до минуты)...");
                int code = Program.RunPs("-File \"" + Path.Combine(dir, @"improved\setup.ps1") + "\" -Silent", 300000);
                if (code == 2) throw new Exception(Program.Unsupported() ?? "этот компьютер не подходит для обхода.");
                if (code == -1) throw new Exception("настройка программы зависла. Попробуйте ещё раз или перезагрузите компьютер.");
                if (!File.Exists(Path.Combine(dir, Program.AppName + ".exe")))
                    throw new Exception("не собралось окно программы. Откройте в папке программы «УСТАНОВИТЬ ПРИЛОЖЕНИЕ» — там будет видно, что не так.");
                Bar(96);
            }
            finally
            {
                try { Directory.Delete(tmp, true); } catch { }
            }
        }

        static void StopRunning()
        {
            string sys = Environment.SystemDirectory;
            Program.RunWait(Path.Combine(sys, "sc.exe"), "stop zapret", 30000);
            Program.RunWait(Path.Combine(sys, "taskkill.exe"), "/F /IM winws.exe /IM winws2.exe", 15000);
            Program.RunWait(Path.Combine(sys, "sc.exe"), "stop WinDivert", 15000);
            Program.RunWait(Path.Combine(sys, "sc.exe"), "stop WinDivert14", 15000);
            Program.RunWait(Path.Combine(sys, "taskkill.exe"), "/F /IM TgWsProxy_windows.exe", 15000);
            Program.RunWait(Path.Combine(sys, "taskkill.exe"), "/F /IM \"" + Program.AppName + ".exe\"", 15000);
            Program.RunPs("-Command \"Get-CimInstance Win32_Process -Filter \\\"Name='powershell.exe'\\\" | Where-Object { $_.CommandLine -like '*\\improved\\app.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }\"", 30000);
            Thread.Sleep(1500);
        }

        // в архиве Flowseal всё лежит в папке верхнего уровня (или прямо в корне)
        static string ZapretPrefix(string zip)
        {
            using (ZipArchive z = ZipFile.OpenRead(zip))
                foreach (string engine in new string[] { "winws2.exe", "winws.exe" })
                    foreach (ZipArchiveEntry e in z.Entries)
                    {
                        string n = e.FullName.Replace('\\', '/');
                        string suffix = "bin/" + engine;
                        if (n.EndsWith(suffix, StringComparison.OrdinalIgnoreCase)) return n.Substring(0, n.Length - suffix.Length);
                    }
            throw new Exception("в архиве запрета нет bin\\winws.exe или bin\\winws2.exe.");
        }

        static void Extract(string zip, string prefix, string dest)
        {
            string root = Path.GetFullPath(dest).TrimEnd('\\') + "\\";
            using (ZipArchive z = ZipFile.OpenRead(zip))
            {
                foreach (ZipArchiveEntry e in z.Entries)
                {
                    string n = e.FullName.Replace('\\', '/');
                    if (!n.StartsWith(prefix, StringComparison.Ordinal)) continue;
                    n = n.Substring(prefix.Length);
                    if (n.Length == 0) continue;
                    string target = Path.GetFullPath(Path.Combine(root, n.Replace('/', '\\')));
                    if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase)) continue;   // ../ в имени — пропускаем
                    if (n.EndsWith("/")) { Directory.CreateDirectory(target); continue; }
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    e.ExtractToFile(target, true);
                }
            }
        }

        static void CopyTree(string src, string dest)
        {
            Directory.CreateDirectory(dest);
            foreach (string f in Directory.GetFiles(src))
            {
                string t = Path.Combine(dest, Path.GetFileName(f));
                if (File.Exists(t)) File.SetAttributes(t, FileAttributes.Normal);
                File.Copy(f, t, true);
            }
            foreach (string d in Directory.GetDirectories(src)) CopyTree(d, Path.Combine(dest, Path.GetFileName(d)));
        }

        void RegisterUninstall()
        {
            // поставлено прежним установщиком Inno Setup — у него своё удаление
            try { using (RegistryKey k = Registry.LocalMachine.OpenSubKey(Program.InnoKey)) if (k != null) return; } catch { }
            string un = Path.Combine(dir, "Удалить программу.exe");
            try { File.Copy(Application.ExecutablePath, un, true); } catch { return; }
            string ver = "";
            try { ver = File.ReadAllText(Path.Combine(dir, @"improved\version.txt")).Trim(); } catch { }
            using (RegistryKey k = Registry.LocalMachine.CreateSubKey(Program.UninstKey))
            {
                k.SetValue("DisplayName", Program.AppName);
                k.SetValue("DisplayVersion", ver);
                k.SetValue("Publisher", "на основе zapret-discord-youtube (Flowseal)");
                k.SetValue("DisplayIcon", Path.Combine(dir, @"improved\app.ico"));
                k.SetValue("InstallLocation", dir);
                k.SetValue("UninstallString", "\"" + un + "\" /uninstall");
                k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
        }
    }

    // ---------- удаление ----------
    static class Uninstaller
    {
        public static int Run(string dir)
        {
            if (string.IsNullOrEmpty(dir))
            {
                dir = Path.GetDirectoryName(Application.ExecutablePath);
                if (!File.Exists(Path.Combine(dir, @"improved\common.ps1"))) dir = Program.FindInstalled();
                if (dir == null) { MessageBox.Show("Программа не найдена — похоже, она уже удалена.", Program.AppName); return 1; }
                if (MessageBox.Show("Удалить «" + Program.AppName + "»?\n\nОбход выключится, задачи и ярлыки удалятся, настройки DNS вернутся прежние, папка программы удалится.",
                    Program.AppName, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return 1;
                // из самой папки себя не удалить — запускаемся из временной копии
                string copy = Path.Combine(Path.GetTempPath(), "zapret-improved-uninstall.exe");
                try
                {
                    File.Copy(Application.ExecutablePath, copy, true);
                    Process.Start(new ProcessStartInfo(copy, "/uninstall \"" + dir + "\"") { UseShellExecute = false });
                    return 0;
                }
                catch { }
            }
            Cursor.Current = Cursors.WaitCursor;
            string un = Path.Combine(dir, @"improved\uninstall.ps1");
            if (File.Exists(un)) Program.RunPs("-File \"" + un + "\" -Silent", 300000);
            Program.RunWait(Path.Combine(Environment.SystemDirectory, "taskkill.exe"), "/F /IM \"" + Program.AppName + ".exe\"", 15000);
            Thread.Sleep(1500);
            try { Registry.LocalMachine.DeleteSubKeyTree(Program.UninstKey); } catch { }
            // удаляем только своё: если программу когда-то распаковали в «Загрузки» или на рабочий стол,
            // остальные файлы там останутся
            DeleteOwn(dir);
            if (Directory.Exists(Path.Combine(dir, "improved")) || Directory.Exists(Path.Combine(dir, "bin")))
                MessageBox.Show("Программа удалена, но часть файлов в папке занята. Удалите папку вручную после перезагрузки:\n" + dir, Program.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
            else
                MessageBox.Show("«" + Program.AppName + "» удалён.", Program.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
            return 0;
        }

        static readonly string[] OwnDirs = { "bin", "lists", "utils", "improved", "tgproxy", "installer", "backup", "backup-app", ".service", ".github" };
        static readonly string[] OwnFiles = { "service.bat", "ПРОЧТИ МЕНЯ.txt", "УСТАНОВИТЬ ПРИЛОЖЕНИЕ.bat", "УДАЛИТЬ ИЗ СИСТЕМЫ.bat", "ЗАПУСК - меню.bat", "Удалить программу.exe" };

        static void DeleteOwn(string dir)
        {
            foreach (string d in OwnDirs)
            {
                string p = Path.Combine(dir, d);
                try { if (Directory.Exists(p)) Directory.Delete(p, true); } catch { }
            }
            try
            {
                foreach (string f in Directory.GetFiles(dir))
                {
                    string n = Path.GetFileName(f);
                    bool own = Array.IndexOf(OwnFiles, n) >= 0 || (n.StartsWith("general", StringComparison.OrdinalIgnoreCase) && n.EndsWith(".bat", StringComparison.OrdinalIgnoreCase))
                        || n.StartsWith(Program.AppName + ".exe", StringComparison.OrdinalIgnoreCase);
                    if (own) { try { File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); } catch { } }
                }
                if (Directory.GetFileSystemEntries(dir).Length == 0) Directory.Delete(dir);
            }
            catch { }
        }
    }
}
