global using System;
global using System.IO;
global using System.Linq;
global using System.Threading.Tasks;
global using System.Collections.Generic;
global using System.Diagnostics;
global using System.IO.Compression;
global using System.Text.RegularExpressions;
global using System.Net.Http;
global using System.Security.Cryptography;
global using System.Text;
global using System.Text.Json;

record Item(string path, long size, string sha256, string source, string label);
record Pack(int schema, string name, string version, Dictionary<string, Item> requires, Item[] files, string[] retired, Dictionary<string, string[]> known);
record Change(string path, string old, Item next, bool conflict)
{
    public override string ToString() => (conflict ? "Конфлікт" : next == null ? "Прибрати" : old == null ? "Додати" : "Оновити") + "    " + path;
}
class Sync
{
    public const string repo = "myasnoemyasko/gta-coop-launcher", raw = "https://raw.githubusercontent.com/" + repo + "/";
    public static readonly string home = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CoopPreview");
    public static HttpClient http = new() { Timeout = TimeSpan.FromMinutes(15) };
    static Sync() { http.DefaultRequestHeaders.UserAgent.ParseAdd("CoopPreview/0.10"); }
    public string root, rev;
    public Pack m;
    public Action<string> log;
    public Action<double, string> progress;
    public List<Change> plan = new();
    public List<string> missing = new();
    public static string Hash(string file)
    {
        if (!File.Exists(file)) return null;
        using var s = File.OpenRead(file); return Convert.ToHexString(SHA256.HashData(s)).ToLowerInvariant();
    }
    public static bool Optional(string k) => Regex.IsMatch(k, @"^(?:scripts/|modloader/[^./][^/]*/(?:[^/]+/)*)?[^/]+\.asi$", RegexOptions.IgnoreCase) && !Regex.IsMatch(Path.GetFileName(k), @"^(coop|modloader|cleo|moonloader)\.asi$", RegexOptions.IgnoreCase);
    public string Safe(string k, bool read = false)
    {
        var p = root;
        if (!read && Regex.IsMatch(k, @"^(anim|audio|data|models|movies|text|readme|stconv|coop|cleo/cleo_saves|modloader/\.(data|profiles)|rainbomizer/logs|coopLauncher)/|^(eax|ogg|vorbis(file|hooked)?)\.dll$|^coop\.asi$|^(unins000.dat|guide.txt|инструкция.txt)$|\.(exe|bat|ini|log|sav|bak|b|rotation|toml|img|set)$", RegexOptions.IgnoreCase)) throw new IOException("Захищено " + k);
        foreach (var a in k.Split('/'))
        {
            if (a.Length == 0 || a.Trim() != a || a.EndsWith('.') || a.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 || Regex.IsMatch(a, @"^(con|prn|aux|nul|com\d|lpt\d)(\.|$)", RegexOptions.IgnoreCase)) throw new IOException(k);
            p = Path.Combine(p, a);
            try { if (File.GetAttributes(p).HasFlag(FileAttributes.ReparsePoint)) throw new IOException("Посилання " + k); } catch (FileNotFoundException) { } catch (DirectoryNotFoundException) { }
        }
        return p;
    }
    public static async Task<string> Head()
    {
        using var j = JsonDocument.Parse(await http.GetStringAsync("https://api.github.com/repos/" + repo + "/commits/main"));
        var h = j.RootElement.GetProperty("sha").GetString(); return Regex.IsMatch(h, "^[a-f0-9]{40}$") ? h : throw new IOException();
    }
    public async Task Scan(string fixture = null)
    {
        plan.Clear(); missing.Clear();
        string json = fixture != null ? File.ReadAllText(fixture) : await http.GetStringAsync(raw + (rev = await Head()) + "/coop-sync/manifest/managed.json");
        m = JsonSerializer.Deserialize<Pack>(json);
        if (m.schema != 1 || m.name != "gta-coop-launcher") throw new IOException("Формат збірки");
        foreach (var (k, v) in m.requires) if (Hash(Safe(k, true)) != v.sha256) missing.Add(k + "  " + v.label);
        int i = 0;
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var f in m.files.Concat(m.retired.Select(k => new Item(k, 0, null, null, null))))
        {
            string k = f.path;
            if (!seen.Add(k) || k.EndsWith(".coop-off", StringComparison.OrdinalIgnoreCase)) throw new IOException(k);
            if(k==ChaosChoice.Hub && ChaosChoice.Trial(this)) k=ChaosChoice.Stock;
            string p = Safe(k);
            if (Optional(k) && File.Exists(Safe(k + ".coop-off")))
            {
                if (File.Exists(p)) throw new IOException("Дві копії " + k);
                k += ".coop-off"; p = Safe(k);
            }
            var h = Hash(p);
            if (h != f.sha256) plan.Add(new(k, h, f.sha256 == null ? null : f, h != null && !(m.known.GetValueOrDefault(f.path) ?? []).Contains(h, StringComparer.OrdinalIgnoreCase)));
            if (++i % 20 == 0) progress((double)i / (m.files.Length + m.retired.Length), "Перевірено " + i);
        }
        log($"Збірка {m.version}   •   {m.files.Length} файлів   •   Змін {plan.Count}   •   Конфліктів {plan.Count(c => c.conflict)}");
        foreach (var s in missing) log("Перевір залежність   " + s);
        foreach (var c in plan.Take(40)) log(c.ToString());
    }
    public async Task Get(string url, string file, string title)
    {
        using var r = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead); r.EnsureSuccessStatusCode();
        long n = r.Content.Headers.ContentLength ?? 0, b = 0; var t = Stopwatch.StartNew(); long last = 0;
        await using var s = await r.Content.ReadAsStreamAsync(); await using var d = File.Create(file);
        byte[] buf = new byte[131072]; int l;
        while ((l = await s.ReadAsync(buf)) > 0)
        {
            await d.WriteAsync(buf.AsMemory(0, l)); b += l;
            if (t.ElapsedMilliseconds - last > 150)
            {
                last = t.ElapsedMilliseconds; double v = b / t.Elapsed.TotalSeconds;
                progress(n > 0 ? (double)b / n : 0, title + $"   {v / 1048576:F1} МБ/с  " + (n > 0 ? $"≈ {(n - b) / v:F0} с" : ""));
            }
        }
        if (n > 0 && b != n) throw new IOException("Неповний файл");
    }
    public static void Idle() { if (Process.GetProcessesByName("gta-sa").Length + Process.GetProcessesByName("gta_sa").Length > 0) throw new IOException("Спершу закрий GTA"); }
    public string backup; public async Task Apply(Change[] changes, string fixture = null)
    {
        Idle(); if (missing.Count > 0) throw new IOException("Перевір залежності");
        var dir = backup = Path.Combine(fixture == null ? home : root, "Backups", DateTime.Now.ToString("yyyyMMdd-HHmmss-fff"));
        Directory.CreateDirectory(dir); log("Резервна копія   " + dir);
        using var zip = changes.Any(c => c.next?.source == "base") ? (fixture == null ? await Base() : ZipFile.OpenRead(fixture)) : null;
        int i = 0;
        foreach (var c in changes)
        {
            var f = c.next; var tmp = Path.Combine(dir, (++i) + ".part"); if (f == null) continue;
            progress((double)i / changes.Length, $"{i} / {changes.Length}   {f.path}");
            if (f.source == "base") (zip.GetEntry("base/" + f.path) ?? throw new IOException(f.path)).ExtractToFile(tmp);
            else await Get(raw + rev + "/coop-sync/mod/" + string.Join("/", f.path.Split('/').Select(Uri.EscapeDataString)), tmp, $"{i} / {changes.Length}");
            if (Hash(tmp) != f.sha256 || new FileInfo(tmp).Length != f.size) throw new IOException("SHA-256   " + f.path);
        }
        Idle(); i = 0;
        foreach (var c in changes)
        {
            var dest = Safe(c.path); var tmp = Path.Combine(dir, (++i) + ".part");
            if (Hash(dest) != c.old) throw new IOException("Файл змінився   " + c.path);
            if (c.old != null) { var bak = Path.Combine(dir, "original", c.path); Directory.CreateDirectory(Path.GetDirectoryName(bak)); File.Copy(dest, bak); }
            if (c.next == null) File.Delete(dest);
            else { Directory.CreateDirectory(Path.GetDirectoryName(dest)); var local = dest + "." + Guid.NewGuid() + ".tmp"; File.Copy(tmp, local); File.Move(local, dest, c.old != null); File.Delete(tmp); }
            log("Готово   " + c.path);
        }
    }
    async Task<ZipArchive> Base()
    {
        const string name = "GTA-Coop-Base.zip";
        var path = Path.Combine(AppContext.BaseDirectory, name);
        if (!File.Exists(path)) path = Path.Combine(home, name);
        if (!File.Exists(path)) { await Get("https://github.com/" + repo + "/releases/download/base-2026.12.21/" + name, path + ".part", "База модів"); File.Move(path + ".part", path); }
        return ZipFile.OpenRead(path);
    }
}
