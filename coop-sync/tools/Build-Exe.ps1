$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$src = Join-Path $root 'launcher'
$out = Join-Path (Split-Path $root -Parent) 'GTA-Coop-Launcher.exe'
$csc = Join-Path $env:windir 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
& $csc /nologo /target:winexe /platform:anycpu /optimize+ "/out:$out" "/resource:$src\LauncherUI.ps1,LauncherUI.ps1" "/resource:$src\CoopLauncher.ps1,CoopLauncher.ps1" "/resource:$src\Diagnostics.ps1,Diagnostics.ps1" "/resource:$src\ReleaseKey.xml,ReleaseKey.xml" "$src\Launcher.cs" "$src\Updates.cs"
if ($LASTEXITCODE) { throw 'Build failed' }
Get-FileHash -LiteralPath $out
