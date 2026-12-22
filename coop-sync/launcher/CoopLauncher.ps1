<#
.SYNOPSIS
  GTA San Andreas Co-op Launcher: синхронизирует управляемые файлы мода
  (CoopHub, CoopChaos, CoopSave, MoonLoader) с репозиторием на GitHub.

.DESCRIPTION
  Лаунчер трогает ТОЛЬКО файлы из манифеста coop-sync/manifest/managed.json:
    * добавляет отсутствующие;
    * обновляет файлы, у которых SHA-256 не совпадает с манифестом, но совпадает
      с одной из опубликованных версий ("known"). Файл с неизвестным SHA-256
      (изменён игроком или поставлен не лаунчером) — конфликт: он остаётся
      на месте, лаунчер предупреждает;
    * непосредственно перед каждым переносом заново проверяет путь, ссылки и
      SHA-256; если что-то изменилось после проверки, обновление откатывается;
    * убирает устаревшие: файлы прежних сборок ("known" в манифесте), файлы из
      state.json и из "retired", которых нет в текущем манифесте, — и только если
      SHA-256 файла совпадает с одной из опубликованных версий ("known").
      Неподтверждённый файл остаётся на месте, лаунчер предупреждает.
  Заменённые и убранные файлы не удаляются, а переносятся в
  CoopLauncher\backup\<время>\ внутри папки игры.

  Никогда не трогаются (даже если манифест их перечислит):
    оригинальные файлы игры, файлы SA:COOP от автора, сохранения,
    настройки (*.ini), логи и всё за пределами папки игры.

.EXAMPLE
  .\CoopLauncher.ps1                 # обновить игру, в папке которой лежит скрипт
  .\CoopLauncher.ps1 -DryRun         # только показать план
  .\CoopLauncher.ps1 -GameDir "D:\Games\GTA San Andreas"
  .\CoopLauncher.ps1 -Source "C:\repo" -Yes   # локальная копия репозитория вместо GitHub (проверки)
#>
[CmdletBinding()]
param(
    [string]$GameDir,
    [string]$Source,
    [string]$Owner  = 'myasnoemyasko',
    [string]$Repo   = 'gta-coop-launcher',
    [string]$Branch = 'main',
    [switch]$BeforePlay,
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$ResolveConflicts,
    [switch]$NoPause,
    [string]$CancelEvent,
    [string]$BaseArchiveDir
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:LauncherVersion = '0.9.0'
$script:CancelSignal = $null

function Assert-NotCancelled {
    if ($script:CancelSignal -and $script:CancelSignal.WaitOne(0)) {
        throw [OperationCanceledException]::new('Отмена по запросу игрока')
    }
}

# Не прерываем сам процесс PowerShell: он отвечает за откат и очистку staging.
function Receive-Update([string]$Url, [string]$Path, [int]$Timeout = 120) {
    Assert-NotCancelled
    $client = [Net.WebClient]::new()
    try {
        $client.Headers['User-Agent'] = 'CoopLauncher'
        if ($Path) { $task = $client.DownloadFileTaskAsync([uri]$Url,$Path) }
        else { $task = $client.DownloadStringTaskAsync([uri]$Url) }
        $watch = [Diagnostics.Stopwatch]::StartNew()
        while (!$task.IsCompleted) {
            $cancel = $script:CancelSignal -and $script:CancelSignal.WaitOne(0)
            if ($cancel -or $watch.Elapsed.TotalSeconds -ge $Timeout) {
                $client.CancelAsync()
                try { $null = $task.GetAwaiter().GetResult() } catch {}
                Assert-NotCancelled
                throw 'Истекло время ожидания ответа GitHub.'
            }
            Start-Sleep -Milliseconds 100
        }
        Assert-NotCancelled
        if ($Path) { $null = $task.GetAwaiter().GetResult() }
        else { return $task.GetAwaiter().GetResult() }
    } finally { $client.Dispose() }
}
$script:ManifestSchema  = 1
$script:RepoSubdir      = 'coop-sync'          # всё наше лежит в этой папке репозитория
$script:WorkDirName     = 'CoopLauncher'       # служебная папка внутри папки игры
$script:GameProcesses   = @('gta_sa', 'gta-sa', 'coop-server', 'SA-COOP')
$script:Root        = $null
$script:LocalSource = $null
$script:Ref         = $null
$script:LogFile     = $null
$script:InRollback  = $false

# ---------------------------------------------------------------- защита ----

# Папки игры и чужие данные. Сравнение без учёта регистра, пути через '/'.
$script:ProtectedPrefixes = @(
    'anim/', 'audio/', 'data/', 'models/', 'movies/', 'text/', 'readme/', 'stconv/',
    'coop/world/', 'coop/server-data/', 'coop/skins/', 'coop/skinpacks/', 'coop/voices/', 'coop/packs/',
    'coop/licenses/', 'coop/loader/',
    'cleo/cleo_saves/', 'modloader/.data/', 'modloader/.profiles/',
    'rainbomizer/logs/', 'coopLauncher/'
)
# Оригинальные файлы игры и файлы SA:COOP, которые обновляет SA-COOP.exe автора.
$script:ProtectedFiles = @(
    'gta_sa.exe', 'gta-sa.exe', 'eax.dll', 'ogg.dll', 'vorbis.dll', 'vorbisfile.dll', 'vorbishooked.dll',
    'unins000.exe', 'unins000.dat', 'uninstall_loc.exe', 'stream.ini',
    'coop.asi', 'sa-coop.exe', 'install.bat', 'guide.txt', 'инструкция.txt',
    'coop/coop-server.exe', 'coop/steam_api.dll', 'coop/coop.pdb'
)
# Личные данные в любой папке: настройки, логи, сохранения, резервные копии.
$script:ProtectedExtensions = @('.ini', '.log', '.sav', '.bak', '.b', '.rotation', '.toml', '.img', '.set')
# Пользовательское состояние по имени файла в любой папке. CoopChaos.rotation
# пишет moonloader/lib/CoopHub/Chaos.lua (история ротации эффектов игрока).
$script:ProtectedNames = @('coopchaos.rotation')

function Get-ProtectionReason {
    param([Parameter(Mandatory)][string]$RelPath)
    $p = $RelPath.ToLowerInvariant()
    if ($p.EndsWith('.coop-off')) { return 'служебное расширение менеджера модов' }
    foreach ($prefix in $script:ProtectedPrefixes) {
        if ($p.StartsWith($prefix.ToLowerInvariant())) { return "защищённая папка '$prefix'" }
    }
    if ($script:ProtectedFiles -contains $p) { return 'оригинальный файл игры или SA:COOP' }
    $leaf = $p.Substring($p.LastIndexOf('/') + 1)
    if ($script:ProtectedNames -contains $leaf) { return "пользовательское состояние ($leaf)" }
    $ext = [IO.Path]::GetExtension($p)
    if ($script:ProtectedExtensions -contains $ext) { return "личные данные ($ext)" }
    return $null
}

$script:ReservedNames = @('con', 'prn', 'aux', 'nul') + (1..9 | ForEach-Object { "com$_"; "lpt$_" })

# Проверяет синтаксис относительного пути из манифеста. Возвращает текст ошибки или $null.
function Test-RelPathSyntax {
    param([string]$RelPath)
    if ([string]::IsNullOrWhiteSpace($RelPath)) { return 'пустой путь' }
    if ($RelPath.Length -gt 200) { return 'слишком длинный путь' }
    if ($RelPath -match '[\\:*?"<>|]' -or $RelPath -match '[\x00-\x1f]') { return 'недопустимые символы' }
    if ($RelPath.StartsWith('/') -or $RelPath.EndsWith('/')) { return 'путь должен быть относительным путём к файлу' }
    foreach ($seg in $RelPath.Split('/')) {
        if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { return 'сегменты "", "." и ".." запрещены' }
        if ($seg.EndsWith('.') -or $seg.EndsWith(' ') -or $seg.StartsWith(' ')) { return 'сегмент с точкой или пробелом по краям' }
        $base = $seg.Split('.')[0].ToLowerInvariant()
        if ($script:ReservedNames -contains $base) { return "зарезервированное имя Windows '$seg'" }
    }
    return $null
}

# Превращает путь манифеста в полный путь внутри папки игры или бросает исключение.
function Resolve-ManagedPath {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$RelPath)
    $err = Test-RelPathSyntax $RelPath
    if ($err) { throw "Путь '$RelPath' отклонён: $err." }
    $full = [IO.Path]::GetFullPath(([IO.Path]::Combine($Root,$RelPath.Replace('/', '\'))))
    if (-not $full.StartsWith($Root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Путь '$RelPath' выходит за пределы папки игры."
    }
    # Симлинки и junction внутри пути могут увести запись наружу.
    $dir = [IO.Path]::GetDirectoryName($full)
    while ($dir -and $dir.Length -gt $Root.TrimEnd('\').Length) {
        if (Test-ReparsePoint $dir) {
            throw "Путь '$RelPath' проходит через ссылку (symlink/junction) '$dir'."
        }
        $dir = [IO.Path]::GetDirectoryName($dir)
    }
    if (Test-ReparsePoint $full) { throw "Файл '$RelPath' является ссылкой." }
    if ([IO.Directory]::Exists($full)) { throw "По пути '$RelPath' лежит папка, а не файл." }
    return $full
}

# Есть ли по пути что-либо, включая «битую» ссылку (Test-Path её не видит).
function Test-OptionalAsi([string]$Rel) {
    return ($Rel -match '^(?:scripts/|modloader/[^./][^/]*/(?:[^/]+/)*)?[^/]+\.asi$' -and
        [IO.Path]::GetFileName($Rel) -notin 'coop.asi','modloader.asi','CLEO.asi','MoonLoader.asi')
}

function Resolve-ModTarget([string]$Root,[string]$Rel,[switch]$KeepOff) {
    $normal = Resolve-ManagedPath $Root $Rel
    if (Test-OptionalAsi $Rel) {
        $off = Resolve-ManagedPath $Root "$Rel.coop-off"
        if ($KeepOff -or (Test-PathEntry $off)) {
            if (Test-PathEntry $normal) { throw "Конфликт версий ASI: $Rel" }
            return $off
        }
    }
    return $normal
}

function Test-PathEntry {
    param([Parameter(Mandatory)][string]$Path)
    try { $null = [IO.File]::GetAttributes($Path); return $true }
    catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return $false }
}

# Тег reparse point без разыменования ссылки и без загрузки облачного файла
# (FindFirstFileW: dwReserved0 = тег). -1, если прочитать не удалось.
if (-not ('CoopReparseTag' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CoopReparseTag {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WIN32_FIND_DATAW {
        public uint dwFileAttributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftCreationTime, ftLastAccessTime, ftLastWriteTime;
        public uint nFileSizeHigh, nFileSizeLow, dwReserved0, dwReserved1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string cFileName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string cAlternateFileName;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileW(string lpFileName, out WIN32_FIND_DATAW lpFindFileData);
    [DllImport("kernel32.dll")]
    static extern bool FindClose(IntPtr hFindFile);
    public static string[] HashFiles(string root, string[] paths, System.Threading.WaitHandle cancel) {
        string[] hashes = new string[paths.Length];
        var opts = new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = 4 };
        System.Threading.Tasks.Parallel.For(0, paths.Length, opts, i => {
            if (cancel != null && cancel.WaitOne(0)) return;
            var path = paths[i];
            try {
                for (string p = path; p.Length > root.Length; p = System.IO.Path.GetDirectoryName(p)) {
                    if ((System.IO.File.GetAttributes(p) & System.IO.FileAttributes.ReparsePoint) != 0 &&
                        (Get(p) & 0x20000000) != 0) throw new System.IO.IOException("Link: " + p);
                }
                using (var stream = System.IO.File.OpenRead(path))
                using (var sha = System.Security.Cryptography.SHA256.Create())
                    hashes[i] = BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
            } catch (System.IO.FileNotFoundException) {
            } catch (System.IO.DirectoryNotFoundException) {}
        });
        return hashes;
    }
    public static long Get(string path) {
        WIN32_FIND_DATAW d;
        IntPtr h = FindFirstFileW(path, out d);
        if (h == new IntPtr(-1)) return -1;
        FindClose(h);
        return (long)d.dwReserved0;
    }
}
'@
}

# Является ли сам путь ссылкой (symlink/junction). Ссылка не разыменовывается.
# Атрибут ReparsePoint есть и у обычных файлов OneDrive (облачный тег 0x9000xxxx):
# они ничего не перенаправляют. Ссылкой считается тег с битом name surrogate
# (0x20000000: symlink 0xA000000C, junction 0xA0000003 и т. п.). Если тег
# прочитать не удалось, путь тоже считается ссылкой.
function Test-ReparsePoint {
    param([Parameter(Mandatory)][string]$Path)
    try { $attr = [IO.File]::GetAttributes($Path) }
    catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return $false }
    if (-not ($attr -band [IO.FileAttributes]::ReparsePoint)) { return $false }
    $tag = [CoopReparseTag]::Get($Path.TrimEnd('\'))
    if ($tag -lt 0) { return $true }
    return [bool]($tag -band 0x20000000)
}

# Служебный путь (CoopLauncher, staging, backup, state.json, журнал, блокировка)
# должен лежать внутри папки игры, и ни он сам, ни его папки не могут быть ссылками:
# иначе перенос, запись или удаление уйдут за пределы игры.
function Assert-ServicePath {
    param([Parameter(Mandatory)][string]$FullPath)
    $rootTrim = $script:Root.TrimEnd('\')
    $full = [IO.Path]::GetFullPath($FullPath)
    if (-not $full.StartsWith($rootTrim + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Служебный путь '$full' находится вне папки игры."
    }
    $p = $full
    while ($p -and $p.Length -gt $rootTrim.Length) {
        if (Test-ReparsePoint $p) {
            throw "Служебный путь '$p' является ссылкой (symlink/junction). Удалите ссылку и запустите лаунчер снова."
        }
        $p = Split-Path $p -Parent
    }
}

# Создаёт служебную папку внутри папки игры с проверкой на ссылки до и после.
function New-ServiceDir {
    param([Parameter(Mandatory)][string]$FullPath)
    Assert-ServicePath $FullPath
    New-Item -ItemType Directory -Force -Path $FullPath | Out-Null
    Assert-ServicePath $FullPath
}

# Удаляет служебное дерево. Ссылки внутри удаляются как ссылки, без захода внутрь.
function Remove-ServiceTree {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-PathEntry $Path)) { return }
    $attr = [IO.File]::GetAttributes($Path)
    if ($attr -band [IO.FileAttributes]::Directory) {
        if (-not (Test-ReparsePoint $Path)) {
            foreach ($child in [IO.Directory]::GetFileSystemEntries($Path)) { Remove-ServiceTree $child }
        }
        [IO.Directory]::Delete($Path, $false)
    } else {
        if ($attr -band [IO.FileAttributes]::ReadOnly) { [IO.File]::SetAttributes($Path, [IO.FileAttributes]::Normal) }
        [IO.File]::Delete($Path)
    }
}

# ---------------------------------------------------------------- утилиты ----

function Get-Sha256 {
    param([Parameter(Mandatory)][string]$Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try { return [BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-','').ToLowerInvariant() }
    finally { $fs.Dispose(); $sha.Dispose() }
}

function Write-Utf8File {
    param([string]$Path, [string]$Text)
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, $Text, (New-Object Text.UTF8Encoding $false))
    # Replace подменяет файл одной операцией: старый не пропадает, если запись сорвётся.
    # [NullString]::Value: в PowerShell 5.1 $null для string-параметра .NET-метода
    # превращается в "", и Replace падает с «The path is not of a legal form».
    if (Test-PathEntry $Path) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) }
    else { [IO.File]::Move($tmp, $Path) }
}

# Журнал никогда не бросает исключений: его отказ не должен прерывать откат
# или подменять исходную ошибку обновления. При первой ошибке записи журнал
# в файл отключается до конца запуска, сообщения идут только на экран.
function Write-Log {
    param([string]$Message, [string]$Color = 'Gray')
    try { Write-Host $Message -ForegroundColor $Color } catch { }
    if ($script:LogFile) {
        try {
            # Только для tools\Test-Launcher.ps1: имитация отказа журнала прямо во время отката.
            if ($script:InRollback -and $env:COOPLAUNCHER_TEST_FAULT -eq 'log-in-rollback') {
                throw 'test fault: log write failed during rollback (COOPLAUNCHER_TEST_FAULT)'
            }
            Add-Content -LiteralPath $script:LogFile -Value ("[{0:yyyy-MM-dd HH:mm:ss}] {1}" -f (Get-Date), $Message) -Encoding UTF8 -ErrorAction Stop
        } catch {
            $script:LogFile = $null
            try { Write-Host "Журнал недоступен, запись в файл отключена: $($_.Exception.Message)" -ForegroundColor DarkYellow } catch { }
        }
    }
}

function ConvertTo-UrlPath {
    param([string]$RelPath)
    return (($RelPath.Split('/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/')
}

# Получает файл репозитория (путь относительно корня репозитория) в $Destination.
function Get-RepoFile {
    param([string]$RepoPath, [string]$Destination)
    $dir = Split-Path $Destination -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    if ($script:LocalSource) {
        $srcFile = Join-Path $script:LocalSource ($RepoPath.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $srcFile -PathType Leaf)) { throw "В источнике нет файла '$RepoPath'." }
        Copy-Item -LiteralPath $srcFile -Destination $Destination -Force
    } else {
        $url = "https://raw.githubusercontent.com/$Owner/$Repo/$($script:Ref)/$(ConvertTo-UrlPath $RepoPath)"
        Receive-Update $url $Destination
    }
}

# Фиксирует коммит ветки, чтобы манифест и файлы пришли из одного снимка.
function Resolve-RemoteRef {
    try {
        $info = Receive-Update "https://api.github.com/repos/$Owner/$Repo/commits/$Branch" -Timeout 30 | ConvertFrom-Json
        if ($info.sha -match '^[0-9a-f]{40}$') { return $info.sha }
    } catch {
        Assert-NotCancelled
        Write-Log "GitHub API недоступен ($($_.Exception.Message)). Беру ветку '$Branch' напрямую." 'Yellow'
    }
    return $Branch
}

function Test-JsonObject { param($Value) return ($Value -is [Management.Automation.PSCustomObject]) }

# Значение свойства объекта JSON или $null, если свойства нет (StrictMode не бросает).
function Get-JsonProperty {
    param($Object, [string]$Name)
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return ,$p.Value
}

# Известные (опубликованные) версии файлов мода: путь без учёта регистра -> набор SHA-256.
function Add-KnownVersion {
    param([hashtable]$Known, [string]$RelPath, [string]$Sha256)
    $key = $RelPath.ToLowerInvariant()
    if (-not $Known.ContainsKey($key)) { $Known[$key] = @{ Path = $RelPath; Shas = @{} } }
    $Known[$key].Shas[$Sha256.ToLowerInvariant()] = $true
}

function Test-KnownVersion {
    param([hashtable]$Known, [string]$RelPath, [string]$Sha256)
    $key = $RelPath.ToLowerInvariant()
    return ($Known.ContainsKey($key) -and $Known[$key].Shas.ContainsKey($Sha256.ToLowerInvariant()))
}

# Читает и строго проверяет манифест. Любая ошибка структуры останавливает обновление
# до построения плана: пустой или испорченный список файлов не должен привести
# к массовому удалению.
function Read-Manifest {
    param([string]$Path)
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { throw 'Манифест пуст. Обновление остановлено.' }
    try { $m = $raw | ConvertFrom-Json } catch { throw "Манифест повреждён (не JSON): $($_.Exception.Message). Обновление остановлено." }
    if (-not (Test-JsonObject $m)) { throw 'Манифест повреждён: ожидается объект JSON. Обновление остановлено.' }
    $schema = Get-JsonProperty $m 'schema'
    if ($schema -ne $script:ManifestSchema) { throw "Неизвестная версия манифеста: $schema. Обновите лаунчер." }

    if ($null -eq $m.PSObject.Properties['files']) { throw 'В манифесте нет списка files. Обновление остановлено.' }
    $rawFiles = $m.files
    if ($null -eq $rawFiles) { throw 'В манифесте files = null. Обновление остановлено.' }
    if (-not ($rawFiles -is [array])) { throw 'В манифесте files не является списком. Обновление остановлено.' }
    if ($rawFiles.Count -eq 0) { throw 'В манифесте пустой список files (похоже на ошибку сборки). Обновление остановлено.' }
    $files = @()
    $seen = @{}
    foreach ($f in $rawFiles) {
        Assert-NotCancelled
        if (-not (Test-JsonObject $f)) { throw 'Запись в files не является объектом. Обновление остановлено.' }
        $rel  = Get-JsonProperty $f 'path'
        $sha  = Get-JsonProperty $f 'sha256'
        $size = Get-JsonProperty $f 'size'
        if (-not ($rel -is [string])) { throw 'Запись в files без строкового path. Обновление остановлено.' }
        $resolved = Resolve-ModTarget $script:Root $rel
        $why = Get-ProtectionReason $rel
        if ($why) { throw "Манифест пытается управлять '$rel' ($why). Обновление остановлено." }
        if (-not ($sha -is [string]) -or $sha -cnotmatch '^[0-9a-f]{64}$') { throw "У '$rel' неверный sha256." }
        if (-not ($size -is [int] -or $size -is [long]) -or $size -lt 0) { throw "У '$rel' неверный size." }
        $key = $rel.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { throw "Файл '$rel' указан в манифесте дважды." }
        $seen[$key] = $true
        $origin = Get-JsonProperty $f 'source'
        if ($null -ne $origin -and ($origin -isnot [string] -or $origin -ne 'base')) { throw "Неизвестный источник: $rel" }
        $files += [pscustomobject]@{ Path = $rel; Sha256 = $sha; Full = $resolved; Size = [long]$size; Base = ($origin -eq 'base') }
    }

    # Необязательные разделы (retired, known, requires) можно не указывать,
    # но явное значение null — ошибка сборки, а не «пустой раздел».
    foreach ($opt in @('retired', 'known', 'requires')) {
        $prop = $m.PSObject.Properties[$opt]
        if ($null -ne $prop -and $null -eq $prop.Value) { throw "В манифесте $opt = null. Обновление остановлено." }
    }

    # retired: список путей. Отдельные недопустимые пути пропускаются при удалении
    # с предупреждением, но неверный тип списка останавливает обновление.
    $retired = @()
    $rawRetired = Get-JsonProperty $m 'retired'
    if ($null -ne $m.PSObject.Properties['retired']) {
        if (-not ($rawRetired -is [array])) { throw 'В манифесте retired не является списком. Обновление остановлено.' }
        foreach ($r in $rawRetired) {
            if (-not ($r -is [string])) { throw 'В манифесте retired содержит не строку. Обновление остановлено.' }
            if ($r -ne '') { $retired += $r }
        }
    }

    # known: путь -> SHA-256 всех опубликованных версий (manifest/history.json и хэши
    # из retired.txt). Только по ним подтверждается, что файл в папке игры — наш.
    $known = @{}
    $rawKnown = Get-JsonProperty $m 'known'
    if ($null -ne $m.PSObject.Properties['known']) {
        if (-not (Test-JsonObject $rawKnown)) { throw 'В манифесте known не является объектом. Обновление остановлено.' }
        foreach ($p in $rawKnown.PSObject.Properties) {
            $rel = $p.Name
            $err = Test-RelPathSyntax $rel
            if ($err) { throw "В манифесте known: путь '$rel' недопустим ($err). Обновление остановлено." }
            $why = Get-ProtectionReason $rel
            if ($why) { throw "Манифест объявляет версии защищённого файла '$rel' ($why). Обновление остановлено." }
            if (-not ($p.Value -is [array])) { throw "В манифесте known: у '$rel' нет списка SHA-256. Обновление остановлено." }
            foreach ($h in $p.Value) {
                if (-not ($h -is [string]) -or $h -cnotmatch '^[0-9a-f]{64}$') { throw "В манифесте known: у '$rel' неверный sha256. Обновление остановлено." }
                Add-KnownVersion $known $rel $h
            }
        }
    }
    # Файлы текущей сборки — тоже известные версии.
    foreach ($f in $files) { Add-KnownVersion $known $f.Path $f.Sha256 }

    $requires = @()
    $rawRequires = Get-JsonProperty $m 'requires'
    if ($null -ne $m.PSObject.Properties['requires']) {
        if (-not (Test-JsonObject $rawRequires)) { throw 'В манифесте requires не является объектом. Обновление остановлено.' }
        foreach ($p in $rawRequires.PSObject.Properties) {
            $null = Resolve-ManagedPath -Root $script:Root -RelPath $p.Name
            $requires +=[pscustomobject]@{ Path = $p.Name; Sha256 = [string]$p.Value.sha256; Label = [string]$p.Value.label }
        }
    }
    return [pscustomobject]@{ Version = [string](Get-JsonProperty $m 'version'); Files = $files; Retired = $retired; Known = $known; Requires = $requires }
}

# Читает список файлов, поставленных лаунчером раньше: путь -> SHA-256.
# Каждая запись должна быть опубликованной версией файла мода: путь и SHA-256
# есть в "known" манифеста. Подменённая история (посторонний файл с его
# настоящим SHA-256) так не пройдёт. Некорректный state.json отклоняется целиком:
# по нему ничего не удаляется, а после успешного обновления он перезаписывается.
function Read-State {
    param([string]$Path, $Manifest)
    $state = @{}
    if (-not (Test-PathEntry $Path)) { return $state }
    try {
        $s = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not (Test-JsonObject $s) -or $null -eq $s.PSObject.Properties['files']) { throw 'нет списка files' }
        if ($null -ne $s.files -and -not ($s.files -is [array])) { throw 'files не является списком' }
        foreach ($f in @($s.files)) {
            if (-not (Test-JsonObject $f) -or $null -eq $f.PSObject.Properties['path'] -or $null -eq $f.PSObject.Properties['sha256']) {
                throw 'запись без path или sha256'
            }
            $rel = $f.path
            $sha = $f.sha256
            if (-not ($rel -is [string]) -or -not ($sha -is [string])) { throw 'path и sha256 должны быть строками' }
            if ($sha -cnotmatch '^[0-9a-f]{64}$') { throw "у '$rel' неверный sha256" }
            $err = Test-RelPathSyntax $rel
            if ($err) { throw "путь '$rel' недопустим: $err" }
            $why = Get-ProtectionReason $rel
            if ($why) { throw "путь '$rel' защищён ($why) и не мог быть установлен лаунчером" }
            if (-not $Manifest.Known.ContainsKey($rel.ToLowerInvariant())) { throw "путь '$rel' не входит в перечень файлов мода" }
            if (-not (Test-KnownVersion $Manifest.Known $rel $sha)) { throw "SHA-256 '$rel' не совпадает ни с одной опубликованной версией" }
            # @{} сравнивает ключи без учёта регистра.
            if ($state.ContainsKey($rel)) { throw "путь '$rel' указан дважды" }
            $state[$rel] = $sha
        }
    } catch {
        Write-Log "state.json некорректен и не используется ($($_.Exception.Message)). Файлы по прежней истории не убираются; state.json будет записан заново." 'Yellow'
        return @{}
    }
    return $state
}

function Remove-EmptyParents {
    param([string]$FullPath)
    $dir = Split-Path $FullPath -Parent
    $rootTrim = $script:Root.TrimEnd('\')
    while ($dir -and $dir.Length -gt $rootTrim.Length) {
        if (@(Get-ChildItem -LiteralPath $dir -Force).Count -gt 0) { break }
        Remove-Item -LiteralPath $dir -Force
        $dir = [IO.Path]::GetDirectoryName($dir)
    }
}

# ------------------------------------------------------------------ main ----

function Open-BaseArchive([string]$StagingDir) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $name = 'GTA-Coop-Base.zip'
    $expected = '6ed1612a29008d1a7ff0b52e266b796822a0ed9aa1bd3dfd1b77c60a797b0873'
    $rootDir = if ($script:LocalSource) { $script:LocalSource } elseif ($BaseArchiveDir) { $BaseArchiveDir } else { [IO.Path]::GetFullPath("$PSScriptRoot\..\..") }
    $archivePath = Join-Path $rootDir $name
    if (!(Test-Path -LiteralPath $archivePath -PathType Leaf)) {
        if ($script:LocalSource) { throw "Для офлайн-установки положите $name в корень проекта." }
        $archivePath = Join-Path $StagingDir $name
        Assert-ServicePath $archivePath
        Write-Log 'Загрузка общей базы модов (234 МиБ)…' 'Cyan'
        Receive-Update "https://github.com/$Owner/$Repo/releases/download/base-2026.12.21/$name" $archivePath 3600
    } else { Write-Log "Проверка локального $name без скачивания." }
    Assert-NotCancelled
    if ((Get-Sha256 $archivePath) -ne $expected) { throw "Неверная контрольная сумма $name" }
    return [IO.Compression.ZipFile]::OpenRead($archivePath)
}

function Select-ConflictFiles($Items) {
    Add-Type -AssemblyName System.Windows.Forms
    $window = New-Object Windows.Forms.Form
    try {
        $window.Text = 'Конфликты файлов GTA Co-op'
        $window.ClientSize = [Drawing.Size]::new(760,440)
        $window.StartPosition = 'CenterScreen'
        $window.TopMost = $true
        $info = New-Object Windows.Forms.Label
        $info.SetBounds(14,10,730,62)
        $info.Text = "Папка игры: $script:Root`nОтметьте файлы для переноса в CoopLauncher\backup. Они могут содержать ваши изменения.`nПосле переноса нажмите «Обновить» в главном окне, чтобы получить текущие версии."
        $list = New-Object Windows.Forms.CheckedListBox
        $list.SetBounds(14,76,730,296)
        $list.CheckOnClick = $true
        $list.HorizontalScrollbar = $true
        foreach ($item in $Items) { [void]$list.Items.Add("$($item.Path)    SHA-256 $($item.OldSha)", $false) }
        $ok = New-Object Windows.Forms.Button
        $ok.SetBounds(362,389,252,34)
        $ok.Text = 'Удалить выбранные с резервной копией'
        $ok.Enabled = $false
        $list.Add_ItemCheck({ param($sender,$e)
            $ok.Enabled = ($sender.CheckedItems.Count + [int]$e.NewValue - [int]$e.CurrentValue) -gt 0
        })
        $ok.DialogResult = 'OK'
        $cancel = New-Object Windows.Forms.Button
        $cancel.SetBounds(624,389,120,34)
        $cancel.Text = 'Отмена'
        $cancel.DialogResult = 'Cancel'
        $window.CancelButton = $cancel
        $window.Controls.AddRange(@($info,$list,$ok,$cancel))
        if ($window.ShowDialog() -eq 'OK') {
            foreach ($i in $list.CheckedIndices) { $Items[$i] }
        }
    } finally { $window.Dispose() }
}

function Invoke-CoopSync {
    Assert-NotCancelled
    if ($ResolveConflicts -and ($BeforePlay -or $DryRun)) { throw 'Выберите только один режим.' }
    if (-not $GameDir) { $GameDir = $PSScriptRoot }
    $script:Root = [IO.Path]::GetFullPath($GameDir).TrimEnd('\')
    if (-not ((Test-Path -LiteralPath (Join-Path $script:Root 'gta_sa.exe')) -or (Test-Path -LiteralPath (Join-Path $script:Root 'gta-sa.exe'))) -or
        -not (Test-Path -LiteralPath (Join-Path $script:Root 'models\gta3.img'))) {
        throw "В '$script:Root' нет GTA San Andreas (gta_sa.exe и models\gta3.img). Положите лаунчер в папку игры или укажите -GameDir."
    }

    $work = Join-Path $script:Root $script:WorkDirName
    $statePath = Join-Path $work 'state.json'
    $lock = $null
    if ($DryRun) {
        # -DryRun ничего не пишет в папку игры: ни служебной папки, ни журнала, ни блокировки.
        # state.json только читается, и только если путь к нему не идёт через ссылку.
        Assert-ServicePath $statePath
    } else {
        New-ServiceDir $work
        $logPath  = Join-Path $work 'launcher.log'
        $lockPath = Join-Path $work 'launcher.lock'
        foreach ($f in @($logPath, $lockPath, $statePath, "$statePath.tmp")) { Assert-ServicePath $f }
        $script:LogFile = $logPath

        # Один запуск за раз.
        try { $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None') }
        catch { throw 'Лаунчер уже запущен.' }
    }

    try {
        Write-Log "CoopLauncher $script:LauncherVersion • папка игры: $script:Root" 'Cyan'

        $running = @(Get-Process -Name $script:GameProcesses -ErrorAction SilentlyContinue)
        if ($running.Count -gt 0) {
            throw ('Закройте ' + (($running | ForEach-Object { $_.ProcessName } | Sort-Object -Unique) -join ', ') + ' и запустите лаунчер снова.')
        }

        if ($Source) {
            $script:LocalSource = [IO.Path]::GetFullPath($Source)
            $script:Ref = 'local'
            Write-Log "Источник: локальная папка $script:LocalSource"
        } else {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            Write-Log 'Проверка версии на GitHub…'
            $script:Ref = Resolve-RemoteRef
            Write-Log "Источник: github.com/$Owner/$Repo @ $script:Ref"
        }

        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        if ($DryRun) {
            # Манифест для показа плана скачивается во временную папку Windows, не в папку игры.
            $staging = Join-Path ([IO.Path]::GetTempPath()) ('CoopLauncher-dryrun-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Force -Path $staging | Out-Null
        } else {
            # Свежие staging\<время> и backup\<время>: в уже существующую папку не пишем.
            $base = $stamp; $n = 0
            while ((Test-PathEntry (Join-Path $work "staging\$stamp")) -or (Test-PathEntry (Join-Path $work "backup\$stamp"))) {
                $n++; $stamp = "$base-$n"
            }
            $staging = Join-Path $work "staging\$stamp"
            New-ServiceDir $staging
        }
        try {
            $manifestFile = Join-Path $staging 'managed.json'
            Assert-NotCancelled
            if (!$script:LocalSource) { Write-Log 'Получение списка файлов managed.json с GitHub. Моды пока не скачиваются.' }
            Get-RepoFile -RepoPath "$script:RepoSubdir/manifest/managed.json" -Destination $manifestFile
            Assert-NotCancelled
            Write-Log 'Проверка локальных файлов и SHA-256…'
            $manifest = Read-Manifest $manifestFile
            Write-Log "Версия сборки: $($manifest.Version), управляемых файлов: $($manifest.Files.Count)"

            $missing = 0
            foreach ($r in $manifest.Requires) {
                $req = Join-Path $script:Root ($r.Path.Replace('/', '\'))
                if (-not (Test-Path -LiteralPath $req -PathType Leaf)) {
                    $missing++
                    Write-Log "Внимание: нет $($r.Path). Требуется $($r.Label)." 'Yellow'
                } elseif ((Get-Sha256 $req) -ne $r.Sha256) {
                    $missing++
                    Write-Log "Внимание: $($r.Path) отличается от проверенной версии ($($r.Label)). Плагины CoopHub могут не работать." 'Yellow'
                }
            }

            # --- план ---
            $state = Read-State $statePath $manifest
            $plan = New-Object System.Collections.ArrayList
            $managed = @{}
            # Конфликты: по пути мода лежит файл, чей SHA-256 не совпадает ни с одной
            # опубликованной версией (изменён игроком или поставлен не лаунчером).
            # Такой файл не заменяется, а остаётся на месте с предупреждением.
            $conflicts = @{}
            $choices = New-Object Collections.ArrayList
            $hashes = [CoopReparseTag]::HashFiles($script:Root, [string[]]@($manifest.Files | ForEach-Object Full), $script:CancelSignal)
            Assert-NotCancelled
            $index = 0
            foreach ($f in $manifest.Files) {
                Assert-NotCancelled
                $managed[$f.Path.ToLowerInvariant()] = $true
                $full = $f.Full
                $cur = $hashes[$index++]
                if ($null -eq $cur) {
                    [void]$plan.Add([pscustomobject]@{ Action = 'add'; Path = $f.Path; Full = $full; Entry = $f; OldSha = $null })
                    continue
                }
                if ($cur -eq $f.Sha256) { continue }
                if (Test-KnownVersion $manifest.Known $f.Path $cur) {
                    [void]$plan.Add([pscustomobject]@{ Action = 'update'; Path = $f.Path; Full = $full; Entry = $f; OldSha = $cur })
                } else {
                    $conflicts[$f.Path.ToLowerInvariant()] = $true
                    [void]$choices.Add([pscustomobject]@{ Action='remove'; Path=$f.Path; Full=$full; Entry=$null; OldSha=$cur })
                    if ($ResolveConflicts) { continue }
                    Write-Log "Конфликт: '$($f.Path)' не совпадает ни с одной опубликованной версией мода (изменён игроком или установлен не лаунчером). Файл оставлен без изменений. Чтобы получить версию мода, переименуйте или удалите его и запустите лаунчер снова." 'Yellow'
                }
            }
            # Кандидаты на удаление: история (state.json), прежние версии (known) и retired,
            # которых нет в текущем манифесте. Убирается только файл, чей SHA-256 совпадает
            # с опубликованной версией этого пути. Иначе принадлежность моду не подтверждена
            # (файл изменён игроком, чужой или из сборки без известных хэшей) — он остаётся.
            $candidates = @($state.Keys) + @($manifest.Known.Values | ForEach-Object { $_.Path }) + @($manifest.Retired)
            $removeSeen = @{}
            foreach ($rel in $candidates) {
                $key = $rel.ToLowerInvariant()
                if ($managed.ContainsKey($key) -or $removeSeen.ContainsKey($key)) { continue }
                $removeSeen[$key] = $true
                if (Get-ProtectionReason $rel) { Write-Log "Пропуск удаления '$rel': защищённый файл." 'DarkYellow'; continue }
                try { $full = Resolve-ModTarget $script:Root $rel }
                catch { Write-Log "Пропуск удаления: $($_.Exception.Message)" 'DarkYellow'; continue }
                if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
                $cur = Get-Sha256 $full
                if (-not (Test-KnownVersion $manifest.Known $rel $cur)) {
                    if ($ResolveConflicts -and $manifest.Retired -contains $rel) {
                        [void]$choices.Add([pscustomobject]@{ Action='remove'; Path=$rel; Full=$full; Entry=$null; OldSha=$cur })
                        continue
                    }
                    Write-Log "Пропуск удаления '$rel': SHA-256 не совпадает ни с одной известной версией мода, принадлежность не подтверждена. Файл оставлен; если он не нужен, удалите его вручную." 'Yellow'
                    continue
                }
                [void]$plan.Add([pscustomobject]@{ Action = 'remove'; Path = $rel; Full = $full; Entry = $null; OldSha = $cur })
            }

            Assert-NotCancelled
            if ($ResolveConflicts) {
                if (!$choices.Count) { Write-Log 'Конфликтов нет.' 'Green'; return 0 }
                $plan = @(Select-ConflictFiles $choices)
                if (!$plan.Count) { Write-Log 'Перенос отменён.'; return 0 }
                $conflicts.Clear()
            }
            if ($BeforePlay -and ($missing -or $conflicts.Count)) {
                Write-Log 'Запуск отменён. Проверьте зависимости и конфликты выше. Файлы мода не изменены.' 'Yellow'
                return 3
            }
            if ($plan.Count -eq 0) {
                if ($conflicts.Count -gt 0) { Write-Log "Остальные файлы мода актуальны. Конфликтов (файлы оставлены): $($conflicts.Count)." 'Yellow' }
                else { Write-Log 'Все файлы мода актуальны.' 'Green' }
                Write-Log 'Скачивать файлы модов не требуется.'
                if ($DryRun) { return 0 }
            }
            $labels = @{ add = '+ добавить '; update = '~ обновить '; remove = '- убрать   ' }
            $colors = @{ add = 'Green'; update = 'Cyan'; remove = 'Yellow' }
            foreach ($p in $plan) { Write-Log ($labels[$p.Action] + $p.Path) $colors[$p.Action] }
            if ($DryRun) { Write-Log 'Режим -DryRun: изменения не применены.' 'Cyan'; return 0 }
            if ($plan.Count -and -not $Yes) {
                $answer = Read-Host 'Применить изменения? (y/n)'
                if ($answer -notmatch '^(y|yes|д|да)$') { Write-Log 'Отменено.'; return 2 }
            }

            # --- загрузка и проверка до любых изменений ---
            $archive = $null
            try {
            foreach ($p in $plan) {
                Assert-NotCancelled
                if ($p.Action -eq 'remove') { continue }
                $staged = Join-Path $staging ('files\' + $p.Path.Replace('/', '\'))
                New-ServiceDir (Split-Path $staged -Parent)
                if ($p.Entry.Base) {
                    if (!$archive) {
                        Write-Log "Для файла $($p.Path) нужен общий архив GTA-Coop-Base.zip."
                        $archive = Open-BaseArchive $staging
                    }
                    Assert-NotCancelled
                    Write-Log "Распаковка $($p.Path)"
                    $item = $archive.GetEntry("base/$($p.Path)")
                    if (!$item -or $item.Length -ne $p.Entry.Size) { throw "В архиве отсутствует или повреждён $($p.Path)" }
                    Assert-ServicePath $staged
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($item, $staged)
                } else {
                    if ($script:LocalSource) { Write-Log "Копирование $($p.Path)" }
                    else { Write-Log "Загрузка $($p.Path) ($($p.Entry.Size) байт)" }
                    Get-RepoFile -RepoPath "$script:RepoSubdir/mod/$($p.Path)" -Destination $staged
                }
                $len = (Get-Item -LiteralPath $staged).Length
                if ($len -ne $p.Entry.Size -or (Get-Sha256 $staged) -ne $p.Entry.Sha256) {
                    throw "Файл $($p.Path) повреждён или не совпадает с манифестом. Ничего не изменено."
                }
                $p | Add-Member -NotePropertyName Staged -NotePropertyValue $staged
            }

            } finally { if ($archive) { $archive.Dispose() } }

            # --- применение с откатом ---
            Assert-NotCancelled
            if ($plan.Count) { Write-Log 'Применение изменений…' }
            $backup = Join-Path $work "backup\$stamp"
            $journal = New-Object System.Collections.ArrayList
            # Прежний state.json запоминается до изменений, чтобы откат вернул и его.
            $stateExisted = Test-PathEntry $statePath
            $stateBefore = $null
            if ($stateExisted) { $stateBefore = [IO.File]::ReadAllBytes($statePath) }
            try {
                # Между планом и применением были подтверждение и загрузка: файлы и папки
                # могли измениться. Поэтому каждый шаг непосредственно перед переносом
                # заново проверяет путь, ссылки и SHA-256; расхождение прерывает
                # обновление, а уже сделанные шаги откатываются.
                foreach ($p in $plan) {
                    Assert-NotCancelled
                    if ($p.Action -eq 'add') { continue }
                    $bak = Join-Path $backup ($p.Path.Replace('/', '\'))
                    New-ServiceDir (Split-Path $bak -Parent)
                    Assert-ServicePath $bak
                    if (Test-PathEntry $bak) { throw "Assert-Plan: в резервной копии уже есть '$bak'." }
                    Assert-PlanSource $p
                    Move-Item -LiteralPath $p.Full -Destination $bak
                    [void]$journal.Add(@{ Kind = 'moved'; From = $p.Full; To = $bak; Item = $p })
                }
                foreach ($p in $plan) {
                    Assert-NotCancelled
                    if ($p.Action -eq 'remove') { continue }
                    # Родительские папки проверяются на ссылки до создания и после.
                    $null = Assert-PlanTarget $p
                    $parent = [IO.Path]::GetDirectoryName($p.Full)
                    $dirs = @()
                    while (![IO.Directory]::Exists($parent)) {
                        $dirs += $parent
                        $parent = [IO.Path]::GetDirectoryName($parent)
                    }
                    if ($dirs.Count) { [void]$journal.Add(@{Kind='dirs'; To=$parent; Paths=$dirs; Item=$p}) }
                    New-Item -ItemType Directory -Force -Path (Split-Path $p.Full -Parent) | Out-Null
                    $null = Assert-PlanTarget $p
                    Move-Item -LiteralPath $p.Staged -Destination $p.Full
                    [void]$journal.Add(@{ Kind = 'placed'; From = $null; To = $p.Full; Item = $p })
                }
                # Запись состояния — часть той же транзакции.
                Assert-NotCancelled
                if (!$ResolveConflicts) { Save-State $statePath $manifest $conflicts }
                Assert-NotCancelled
            } catch {
                # Исходная ошибка запоминается сразу: дальше ни журнал, ни шаги отката её не подменят.
                $original = $_.Exception
                $failure = $original.Message.TrimEnd('.')
                $script:InRollback = $true
                $rollbackFailed = $false
                if ($original -is [OperationCanceledException]) { Write-Log 'Отмена. Откатываю изменения.' 'Yellow' }
                else { Write-Log "Ошибка: $failure. Откатываю изменения." 'Red' }
                for ($i = $journal.Count - 1; $i -ge 0; $i--) {
                    $j = $journal[$i]
                    try {
                        $target = Resolve-ModTarget $script:Root $j.Item.Path -KeepOff:($j.Item.Full.EndsWith('.coop-off'))
                        if ($target -ne $j.Item.Full) { throw 'Путь изменён во время отката.' }
                        if ($j.Kind -eq 'placed') {
                            if ((Get-Sha256 $target) -ne $j.Item.Entry.Sha256) { throw 'Новый файл изменён извне.' }
                            Remove-Item -LiteralPath $target -Force
                        }
                        elseif ($j.Kind -eq 'dirs') {
                            foreach ($dir in $j.Paths) {
                                if ([IO.Directory]::Exists($dir)) { [IO.Directory]::Delete($dir) }
                            }
                        } else {
                            Assert-ServicePath $j.To
                            if ((Get-Sha256 $j.To) -ne $j.Item.OldSha) { throw 'Резервная копия изменилась.' }
                            [IO.File]::Move($j.To,$target)
                        }
                    } catch { $rollbackFailed = $true; Write-Log "Не удалось откатить $($j.To): $($_.Exception.Message)" 'Red' }
                }
                try {
                    Assert-ServicePath $statePath
                    Assert-ServicePath "$statePath.tmp"
                    if ($stateExisted) {
                        $now = $null
                        if (Test-PathEntry $statePath) { $now = [IO.File]::ReadAllBytes($statePath) }
                        if ($null -eq $now -or [Convert]::ToBase64String($now) -ne [Convert]::ToBase64String($stateBefore)) {
                            [IO.File]::WriteAllBytes($statePath, $stateBefore)
                        }
                    } elseif (Test-PathEntry $statePath) {
                        [IO.File]::Delete($statePath)
                    }
                    if (Test-PathEntry "$statePath.tmp") { [IO.File]::Delete("$statePath.tmp") }
                } catch { $rollbackFailed = $true; Write-Log "Не удалось восстановить state.json: $($_.Exception.Message)" 'Red' }
                if ($rollbackFailed) { throw "Откат неполный. Проверьте журнал и резервные копии в $backup." }
                if ($original -is [OperationCanceledException]) { throw $original }
                throw (New-Object InvalidOperationException ("Обновление не применено: $failure", $original))
            }
            foreach ($p in $plan) {
                if ($p.Action -ne 'remove') { continue }
                try { Remove-EmptyParents $p.Full }
                catch { Write-Log "Не удалось убрать пустую папку для $($p.Path): $($_.Exception.Message)" 'DarkYellow' }
            }

            if (!$plan.Count) { return 0 }
            $n = @{ add = 0; update = 0; remove = 0 }
            foreach ($p in $plan) { $n[$p.Action]++ }
            Write-Log ("Готово: добавлено {0}, обновлено {1}, убрано {2}." -f $n.add, $n.update, $n.remove) 'Green'
            if ($conflicts.Count -gt 0) { Write-Log "Конфликтов (файлы оставлены без изменений): $($conflicts.Count)." 'Yellow' }
            if ($n.update + $n.remove -gt 0) { Write-Log "Прежние версии файлов: $backup" }
            return 0
        } finally {
            try { Remove-ServiceTree $staging }
            catch { Write-Log "Не удалось убрать временную папку $($staging): $($_.Exception.Message)" 'DarkYellow' }
        }
    } finally {
        if ($lock) { $lock.Dispose() }
    }
}

# Повторная проверка перед переносом существующего файла (update/remove):
# путь по-прежнему внутри игры и без ссылок, файл на месте, SHA-256 тот же, что при планировании.
function Assert-PlanSource {
    param([Parameter(Mandatory)]$Item)
    try { $full = Resolve-ModTarget $script:Root $Item.Path }
    catch { throw "Assert-Plan: $($_.Exception.Message) Условия изменились после проверки, обновление прервано." }
    if ($full -ne $Item.Full) { throw "Assert-Plan: путь '$($Item.Path)' изменился после проверки." }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Assert-Plan: '$($Item.Path)' исчез после проверки, обновление прервано." }
    if ((Get-Sha256 $full) -ne $Item.OldSha) { throw "Assert-Plan: '$($Item.Path)' изменён после проверки, обновление прервано. Файл не тронут." }
}

# Повторная проверка перед размещением нового файла (add/update): путь без ссылок,
# место свободно (прежняя версия уже в backup), загруженный файл не подменён.
function Assert-PlanTarget {
    param([Parameter(Mandatory)]$Item)
    try { $full = Resolve-ModTarget $script:Root $Item.Path -KeepOff:($Item.Full.EndsWith('.coop-off')) }
    catch { throw "Assert-Plan: $($_.Exception.Message) Условия изменились после проверки, обновление прервано." }
    if ($full -ne $Item.Full) { throw "Assert-Plan: путь '$($Item.Path)' изменился после проверки." }
    if (Test-PathEntry $full) { throw "Assert-Plan: по пути '$($Item.Path)' появился файл после проверки, обновление прервано. Файл не тронут." }
    Assert-ServicePath $Item.Staged
    if ((Get-Sha256 $Item.Staged) -ne $Item.Entry.Sha256) { throw "Assert-Plan: загруженный '$($Item.Path)' изменён после проверки." }
    return $full
}

# Записывает state.json: файлы текущей сборки, кроме конфликтных (их ставил не лаунчер).
function Save-State {
    param([string]$Path, $Manifest, [hashtable]$Exclude = @{})
    $files = @($Manifest.Files | Where-Object { -not $Exclude.ContainsKey($_.Path.ToLowerInvariant()) } |
        ForEach-Object { [ordered]@{ path = $_.Path; sha256 = $_.Sha256 } })
    $obj = [ordered]@{
        launcher = $script:LauncherVersion
        version  = $Manifest.Version
        ref      = $script:Ref
        updated  = (Get-Date).ToString('s')
        files    = $files
    }
    try { Write-Utf8File $Path (ConvertTo-Json -InputObject $obj -Depth 4) }
    catch { throw (New-Object IO.IOException ("Save-State: не удалось записать state.json ($($_.Exception.Message))", $_.Exception)) }
}

function Get-ModSelection([string]$Game) {
    if (Test-ReparsePoint $Game) { throw 'Папка игры является ссылкой.' }
    $profile = Resolve-ManagedPath $Game 'modloader/.profiles/GTACoopLauncher.ini'
    $encoding = [Text.Encoding]::Default
    $disabled = @()
    $signature = '; GTA Co-op Launcher 1'
    $previous = ''
    if (Test-PathEntry $profile) {
        $previous = Get-Sha256 $profile
        $lines = [IO.File]::ReadAllLines($profile,$encoding)
        if (!$lines.Length -or $lines[0] -cne $signature) { throw 'Профиль GTACoopLauncher.ini создан другой программой.' }
        $disabled = @($lines | Select-Object -Skip 4 | Where-Object { $_ })
    }
    $folders = @()
    $dirs = @($Game)
    if ([IO.Directory]::Exists("$Game\scripts") -and !(Test-ReparsePoint "$Game\scripts")) { $dirs += "$Game\scripts" }
    if ([IO.Directory]::Exists("$Game\modloader")) {
        foreach ($sub in [IO.Directory]::GetDirectories("$Game\modloader")) {
            $name = [IO.Path]::GetFileName($sub)
            if ($name.StartsWith('.') -or (Test-ReparsePoint $sub)) { continue }
            $folders += $name
            $dirs += $sub
        }
    }
    $plugins = @{}
    foreach ($dir in $dirs) {
        foreach ($file in [IO.Directory]::GetFiles($dir)) {
            if ($file -notmatch '\.asi(\.coop-off)?$') { continue }
            $key = $file.Substring($Game.TrimEnd('\').Length+1).Replace('\','/') -replace '\.coop-off$',''
            if (!(Test-OptionalAsi $key) -or (Get-ProtectionReason $key)) { continue }
            $target = Resolve-ModTarget $Game $key
            $plugins[$key] = !$target.EndsWith('.coop-off')
        }
    }
    return @{Folders=@($folders | Sort-Object); Disabled=$disabled; Plugins=$plugins; Profile=$profile; Previous=$previous; Signature=$signature}
}

function Save-ModSelection([string]$Game,$Selection,[string[]]$Disabled,[hashtable]$Enabled) {
    if (Get-Process -Name $script:GameProcesses -ErrorAction SilentlyContinue) { throw 'Закройте игру и сервер перед изменением модов.' }
    $script:Root = $Game
    $work = Join-Path $Game 'CoopLauncher'
    New-ServiceDir $work
    $lockPath = Join-Path $work 'launcher.lock'
    Assert-ServicePath $lockPath
    $lock = [IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None')
    $moves = New-Object Collections.ArrayList
    $temp = $null
    try {
        $now = Get-ModSelection $Game
        if ($now.Profile -ne $Selection.Profile -or $now.Previous -ne $Selection.Previous) { throw 'Профиль изменился. Откройте вкладку заново.' }
        $encoding = [Text.Encoding]::Default
        $names = @($now.Disabled | Where-Object { $_ -notin $now.Folders }) + @($Disabled | Where-Object { $_ })
        foreach ($name in $names) {
            if ($name -match '[;#*?\[\]\\/\r\n=]' -or $encoding.GetString($encoding.GetBytes($name)) -cne $name) {
                throw "Mod Loader не поддерживает это имя в профиле: $name"
            }
        }
        foreach ($key in $Enabled.Keys) {
            if (!$now.Plugins.ContainsKey($key) -or $now.Plugins[$key] -ne $Selection.Plugins[$key]) { throw "Состояние изменилось: $key" }
            if ($now.Plugins[$key] -eq $Enabled[$key]) { continue }
            $from = Resolve-ModTarget $Game $key
            $to = Resolve-ManagedPath $Game $(if ($Enabled[$key]) { $key } else { "$key.coop-off" })
            [IO.File]::Move($from,$to)
            [void]$moves.Add(@{From=$from;To=$to})
        }
        if (($names -join "`n") -cne ($now.Disabled -join "`n")) {
            $lines = @($now.Signature,'[Profiles.GTACoopLauncher.Config]','Parents = $Current','[Profiles.GTACoopLauncher.IgnoreMods]') + $names
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($now.Profile))
            $path = Resolve-ManagedPath $Game 'modloader/.profiles/GTACoopLauncher.ini'
            $temp = Resolve-ManagedPath $Game ('modloader/.profiles/' + [guid]::NewGuid() + '.tmp')
            [IO.File]::WriteAllLines($temp,[string[]]$lines,$encoding)
            if ($now.Previous) { [IO.File]::Replace($temp,$path,[NullString]::Value) }
            else { [IO.File]::Move($temp,$path) }
        }
    } catch {
        for ($i=$moves.Count-1; $i -ge 0; $i--) { [IO.File]::Move($moves[$i].To,$moves[$i].From) }
        throw
    } finally {
        $lock.Dispose()
        if ($temp -and [IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

# При dot-source (tools\Build-Manifest.ps1) нужны только функции.
if ($MyInvocation.InvocationName -eq '.') { return }

try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$code = 1
try {
    if ($CancelEvent) { $script:CancelSignal = [Threading.EventWaitHandle]::OpenExisting($CancelEvent) }
    $code = Invoke-CoopSync
} catch [OperationCanceledException] {
    Write-Log 'Отменено. Файлы модов и состояние установки сохранены в прежнем виде.' 'Yellow'
    $code = 2
} catch {
    Write-Log "Ошибка: $($_.Exception.Message)" 'Red'
    $code = 1
}
if ($script:CancelSignal) { $script:CancelSignal.Dispose() }
if (-not $NoPause -and -not $Yes) { [void](Read-Host 'Нажмите Enter, чтобы закрыть') }
exit $code
