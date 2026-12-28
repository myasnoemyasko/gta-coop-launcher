static class VideoRuntime
{
    const string Url = "https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.net.ref/10.0.17763.56/microsoft.windows.sdk.net.ref.10.0.17763.56.nupkg";
    const string Digest = "293A9C9626A599DB642E7CC49276A216D3946FFAFD343F411D07E64E931A5BF2";
    static bool Valid(byte[] data) => Convert.ToHexString(SHA256.HashData(data)) == Digest;
    public static async Task Prepare()
    {
        var dir = Directory.CreateDirectory(Path.Combine(Sync.home,"Cache")).FullName;
        var path = Path.Combine(dir,"WindowsSDK-10.0.17763.56.nupkg");
        byte[] data = File.Exists(path) && new FileInfo(path).Length == 8952152
            ? await File.ReadAllBytesAsync(path) : [];
        if (!Valid(data))
        {
            using var timeout = new System.Threading.CancellationTokenSource(TimeSpan.FromSeconds(40));
            using var client = new HttpClient { MaxResponseContentBufferSize = 10*1024*1024 };
            data = await client.GetByteArrayAsync(Url,timeout.Token);
            if (!Valid(data)) throw new IOException("SHA-256 Windows SDK");
            var tmp = path + Guid.NewGuid().ToString("N") + ".part";
            try { await File.WriteAllBytesAsync(tmp,data); File.Move(tmp,path,true); }
            finally { if(File.Exists(tmp)) File.Delete(tmp); }
        }
        using var zip = new ZipArchive(new MemoryStream(data),ZipArchiveMode.Read);
        foreach(var name in new[]{"WinRT.Runtime","Microsoft.Windows.SDK.NET"})
        {
            using var input = zip.GetEntry("lib/net8.0/"+name+".dll").Open();
            using var dll = new MemoryStream();
            input.CopyTo(dll);
            dll.Position=0;
            System.Runtime.Loader.AssemblyLoadContext.Default.LoadFromStream(dll);
        }
    }
}