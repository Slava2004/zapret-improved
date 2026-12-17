using System;
using System.Collections.Generic;
using System.Windows.Forms;
using ZapretImproved;

class Checks
{
    static void Check(bool ok, string name)
    {
        if (!ok) throw new Exception(name);
        Console.WriteLine("OK " + name);
    }

    static void Hour(string expected, params string[] samples)
    {
        Check(HistoryChart.Hour(new List<string>(samples)) == expected, String.Join("+", samples));
    }

    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        GameChecks.Run();
        MainForm.TestLayout(Paths.Root);
        Console.WriteLine("OK layout 100/125/150");
        var results = new List<SiteResult>();
        results.Add(new SiteResult { T = new SiteTarget { Group = "YouTube" }, Ok = true });
        results.Add(new SiteResult { T = new SiteTarget { Group = "YouTube" }, Ok = false });
        Check(History.GroupState(results, "YouTube") == "partial", "mixed service");
        Check(History.GroupState(results, "Discord") == "-", "missing service");
        System.IO.Directory.CreateDirectory(Paths.Improved);
        History.Add("ok");
        History.Add("partial", results);
        Check(History.Load(DateTime.Today).Count == 2, "legacy and current history");
        Check(History.Load(DateTime.Today, 2).Count == 1, "service series");
        Check(History.Load(DateTime.Today, 3).Count == 0, "unobserved service");
        Hour("partial", "ok", "partial");
        Hour("fail", "down", "offline");
        Hour("fail", "ok", "fail", "pause");
        Hour("fixed", "fail", "fail", "ok");
        Hour("off", "pause");
        Hour(null, "unknown");
        var data = new List<KeyValuePair<DateTime,string>>();
        foreach (string state in new[] {"offline", "pause", "off"})
            data.Add(new KeyValuePair<DateTime,string>(DateTime.Now, state));
        Check(HistoryChart.Summary(data, true).Contains("Нет проверок"), "no observations");
        foreach (string state in new[] {"partial", "fail", "ok", "ok"})
            data.Add(new KeyValuePair<DateTime,string>(DateTime.Now, state));
        string summary = HistoryChart.Summary(data, true);
        Check(summary.Contains("50%") && summary.Contains("2 из 4"), "non-checks excluded");
        Check(summary.Contains("Восстановлений  1"), "recovery counted once");
        Check(Sys.CompareVersion("3.0.0", "2.7.0") > 0, "upgrade");
    }
}
