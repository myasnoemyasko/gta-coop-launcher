param([Parameter(Mandatory)][ValidateLength(1,1000)][string]$Notes)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$exe = Join-Path $root 'GTA-Coop-Launcher.exe'
$v = [Reflection.AssemblyName]::GetAssemblyName($exe).Version.ToString()
$sha = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
$description = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Notes))
$body = "$v|$sha|$description"
$p = New-Object Security.Cryptography.CspParameters 24
$p.KeyContainerName = 'GTACoopLauncher.Release.v1'
$p.Flags = [Security.Cryptography.CspProviderFlags]::UseExistingKey
$key = New-Object Security.Cryptography.RSACryptoServiceProvider $p
try {
    $public = [IO.File]::ReadAllText("$root\coop-sync\launcher\ReleaseKey.xml").Trim()
    if ($key.ToXmlString($false) -cne $public) { throw 'Wrong release key' }
    $signature = [Convert]::ToBase64String($key.SignData([Text.Encoding]::UTF8.GetBytes($body),'SHA256'))
    [IO.File]::WriteAllText("$root\launcher-update.txt","$body|$signature",[Text.Encoding]::ASCII)
} finally { $key.Dispose() }
