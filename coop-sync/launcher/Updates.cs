using System;
using System.IO;
using System.Net;
using System.Text;
using System.Security.Cryptography;
using System.Diagnostics;
using System.Windows.Forms;
using System.Reflection;

internal static class Updates {
    const string Root = "https://raw.githubusercontent.com/myasnoemyasko/gta-coop-launcher/main/";
    const string Title = "GTA Co-op Launcher";

    static byte[] Fetch(string name, int limit, int timeout) {
        var request = (HttpWebRequest)WebRequest.Create(Root + name);
        request.UserAgent = "GTA-Coop-Launcher";
        request.Timeout = request.ReadWriteTimeout = timeout;
        request.AllowAutoRedirect = false;
        using (var response = request.GetResponse())
        using (var input = response.GetResponseStream())
        using (var output = new MemoryStream()) {
            byte[] buf = new byte[16384];
            int n;
            while ((n = input.Read(buf, 0, buf.Length)) > 0) {
                if (output.Length + n > limit) throw new InvalidDataException();
                output.Write(buf, 0, n);
            }
            return output.ToArray();
        }
    }

    internal static bool Check() {
        try {
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
            byte[] raw;
            try { raw = Fetch("launcher-update.txt", 16384, 4000); }
            catch (WebException) { return false; }
            return Offer(raw, typeof(Updates).Assembly.GetName().Version,
                question => MessageBox.Show(question, Title, MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes,
                () => Fetch("GTA-Coop-Launcher.exe", 16777216, 30000),
                typeof(Updates).Assembly.Location, Restart);
        } catch (Exception ex) {
            MessageBox.Show("Обновление не установлено. " + ex.Message, Title);
            return false;
        }
    }

    internal static bool Offer(byte[] raw, Version current, Func<string,bool> confirm,
            Func<byte[]> download, string target, Action<string> restart) {
        string[] fields = Encoding.UTF8.GetString(raw).TrimEnd('\r','\n').Split('|');
        if (fields.Length != 4) throw new InvalidDataException("Неверный формат обновления.");
        using (var reader = new StreamReader(typeof(Updates).Assembly.GetManifestResourceStream("ReleaseKey.xml")))
        using (var rsa = new RSACryptoServiceProvider(new CspParameters(24))) {
            rsa.PersistKeyInCsp = false;
            rsa.FromXmlString(reader.ReadToEnd());
            byte[] payload = Encoding.UTF8.GetBytes(string.Join("|", fields, 0, 3));
            if (!rsa.VerifyData(payload, "SHA256", Convert.FromBase64String(fields[3])))
                throw new InvalidDataException("Подпись обновления не подтверждена.");
        }
        var next = new Version(fields[0]);
        if (next <= current) return false;
        string notes = Encoding.UTF8.GetString(Convert.FromBase64String(fields[2]));
        if (!confirm("Доступна версия " + next.ToString(3) + ". Сейчас установлена " + current.ToString(3)
            + ".\n\n" + notes + "\n\nСкачать обновление и перезапустить лаунчер?\n«Нет» — отложить до следующего запуска.")) return false;
        byte[] data = download();
        using (var sha = SHA256.Create()) {
            string hash = BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "");
            if (!hash.Equals(fields[1], StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Контрольная сумма EXE не совпала.");
        }
        Install(target, data, next, restart);
        return true;
    }

    static void Restart(string path) {
        Process.Start(new ProcessStartInfo(path, "--updated") { UseShellExecute=false,
            WorkingDirectory=Path.GetDirectoryName(path) }).Dispose();
    }

    static void Install(string target, byte[] data, Version expected, Action<string> restart) {
        string temp = Path.Combine(Path.GetDirectoryName(target), Guid.NewGuid().ToString("N") + ".exe");
        string backup = target + "." + DateTime.UtcNow.ToString("yyyyMMdd-HHmmss-fff") + ".bak";
        var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        try {
            using (stream) stream.Write(data, 0, data.Length);
            if (AssemblyName.GetAssemblyName(temp).Version != expected)
                throw new InvalidDataException("Версия EXE не совпала.");
            using (var test = Process.Start(new ProcessStartInfo(temp, "--self-test") { UseShellExecute=false })) {
                if (!test.WaitForExit(30000)) { test.Kill(); test.WaitForExit(); throw new TimeoutException(); }
                if (test.ExitCode != 0) throw new InvalidDataException("Новая версия не прошла самопроверку.");
            }
            File.Move(target, backup);
            bool installed = false;
            try {
                File.Move(temp, target);
                installed = true;
                restart(target);
            } catch {
                try {
                    if (installed) File.Move(target, temp);
                    File.Move(backup, target);
                } catch { throw new IOException("Восстановите прежний EXE из " + backup); }
                throw;
            }
        } finally { try { File.Delete(temp); } catch (IOException) {} }
    }
}
