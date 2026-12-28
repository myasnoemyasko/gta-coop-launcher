param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference='Stop'
$path=(Resolve-Path -LiteralPath $Exe).Path
$v=[version][Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileVersion
if($v.Revision -ne 0 -or (Get-Item -LiteralPath $path).Length -gt 16MB){throw 'Unsupported version or size'}
$body=$v.ToString(3)+'|'+(Get-FileHash -LiteralPath $path).Hash
$key=[Security.Cryptography.RSACng]::new([Security.Cryptography.CngKey]::Open('GTACoopLauncher.Wpf.v1'))
try {
    if($key.ToXmlString($false) -cne [IO.File]::ReadAllText("$PSScriptRoot/../wpf/WpfPublic.xml").Trim()){throw 'Wrong key'}
    $sig=$key.SignData([Text.Encoding]::ASCII.GetBytes($body),[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
    [IO.File]::WriteAllText("$PSScriptRoot/../../wpf-update.txt",$body+'|'+[Convert]::ToBase64String($sig),[Text.Encoding]::ASCII)
} finally {$key.Dispose()}