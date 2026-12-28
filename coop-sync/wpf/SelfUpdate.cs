static class SelfUpdate
{
    public static async Task<string> Check(HttpClient client, string repo, string exe, Version current, string key)
    {
        using var timeout = new System.Threading.CancellationTokenSource(TimeSpan.FromSeconds(60));
        var token = timeout.Token;
        var feed = "https://raw.githubusercontent.com/" + repo + "/main/wpf-update.txt";
        using var meta = await client.GetAsync(feed, HttpCompletionOption.ResponseHeadersRead, token);
        meta.EnsureSuccessStatusCode();
        await meta.Content.LoadIntoBufferAsync(4096);
        var fields = (await meta.Content.ReadAsStringAsync(token)).TrimEnd().Split('|');
        using var rsa = RSA.Create();
        rsa.FromXmlString(key);
        if (fields.Length != 3 || !rsa.VerifyData(Encoding.ASCII.GetBytes(fields[0]+"|"+fields[1]),
            Convert.FromBase64String(fields[2]), HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1))
            throw new IOException("Неправильний підпис оновлення");
        var version = Version.Parse(fields[0]);
        if (version <= current) return "Лаунчер актуальний";
        var url = $"https://github.com/{repo}/releases/download/launcher-{version}/GTA-Coop-Launcher.exe";
        var tmp = exe+"."+Guid.NewGuid().ToString("N")+".part";
        try
        {
            using var response = await client.GetAsync(url,HttpCompletionOption.ResponseHeadersRead,token);
            response.EnsureSuccessStatusCode();
            await response.Content.LoadIntoBufferAsync(16*1024*1024);
            var bytes = await response.Content.ReadAsByteArrayAsync(token);
            if (!Convert.ToHexString(SHA256.HashData(bytes)).Equals(fields[1],StringComparison.OrdinalIgnoreCase))
                throw new IOException("SHA-256 оновлення не збігається");
            using (var f = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write))
            {
                f.Write(bytes);
                f.Flush(true);
            }
            if (Version.Parse(FileVersionInfo.GetVersionInfo(tmp).FileVersion) != Version.Parse(version+".0"))
                throw new IOException("Невідповідна версія EXE");
            if (Version.Parse(FileVersionInfo.GetVersionInfo(exe).FileVersion) >= Version.Parse(version+".0"))
                return "Оновлення вже встановлено. Перезапусти лаунчер.";
            var backup = exe+".previous";
            if (File.Exists(backup) && (File.GetAttributes(backup) & FileAttributes.ReparsePoint)!=0)
                throw new IOException("Перевір файл резервної копії");
            File.Replace(tmp,exe,backup);
            return $"Лаунчер {version} встановлено. Нова версія запуститься наступного разу.";
        }
        finally { if(File.Exists(tmp)) File.Delete(tmp); }
    }
}