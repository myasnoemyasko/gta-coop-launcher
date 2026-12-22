$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$scriptFile = Join-Path $PSScriptRoot '..\launcher\Diagnostics.ps1'
$out = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ('..\..\tools\out\diagnostic test '+[guid]::NewGuid())))
$game = "$out\game"
[void][IO.Directory]::CreateDirectory("$game\coop")
[void][IO.Directory]::CreateDirectory("$out\outside")
[IO.File]::WriteAllText("$out\outside\status.log",'outside-secret')
[void](New-Item -ItemType Junction -Path "$game\CoopSave" -Target "$out\outside")
[IO.File]::WriteAllText("$game\coop\coop.log","WRN пинг 85 мс 192.168.10.5:7777`r`n[chat] hidden-chat",[Text.Encoding]::GetEncoding(1251))
[IO.File]::WriteAllText("$game\coop\crash.log","hidden-start"+('x'*300KB)+[Environment]::NewLine+'fatal test')
[IO.File]::WriteAllText("$game\other.log",'hidden-unlisted')
[IO.File]::WriteAllText("$game\cleo.log",'hidden-busy')
$before = (Get-FileHash "$game\coop\coop.log").Hash
$busy = [IO.File]::Open("$game\cleo.log",'Open','Write','None')
$active = [IO.File]::Open("$game\coop\coop.log",'Open','Write','ReadWrite')
try {
    $data = & $scriptFile -Title 'test' -GameRoot $game -WindowLog "C:\Users\hidden-user\foo token=hidden-token" -ArchiveDir $out -SkipHardware
} finally { $active.Dispose(); $busy.Dispose() }
if ($before -ne (Get-FileHash "$game\coop\coop.log").Hash) { throw 'Log changed' }
if ($data.CountFiles -ne 2 -or $data.Text -match 'hidden|outside-secret|192\.168') { throw 'Unexpected content' }
foreach ($expected in 'пинг 85','fatal test','cleo.log — не удалось','CoopSave/status.log — не удалось','Показан конец файла') {
    if (!$data.Text.Contains($expected)) { throw $expected }
}
$zip = [IO.Compression.ZipFile]::OpenRead($data.Zip)
try {
    if ($zip.Entries.Count -ne 1) { throw 'Unexpected archive contents' }
    $reader = [IO.StreamReader]::new($zip.GetEntry('diagnostics.txt').Open())
    try { if ($reader.ReadToEnd() -cne $data.Text) { throw 'ZIP mismatch' } }
    finally { $reader.Dispose() }
} finally { $zip.Dispose() }
$empty = & $scriptFile -WindowLog 'only UI' -SkipHardware
if ($empty.CountFiles -or !$empty.Text.Contains('only UI')) { throw 'Empty game folder' }
'PASS diagnostics / sharing / junction / encoding / redaction / size / ZIP / empty path'
