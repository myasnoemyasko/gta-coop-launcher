using System;
using System.IO;
using System.Linq;
using System.Reflection;

// Run the compiled probe from a disposable directory. It replaces its own EXE.
class TestUpdate {
    static void Require(bool ok) { if (!ok) throw new Exception("Update assertion failed"); }
    static void Main() {
        string path = Assembly.GetExecutingAssembly().Location;
        byte[] before = File.ReadAllBytes(path);
        byte[] update = File.ReadAllBytes("GTA-Coop-Launcher.exe");
        byte[] raw = File.ReadAllBytes("launcher-update.txt");
        var old = new Version("0.3.0.0");
        var current = AssemblyName.GetAssemblyName("GTA-Coop-Launcher.exe").Version;
        Func<byte[]> noDownload = delegate { throw new Exception("Unexpected download"); };
        Action<string> noRestart = delegate { throw new Exception("Unexpected restart"); };
        Require(!Updates.Offer(raw, current, q=>{throw new Exception("Unexpected prompt");}, noDownload, path, noRestart));
        Require(!Updates.Offer(raw, old, q=>false, noDownload, path, noRestart));
        Console.WriteLine("PASS current / declined without download");
        byte[] fake = (byte[])raw.Clone();
        fake[0] ^= 1;
        try { Updates.Offer(fake, old, q=>true, noDownload, path, noRestart); Require(false); }
        catch (InvalidDataException) {}
        try { Updates.Offer(raw, old, q=>true, ()=>before, path, noRestart); Require(false); }
        catch (InvalidDataException) {}
        Console.WriteLine("PASS signature / SHA-256 rejection");
        bool attempted = false;
        try { Updates.Offer(raw, old, q=>true, ()=>update, path, p=>{attempted=true; throw new IOException("test");}); }
        catch (IOException) {}
        Require(attempted && File.ReadAllBytes(path).SequenceEqual(before));
        Console.WriteLine("PASS rollback");
        bool restarted = false;
        Require(Updates.Offer(raw, old, q=>true, ()=>update, path, p=>restarted=p==path));
        Require(restarted && File.ReadAllBytes(path).SequenceEqual(update));
        Require(File.ReadAllBytes(Directory.GetFiles(Path.GetDirectoryName(path),"*.bak").Single()).SequenceEqual(before));
        Console.WriteLine("PASS confirmed replacement / backup / restart callback");
    }
}
