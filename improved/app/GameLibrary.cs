using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace ZapretImproved
{
    internal sealed class GameProfile
    {
        public string Name { get; set; }
        public string Source { get; set; }
        public string Folder { get; set; }
        public string Exe { get; set; }
        public string Server { get; set; }
        public string Group { get; set; }
        public int Mode { get; set; } // 0 off, 1 monitor, 2 pause, 3 both
        public bool Favorite { get; set; }
        public List<GameSession> History { get; set; }
        public GameProfile()
        {
            Name = Source = Folder = Exe = Server = Group = "";
            History = new List<GameSession>();
        }
        public override string ToString() { return (Favorite ? "★  " : "") + Name; }
    }

    internal static class GameLibrary
    {
        internal static readonly string Store = Path.Combine(Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData), "ZapretImproved", "games.json");

        static JavaScriptSerializer Json()
        {
            return new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };
        }

        public static List<GameProfile> Load(string path)
        {
            if (!File.Exists(path)) return new List<GameProfile>();
            var profiles = Json().Deserialize<List<GameProfile>>(File.ReadAllText(path));
            if (profiles == null || profiles.Any(p => p == null || String.IsNullOrWhiteSpace(p.Name)
                || p.Mode < 0 || p.Mode > 3 || p.History == null || p.Exe == null || p.Server == null))
                throw new InvalidDataException("Проверьте файл игровых профилей.");
            return profiles;
        }

        public static void Save(string path, List<GameProfile> profiles)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string temp = path + ".tmp";
            File.WriteAllText(temp, Json().Serialize(profiles));
            if (File.Exists(path)) File.Replace(temp, path, path + ".bak");
            else File.Move(temp, path);
        }

        internal static string Field(string text, string key)
        {
            Match m = Regex.Match(text, "\"" + key + "\"\\s*\"([^\"]+)\"", RegexOptions.IgnoreCase);
            return m.Success ? m.Groups[1].Value.Replace(@"\\", @"\") : "";
        }

        static string Read(string path)
        {
            try { if (File.Exists(path) && new FileInfo(path).Length < 4194304) return File.ReadAllText(path); }
            catch (Exception) { }
            return "";
        }

        static string[] Files(string dir, string pattern)
        {
            try { return Directory.GetFiles(dir, pattern, SearchOption.TopDirectoryOnly); }
            catch (Exception) { return new string[0]; }
        }

        static void Add(List<GameProfile> result, string title, string source, string folder, string exe)
        {
            if (String.IsNullOrWhiteSpace(title) || String.IsNullOrWhiteSpace(folder)
                || folder.StartsWith(@"\\") || !Path.IsPathRooted(folder) || !Directory.Exists(folder)) return;
            string root = Path.GetFullPath(folder).TrimEnd('\\');
            if (root.Length < 4 || result.Any(g => String.Equals(g.Folder, root, StringComparison.OrdinalIgnoreCase))) return;
            string file = String.IsNullOrEmpty(exe) ? "" : Path.GetFullPath(Path.Combine(root, exe));
            if (!file.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase)
                || !file.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || !File.Exists(file)) file = "";
            result.Add(new GameProfile { Name = title.Trim(), Folder = root, Source = source, Exe = file });
        }

        internal static void Steam(List<GameProfile> result, string root)
        {
            if (String.IsNullOrEmpty(root)) return;
            var folders = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { root };
            string config = Read(Path.Combine(root, @"steamapps\libraryfolders.vdf"));
            foreach (Match m in Regex.Matches(config, "\"path\"\\s*\"([^\"]+)\""))
                folders.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
            foreach (string library in folders)
            {
                if (library.StartsWith(@"\") || !Path.IsPathRooted(library)) continue;
                string dir = Path.Combine(library, "steamapps");
                foreach (string path in Files(dir, "appmanifest_*.acf"))
                {
                    string text = Read(path), sub = Field(text, "installdir");
                    if (sub.Length == 0 || sub.Contains("..") || sub.IndexOfAny(new char[]{'\\','/',':'}) >= 0) continue;
                    string id = Field(text, "appid");
                    string exe = id == "730" ? @"game\bin\win64\cs2.exe" :
                        id == "570" ? @"game\bin\win64\dota2.exe" : "";
                    Add(result, Field(text,"name"), "Steam", Path.Combine(dir,"common",sub), exe);
                }
            }
        }

        internal static void Epic(List<GameProfile> result, string dir)
        {
            foreach (string path in Files(dir, "*.item"))
            {
                try
                {
                    var item = Json().Deserialize<Dictionary<string,object>>(Read(path));
                    if (item.ContainsKey("bIsIncompleteInstall") && Object.Equals(item["bIsIncompleteInstall"],true)) continue;
                    Add(result, (string)item["DisplayName"], "Epic Games", (string)item["InstallLocation"],
                        item.ContainsKey("LaunchExecutable") ? item["LaunchExecutable"] as string : "");
                }
                catch (Exception) { continue; }
            }
        }

        internal static string Platform(string publisher)
        {
            string p = publisher.ToLowerInvariant();
            if (p.Contains("riot games")) return "Riot Games";
            if (p.Contains("blizzard")) return "Battle.net";
            if (p.Contains("electronic arts")) return "EA";
            if (p.Contains("ubisoft")) return "Ubisoft";
            return "";
        }

        static void Installed(List<GameProfile> result, RegistryKey hive, string location)
        {
            using (var list = hive.OpenSubKey(location))
            {
                if (list == null) return;
                foreach (string key in list.GetSubKeyNames())
                try
                {
                    using (var item = list.OpenSubKey(key))
                    {
                        if (item == null) continue;
                        string platform = Platform(Convert.ToString(item.GetValue("Publisher")));
                        string title = Convert.ToString(item.GetValue("DisplayName"));
                        if (platform == "" || Regex.IsMatch(title, @"^(Riot Client|Battle\.net|EA app|Ubisoft Connect|Riot Vanguard)$", RegexOptions.IgnoreCase)) continue;
                        Add(result,title,platform,Convert.ToString(item.GetValue("InstallLocation")),"");
                    }
                }
                catch (Exception) { continue; }
            }
        }

        public static List<GameProfile> Discover()
        {
            var result = new List<GameProfile>();
            try { Steam(result, Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam","SteamPath","") as string); }
            catch (Exception) { }
            Epic(result, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                @"Epic\EpicGamesLauncher\Data\Manifests"));
            foreach (RegistryKey hive in new[] { Registry.CurrentUser, Registry.LocalMachine })
            foreach (string key in new[] { @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
                @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall" })
                try { Installed(result,hive,key); } catch (Exception) { }
            return result;
        }
    }
}
