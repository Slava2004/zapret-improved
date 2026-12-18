// «Улучшенный запрет» — окно программы, значок у часов и сторож.
// Собирается на вашем компьютере встроенным в Windows компилятором (.NET Framework 4, C# 5) — см. improved\setup.ps1.
//   «Улучшенный запрет.exe»            — окно (если окно уже открыто, просто показывает его);
//   «Улучшенный запрет.exe /tray»      — запуск свёрнутым к часам (при входе в Windows);
//   «Улучшенный запрет.exe /watchdog»  — сторож (его запускает Планировщик от имени системы).
// Действия (включить, подобрать, проверить...) выполняет improved\task.ps1, окно показывает их ход.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Улучшенный запрет")]
[assembly: AssemblyProduct("Улучшенный запрет")]
[assembly: AssemblyDescription("Обход блокировок YouTube, Discord и Telegram (на основе zapret)")]
[assembly: AssemblyVersion("3.3.0.0")]
[assembly: AssemblyFileVersion("3.3.0.0")]

namespace ZapretImproved
{
    static class Program
    {
        // Версия программы — из improved\version.txt (её меняет обновление, а .exe пересобирается)
        static string version;
        public static string Version
        {
            get
            {
                if (version == null)
                {
                    version = "2.0";
                    try
                    {
                        foreach (string l in File.ReadAllLines(Path.Combine(Paths.Improved, "version.txt")))
                            if (l.Trim().Length > 0) { version = l.Trim(); break; }
                    }
                    catch { }
                }
                return version;
            }
        }
        public static Mutex AppMutex;

        [STAThread]
        static int Main(string[] args)
        {
            bool tray = false, watchdog = false;
            foreach (string a in args)
            {
                string x = a.Trim().ToLowerInvariant().TrimStart('/', '-');
                if (x == "tray") tray = true;
                else if (x == "watchdog") watchdog = true;
            }

            if (watchdog) return Watchdog.Run();

            if (!File.Exists(Paths.TaskScript))
            {
                MessageBox.Show("Не найден файл improved\\task.ps1.\n\nЭтот .exe должен лежать в папке «улучшенный запрет» рядом с папкой improved.",
                    "Улучшенный запрет", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }

            if (!Sys.IsAdmin())
            {
                // без прав администратора: задача Планировщика запускает окно с правами без вопроса «Разрешить?»
                if (!tray && RunLaunchTask()) return 0;
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo(Application.ExecutablePath, tray ? "/tray" : "");
                    psi.UseShellExecute = true;
                    psi.Verb = "runas";
                    psi.WorkingDirectory = Paths.Root;
                    Process.Start(psi);
                }
                catch { }
                return 0;
            }

            // одна копия: вторая просто показывает окно первой
            bool created;
            AppMutex = new Mutex(true, "Local\\ZapretImprovedApp", out created);
            EventWaitHandle show = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\ZapretImprovedShow");
            if (!created)
            {
                if (!tray) show.Set();
                return 0;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try
            {
                using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) Theme.Scale = Math.Min(g.DpiX / 96f,
                    Math.Min((Screen.PrimaryScreen.WorkingArea.Width - 32) / 780f,
                             (Screen.PrimaryScreen.WorkingArea.Height - 64) / 600f));
            }
            catch { }

            Application.ThreadException += delegate (object s, ThreadExceptionEventArgs e)
            {
                Log.Write("Окно: ошибка — " + e.Exception.Message);
            };
            MainForm f = new MainForm(tray, show);
            Application.Run(f);
            try { AppMutex.ReleaseMutex(); } catch { }
            return 0;
        }

        public static void ReleaseInstance()
        {
            try { AppMutex.ReleaseMutex(); AppMutex.Dispose(); } catch { }
        }

        static bool RunLaunchTask()
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Path.Combine(Environment.SystemDirectory, "schtasks.exe");
                psi.Arguments = "/run /tn \"" + Paths.LaunchTask + "\"";
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                Process p = Process.Start(psi);
                p.StandardOutput.ReadToEnd();
                p.StandardError.ReadToEnd();
                p.WaitForExit(10000);
                return p.HasExited && p.ExitCode == 0;
            }
            catch { return false; }
        }
    }
}
