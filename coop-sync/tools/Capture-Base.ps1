# Capture only the shared plugin set. Never enumerate the entire game directory.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$GameDir)
$ErrorActionPreference = 'Stop'
$gamePath = (Resolve-Path -LiteralPath $GameDir).Path
$kit = Split-Path $PSScriptRoot -Parent
. (Join-Path $kit 'launcher\CoopLauncher.ps1')
$dest = Join-Path $kit 'base'
if (Test-PathEntry $dest) { throw 'base/ already exists. Move it aside before rebuilding.' }
if (!(Test-Path -LiteralPath "$gamePath\gta-sa.exe" -PathType Leaf)) { throw 'Expected gta-sa.exe' }
$paths = New-Object 'System.Collections.Generic.List[string]'
function Collect-Files([string]$relative) {
    $dir = Join-Path $gamePath $relative
    if (Test-ReparsePoint $dir) { throw "Link: $relative" }
    foreach ($item in (Get-ChildItem -LiteralPath $dir -Force)) {
        if (Test-ReparsePoint $item.FullName) { throw "Link: $($item.Name)" }
        $key = "$relative/$($item.Name)"
        if ($item.PSIsContainer) {
            if (!$item.Name.StartsWith('.')) { Collect-Files $key }
        } elseif ($item.Extension -in '.cs','.asi','.dll','.fme','.dff','.txd','.ide','.ipl','.col','.sami','.txt') {
            $paths.Add($key)
        }
    }
}
foreach ($name in @('camerapointfix.asi','CLEO.asi','III.VC.SA.LimitAdjuster.asi','modloader.asi','skygfx.asi',
    'cleo/FileSystemOperations.cleo','cleo/IniFiles.cleo','cleo/IntOperations.cleo')) {
    $paths.Add($name)
}
Collect-Files 'modloader'
$paths.Sort([StringComparer]::Ordinal)
$null = New-Item -ItemType Directory -Path $dest
$items = foreach ($key in $paths) {
    $sourcePath = Resolve-ManagedPath $gamePath $key
    if (Get-ProtectionReason $key) { throw "Protected: $key" }
    $target = Resolve-ManagedPath $dest $key
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
    [IO.File]::Copy($sourcePath,$target)
    [ordered]@{path=$key; size=([IO.FileInfo]$target).Length; sha256=Get-Sha256 $target}
}
Write-Utf8File "$kit\manifest\base.json" (ConvertTo-Json -InputObject @($items) -Depth 4)
Write-Host "Base files: $($items.Count)"
