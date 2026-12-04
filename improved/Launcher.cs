// «Улучшенный запрет» — запускалка окна приложения.
// Собирается на вашем компьютере встроенным в Windows компилятором (.NET Framework 4, C# 5).
// Окну нужны права администратора. Чтобы Windows не спрашивала «Разрешить?» при каждом запуске,
// установщик создаёт задачу Планировщика «Улучшенный запрет (окно)» с наивысшими правами,
// и запускалка просто запускает её. Если задачи нет — окно само попросит разрешение, как раньше.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Windows.Forms;

[assembly: AssemblyTitle("Улучшенный запрет")]
[assembly: AssemblyProduct("Улучшенный запрет")]
[assembly: AssemblyDescription("Обход блокировок YouTube, Discord и Telegram (на основе zapret)")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "improved\\app.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("Не найден файл improved\\app.ps1.\n\nЭтот .exe должен лежать в папке «улучшенный запрет» рядом с папкой improved.",
                "Улучшенный запрет", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }

        bool tray = false;
        foreach (string a in args)
        {
            string x = a.Trim().ToLowerInvariant();
            if (x == "/tray" || x == "-tray") tray = true;
        }

        // без прав администратора — пробуем запуститься через задачу Планировщика (без окна «Разрешить?»)
        if (!IsAdmin() && !tray && RunLaunchTask()) return 0;

        string ps = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell\\v1.0\\powershell.exe");
        if (!File.Exists(ps)) ps = "powershell.exe";

        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = ps;
        psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File \"" + script + "\"" + (tray ? " -Tray" : "");
        psi.WorkingDirectory = dir;
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        try
        {
            Process.Start(psi);
        }
        catch (Exception ex)
        {
            MessageBox.Show("Не удалось запустить PowerShell:\n" + ex.Message, "Улучшенный запрет",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 2;
        }
        return 0;
    }

    static bool IsAdmin()
    {
        try
        {
            WindowsPrincipal p = new WindowsPrincipal(WindowsIdentity.GetCurrent());
            return p.IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch { return false; }
    }

    static bool RunLaunchTask()
    {
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = Path.Combine(Environment.SystemDirectory, "schtasks.exe");
            psi.Arguments = "/run /tn \"Улучшенный запрет (окно)\"";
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
