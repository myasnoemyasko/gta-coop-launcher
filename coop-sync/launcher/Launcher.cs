using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyVersion("0.9.1.0")]
[assembly: AssemblyTitle("GTA Co-op Launcher")]
internal static class Launcher {
    [STAThread]
    static int Main(string[] args) {
        if (args.Length == 0 && Updates.Check()) return 0;
        string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                                  "GTACoopLauncher", Guid.NewGuid().ToString("N"));
        string[] files = {"LauncherUI.ps1", "CoopLauncher.ps1", "Diagnostics.ps1","Microsoft.Web.WebView2.Core.dll","Microsoft.Web.WebView2.WinForms.dll","WebView2Loader.dll","HeroVideo.dll","index.html","LICENSE.txt","NOTICE.txt","scare.png","scare.mp3"};
        try {
            Directory.CreateDirectory(Path.Combine(dir,"banner"));
            foreach (string name in files) {
                using (Stream input = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
                using (Stream output = File.Open(Path.Combine(dir,name=="index.html"?"banner":"",name),FileMode.CreateNew,FileAccess.Write,FileShare.None))
                    input.CopyTo(output);
            }
            string game = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            var start = new ProcessStartInfo(ps, "-NoProfile -STA -ExecutionPolicy Bypass -File \"" +
                Path.Combine(dir,files[0]) + "\" -LauncherDir \"" + game + "\\.\"");
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.WorkingDirectory = dir;
            if (args.Length == 1 && args[0] == "--self-test") start.Arguments += " -SelfTest";
            using (var child = Process.Start(start)) {
                child.WaitForExit();
                if (child.ExitCode != 0) throw new Exception("LauncherUI failed: " + child.ExitCode);
            }
            return 0;
        } catch (Exception e) {
            if (args.Length == 0 || args[0] == "--updated") MessageBox.Show(e.Message,"GTA Co-op Launcher",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        } finally {
            try {
                foreach (string name in files) File.Delete(Path.Combine(dir,name=="index.html"?"banner":"",name));
                Directory.Delete(Path.Combine(dir,"banner"),false); Directory.Delete(dir,false);
            } catch (IOException) {} catch (UnauthorizedAccessException) {}
        }
    }
}
