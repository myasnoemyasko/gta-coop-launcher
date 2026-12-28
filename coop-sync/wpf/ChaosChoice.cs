static class ChaosChoice
{
    public const string Hub="moonloader/CoopHub.lua", Asi="ZChaosSA.asi", Stock="moonloader/lib/CoopHub/Standard.lua.off";
    const string ZHub="41b49778b2b7f9df9fed4908eb9c2db0a6f7aaddd22220fcb8738db617bd4adc";
    const string ZAsi="b973596639b53eab4e238fbeFB0f599f9ae2320bb4687d97a6ce15741b3e3243";
    static Stream Embedded(string key) => typeof(ChaosChoice).Assembly.GetManifestResourceStream(key) ?? throw new IOException(key);
    public static bool Trial(Sync s)=>Sync.Hash(s.Safe(Hub))==ZHub;
    public static bool Active(Sync s)=>Trial(s)&&File.Exists(s.Safe(Asi));
    public static void Switch(Sync s,bool original)
    {
        Sync.Idle();
        string hub=s.Safe(Hub),asi=s.Safe(Asi),stock=s.Safe(Stock);
        if(!File.Exists(hub)||!File.Exists(s.Safe("moonloader/lib/coopSave.dll")))throw new IOException("Спочатку встанови CoopHub через «Оновити моди».");
        if(File.Exists(s.Safe(Asi+".coop-off")))throw new IOException("Знайдено окрему вимкнену копію ZChaosSA.asi. Перенеси її з папки гри.");
        if(File.Exists(asi)&&!ZAsi.Equals(Sync.Hash(asi),StringComparison.OrdinalIgnoreCase))throw new IOException("Інша версія ZChaosSA.asi. Файл залишено без змін.");
        bool trial=Trial(s);
        var dir=Directory.CreateDirectory(Path.Combine(Sync.home,"Backups","Chaos-"+Guid.NewGuid().ToString("N"))).FullName;
        var undo=new Stack<Action>();
        void Write(string k,Stream input)
        {
            var path=s.Safe(k,true);
            if(File.Exists(path))
            {
                var save=Path.Combine(dir,k);
                Directory.CreateDirectory(Path.GetDirectoryName(save));
                File.Copy(path,save);
                undo.Push(()=>File.Copy(save,path,true));
            }
            else undo.Push(()=>File.Delete(path));
            if(input==null){File.Delete(path);return;}
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string tmp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
            try{
                using(var d=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write))input.CopyTo(d);
                File.Move(tmp,path,true);
            }finally{if(File.Exists(tmp))File.Delete(tmp);}
        }
        try
        {
            if(original)
            {
                if(!File.Exists(s.Safe("bass.dll"))||!File.Exists(s.Safe("coop.asi",true)))throw new IOException("Потрібні bass.dll та SA:COOP 0.3.6.1.");
                using var data=Embedded("Original.zip");
                using var zip=new ZipArchive(data,ZipArchiveMode.Read);
                if(!trial){
                    using var current=File.OpenRead(hub);
                    Write(Stock,current);
                }
                foreach(var e in zip.Entries.OrderBy(e=>e.FullName==Asi?2:e.FullName==Hub?1:0))
                {
                    if(e.Name=="")continue;
                    var k=e.FullName;var dest=s.Safe(k,true);
                    if(File.Exists(dest)){
                        if(k.StartsWith("ZMenuAssets/")||k=="ZChaosSA.ini"||k==Asi||k==Hub&&trial)continue;
                        if(k!=Hub){
                            using var check=e.Open();
                            if(Convert.ToHexString(SHA256.HashData(check)).Equals(Sync.Hash(dest),StringComparison.OrdinalIgnoreCase))continue;
                            if(k!="moonloader/lib/ZCoop.dll" || Sync.Hash(dest) is not ("d66b741283179bb3ef747fe85026b02ad59fda245ab8b95ae866ec5dbe495402" or "b01389d71fbe9df7b3a671e511fdfeaa4fb4e387842985ce765673df9b5cbe0c"))
                                throw new IOException("Конфлікт файлів — "+k);
                        }
                    }
                    using var source=e.Open();
                    Write(k,source);
                }
                if(!Active(s))throw new IOException("Не вдалося перевірити ZChaos.");
            }
            else
            {
                if(File.Exists(asi))Write(Asi,null);
                if(trial){
                    using var src=File.Exists(stock)?File.OpenRead(stock):Embedded("Standard.lua");
                    Write(Hub,src);
                }
            }
        }
        catch{
            foreach(var action in undo)try{action();}catch(Exception err){s.log("Помилка відкату "+err.Message);}
            s.log("Резервна копія "+dir);throw;
        }
        s.log(original?"Активний оригінальний ZChaos • F7":"Активний CoopChaos • CoopHub");
    }
}
