<#
.SYNOPSIS
  Пересобирает coop-sync/manifest/managed.json по содержимому coop-sync/mod.
  Запускать после любого изменения файлов в mod/ или retired.txt, перед коммитом.

.DESCRIPTION
  manifest/history.json накапливает SHA-256 всех собранных версий файлов мода
  (путь -> список SHA-256). Его нельзя удалять или чистить вручную: по нему лаунчер
  подтверждает, что устаревший файл в папке игры — наш, и только тогда убирает его.
  В retired.txt после пути через '|' можно перечислить SHA-256 версий, которые
  раздавались до лаунчера (только реально посчитанные по файлам тех сборок).

  Обход mod/ не заходит в ссылки: любой symlink/junction в mod/ — ошибка сборки,
  файл за ссылкой не читается.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File coop-sync\tools\Build-Manifest.ps1 -Version 2026.12.21
#>
[CmdletBinding()]
param(
    [string]$Version = (Get-Date -Format 'yyyy.MM.dd.HHmm'),
    [string]$KitRoot
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
if (-not $KitRoot) { $KitRoot = Split-Path (Split-Path $MyInvocation.MyCommand.Path -Parent) -Parent }

# Берём правила путей и защиты из самого лаунчера, чтобы они не расходились.
. (Join-Path $KitRoot 'launcher\CoopLauncher.ps1')

$KitRoot = [IO.Path]::GetFullPath($KitRoot)
$modDir  = Join-Path $KitRoot 'mod'
$script:Root = $modDir
$errors = @()

$retiredFile  = Join-Path $KitRoot 'manifest\retired.txt'
$requiresFile = Join-Path $KitRoot 'manifest\requires.json'
$historyFile  = Join-Path $KitRoot 'manifest\history.json'
$out          = Join-Path $KitRoot 'manifest\managed.json'

# Входные и выходные файлы и сама mod/ не должны быть ссылками.
foreach ($p in @($modDir, (Join-Path $KitRoot 'manifest'), $retiredFile, $requiresFile, $historyFile, $out)) {
    if (Test-ReparsePoint $p) { throw "'$p' является ссылкой (symlink/junction). Сборка остановлена." }
}
if (-not (Test-Path -LiteralPath $modDir -PathType Container)) { throw "Нет папки '$modDir'." }

# Обход без захода в ссылки: атрибуты проверяются до входа в папку и до чтения файла.
function Get-ModFiles {
    param([string]$Dir, [string]$Prefix)
    $result = New-Object System.Collections.ArrayList
    foreach ($e in [IO.Directory]::GetFileSystemEntries($Dir)) {
        $rel = $Prefix + [IO.Path]::GetFileName($e)
        $a = [IO.File]::GetAttributes($e)
        # Test-ReparsePoint из лаунчера: файлы OneDrive (облачный тег) не считаются ссылками.
        if (Test-ReparsePoint $e) {
            $script:errors += "${rel}: ссылка (symlink/junction) в mod/ запрещена, содержимое не читается"
            continue
        }
        if ($a -band [IO.FileAttributes]::Directory) {
            foreach ($x in (Get-ModFiles $e ($rel + '/'))) { [void]$result.Add($x) }
        } else {
            [void]$result.Add($rel)
        }
    }
    return ,$result
}

$files = @()
$modList = Get-ModFiles $modDir ''
$sorted = [string[]]$modList.ToArray()
[Array]::Sort($sorted, [StringComparer]::Ordinal)
$seen = @{}
foreach ($rel in $sorted) {
    $err = Test-RelPathSyntax $rel
    if ($err) { $errors += "${rel}: $err"; continue }
    $why = Get-ProtectionReason $rel
    if ($why) { $errors += "${rel}: защищённый путь ($why) нельзя распространять через лаунчер"; continue }
    $key = $rel.ToLowerInvariant()
    if ($seen.ContainsKey($key)) { $errors += "${rel}: дубликат без учёта регистра"; continue }
    $seen[$key] = $true
    $full = Join-Path $modDir ($rel.Replace('/', '\'))
    $files += [ordered]@{ path = $rel; size = (New-Object IO.FileInfo $full).Length; sha256 = (Get-Sha256 $full) }
}

# Известные версии: путь (ключ без учёта регистра) -> @{ Path; Shas = список в порядке добавления }.
$known = @{}
function Add-Known([string]$Rel, [string]$Sha) {
    $k = $Rel.ToLowerInvariant()
    if (-not $known.ContainsKey($k)) { $known[$k] = @{ Path = $Rel; Shas = New-Object System.Collections.ArrayList } }
    if (-not ($known[$k].Shas -contains $Sha)) { [void]$known[$k].Shas.Add($Sha) }
}
function Test-KnownEntry([string]$Where, [string]$Rel, [string]$Sha) {
    $err = Test-RelPathSyntax $Rel
    if ($err) { $script:errors += "$Where ${Rel}: $err"; return $false }
    $why = Get-ProtectionReason $Rel
    if ($why) { $script:errors += "$Where ${Rel}: защищённый путь ($why)"; return $false }
    if ($Sha -cnotmatch '^[0-9a-f]{64}$') { $script:errors += "$Where ${Rel}: неверный sha256 '$Sha'"; return $false }
    return $true
}

if (Test-Path -LiteralPath $historyFile) {
    $h = Get-Content -LiteralPath $historyFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not (Test-JsonObject $h) -or -not (Test-JsonObject (Get-JsonProperty $h 'files'))) {
        $errors += 'history.json: ожидается объект { "files": { "путь": ["sha256", ...] } }'
    } else {
        foreach ($p in $h.files.PSObject.Properties) {
            if (-not ($p.Value -is [array])) { $errors += "history $($p.Name): ожидается список SHA-256"; continue }
            foreach ($s in $p.Value) {
                if (Test-KnownEntry 'history' $p.Name ([string]$s)) { Add-Known $p.Name ([string]$s) }
            }
        }
    }
}
# A loose file overrides the same path in the immutable release archive.
$baseIndex = Join-Path $KitRoot 'manifest\base.json'
if (Test-ReparsePoint $baseIndex) { throw 'base.json is a link' }
if (!(Test-Path -LiteralPath $baseIndex) -and (Test-Path -LiteralPath $out)) {
    $oldManifest = Get-Content -Raw -Encoding UTF8 -LiteralPath $out | ConvertFrom-Json
    if (@($oldManifest.files | Where-Object { (Get-JsonProperty $_ 'source') -eq 'base' }).Count) {
        throw 'Missing base.json. Refusing to retire the whole base.'
    }
}
if (Test-Path -LiteralPath $baseIndex) {
    $baseFiles = Get-Content -Raw -Encoding UTF8 -LiteralPath $baseIndex | ConvertFrom-Json
    if (!$baseFiles) { throw 'Empty base index' }
    $baseSeen = @{}
    foreach ($b in $baseFiles) {
        $key = $b.path.ToLowerInvariant()
        if ($baseSeen.ContainsKey($key)) { throw "Duplicate base path: $key" }
        $baseSeen[$key] = $true
        if (!(Test-KnownEntry 'base' $b.path $b.sha256)) { continue }
        Add-Known $b.path $b.sha256
        if ($seen.ContainsKey($key)) { continue }
        $files += [ordered]@{ path=$b.path; size=$b.size; sha256=$b.sha256; source='base' }
        $seen[$key] = $true
    }
}
foreach ($f in $files) { Add-Known $f.path $f.sha256 }

$retired = @()
$retiredSeen = @{}
if (Test-Path -LiteralPath $retiredFile) {
    foreach ($line in (Get-Content -LiteralPath $retiredFile -Encoding UTF8)) {
        $t = $line.Trim()
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        # Формат: путь [| sha256 sha256 ...]
        $parts = $t.Split('|')
        if ($parts.Count -gt 2) { $errors += "retired ${t}: больше одного '|'"; continue }
        $rel = $parts[0].Trim()
        $hashes = @()
        if ($parts.Count -eq 2) { $hashes = @($parts[1].Trim().Split(@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)) }
        $err = Test-RelPathSyntax $rel
        if ($err) { $errors += "retired ${rel}: $err"; continue }
        # Get-ProtectionReason включает личные данные, в том числе CoopChaos.rotation.
        $why = Get-ProtectionReason $rel
        if ($why) { $errors += "retired ${rel}: защищённый путь ($why)"; continue }
        $key = $rel.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { $errors += "retired ${rel}: одновременно есть в mod/"; continue }
        if ($retiredSeen.ContainsKey($key)) { $errors += "retired ${rel}: дубликат '$($retiredSeen[$key])' без учёта регистра"; continue }
        $retiredSeen[$key] = $rel
        $retired += $rel
        foreach ($s in $hashes) { if (Test-KnownEntry 'retired' $rel $s) { Add-Known $rel $s } }
    }
}

$requires = [ordered]@{}
if (Test-Path -LiteralPath $requiresFile) {
    $r = Get-Content -LiteralPath $requiresFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $r.PSObject.Properties) {
        $err = Test-RelPathSyntax $p.Name
        if ($err) { $errors += "requires $($p.Name): $err"; continue }
        $requires[$p.Name] = [ordered]@{ label = [string]$p.Value.label; sha256 = [string]$p.Value.sha256 }
    }
}

if ($files.Count -eq 0) { $errors += 'mod/ пуста: лаунчер отклонит манифест без файлов' }

if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    throw "Манифест не собран: ошибок $($errors.Count)."
}

$knownKeys = [string[]]@($known.Keys)
[Array]::Sort($knownKeys, [StringComparer]::Ordinal)
$knownOut = [ordered]@{}
foreach ($k in $knownKeys) { $knownOut[$known[$k].Path] = [object[]]@($known[$k].Shas) }

$utf8 = New-Object Text.UTF8Encoding $false
$historyJson = (ConvertTo-Json -InputObject ([ordered]@{ files = $knownOut }) -Depth 6) -replace "`r`n", "`n"
$manifest = [ordered]@{
    schema   = $script:ManifestSchema
    name     = 'gta-coop-launcher'
    version  = $Version
    requires = $requires
    files    = $files
    retired  = $retired
    known    = $knownOut
}
$json = (ConvertTo-Json -InputObject $manifest -Depth 6) -replace "`r`n", "`n"

# Безопасная замена: сначала оба временных файла целиком, затем подмена
# с сохранением прежних версий (*.prev). Если вторая подмена сорвётся,
# history.json возвращается к прежнему виду: оба файла остаются согласованы.
$pairs = @(
    @{ Dest = $historyFile; Tmp = "$historyFile.tmp"; Prev = "$historyFile.prev"; Text = $historyJson + "`n" },
    @{ Dest = $out;         Tmp = "$out.tmp";         Prev = "$out.prev";         Text = $json + "`n" }
)
foreach ($x in $pairs) {
    foreach ($p in @($x.Tmp, $x.Prev)) {
        if (Test-ReparsePoint $p) { throw "'$p' является ссылкой (symlink/junction). Сборка остановлена." }
        if (Test-PathEntry $p) { throw "Остался временный файл '$p' от прерванной сборки. Проверьте его и удалите вручную." }
    }
}
$done = New-Object System.Collections.ArrayList
try {
    foreach ($x in $pairs) { [IO.File]::WriteAllText($x.Tmp, $x.Text, $utf8) }
    foreach ($x in $pairs) {
        if (Test-PathEntry $x.Dest) {
            [IO.File]::Replace($x.Tmp, $x.Dest, $x.Prev)
            [void]$done.Add(@{ Dest = $x.Dest; Prev = $x.Prev; Existed = $true })
        } else {
            [IO.File]::Move($x.Tmp, $x.Dest)
            [void]$done.Add(@{ Dest = $x.Dest; Prev = $null; Existed = $false })
        }
    }
} catch {
    $failure = $_.Exception.Message
    for ($i = $done.Count - 1; $i -ge 0; $i--) {
        $d = $done[$i]
        try {
            if ($d.Existed) { [IO.File]::Replace($d.Prev, $d.Dest, [NullString]::Value) }
            else { [IO.File]::Delete($d.Dest) }
        } catch { Write-Host "Не удалось восстановить '$($d.Dest)': $($_.Exception.Message). Прежняя версия: '$($d.Prev)'." -ForegroundColor Red }
    }
    foreach ($x in $pairs) { if (Test-PathEntry $x.Tmp) { try { [IO.File]::Delete($x.Tmp) } catch { } } }
    throw "Манифест не записан ($failure). history.json и managed.json оставлены в прежнем виде."
}
foreach ($d in $done) { if ($d.Prev -and (Test-PathEntry $d.Prev)) { [IO.File]::Delete($d.Prev) } }
Write-Host "managed.json: версия $Version, файлов $($files.Count), устаревших $($retired.Count), путей с известными версиями $($knownOut.Count)." -ForegroundColor Green
