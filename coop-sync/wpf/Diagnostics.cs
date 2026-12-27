static class Diagnostics
{
    public static void AddLogs(Sync game, ZipArchive zip, Action<string> warn)
    {
        var paths = new List<string> {
            "coop/crash.log", "coop/coop.log", "moonloader/moonloader.log",
            "modloader/modloader.log", "cleo.log", "crashinfo.txt", "CrashInfo.log", "gta_sa.exe.log"
        };
        try
        {
            var dir = game.Safe("coop", true);
            if (Directory.Exists(dir))
                foreach (var file in Directory.EnumerateFiles(dir, "coop.old*.log"))
                {
                    var name = Path.GetFileName(file);
                    if (Regex.IsMatch(name, @"\Acoop\.old[0-9]*\.log\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
                        paths.Add("coop/" + name);
                }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            warn("Не вдалося прочитати список старих журналів SA:COOP.");
        }
        foreach (var key in paths)
        {
            FileStream src;
            try
            {
                var path = game.Safe(key, true);
                src = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            }
            catch (FileNotFoundException) { continue; }
            catch (DirectoryNotFoundException) { continue; }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                warn("Не вдалося додати журнал — " + key);
                continue;
            }
            using (src)
            {
                var remaining = src.Length;
                using var dst = zip.CreateEntry(key).Open();
                var buffer = new byte[65536];
                while (remaining > 0)
                {
                    int n = src.Read(buffer, 0, (int)Math.Min(buffer.Length, remaining));
                    if (n == 0) { warn("Журнал змінився під час копіювання — " + key); break; }
                    dst.Write(buffer, 0, n);
                    remaining -= n;
                }
            }
        }
    }
}
