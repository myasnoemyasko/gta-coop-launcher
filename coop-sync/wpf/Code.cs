using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using static Sync;
using System.Reflection;
class Entry
{
    [STAThread]
    public static void Main(string[] args)
    {
        var app = new Application();
        if (args.Length == 3 && args[2] == "--test")
        {
            var b = new StringBuilder();
            try
            {
                var wnd = new Main(); wnd.TestScare();
                var s = new Sync { root = args[0], log = x => b.AppendLine(x), progress = (_, _) => { } };
                s.Scan(args[1]).GetAwaiter().GetResult();
                foreach (var p in new[] { "../evil", "C:/bad", "data/test", "coop.asi", "a.ini", "a\\b" }) { try { s.Safe(p); } catch (IOException) { continue; } throw new Exception(p); }
                var data = Directory.CreateDirectory(Path.Combine(Path.GetTempPath(), "Preview-" + Guid.NewGuid())).FullName;
                var test = new Sync { root = data, log = x => b.AppendLine(x), progress = (_, _) => { } };
                var src = Path.Combine(data, "demo.asi.coop-off");
                File.WriteAllText(src, "custom");
                var item = new Item("demo.asi", 3, "11507a0e2f5e69d5dfa40a62a1bd7b6ee57e6bcd85c67c9b8431b36fff21c437", "base", null);
                var archive = Path.Combine(data, "test.zip");
                using (var z = ZipFile.Open(archive, ZipArchiveMode.Create)) using (var t = new StreamWriter(z.CreateEntry("base/demo.asi").Open())) t.Write("new");
                var file = Path.Combine(data, "manifest.json");
                File.WriteAllText(file, JsonSerializer.Serialize(new Pack(1, "gta-coop-launcher", "test", new(), [item], [], new())));
                test.Scan(file).GetAwaiter().GetResult();
                if (!test.plan.Single().conflict) throw new Exception("conflict");
                test.Apply(test.plan.ToArray(), archive).GetAwaiter().GetResult();
                if (File.ReadAllText(src) != "new" || File.ReadAllText(Path.Combine(test.backup, "original", "demo.asi.coop-off")) != "custom") throw new Exception("backup");
                b.AppendLine("PASS");
            }
            catch (Exception e) { b.AppendLine(e.ToString()); }
            File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "preview-test.txt"), b.ToString()); return;
        }
        app.Run(new Main());
    }
}
public partial class Main : Window
{
    bool busy;
    WebView2CompositionControl video;
    string pref = Path.Combine(home, "game.txt");
    Sync sync;
    string asset(string n) => Path.Combine(home, n);
    public Main()
    {
        InitializeComponent();
        folder.Text = File.Exists(pref) ? File.ReadAllText(pref) : File.Exists(Path.Combine(AppContext.BaseDirectory, "gta-sa.exe")) ? AppContext.BaseDirectory : File.Exists(@"D:\Grand Theft Auto San Andreas\gta-sa.exe") ? @"D:\Grand Theft Auto San Andreas" : Environment.CurrentDirectory;
        Tab(start, null);
        Closing += (_, e) => e.Cancel = busy;
        Loaded += async (_, _) =>
        {
            try
            {
                Directory.CreateDirectory(home); Directory.CreateDirectory(asset("hero"));
                foreach (string n in new[] { "index.html", "scare.mp3", "scare.png" })
                {
                    using var s = Resource(n); using var d = File.Create(asset(n == "index.html" ? "hero/index.html" : n)); s.CopyTo(d);
                }
                var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
                timer.Tick += (_, _) => {
                    if (CanScare(IsActive, WindowState) && Random.Shared.Next(500) == 0) Scare();
                };
                hideTimer.Tick += (_, _) => HideScare();
                Deactivated += (_, _) => HideScare();
                StateChanged += (_, _) => { if (WindowState == WindowState.Minimized) HideScare(); };
                Closed += (_, _) => { timer.Stop(); HideScare(); };
                PreviewKeyDown += (_, e) => {
                    if (scareLayer.Visibility == Visibility.Visible && e.Key == System.Windows.Input.Key.Escape)
                    { e.Handled = true; HideScare(); }
                };
                timer.Start();
                _ = Updates(false);
                video = new() { IsHitTestVisible = false, Focusable = false }; var layer = new Grid { Opacity = 0 }; layer.Children.Add(video); hero.Children.Add(layer);
                await video.EnsureCoreWebView2Async(await CoreWebView2Environment.CreateAsync(null, asset("web-audio"), new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required")));
                var web = video.CoreWebView2;
                web.SetVirtualHostNameToFolderMapping("launcher.example", asset("hero"), CoreWebView2HostResourceAccessKind.Deny);
                web.Settings.AreDevToolsEnabled = false;
                web.NewWindowRequested += (_, e) => e.Handled = true;
                web.NavigationStarting += (_, e) => e.Cancel = e.Uri != "https://launcher.example/index.html";
                web.WebMessageReceived += (_, e) => { if (e.Source == "https://launcher.example/index.html") { var msg=e.TryGetWebMessageAsString(); if(msg=="muted"||msg=="sound"||msg=="blocked"){audioButton.Visibility=Visibility.Visible;audioButton.Content=msg=="sound"?"Вимкнути звук":"Увімкнути звук";return;} layer.Opacity=msg=="playing"?1:0;audioButton.Visibility=msg=="playing"?Visibility.Visible:Visibility.Collapsed; web.PostWebMessageAsString("line" + build.Text); } };
                web.ProcessFailed+=(_,_)=>layer.Opacity=0;web.Navigate("https://launcher.example/index.html");
            }
            catch (Exception e) { Log(e.Message); }
        };
    }
    static Stream Resource(string n) { var a = Assembly.GetExecutingAssembly(); return a.GetManifestResourceStream(a.GetManifestResourceNames().Single(x => x.EndsWith("." + n))); }
    void Log(string text) => Dispatcher.Invoke(() => { log.AppendText(text + "\n"); log.ScrollToEnd(); });
    void Progress(double v, string t) => Dispatcher.Invoke(() => { bar.Value = v; status.Text = t; });
    string Root() { string p = Path.GetFullPath(folder.Text.Trim('"', ' ')); if (!File.Exists(Path.Combine(p, "gta-sa.exe"))) throw new IOException("Вкажи папку з gta-sa.exe"); File.WriteAllText(pref, p); return p; }
    Sync Engine() => new() { root = Root(), progress = Progress, log = Log };
    async void Work(Func<Task> action)
    {
        if (busy) return; busy = true; pages.IsEnabled = false;
        try { Progress(0, "Виконую…"); await action(); Progress(1, "Завершено"); }
        catch (Exception e) { Log(e.Message); Progress(0, "Перевір журнал"); }
        finally { busy = false; pages.IsEnabled = true; }
    }
    void AudioClick(object sender,RoutedEventArgs e)=>video?.CoreWebView2?.PostWebMessageAsString("audio");
    void More(object o,RoutedEventArgs e){var b=(Button)o;b.ContextMenu.PlacementTarget=b;b.ContextMenu.Placement=System.Windows.Controls.Primitives.PlacementMode.Bottom;b.ContextMenu.IsOpen=true;}
    void Tab(object sender, RoutedEventArgs e)
    {
        if (busy) return;
        int i = 0;
        foreach (var b in new[] { start, mods })
        {
            bool on = b == sender; b.Background = (Brush)new BrushConverter().ConvertFromString(on ? "#375889" : "#243047");
            var page = pages.Children[i++]; page.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
            if (on) page.BeginAnimation(OpacityProperty, new DoubleAnimation(.4, 1, TimeSpan.FromMilliseconds(180)));
        }
        if (sender == mods) try { ListMods(); } catch (Exception ex) { Log(ex.Message); }
    }
    void ApplyChaos(object sender, RoutedEventArgs e) => Work(async () =>
    {
        var s=Engine();
        if(chaosChoice.SelectedIndex<0)return;
        bool original=chaosChoice.SelectedIndex==1;
        sync=null;conflicts.ItemsSource=null;
        await Task.Run(()=>ChaosChoice.Switch(s,original));
        ListMods();
    });
    void ListMods()
    {
        plugins.Items.Clear(); var s = Engine(); bool z=ChaosChoice.Active(s); chaosChoice.SelectedIndex=z?1:0; chaosState.Text=z?"Активний ZChaos • F7":ChaosChoice.Trial(s)||File.Exists(s.Safe(ChaosChoice.Asi))?"Перевір вибір":"Активний CoopChaos";
        foreach (var k in Directory.EnumerateFiles(s.root, "*.asi*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint }).Order())
        {
            var rel = Path.GetRelativePath(s.root, k).Replace('\\', '/'); var key = Regex.Replace(rel, @"\.coop-off$", "");
            if (!key.Equals(ChaosChoice.Asi,StringComparison.OrdinalIgnoreCase) && Optional(key)) plugins.Items.Add(new ListBoxItem { Content = (rel == key ? "●   Увімкнено    " : "○   Вимкнено    ") + key, Tag = rel, Padding = new Thickness(5) });
        }
    }
    void Toggle(object o, RoutedEventArgs e) => Work(() =>
    {
        Idle(); if (plugins.SelectedItem is ListBoxItem li)
        {
            var s = Engine(); string k = (string)li.Tag;
            File.Move(s.Safe(k), s.Safe(k.EndsWith(".coop-off") ? k[..^9] : k + ".coop-off")); ListMods();
        }
        return Task.CompletedTask;
    });
    void Browse(object o, RoutedEventArgs e)
    {
        if (Random.Shared.Next(2) == 1) { Process.Start(new ProcessStartInfo("https://www.youtube.com/watch?v=ypPcjw4pKBc") { UseShellExecute = true }); return; }
        var d = new Microsoft.Win32.OpenFolderDialog(); if (d.ShowDialog() == true) folder.Text = d.FolderName;
    }
    void Play(object o, RoutedEventArgs e) => Work(() => { Idle(); var p = Root(); Process.Start(new ProcessStartInfo(Path.Combine(p, "gta-sa.exe")) { WorkingDirectory = p }); WindowState = WindowState.Minimized; return Task.CompletedTask; });
    async Task Scan()
    {
        var s = Engine(); conflicts.ItemsSource = null; sync = null;
        await Task.Run(() => s.Scan()); sync = s;
        build.Text = "SA:COOP   /   " + s.m.version + "   /   " + s.m.files.Length + " файлів";
        video?.CoreWebView2?.PostWebMessageAsString("line" + build.Text);
        conflicts.ItemsSource = s.plan.Where(c => c.conflict).ToArray();
    }
    void Check(object o, RoutedEventArgs e) => Work(Scan);
    void Update(object o, RoutedEventArgs e) => Work(async () =>
    {
        await Scan(); var list = sync.plan.Where(c => !c.conflict).ToArray();
        if (list.Length > 0) { await Task.Run(() => sync.Apply(list)); await Scan(); }
        if (sync.plan.Count > 0) Log("Відкрий «Менеджер модів» → Конфлікти");
    });
    void Resolve(object o, RoutedEventArgs e) => Work(async () =>
    {
        var a = conflicts.SelectedItems.Cast<Change>().ToArray();
        if (a.Length == 0 || sync.root != Root()) throw new IOException("Перевір папку й вибери конфлікти");
        if (MessageBox.Show($"Замінити файлів: {a.Count(c => c.next != null)}. Видалити: {a.Count(c => c.next == null)}. Створити копії та продовжити?", "Конфлікти", MessageBoxButton.YesNo) == MessageBoxResult.Yes) { await Task.Run(() => sync.Apply(a)); await Scan(); }
    });
    void Copy(object o, RoutedEventArgs e) => Clipboard.SetText(log.Text);
    void Diag(object o, RoutedEventArgs e) => Work(() =>
    {
        var s = Engine(); var d = new Microsoft.Win32.SaveFileDialog { FileName = "Coop-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + ".zip", Filter = "ZIP|*.zip" };
        if (d.ShowDialog() == true)
        {
            using var z = ZipFile.Open(d.FileName, ZipArchiveMode.Create);
            using (var t = new StreamWriter(z.CreateEntry("launcher.txt").Open())) t.Write(log.Text);
            Diagnostics.AddLogs(s, z, Log);
            Log("ZIP збережено локально. Перед передачею перевір вміст журналів.");
        }
        return Task.CompletedTask;
    });
    void Upgrade(object o, RoutedEventArgs e) => Work(() => Updates(true));
    async Task Updates(bool manual)
    {
        try
        {
            string url = raw + "main/";
            var f = (await http.GetStringAsync(url + "launcher-update.txt")).TrimEnd().Split('|');
            using var rsa = RSA.Create(); using var sr = new StreamReader(Resource("ReleaseKey.xml")); rsa.FromXmlString(sr.ReadToEnd());
            if (f.Length != 4 || !rsa.VerifyData(Encoding.UTF8.GetBytes(string.Join("|", f.Take(3))), Convert.FromBase64String(f[3]), HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1)) throw new IOException("Підпис не підтверджено");
            if (Version.Parse(f[0]) <= Assembly.GetExecutingAssembly().GetName().Version) { if (manual) Log("Новішої підписаної версії немає"); return; }
            if (!manual && busy) return;
            if (MessageBox.Show("Встановити " + f[0] + " після перевірки підпису?", "GTA Co-op", MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
            string exe = Environment.ProcessPath, tmp = exe + Guid.NewGuid() + ".part", bak = exe + "." + DateTime.Now.Ticks + ".old";
            await new Sync { progress = Progress }.Get(url + "GTA-Coop-Launcher.exe", tmp, "Лаунчер");
            if (!f[1].Equals(Hash(tmp), StringComparison.OrdinalIgnoreCase)) throw new IOException("SHA-256");
            File.Move(exe, bak); try { File.Move(tmp, exe); } catch { File.Move(bak, exe); throw; }
            Log("Оновлено. Перезапусти лаунчер.");
        }
        catch (Exception ex) { Log("Оновлення лаунчера   " + ex.Message); }
    }
    readonly System.Windows.Threading.DispatcherTimer hideTimer = new() { Interval = TimeSpan.FromSeconds(5.7) };
    readonly MediaPlayer scareSound = new();
    bool CanScare(bool active, WindowState state) =>
        active && state != WindowState.Minimized && scareLayer.Visibility != Visibility.Visible;

    void Scare()
    {
        if (!IsVisible || !CanScare(IsActive, WindowState) || !IsEnabled) return;
        try
        {
            scareLayer.Source = new BitmapImage(new Uri(asset("scare.png")));
            scareLayer.Visibility = Visibility.Visible;
            hideTimer.Start();
            scareSound.Volume = .25;
            scareSound.Open(new Uri(asset("scare.mp3")));
            scareSound.Play();
        }
        catch (Exception) { HideScare(); }
    }
    void DismissScare(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        e.Handled = true;
        HideScare();
    }
    void HideScare()
    {
        hideTimer.Stop();
        scareLayer.Visibility = Visibility.Collapsed;
        scareSound.Close();
    }
    internal void TestScare()
    {
        if (CanScare(false, WindowState.Normal) || CanScare(true, WindowState.Minimized)
            || !CanScare(true, WindowState.Maximized)) throw new Exception("scare gate");
        scareLayer.Visibility = Visibility.Visible;
        hideTimer.Start();
        if (CanScare(true, WindowState.Normal) || scareLayer.Parent != Content) throw new Exception("overlay");
        HideScare();
        if (hideTimer.IsEnabled || scareLayer.Visibility != Visibility.Collapsed) throw new Exception("dismiss");
        Scare();
        if (scareLayer.Visibility != Visibility.Collapsed) throw new Exception("hidden launcher");
    }
}
