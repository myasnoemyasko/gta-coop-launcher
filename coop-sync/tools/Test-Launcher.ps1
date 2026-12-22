<#
.SYNOPSIS
  Офлайн-проверка CoopLauncher.ps1 на фиктивной папке игры.
  Сеть, настоящая игра и папка игры пользователя не используются:
  всё создаётся в tools\out\launcher-test\<время>-<GUID>\ в корне проекта.
  Обход дерева не заходит в ссылки (symlink/junction), удаление убирает ссылку,
  а не содержимое её назначения.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File coop-sync\tools\Test-Launcher.ps1
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$kit      = Split-Path $PSScriptRoot -Parent
$project  = Split-Path $kit -Parent
$launcher = Join-Path $kit 'launcher\CoopLauncher.ps1'
$builder  = Join-Path $kit 'tools\Build-Manifest.ps1'
$base     = Join-Path $project ("tools\out\launcher-test\" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $base) { throw "Папка теста уже существует: $base" }
$src      = Join-Path $base 'source'        # имитация корня репозитория
$srcKit   = Join-Path $src 'coop-sync'
$game     = Join-Path $base 'game'
$script:failed = 0

# Test-ReparsePoint из лаунчера: проект лежит в OneDrive, где атрибут ReparsePoint есть
# у всех файлов (облачный тег). Ссылкой считаются только symlink/junction.
. $launcher
$ErrorActionPreference = 'Stop'

function Put([string]$Path, [string]$Text) {
    New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent) | Out-Null
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding $false))
}
function Check([bool]$Ok, [string]$Name) {
    if ($Ok) { Write-Host "  OK   $Name" -ForegroundColor Green }
    else { Write-Host "  FAIL $Name" -ForegroundColor Red; $script:failed++ }
}
function Text([string]$Path) { if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } else { $null } }
$script:LastOutput = ''
function Run-Launcher([string[]]$Extra) {
    # Вывод сохраняется для проверки причины отказа. Метки вида 'Save-State:' — ASCII,
    # поэтому проверка не зависит от кодировки консоли.
    # В PowerShell 5.1 stderr дочернего процесса при 2>&1 и Stop стал бы исключением теста.
    $ErrorActionPreference = 'Continue'
    $out =& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcher -GameDir $game -Source $src -Yes -NoPause @Extra 2>&1
    $code = $LASTEXITCODE
    $script:LastOutput = (@($out) | ForEach-Object { "$_" }) -join "`n"
    $script:LastOutput | Out-Host
    return $code
}
# Запуск без -Yes: лаунчер строит план и ждёт подтверждения из stdin. Как только
# в выводе появилась строка плана $WaitFor (план построен, хэши посчитаны),
# выполняется $Mutate — изменение файлов «во время ожидания подтверждения», —
# затем отправляется ответ 'y'. Так проверяется повторная проверка перед применением.
function Run-LauncherInteractive([string]$WaitFor, [scriptblock]$Mutate) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -GameDir "{1}" -Source "{2}" -NoPause' -f $launcher, $game, $src)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding $false
    $proc = [Diagnostics.Process]::Start($psi)
    $lines = New-Object Collections.ArrayList
    $script:MutateDone = $false
    try {
        while ($null -ne ($line = $proc.StandardOutput.ReadLine())) {
            [void]$lines.Add($line)
            if ($line -match $WaitFor) { & $Mutate; $script:MutateDone = $true; break }
        }
        try { $proc.StandardInput.WriteLine('y'); $proc.StandardInput.Close() } catch { }
        $rest = $proc.StandardOutput.ReadToEnd()
        if (-not $proc.WaitForExit(120000)) { $proc.Kill(); throw 'Лаунчер не завершился за 120 с.' }
    } finally { if (-not $proc.HasExited) { $proc.Kill() } }
    $script:LastOutput = ((@($lines) + @($rest)) -join "`n")
    $script:LastOutput | Out-Host
    return $proc.ExitCode
}
function Build([string]$Version) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $builder -KitRoot $srcKit -Version $Version | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Build-Manifest завершился с ошибкой' }
}
function Build-Code([string]$Version) {
    $ErrorActionPreference = 'Continue'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $builder -KitRoot $srcKit -Version $Version 2>&1 | Out-Host
    return $LASTEXITCODE
}
# Get-Sha256 из лаунчера: Get-FileHash доступен не во всех окружениях PowerShell 5.1.
function Sha([string]$Path) { Get-Sha256 $Path }
# SHA-256 текста в той же кодировке, в какой его пишет Put (UTF-8 без BOM).
function ShaText([string]$Text) {
    $s = [Security.Cryptography.SHA256]::Create()
    try { return (-join ($s.ComputeHash((New-Object Text.UTF8Encoding $false).GetBytes($Text)) | ForEach-Object { $_.ToString('x2') })) }
    finally { $s.Dispose() }
}

# Обход дерева без захода в ссылки: ссылка попадает в список как 'L', её назначение не читается.
function Walk([string]$Dir, [string]$Skip) {
    $list = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return ,$list }
    foreach ($e in [IO.Directory]::GetFileSystemEntries($Dir)) {
        if ($Skip -and $e -eq $Skip) { continue }
        $a = [IO.File]::GetAttributes($e)
        if (Test-ReparsePoint $e) { [void]$list.Add(@{ Kind = 'L'; Path = $e }) }
        elseif ($a -band [IO.FileAttributes]::Directory) {
            [void]$list.Add(@{ Kind = 'D'; Path = $e })
            foreach ($x in (Walk $e $Skip)) { [void]$list.Add($x) }
        } else { [void]$list.Add(@{ Kind = 'F'; Path = $e }) }
    }
    return ,$list
}
# Удаление дерева: ссылка удаляется как ссылка, без рекурсии в её назначение.
function Remove-Tree([string]$Path) {
    try { $a = [IO.File]::GetAttributes($Path) } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return }
    if ($a -band [IO.FileAttributes]::Directory) {
        if (-not (Test-ReparsePoint $Path)) {
            foreach ($c in [IO.Directory]::GetFileSystemEntries($Path)) { Remove-Tree $c }
        }
        [IO.Directory]::Delete($Path, $false)
    } else {
        [IO.File]::SetAttributes($Path, [IO.FileAttributes]::Normal)
        [IO.File]::Delete($Path)
    }
}
# Снимок: путь (с учётом регистра) -> SHA-256 байтов файла. Сравнение побайтовое,
# поэтому изменение регистра в содержимом или порча бинарных данных не пройдут незамеченными.
function Snapshot {
    $h = New-Object Collections.Hashtable ([StringComparer]::Ordinal)
    foreach ($e in (Walk $game "$game\CoopLauncher")) {
        if ($e.Kind -eq 'F') { $h[$e.Path] = 'F:' + (Get-Sha256 $e.Path) }
        elseif ($e.Kind -eq 'L') { $h[$e.Path] = 'L' }
        else { $h[$e.Path] = 'D' }
    }
    return ,$h
}
function ServiceSnapshot {
    return (@((Walk "$game\CoopLauncher" $null) | ForEach-Object {
        if ($_.Kind -eq 'F') { $i = Get-Item -LiteralPath $_.Path -Force; "F|$($_.Path)|$($i.Length)|$($i.LastWriteTimeUtc.Ticks)" }
        else { "$($_.Kind)|$($_.Path)" }
    }) -join "`n")
}
function Put-State($Files) {
    $obj = [ordered]@{ launcher = 'test'; version = 'test'; ref = 'local'; updated = 'test'; files = @($Files) }
    Put "$game\CoopLauncher\state.json" (ConvertTo-Json -InputObject $obj -Depth 4)
}
function Same($a, $b) {
    if ($a.Count -ne $b.Count) { return $false }
    foreach ($k in $a.Keys) { if (-not $b.ContainsKey($k) -or $a[$k] -cne $b[$k]) { return $false } }
    return $true
}
# Самопроверка Same: снимки должны различать регистр содержимого и бинарные байты.
$selfDir = Join-Path $base 'selfcheck'
$selfFile = Join-Path $selfDir 'x.bin'
Put $selfFile 'Hub'
$s1 = New-Object Collections.Hashtable ([StringComparer]::Ordinal); $s1['x'] = Get-Sha256 $selfFile
Put $selfFile 'hub'
$s2 = New-Object Collections.Hashtable ([StringComparer]::Ordinal); $s2['x'] = Get-Sha256 $selfFile
[IO.File]::WriteAllBytes($selfFile, [byte[]](0, 1, 2, 255))
$s3 = New-Object Collections.Hashtable ([StringComparer]::Ordinal); $s3['x'] = Get-Sha256 $selfFile
[IO.File]::WriteAllBytes($selfFile, [byte[]](0, 1, 2, 254))
$s4 = New-Object Collections.Hashtable ([StringComparer]::Ordinal); $s4['x'] = Get-Sha256 $selfFile
Write-Host '0. Самопроверка сравнения снимков'
Check (-not (Same $s1 $s2)) 'снимки различают регистр содержимого'
Check (-not (Same $s3 $s4)) 'снимки различают бинарные байты'
Check (Same $s1 $s1) 'одинаковые снимки равны'
Remove-Tree $selfDir

# --- источник: копия лаунчера и сборщика + тестовый mod/ ---
New-Item -ItemType Directory -Force -Path "$srcKit\launcher", "$srcKit\tools", "$srcKit\manifest" | Out-Null
Copy-Item $launcher "$srcKit\launcher\"
Copy-Item $builder "$srcKit\tools\"
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v1'
Put "$srcKit\mod\CoopSave\save.lua" 'save v1'
# coopRadius.dll — с известным SHA-256 прежней сборки; CoopRadius.lua — без хэшей;
# radius.lua — с хэшем, но у игрока другое содержимое.
Put "$srcKit\manifest\retired.txt" ("moonloader/lib/coopRadius.dll | " + (ShaText 'old radius') + "`nmoonloader/CoopRadius.lua`nCoopRadius/radius.lua | " + (ShaText 'radius v0') + "`n")
Build '1'
Check (Test-Path -LiteralPath "$srcKit\manifest\history.json") 'сборщик создал history.json'

# --- фиктивная игра ---
Put "$game\gta_sa.exe" 'exe'
Put "$game\models\gta3.img" 'img'
Put "$game\CoopSave\settings.ini" 'user settings'
Put "$game\cleo\cleo_saves\cs0.sav" 'save'
Put "$game\moonloader\lib\coopRadius.dll" 'old radius'
Put "$game\moonloader\CoopRadius.lua" 'unknown radius'
Put "$game\CoopRadius\radius.lua" 'radius edited by player'
Put "$game\moonloader\MyScript.lua" 'user script'
Put "$game\moonloader\CoopHub.lua" 'hub edited by user'

Check ((Run-Launcher @('-BeforePlay')) -eq 3) 'конфликт блокирует запуск до применения'
Check (!(Test-Path "$game\CoopSave\save.lua")) 'до разрешения конфликта план не применён'
Check ((Run-Launcher @('-DryRun','-BeforePlay')) -eq 3) 'параллельная проверка распознаёт конфликт до запуска'
Check (!(Test-Path "$game\CoopSave\save.lua")) 'проверка не установила отсутствующий файл'
Write-Host '1. Первая установка'
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub edited by user') 'файл с неизвестным SHA-256 по пути мода не заменён (конфликт)'
Check ($script:LastOutput -match "Конфликт: 'moonloader/CoopHub\.lua'") 'выведено предупреждение о конфликте'
Check ((Text "$game\CoopSave\save.lua") -eq 'save v1') 'новый файл добавлен'
Check (-not (Test-Path "$game\moonloader\lib\coopRadius.dll")) 'устаревший файл с известным SHA-256 убран'
Check ((Text "$game\moonloader\CoopRadius.lua") -eq 'unknown radius') 'retired без известных хэшей оставлен'
Check ((Text "$game\CoopRadius\radius.lua") -eq 'radius edited by player') 'retired с несовпадающим SHA-256 оставлен'
Check ($script:LastOutput -match 'moonloader/CoopRadius\.lua') 'выведено предупреждение о неподтверждённом файле'
$bak = @((Walk "$game\CoopLauncher\backup" $null) | Where-Object { $_.Kind -eq 'F' } | ForEach-Object { Split-Path $_.Path -Leaf })
Check ($bak -contains 'coopRadius.dll') 'старая версия в backup'
Check (-not ($bak -contains 'CoopHub.lua')) 'конфликтный файл не переносился в backup'
Check ((Text "$game\CoopSave\settings.ini") -eq 'user settings') 'настройки не тронуты'
Check ((Text "$game\cleo\cleo_saves\cs0.sav") -eq 'save') 'сохранение не тронуто'
Check ((Text "$game\moonloader\MyScript.lua") -eq 'user script') 'чужой файл не тронут'
Check (Test-Path "$game\CoopLauncher\state.json") 'state.json создан'
$statePaths = @(((Text "$game\CoopLauncher\state.json") | ConvertFrom-Json).files | ForEach-Object { $_.path })
Check (($statePaths -contains 'CoopSave/save.lua') -and -not ($statePaths -contains 'moonloader/CoopHub.lua')) 'конфликтный файл не записан в state.json как установленный'
Write-Host '1b. Выбор конфликта в тестовой копии без диалога'
$originalLauncher = $launcher
try {
    $launcher = Join-Path $base 'ConflictTest.ps1'
    $codeText = [IO.File]::ReadAllText($originalLauncher)
    $marker = 'function Select-ConflictFiles($Items) {'
    foreach ($answer in @('return', 'return $Items | Where-Object { $_.Path -eq "moonloader/CoopHub.lua" }')) {
        [IO.File]::WriteAllText($launcher,$codeText.Replace($marker,$marker + "`r`n" + $answer + "`r`n"),[Text.UTF8Encoding]::new($true))
        Check ((Run-Launcher @('-ResolveConflicts')) -eq 0) 'обработка конфликтов'
        if ($answer -eq 'return') { Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub edited by user') 'отмена сохраняет файл' }
    }
    Check (!(Test-Path "$game\moonloader\CoopHub.lua")) 'конфликт убран из игры'
    $savedConflict = @(Get-ChildItem "$game\CoopLauncher\backup" -Filter CoopHub.lua -File -Recurse)
    Check ($savedConflict.Count -eq 1 -and (Text $savedConflict[0].FullName) -ceq 'hub edited by user') 'копия совпадает'
} finally { $launcher = $originalLauncher }
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub v1') 'файл мода установлен'

Write-Host '2. Повторный запуск ничего не меняет'
$before = Snapshot
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check (Same $before (Snapshot)) 'файлы игры без изменений'

Write-Host '3. Новая версия: изменение, добавление, исключение файла'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v2'
Remove-Item "$srcKit\mod\CoopSave\save.lua"
Put "$srcKit\mod\moonloader\lib\CoopHub\New.lua" 'new'
Build '2'
Write-Host '3a. -DryRun'
$before = Snapshot
$svcBefore = ServiceSnapshot
Check ((Run-Launcher @('-DryRun')) -eq 0) 'код выхода 0'
Check (Same $before (Snapshot)) 'DryRun ничего не изменил'
Check ($svcBefore -eq (ServiceSnapshot)) 'DryRun не тронул CoopLauncher\ (журнал, блокировку, staging)'
Write-Host '3b. Отмена до загрузки и после записи состояния'
$signalName = 'CoopCancel'+[guid]::NewGuid().ToString('N')
$signal = [Threading.EventWaitHandle]::new($true,'ManualReset',$signalName)
$oldStateHash = Sha "$game\CoopLauncher\state.json"
try {
    Check ((Run-Launcher @('-BeforePlay','-CancelEvent',$signalName)) -eq 2) 'отмена блокирует запуск'
    [void]$signal.Reset()
    $launcher = Join-Path $base 'CancelTest.ps1'
    $marker = 'if (!$ResolveConflicts) { Save-State $statePath $manifest $conflicts }'
    [IO.File]::WriteAllText($launcher,$codeText.Replace($marker,$marker+'; [void]$script:CancelSignal.Set()'),[Text.UTF8Encoding]::new($true))
    Check ((Run-Launcher @('-CancelEvent',$signalName)) -eq 2) 'отмена после применения'
    Check ($signal.WaitOne(0) -and (Same $before (Snapshot))) 'восстановлены заменённые и удалённые файлы, добавленные убраны'
    Check ((Sha "$game\CoopLauncher\state.json") -eq $oldStateHash) 'state.json восстановлен побайтно'
    Check (!(Test-Path "$game\moonloader\lib\CoopHub\New.lua")) 'новый файл не остался'
} finally { $launcher = $originalLauncher; $signal.Dispose() }
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -eq 'hub v2') 'обновлён'
Check ((Text "$game\moonloader\lib\CoopHub\New.lua") -eq 'new') 'добавлен'
Check (-not (Test-Path "$game\CoopSave\save.lua")) 'исключённый из манифеста файл убран'
Check ((Text "$game\CoopSave\settings.ini") -eq 'user settings') 'настройки в той же папке сохранены'

Write-Host '4. Подмена файла после сборки манифеста'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v3'
Build '3'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'tampered'
$before = Snapshot
Check ((Run-Launcher) -ne 0) 'обновление отклонено'
Check (Same $before (Snapshot)) 'ничего не изменено'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v3'

$manifestPath = "$srcKit\manifest\managed.json"
$good = [IO.File]::ReadAllText($manifestPath)
$hash = (Get-Content $manifestPath -Raw | ConvertFrom-Json).files[0].sha256
foreach ($bad in @('../evil.txt', 'CoopSave/settings.ini', 'gta_sa.exe', 'models/gta3.img', 'C:/evil.txt', 'cleo/cleo_saves/cs0.sav')) {
    Write-Host "5. Манифест с путём '$bad'"
    $m = $good | ConvertFrom-Json
    $m.files = @([pscustomobject]@{ path = $bad; size = 4; sha256 = $hash })
    Put $manifestPath (ConvertTo-Json -InputObject $m -Depth 6)
    $before = Snapshot
    Check ((Run-Launcher) -ne 0) 'манифест отклонён'
    Check (Same $before (Snapshot)) 'ничего не изменено'
    Check (-not (Test-Path (Join-Path $base 'evil.txt'))) 'вне папки игры ничего не создано'
}

# Некорректная структура манифеста. Без проверки пустой files превратил бы все
# прежние версии (known) в кандидатов на удаление — массовое удаление.
$structCases = @(
    @{ Name = 'files = null';        Edit = { param($m) $m.files = $null } },
    @{ Name = 'files = []';          Edit = { param($m) $m.files = @() } },
    @{ Name = 'files = {}';          Edit = { param($m) $m.files = [pscustomobject]@{} } },
    @{ Name = 'files = строка';      Edit = { param($m) $m.files = 'moonloader/CoopHub.lua' } },
    @{ Name = 'нет files';           Edit = { param($m) $m.PSObject.Properties.Remove('files') } },
    @{ Name = 'files без size';      Edit = { param($m) $m.files[0].PSObject.Properties.Remove('size') } },
    @{ Name = 'retired = строка';    Edit = { param($m) $m.retired = 'moonloader/CoopHub.lua' } },
    @{ Name = 'known = список';      Edit = { param($m) $m.known = @('moonloader/CoopHub.lua') } },
    @{ Name = 'known = null';        Edit = { param($m) $m.known = $null };    Expect = 'known = null' },
    @{ Name = 'retired = null';      Edit = { param($m) $m.retired = $null };  Expect = 'retired = null' },
    @{ Name = 'requires = null';     Edit = { param($m) $m.requires = $null }; Expect = 'requires = null' }
)
foreach ($c in $structCases) {
    Write-Host "5b. Манифест: $($c.Name)"
    $m = $good | ConvertFrom-Json
    & $c.Edit $m
    $j = ConvertTo-Json -InputObject $m -Depth 6
    if ($c.ContainsKey('Expect')) { Check ($j -match ('"' + $c.Expect.Split(' ')[0] + '":\s+null')) 'в манифесте явно записан null' }
    Put $manifestPath $j
    $before = Snapshot
    Check ((Run-Launcher) -ne 0) 'манифест отклонён'
    if ($c.ContainsKey('Expect')) { Check ($script:LastOutput -match [regex]::Escape($c.Expect)) "причина отказа — $($c.Expect)" }
    Check (Same $before (Snapshot)) 'ничего не изменено'
}
Write-Host '5b. Манифест без необязательных known, retired, requires принимается'
$m = $good | ConvertFrom-Json
foreach ($opt in @('known', 'retired', 'requires')) { $m.PSObject.Properties.Remove($opt) }
Put $manifestPath (ConvertTo-Json -InputObject $m -Depth 6)
$before = Snapshot
Check ((Run-Launcher) -eq 0) 'код выхода 0'
# Без known прежняя версия CoopHub.lua (v2) не подтверждена — это конфликт, файл не заменяется.
Check ($script:LastOutput -match "Конфликт: 'moonloader/CoopHub\.lua'") 'без known прежняя версия — конфликт'
Check (Same $before (Snapshot)) 'файлы игры не изменены'
foreach ($t in @('', 'null', '[]', 'not json {')) {
    Write-Host "5c. Манифест-текст '$t'"
    Put $manifestPath $t
    $before = Snapshot
    Check ((Run-Launcher) -ne 0) 'манифест отклонён'
    Check (Same $before (Snapshot)) 'ничего не изменено'
}

Write-Host '6. Защищённый путь в retired не удаляется'
$m = $good | ConvertFrom-Json
$m.retired = @('CoopSave/settings.ini', 'cleo/cleo_saves/cs0.sav', '../outside.txt')
Put $manifestPath (ConvertTo-Json -InputObject $m -Depth 6)
Put (Join-Path $base 'outside.txt') 'outside'
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ((Text "$game\CoopSave\settings.ini") -eq 'user settings') 'settings.ini на месте'
Check ((Text "$game\cleo\cleo_saves\cs0.sav") -eq 'save') 'сейв на месте'
Check ((Text (Join-Path $base 'outside.txt')) -eq 'outside') 'файл вне игры на месте'

Write-Host '7. Служебная папка staging подменена junction наружу'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v4'
Build '4'
$outsideDir = Join-Path $base 'outside-dir'
New-Item -ItemType Directory -Force -Path $outsideDir | Out-Null
Remove-Tree "$game\CoopLauncher\staging"
New-Item -ItemType Junction -Path "$game\CoopLauncher\staging" -Target $outsideDir | Out-Null
$before = Snapshot
Check ((Run-Launcher) -ne 0) 'обновление отклонено'
Check (Same $before (Snapshot)) 'ничего не изменено'
Check ([IO.Directory]::GetFileSystemEntries($outsideDir).Count -eq 0) 'вне папки игры ничего не создано'
Remove-Tree "$game\CoopLauncher\staging"
Check (Test-Path -LiteralPath $outsideDir) 'удалена ссылка, а не папка назначения'

Write-Host '8. Ошибка записи state.json откатывает установку'
$stateFile = "$game\CoopLauncher\state.json"
$stateText = Text $stateFile
[IO.File]::SetAttributes($stateFile, [IO.FileAttributes]::ReadOnly)
$before = Snapshot
Check ((Run-Launcher) -ne 0) 'обновление отклонено'
Check ($script:LastOutput -match 'Save-State: ') 'причина отказа — запись state.json (Save-State)'
Check (Same $before (Snapshot)) 'файлы игры возвращены'
Check ((Text $stateFile) -eq $stateText) 'state.json прежний'
Check (-not (Test-Path -LiteralPath "$stateFile.tmp")) 'временный state.json.tmp убран'
[IO.File]::SetAttributes($stateFile, [IO.FileAttributes]::Normal)
Check ((Run-Launcher) -eq 0) 'после снятия защиты код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -eq 'hub v4') 'обновлён'

Write-Host '9. Подменённый и повреждённый state.json'
# Посторонний Lua-файл игрока и чужое содержимое под путём прежней версии мода.
Put "$game\moonloader\Orphan.lua" 'orphan'
Put "$game\CoopSave\save.lua" 'foreign save'
$orphan  = [ordered]@{ path = 'moonloader/Orphan.lua'; sha256 = (Sha "$game\moonloader\Orphan.lua") }
$foreign = [ordered]@{ path = 'CoopSave/save.lua'; sha256 = (Sha "$game\CoopSave\save.lua") }
$hubNow  = [ordered]@{ path = 'moonloader/CoopHub.lua'; sha256 = (Sha "$game\moonloader\CoopHub.lua") }
Write-Host '9a. Не JSON'
Put $stateFile 'not json {'
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ((Text "$game\moonloader\Orphan.lua") -eq 'orphan') 'посторонний файл не тронут'
Check ((Text "$game\CoopSave\save.lua") -eq 'foreign save') 'чужое содержимое под путём мода не тронуто'
Check ($null -ne ((Text $stateFile) | ConvertFrom-Json).files) 'state.json записан заново'
# Expect — фрагмент диагностики Read-State: сценарий проходит, только если state.json
# отклонён именно по заявленной причине, а не просто «ничего не случилось».
$cases = @(
    @{ Name = 'подменённая история: посторонний Lua-файл с настоящим SHA-256'; Files = @($orphan); Expect = "путь 'moonloader/Orphan.lua' не входит в перечень файлов мода" },
    @{ Name = 'подменённая история: путь мода, SHA-256 чужого содержимого'; Files = @($foreign); Expect = "SHA-256 'CoopSave/save.lua' не совпадает ни с одной опубликованной версией" },
    @{ Name = 'защищённый путь рядом с корректной записью'; Files = @($hubNow, [ordered]@{ path = 'CoopSave/settings.ini'; sha256 = (Sha "$game\CoopSave\settings.ini") }); Expect = "путь 'CoopSave/settings.ini' защищён" },
    @{ Name = 'путь за пределы игры'; Files = @($hubNow, [ordered]@{ path = '../outside.txt'; sha256 = $orphan.sha256 }); Expect = "путь '../outside.txt' недопустим" },
    @{ Name = 'неверный sha256'; Files = @($hubNow, [ordered]@{ path = 'moonloader/Other.lua'; sha256 = 'xyz' }); Expect = "у 'moonloader/Other.lua' неверный sha256" },
    @{ Name = 'дубликат без учёта регистра'; Files = @($hubNow, [ordered]@{ path = 'MOONLOADER/coophub.lua'; sha256 = $hubNow.sha256 }); Expect = "путь 'MOONLOADER/coophub.lua' указан дважды" },
    @{ Name = 'запись без sha256'; Files = @($hubNow, [ordered]@{ path = 'moonloader/Other.lua' }); Expect = 'запись без path или sha256' }
)
foreach ($c in $cases) {
    Write-Host "9b. $($c.Name)"
    Put-State $c.Files
    $before = Snapshot
    Check ((Run-Launcher) -eq 0) 'код выхода 0'
    Check ($script:LastOutput -match 'state\.json некорректен и не используется') 'выведена диагностика отклонения state.json'
    Check ($script:LastOutput -match [regex]::Escape($c.Expect)) "причина: $($c.Expect)"
    Check (Same $before (Snapshot)) 'state.json отклонён, файлы игры не тронуты'
}
Write-Host '9c. Опубликованная версия файла убирается, посторонний файл — нет'
Put "$game\CoopSave\save.lua" 'save v1'
Put-State @([ordered]@{ path = 'CoopSave/save.lua'; sha256 = (ShaText 'save v1') })
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check (-not (Test-Path "$game\CoopSave\save.lua")) 'файл опубликованной версии убран'
Check ((Text "$game\moonloader\Orphan.lua") -eq 'orphan') 'посторонний Lua-файл на месте'
Remove-Item -LiteralPath "$game\moonloader\Orphan.lua"

Write-Host '10. Изменённый игроком файл из истории не убирается'
Put "$srcKit\mod\moonloader\lib\CoopHub\Temp.lua" 'temp'
Build '5'
Check ((Run-Launcher) -eq 0) 'установка: код выхода 0'
Put "$game\moonloader\lib\CoopHub\Temp.lua" 'temp edited by player'
Remove-Item -LiteralPath "$srcKit\mod\moonloader\lib\CoopHub\Temp.lua"
Put "$srcKit\manifest\retired.txt" "moonloader/lib/coopRadius.dll`nmoonloader/lib/CoopHub/Temp.lua`n"
Build '6'
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ((Text "$game\moonloader\lib\CoopHub\Temp.lua") -eq 'temp edited by player') 'изменённый файл оставлен (хотя есть в retired)'
Check ((Run-Launcher) -eq 0) 'повторный запуск: код выхода 0'
Check ((Text "$game\moonloader\lib\CoopHub\Temp.lua") -eq 'temp edited by player') 'и при повторном запуске оставлен'
Put "$srcKit\manifest\retired.txt" "moonloader/lib/coopRadius.dll`n"
Build '7'
Write-Host '10b. Без state.json файл прежней версии убирается по известному SHA-256'
Put "$srcKit\mod\moonloader\lib\CoopHub\Temp2.lua" 'temp2'
Build '7a'
Check ((Run-Launcher) -eq 0) 'установка: код выхода 0'
Remove-Item -LiteralPath $stateFile
Remove-Item -LiteralPath "$srcKit\mod\moonloader\lib\CoopHub\Temp2.lua"
Build '7b'
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check (-not (Test-Path "$game\moonloader\lib\CoopHub\Temp2.lua")) 'файл опубликованной версии убран'
Check ((Text "$game\moonloader\lib\CoopHub\Temp.lua") -eq 'temp edited by player') 'изменённый игроком файл всё ещё на месте'

Write-Host '11. CoopChaos.rotation защищён'
Put "$game\moonloader\CoopChaos.rotation" '1,2|3'
Put "$srcKit\mod\moonloader\CoopChaos.rotation" '9|9'
Check ((Build-Code '8') -ne 0) 'сборщик отклоняет CoopChaos.rotation в mod/'
Remove-Item -LiteralPath "$srcKit\mod\moonloader\CoopChaos.rotation"
Put "$srcKit\manifest\retired.txt" "moonloader/lib/coopRadius.dll`nmoonloader/CoopChaos.rotation`n"
Check ((Build-Code '8') -ne 0) 'сборщик отклоняет CoopChaos.rotation в retired.txt'
Put "$srcKit\manifest\retired.txt" "moonloader/lib/coopRadius.dll`n"
$historyPath = "$srcKit\manifest\history.json"
$historyGood = [IO.File]::ReadAllText($historyPath)
$hist = $historyGood | ConvertFrom-Json
$hist.files | Add-Member -NotePropertyName 'moonloader/CoopChaos.rotation' -NotePropertyValue @((Sha "$game\moonloader\CoopChaos.rotation"))
Put $historyPath (ConvertTo-Json -InputObject $hist -Depth 6)
Check ((Build-Code '8') -ne 0) 'сборщик отклоняет CoopChaos.rotation в history.json'
Put $historyPath $historyGood
Build '8'
$good = [IO.File]::ReadAllText($manifestPath)
$m = $good | ConvertFrom-Json
$m.files = @($m.files) + @([pscustomobject]@{ path = 'moonloader/CoopChaos.rotation'; size = 4; sha256 = $hash })
Put $manifestPath (ConvertTo-Json -InputObject $m -Depth 6)
$before = Snapshot
Check ((Run-Launcher) -ne 0) 'лаунчер отклоняет манифест с CoopChaos.rotation'
Check (Same $before (Snapshot)) 'ничего не изменено'
$m = $good | ConvertFrom-Json
$m.known | Add-Member -NotePropertyName 'moonloader/CoopChaos.rotation' -NotePropertyValue @((Sha "$game\moonloader\CoopChaos.rotation"))
Put $manifestPath (ConvertTo-Json -InputObject $m -Depth 6)
Check ((Run-Launcher) -ne 0) 'лаунчер отклоняет known с CoopChaos.rotation'
Check (Same $before (Snapshot)) 'ничего не изменено'
$m = $good | ConvertFrom-Json
$m.retired = @('moonloader/CoopChaos.rotation', 'CoopChaos.rotation')
Put $manifestPath (ConvertTo-Json -InputObject $m -Depth 6)
Check ((Run-Launcher) -eq 0) 'retired с CoopChaos.rotation: код выхода 0'
Check ((Text "$game\moonloader\CoopChaos.rotation") -eq '1,2|3') 'CoopChaos.rotation на месте'
Put $manifestPath $good
Put-State @([ordered]@{ path = 'moonloader/CoopChaos.rotation'; sha256 = (Sha "$game\moonloader\CoopChaos.rotation") })
Check ((Run-Launcher) -eq 0) 'state.json с CoopChaos.rotation: код выхода 0'
Check ((Text "$game\moonloader\CoopChaos.rotation") -eq '1,2|3') 'CoopChaos.rotation на месте'

Write-Host '12. Дубликаты retired.txt без учёта регистра'
Put "$srcKit\manifest\retired.txt" "moonloader/lib/coopRadius.dll`nMoonLoader/Lib/CoopRadius.DLL`n"
Check ((Build-Code '9') -ne 0) 'сборщик отклоняет дубликат'
Check ([IO.File]::ReadAllText($manifestPath) -eq $good) 'managed.json не перезаписан'
Put "$srcKit\manifest\retired.txt" "moonloader/lib/coopRadius.dll`n"

Write-Host '13a. Журнал недоступен с начала запуска, откат не прерывается'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v5'
Build '10'
$logFile = "$game\CoopLauncher\launcher.log"
if (-not (Test-Path -LiteralPath $logFile)) { Put $logFile '' }
$logText = Text $logFile
$stateText = Text $stateFile
[IO.File]::SetAttributes($logFile, [IO.FileAttributes]::ReadOnly)
[IO.File]::SetAttributes($stateFile, [IO.FileAttributes]::ReadOnly)
$before = Snapshot
Check ((Run-Launcher) -ne 0) 'обновление отклонено'
Check ($script:LastOutput -match 'Save-State: ') 'сохранена исходная причина (Save-State), а не ошибка журнала'
Check (Same $before (Snapshot)) 'файлы игры возвращены'
Check ((Text $stateFile) -eq $stateText) 'state.json прежний'
Check ((Text $logFile) -eq $logText) 'журнал не изменён (запись в него невозможна)'
[IO.File]::SetAttributes($logFile, [IO.FileAttributes]::Normal)
[IO.File]::SetAttributes($stateFile, [IO.FileAttributes]::Normal)
Check ((Run-Launcher) -eq 0) 'после снятия защиты код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -eq 'hub v5') 'обновлён'

Write-Host '13b. Журнал отказывает непосредственно во время отката'
# Журнал работает до ошибки; COOPLAUNCHER_TEST_FAULT ломает первую же запись
# в журнал внутри отката (это сообщение «Ошибка: ... Откатываю»).
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v6'
Build '11'
$logLen = (Get-Item -LiteralPath $logFile).Length
$stateText = Text $stateFile
[IO.File]::SetAttributes($stateFile, [IO.FileAttributes]::ReadOnly)
$before = Snapshot
$env:COOPLAUNCHER_TEST_FAULT = 'log-in-rollback'
try { $code = Run-Launcher } finally { Remove-Item Env:\COOPLAUNCHER_TEST_FAULT }
Check ($code -ne 0) 'обновление отклонено'
Check ($script:LastOutput -match 'COOPLAUNCHER_TEST_FAULT') 'отказ журнала произошёл во время отката'
Check ($script:LastOutput -match 'Save-State: ') 'сохранена исходная причина (Save-State)'
Check (Same $before (Snapshot)) 'файлы игры возвращены'
Check ((Text $stateFile) -eq $stateText) 'state.json прежний'
$logBytes = [IO.File]::ReadAllBytes($logFile)
$logNew = [Text.Encoding]::UTF8.GetString($logBytes, [int]$logLen, $logBytes.Length - [int]$logLen)
Check ($logNew.Length -gt 0) 'до отката журнал писался'
Check (-not ($logNew -match 'Save-State: ')) 'записи отката в журнал не попали'
[IO.File]::SetAttributes($stateFile, [IO.FileAttributes]::Normal)
Check ((Run-Launcher) -eq 0) 'после снятия защиты код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -eq 'hub v6') 'обновлён'

Write-Host '14. Ссылка внутри mod/ отклоняется сборщиком'
$manifestBefore = [IO.File]::ReadAllText($manifestPath)
$linkTarget = Join-Path $base 'outside-mod'
Put "$linkTarget\secret.lua" 'outside'
New-Item -ItemType Junction -Path "$srcKit\mod\moonloader\linked" -Target $linkTarget | Out-Null
Check ((Build-Code '12') -ne 0) 'сборщик отклоняет junction в mod/'
Check ([IO.File]::ReadAllText($manifestPath) -eq $manifestBefore) 'managed.json не перезаписан'
Check (-not ([IO.File]::ReadAllText($manifestPath) -match 'secret\.lua')) 'файл за ссылкой в манифест не попал'
Remove-Tree "$srcKit\mod\moonloader\linked"
Check ((Text "$linkTarget\secret.lua") -eq 'outside') 'назначение ссылки не тронуто'

Write-Host '15a. Файл изменён между планом и применением — обновление прервано с откатом'
Put "$srcKit\mod\moonloader\lib\CoopHub\Gone.lua" 'gone'
Build '13'
Check ((Run-Launcher) -eq 0) 'установка: код выхода 0'
Check ((Text "$game\moonloader\lib\CoopHub\Gone.lua") -ceq 'gone') 'Gone.lua установлен'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v7'
Remove-Item -LiteralPath "$srcKit\mod\moonloader\lib\CoopHub\Gone.lua"
Build '14'
$stateText = Text $stateFile
# План: ~ CoopHub.lua (переносится в backup первым), - Gone.lua. Gone.lua меняется после плана.
$code = Run-LauncherInteractive '^- .*moonloader/lib/CoopHub/Gone\.lua$' {
    Put "$game\moonloader\lib\CoopHub\Gone.lua" 'gone edited after plan'
    $script:snapBefore = Snapshot
}
Check $script:MutateDone 'изменение сделано во время ожидания подтверждения'
Check ($code -ne 0) 'обновление прервано'
Check ($script:LastOutput -match "Assert-Plan: 'moonloader/lib/CoopHub/Gone\.lua' изменён после проверки") 'причина — повторная проверка SHA-256 (Assert-Plan)'
Check ($script:LastOutput -match 'Откатываю изменения') 'выполнен откат уже перенесённого CoopHub.lua'
Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub v6') 'CoopHub.lua возвращён'
Check ((Text "$game\moonloader\lib\CoopHub\Gone.lua") -ceq 'gone edited after plan') 'изменённый файл не тронут'
Check (Same $script:snapBefore (Snapshot)) 'файлы игры как до применения'
Check ((Text $stateFile) -ceq $stateText) 'state.json прежний'
Put "$game\moonloader\lib\CoopHub\Gone.lua" 'gone'
Check ((Run-Launcher) -eq 0) 'после возврата файла код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub v7') 'обновлён'
Check (-not (Test-Path -LiteralPath "$game\moonloader\lib\CoopHub\Gone.lua")) 'устаревший файл убран'

Write-Host '15b. По пути нового файла появился файл после плана'
Put "$srcKit\mod\moonloader\lib\CoopHub\Late.lua" 'late'
Build '15'
$code = Run-LauncherInteractive '^\+ .*moonloader/lib/CoopHub/Late\.lua$' {
    Put "$game\moonloader\lib\CoopHub\Late.lua" 'player late'
    $script:snapBefore = Snapshot
}
Check $script:MutateDone 'изменение сделано во время ожидания подтверждения'
Check ($code -ne 0) 'обновление прервано'
Check ($script:LastOutput -match "Assert-Plan: по пути 'moonloader/lib/CoopHub/Late\.lua' появился файл") 'причина — повторная проверка (Assert-Plan)'
Check ((Text "$game\moonloader\lib\CoopHub\Late.lua") -ceq 'player late') 'файл игрока не тронут'
Check (Same $script:snapBefore (Snapshot)) 'файлы игры как до применения'
Write-Host '15b. Следующий запуск: файл игрока — конфликт'
$before = Snapshot
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ($script:LastOutput -match "Конфликт: 'moonloader/lib/CoopHub/Late\.lua'") 'выведено предупреждение о конфликте'
Check (Same $before (Snapshot)) 'файл игрока не заменён'
Remove-Item -LiteralPath "$game\moonloader\lib\CoopHub\Late.lua"
Check ((Run-Launcher) -eq 0) 'после удаления файла игрока код выхода 0'
Check ((Text "$game\moonloader\lib\CoopHub\Late.lua") -ceq 'late') 'версия мода установлена'

Write-Host '15c. Папка нового файла подменена junction после плана'
Put "$srcKit\mod\moonloader\JDir\j.lua" 'j'
Build '16'
$jOutside = Join-Path $base 'outside-j'
New-Item -ItemType Directory -Force -Path $jOutside | Out-Null
$code = Run-LauncherInteractive '^\+ .*moonloader/JDir/j\.lua$' {
    New-Item -ItemType Junction -Path "$game\moonloader\JDir" -Target $jOutside | Out-Null
    $script:snapBefore = Snapshot
}
Check $script:MutateDone 'изменение сделано во время ожидания подтверждения'
Check ($code -ne 0) 'обновление прервано'
Check ($script:LastOutput -match "Assert-Plan: Путь 'moonloader/JDir/j\.lua' проходит через ссылку") 'причина — ссылка обнаружена повторной проверкой'
Check ([IO.Directory]::GetFileSystemEntries($jOutside).Count -eq 0) 'в назначение ссылки ничего не записано'
Check (Same $script:snapBefore (Snapshot)) 'файлы игры как до применения'
Remove-Tree "$game\moonloader\JDir"
Check (Test-Path -LiteralPath $jOutside) 'удалена ссылка, а не папка назначения'
Check ((Run-Launcher) -eq 0) 'без ссылки код выхода 0'
Check ((Text "$game\moonloader\JDir\j.lua") -ceq 'j') 'файл установлен в папку игры'

Write-Host '16. Изменённый игроком файл мода не заменяется новой версией'
Put "$game\moonloader\CoopHub.lua" 'hub v7 edited by player'
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v8'
Build '17'
$before = Snapshot
Check ((Run-Launcher) -eq 0) 'код выхода 0'
Check ($script:LastOutput -match "Конфликт: 'moonloader/CoopHub\.lua'") 'выведено предупреждение о конфликте'
Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub v7 edited by player') 'файл игрока сохранён'
Check (Same $before (Snapshot)) 'файлы игры не изменены'
$statePaths = @(((Text $stateFile) | ConvertFrom-Json).files | ForEach-Object { $_.path })
Check (-not ($statePaths -contains 'moonloader/CoopHub.lua')) 'конфликтный файл не записан в state.json'
Remove-Item -LiteralPath "$game\moonloader\CoopHub.lua"
Check ((Run-Launcher) -eq 0) 'после удаления файла игрока код выхода 0'
Check ((Text "$game\moonloader\CoopHub.lua") -ceq 'hub v8') 'версия мода установлена'

Write-Host '17. Сбой записи managed.json не портит history.json'
$historyPath = "$srcKit\manifest\history.json"
$histSha = Sha $historyPath
$manSha  = Sha $manifestPath
Put "$srcKit\mod\moonloader\CoopHub.lua" 'hub v9'
[IO.File]::SetAttributes($manifestPath, [IO.FileAttributes]::ReadOnly)
Check ((Build-Code '18') -ne 0) 'сборка завершилась ошибкой'
[IO.File]::SetAttributes($manifestPath, [IO.FileAttributes]::Normal)
Check ((Sha $historyPath) -eq $histSha) 'history.json восстановлен (байт в байт)'
Check ((Sha $manifestPath) -eq $manSha) 'managed.json прежний'
$leftovers = @(Get-ChildItem -LiteralPath "$srcKit\manifest" -Force | Where-Object { $_.Name -match '\.(tmp|prev)$' })
Check ($leftovers.Count -eq 0) 'временных .tmp/.prev не осталось'
Build '18'
Check ((Text $historyPath) -match (ShaText 'hub v9')) 'после снятия защиты history.json пополнен'
Check (((Text $manifestPath) | ConvertFrom-Json).version -eq '18') 'managed.json записан'
$leftovers = @(Get-ChildItem -LiteralPath "$srcKit\manifest" -Force | Where-Object { $_.Name -match '\.(tmp|prev)$' })
Check ($leftovers.Count -eq 0) 'после успешной сборки .tmp/.prev не осталось'

Write-Host 'Эталон и проверка перед запуском'
$baseFile = "$srcKit\manifest\base.json"
$hubHash = ShaText 'hub v1'
Put $baseFile ('[{"path":"moonloader/CoopHub.lua","size":6,"sha256":"' + $hubHash + '"}]')
Put "$srcKit\manifest\requires.json" ('{"coop.asi":{"label":"test","sha256":"' + (ShaText 'coop') + '"}}')
Build '19'
$m = (Text $manifestPath) | ConvertFrom-Json
$hub = @($m.files | Where-Object path -eq 'moonloader/CoopHub.lua')
Check ($hub.Count -eq 1 -and $hub[0].sha256 -eq (ShaText 'hub v9')) 'файл исправления имеет приоритет над архивом'
Check ((Run-Launcher @('-BeforePlay')) -eq 3) 'отсутствие зависимости блокирует запуск'
Put "$game\coop.asi" 'coop'
Check ((Run-Launcher @('-BeforePlay')) -eq 0) 'после установки зависимости синхронизация разрешена'
Write-Host 'Менеджер модов'
Put "$game\modloader\HD радар\test.txd" 'texture'
Put "$game\modloader\modloader.ini" 'custom'
Put "$srcKit\mod\sample.asi" 'plugin1'
Build '19.1'
Check ((Run-Launcher) -eq 0) 'установка ASI'
$selection = Get-ModSelection $game
Check (!$selection.Plugins.ContainsKey('coop.asi')) 'ядро кооператива защищено'
Save-ModSelection $game $selection @('HD радар') @{'sample.asi'=$false}
$selection = Get-ModSelection $game
Check ('HD радар' -in $selection.Disabled -and !$selection.Plugins['sample.asi']) 'профиль и ASI сохранены'
Check ((Text "$game\modloader\modloader.ini") -eq 'custom') 'исходный профиль не изменён'
Put "$srcKit\mod\sample.asi" 'plugin2'
Build '19.2'
Check ((Run-Launcher) -eq 0) 'обновление отключённого плагина'
Check (!(Test-Path "$game\sample.asi") -and (Text "$game\sample.asi.coop-off") -eq 'plugin2') 'обновление не включает ASI'
Save-ModSelection $game $selection @() @{'sample.asi'=$true}
Check ((Text "$game\sample.asi") -eq 'plugin2' -and !(Get-ModSelection $game).Disabled.Count) 'включение папки и новой версии ASI'
Put $baseFile ('[{"path":"modloader/test.asi","size":6,"sha256":"' + $hubHash + '"}]')
Build '20'
Check ((Run-Launcher @('-BeforePlay')) -ne 0) 'архив отсутствует, установка отменена'
Check (!(Test-Path "$game\modloader\test.asi")) 'нет частичного обновления'
Remove-Tree $baseFile
Check ((Build-Code '21') -ne 0) 'потеря индекса не снимает с поставки всю базу'

Write-Host ''
if ($script:failed -gt 0) { Write-Host "Провалено проверок: $script:failed" -ForegroundColor Red; exit 1 }
Write-Host 'Все проверки пройдены.' -ForegroundColor Green
exit 0
