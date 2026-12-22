param([string]$GameRoot, [string]$WindowLog, [string]$Title, [string]$ArchiveDir, [switch]$SkipHardware)
. (Join-Path $PSScriptRoot 'CoopLauncher.ps1')

function Protect-Report([string]$value) {
    $value = $value.Replace([string][char]0,'')
    if ($GameRoot) { $value = $value -replace [regex]::Escape($GameRoot),'[GTA]' }
    $value = $value -replace '(?i)[a-z]:[\\/](users|documents and settings)[\\/][^\\/\r\n]+','[профиль]'
    $value = $value -replace '(?im)\b(chat|чат|password|passwd|пароль|secret|token|access_token|authorization|api[_-]?key|nickname|nick|username|steamid)\b[^\r\n]*','$1 [скрыто]'
    $value = $value -replace '\b7656\d{13}\b','[SteamID]'
    $value = $value -replace '(?<!\d)(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?(?!\d)','[IP]'
    return ($value -replace '(?i)(?<![\da-f:])(?:[\da-f]{0,4}:){3,7}[\da-f]{0,4}(?![\da-f:])','[IPv6]')
}

function Read-LogTail([string]$path) {
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $stream = [IO.File]::Open($path,'Open','Read',$share)
    try {
        $size = $stream.Length
        $bytes = [byte[]]::new([Math]::Min([long]256KB,$size))
        $stream.Position = $size - $bytes.Length
        $n = 0
        while ($n -lt $bytes.Length) {
            $read = $stream.Read($bytes,$n,$bytes.Length-$n)
            if (!$read) { break }
            $n += $read
        }
    } finally { $stream.Dispose() }
    $start = 0
    if ($size -gt $bytes.Length) {
        # Не экспортируем обрывок строки без заголовка (в нём возможен пароль).
        $lf = [Array]::IndexOf($bytes,[byte]10)
        if ($lf -lt 0) { return '[Длинная строка пропущена]' }
        $start = $lf+1
    }
    try { $body = [Text.UTF8Encoding]::new($false,$true).GetString($bytes,$start,$n-$start) }
    catch { $body = [Text.Encoding]::GetEncoding(1251).GetString($bytes,$start,$n-$start) }
    if ($start) { $body = "[Показан конец файла]"+[Environment]::NewLine+$body }
    Protect-Report $body
}

$names = @(
    'CoopLauncher/launcher.log','coop/coop.log','coop/coop.old.log','coop/crash.log',
    'coop/server-data/server.log','coop/server-data/server.old.log',
    'moonloader/moonloader.log','modloader/modloader.log','modloader/Lifelike/Lifelike.log',
    'cleo.log','CoopChaos/status.log','CoopRadius/status.log','CoopSave/status.log','CoopSave/load-times.log'
)
$summary = [Text.StringBuilder]::new()
$details = [Text.StringBuilder]::new()
[void]$summary.AppendLine("$Title | $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')")
function Get-SystemInfo($class,$fields) {
    if ($SkipHardware) { return }
    try { Get-CimInstance -ClassName $class -Property $fields -OperationTimeoutSec 3 -ErrorAction Stop }
    catch { [void]$summary.AppendLine("$class — сведения недоступны") }
}
foreach ($os in (Get-SystemInfo Win32_OperatingSystem @('Caption','BuildNumber','OSArchitecture','TotalVisibleMemorySize','FreePhysicalMemory'))) {
    [void]$summary.AppendLine("$($os.Caption) $($os.OSArchitecture), сборка $($os.BuildNumber)")
    [void]$summary.AppendLine(('ОЗУ доступно системе: {0:N1} ГиБ, свободно при сборе: {1:N1} ГиБ' -f ($os.TotalVisibleMemorySize/1MB),($os.FreePhysicalMemory/1MB)))
}
foreach ($cpu in (Get-SystemInfo Win32_Processor @('Name','NumberOfCores','NumberOfLogicalProcessors'))) {
    [void]$summary.AppendLine("CPU: $($cpu.Name.Trim()), ядер $($cpu.NumberOfCores), потоков $($cpu.NumberOfLogicalProcessors)")
}
foreach ($gpu in (Get-SystemInfo Win32_VideoController @('Name','DriverVersion'))) {
    [void]$summary.AppendLine("GPU: $($gpu.Name), драйвер $($gpu.DriverVersion)")
}
[void]$summary.AppendLine('Проверьте личные данные перед отправкой. Файлы могут относиться к разным сеансам.')
[void]$summary.AppendLine('Последние совпадения по ошибкам, предупреждениям и сети (до 5 на источник)')
$signals = [regex]'(?im)^.*?(?:\b(?:err|wrn|error|warn|warning|fatal|exception|crash|failed|disconnect\w*|timeout|ping)\b|ошиб|сбой|разрыв|пинг|потер|не удалось).*?$'
$logs = [ordered]@{'Окно лаунчера' = (Protect-Report $WindowLog)}
$valid = $GameRoot -and [IO.Directory]::Exists($GameRoot) -and !(Test-ReparsePoint $GameRoot)
if (!$valid) { [void]$summary.AppendLine('Папка игры недоступна. Собран только журнал окна.') }
foreach ($name in $names) {
    if (!$valid) { break }
    try {
        $file = Resolve-ManagedPath $GameRoot $name
        if (![IO.File]::Exists($file)) { continue }
        $stamp = [IO.File]::GetLastWriteTime($file).ToString('yyyy-MM-dd HH:mm:ss zzz')
        $logs["$name | $stamp"] = Read-LogTail $file
    } catch { [void]$summary.AppendLine("$name — не удалось прочитать") }
}
foreach ($key in $logs.Keys) {
    $hits = $signals.Matches($logs[$key])
    for ($i = [Math]::Max(0,$hits.Count-5); $i -lt $hits.Count; $i++) {
        $line = $hits[$i].Value.Trim()
        [void]$summary.AppendLine("[$key] "+$line.Substring(0,[Math]::Min(300,$line.Length)))
    }
    [void]$details.AppendLine().AppendLine("=== $key ===").AppendLine($logs[$key])
}
$count = $logs.Count-1
$report = $summary.AppendLine("Прочитано файлов: $count").Append($details.ToString()).ToString()
$zip = ''
if ($ArchiveDir) {
    Add-Type -AssemblyName System.IO.Compression
    [void][IO.Directory]::CreateDirectory($ArchiveDir)
    $zip = Join-Path $ArchiveDir ("GTA-$(Get-Date -Format yyyyMMdd-HHmmss)-$([guid]::NewGuid().ToString('N').Substring(0,6)).zip")
    $output = [IO.File]::Open($zip,'CreateNew','Write','None')
    try {
        $archive = [IO.Compression.ZipArchive]::new($output,'Create')
        try {
            $writer = [IO.StreamWriter]::new($archive.CreateEntry('diagnostics.txt').Open(),[Text.Encoding]::UTF8)
            try { $writer.Write($report) } finally { $writer.Dispose() }
        } finally { $archive.Dispose() }
    } finally { $output.Dispose() }
}
[pscustomobject]@{ Text=$report; CountFiles=$count; Zip=$zip }
