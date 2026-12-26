$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$src=Join-Path $root 'coop-sync\launcher'
$cache=Join-Path $env:LOCALAPPDATA 'GTACoopLauncher\SDK\1.0.2903.40'
[void][IO.Directory]::CreateDirectory($cache)
$zip=Join-Path $cache 'wv.zip'
if(!(Test-Path $zip)){
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.2903.40/microsoft.web.webview2.1.0.2903.40.nupkg' -OutFile $zip
}
if((Get-FileHash $zip).Hash -ne 'EF128016DD1E51C59178C827ED5B8AA3322C57AFA8675D930F8109505542AD74'){throw 'WebView2 package checksum mismatch'}
$tmp=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
Expand-Archive $zip $tmp
Push-Location $tmp
try {
    $csc="$env:windir\Microsoft.NET\Framework\v4.0.30319\csc.exe"
    $refs=@('Microsoft.Web.WebView2.Core.dll','Microsoft.Web.WebView2.WinForms.dll')
    foreach($name in $refs){Copy-Item "lib\net462\$name" .}
    Copy-Item 'runtimes\win-x64\native\WebView2Loader.dll' .
    & $csc /nologo /target:library /r:Microsoft.Web.WebView2.Core.dll /r:Microsoft.Web.WebView2.WinForms.dll /out:HeroVideo.dll "$src\HeroVideo.cs"
    if($LASTEXITCODE){throw 'WebView2 build failed'}
    $files=@('LauncherUI.ps1','CoopLauncher.ps1','Diagnostics.ps1','ReleaseKey.xml','index.html','scare.png','scare.mp3')
    foreach($name in $files){Copy-Item "$src\$name" .}
    $files+=@('WebView2Loader.dll','HeroVideo.dll','LICENSE.txt','NOTICE.txt')+$refs
    $res=$files|ForEach-Object {"/resource:$_,$_"}
    & $csc /nologo /target:winexe /platform:x64 /optimize+ "/out:$root\GTA-Coop-Launcher.exe" $res "$src\Launcher.cs" "$src\Updates.cs"
    if($LASTEXITCODE){throw 'Launcher build failed'}
    Get-FileHash "$root\GTA-Coop-Launcher.exe"
} finally {
    Pop-Location
    if((Resolve-Path -LiteralPath $tmp).Path -eq $tmp -and (Split-Path $tmp -Parent) -eq $env:TEMP.TrimEnd('\')){
        Remove-Item -LiteralPath $tmp -Recurse -Force
    }
}
