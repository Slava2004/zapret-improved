using System;
using System.IO;
using System.Collections.Generic;
using System.Drawing;
using System.Web.Script.Serialization;
using ZapretImproved;

static class GameChecks
{
    static void Assert(bool ok, string name)
    {
        if (!ok) throw new Exception(name);
        Console.WriteLine("OK " + name);
    }

    internal static void Run()
    {
        string root = Paths.Root;
        string steam = Path.Combine(root,"steamapps");
        Directory.CreateDirectory(Path.Combine(steam,"common","Sample"));
        File.WriteAllText(Path.Combine(steam,"appmanifest_42.acf"),"\"name\" \"Sample game\"\n\"installdir\" \"Sample\"");
        var games = new List<GameProfile>();
        GameLibrary.Steam(games,root);
        GameLibrary.Steam(games,root);
        Assert(games.Count == 1 && games[0].Name=="Sample game","Steam and deduplication");
        string epic = Path.Combine(root,"example");
        Directory.CreateDirectory(epic);
        File.WriteAllText(Path.Combine(root,"example.item"),new JavaScriptSerializer().Serialize(
            new {DisplayName="Example 2",InstallLocation=epic,LaunchExecutable="none.exe"}));
        GameLibrary.Epic(games,root);
        Assert(games.Count == 2 && games[1].Mode==0 && games[1].Exe=="","Epic and disabled default");
        Assert(GameLibrary.Platform("Ubisoft Entertainment")=="Ubisoft" && GameLibrary.Platform("Riot Games")=="Riot Games"
            && GameLibrary.Platform("Electronic Arts")=="EA" && GameLibrary.Platform("Blizzard Entertainment")=="Battle.net","Publisher filters");
        Assert(GameProbe.ValidAddress("192.0.2.1") && !GameProbe.ValidAddress("999.1.1.1") &&
            !GameProbe.ValidAddress("192.0.2.1/24") && !GameProbe.ValidAddress("255.255.255.255"),"Single IPv4");
        var session = new GameSession { Server="192.0.2.1", Gateway="192.0.2.2" };
        foreach (int i in new int[]{20,30,-1,-1,-1,40,44})
            GameMonitor.Record(session,new int[]{1,i,-1});
        var v = session.External;
        Assert(v.Count==7 && v.Replies==4 && v.Peak==44 && v.Sum==134 && v.Diff==14 && v.Pairs==2 && v.Gaps==1,"RTT, jitter and gaps");
        Assert(session.Advice().Contains("неизвестна") && session.Match.Summary().Contains("нет ICMP"),"silent endpoint");
        for (int i=0;i<130;i++) v.Record(i);
        Assert(v.Trend.Count==120,"bounded history");
        Assert(MainForm.GameAction(true,false,"",true,false)=="gamepause" &&
            MainForm.GameAction(false,true,"game",true,false)=="resume","pause lifecycle");
        Assert(MainForm.GameAction(false,true,"timer",true,false)==null &&
            MainForm.GameAction(false,true,"vpn",true,true)==null &&
            MainForm.GameAction(false,true,"game",true,true)=="vpnpause" &&
            MainForm.GameAction(true,true,"",true,false)==null &&
            MainForm.GameAction(true,false,"",false,false)==null,"manual and VPN precedence");
        games[0].History.Add(session);
        var path = Path.Combine(root,"profiles.json");
        GameLibrary.Save(path,games);
        GameLibrary.Save(path,games);
        var loaded=GameLibrary.Load(path);
        Assert(loaded[0].History[0].External.Replies==v.Replies,"profile storage");
        using (var form = new GamesWindow(new GameMonitor(loaded)))
        using (var panel = new System.Windows.Forms.Panel { Size=form.ClientSize, BackColor=Theme.Bg })
        using (var image = new Bitmap(panel.Width,panel.Height))
        {
            while (form.Controls.Count>0) panel.Controls.Add(form.Controls[0]);
            panel.CreateControl();
            panel.DrawToBitmap(image,panel.ClientRectangle);
            Assert(panel.Controls.Count>15 && panel.Controls[0].Visible,"Games window controls");
            image.Save(Path.Combine(root,"games.png"));
        }
    }
}
