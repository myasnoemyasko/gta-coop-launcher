<#
.SYNOPSIS
  Графическое окно GTA Co-op Launcher (PowerShell 5.1 + Windows Forms).

.DESCRIPTION
  Окно не синхронизирует файлы само: проверку и обновление выполняет
  CoopLauncher.ps1 в отдельном процессе powershell.exe (-DryRun для проверки,
  -Yes для обновления). Вся логика защиты файлов, резервного копирования
  и отката остаётся в CoopLauncher.ps1. Вывод читается асинхронно, поэтому
  окно не зависает во время обновления.

  Окно ничего не записывает вне папки игры и проекта: папка игры берётся
  из параметра -GameDir или определяется по расположению окна, иначе
  выбирается кнопкой «Обзор…».
#>
[CmdletBinding()]
param(
    [string]$GameDir,
    [string]$LauncherDir,
    [switch]$SelfTest
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# ------------------------------------------------------------ процесс -------

# Дочерний процесс с асинхронным чтением stdout/stderr. События вывода приходят
# в потоках пула, поэтому строки складываются в потокобезопасную очередь,
# а окно забирает их таймером в своём потоке (скриптблоки PowerShell
# нельзя вызывать из чужих потоков).
if (-not ('CoopUiProcess' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Text;
public sealed class CoopUiProcess {
    public readonly ConcurrentQueue<string> Lines = new ConcurrentQueue<string>();
    private Process _p;
    private volatile bool _outDone, _errDone;
    public void Start(string file, string args) {
        var si = new ProcessStartInfo(file, args);
        si.UseShellExecute = false;
        si.CreateNoWindow = true;
        si.RedirectStandardInput = true;
        si.RedirectStandardOutput = true;
        si.RedirectStandardError = true;
        si.StandardOutputEncoding = new UTF8Encoding(false);
        si.StandardErrorEncoding = new UTF8Encoding(false);
        _p = new Process();
        _p.StartInfo = si;
        _p.OutputDataReceived += (s, e) => { if (e.Data == null) _outDone = true; else Lines.Enqueue(e.Data); };
        _p.ErrorDataReceived  += (s, e) => { if (e.Data == null) _errDone = true; else Lines.Enqueue("!ERR " + e.Data); };
        _p.Start();
        _p.StandardInput.Close();   // лаунчер не должен ждать ввода
        _p.BeginOutputReadLine();
        _p.BeginErrorReadLine();
    }
    public bool Finished { get { return _p != null && _p.HasExited && _outDone && _errDone; } }
    public int ExitCode { get { return _p.ExitCode; } }
    public bool TryDequeue(out string line) { return Lines.TryDequeue(out line); }
}
'@
}

# ------------------------------------------------------------ настройки -----

$script:LauncherScript = Join-Path $PSScriptRoot 'CoopLauncher.ps1'

# Локальный источник: если окно запущено из папки проекта (coop-sync/launcher),
# корень проекта с coop-sync/manifest/managed.json можно использовать вместо GitHub.
$script:ProjectRoot = $null
$candidate = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
if (Test-Path -LiteralPath (Join-Path $candidate 'coop-sync\manifest\managed.json') -PathType Leaf) {
    $script:ProjectRoot = $candidate
}

function Test-GameDir {
    param([string]$Dir)
    if (-not [IO.Directory]::Exists($Dir)) { return $false }
    return ([IO.File]::Exists([IO.Path]::Combine($Dir, 'gta-sa.exe')) -and
            [IO.File]::Exists([IO.Path]::Combine($Dir, 'models\gta3.img')))
}

function Get-GameExecutable {
    param([string]$Dir)
    if (Test-GameDir $Dir) { return [IO.Path]::Combine($Dir, 'gta-sa.exe') }
    return $null
}

# Аргумент командной строки в кавычках. Завершающая '\' экранировала бы кавычку,
# поэтому к пути, оканчивающемуся на '\', добавляется '.' (как "%~dp0." в BAT).
function ConvertTo-QuotedPath {
    param([string]$Path)
    if ($Path.EndsWith('\')) { $Path += '.' }
    return '"' + $Path + '"'
}

# ------------------------------------------------------------ окно ----------

$colBack   = [Drawing.Color]::FromArgb(24, 24, 28)
$colPanel  = [Drawing.Color]::FromArgb(36, 36, 42)
$colText   = [Drawing.Color]::FromArgb(230, 230, 230)
$colDim    = [Drawing.Color]::FromArgb(150, 150, 160)
$colAccent = [Drawing.Color]::FromArgb(242, 160, 40)
$colGreen  = [Drawing.Color]::FromArgb(110, 200, 120)
$colYellow = [Drawing.Color]::FromArgb(240, 200, 80)
$colRed    = [Drawing.Color]::FromArgb(240, 95, 90)
$colCyan   = [Drawing.Color]::FromArgb(110, 190, 230)
$fontMain  = New-Object Drawing.Font('Segoe UI', 9.5)
$fontTitle = New-Object Drawing.Font('Segoe UI Semibold', 15)
$fontLog   = New-Object Drawing.Font('Consolas', 9)

$form = New-Object Windows.Forms.Form
$form.Text = 'GTA Co-op Launcher 0.6.0'
$form.ClientSize = New-Object Drawing.Size(620, 540)
$form.MinimumSize = New-Object Drawing.Size(640, 510)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $colBack
$form.ForeColor = $colText
$form.Font = $fontMain
try { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon((Get-Process -Id $PID).Path) } catch { }

$title = New-Object Windows.Forms.Label
$title.Text = 'GTA Co-op Launcher'
$title.Font = $fontTitle
$title.ForeColor = $colAccent
$title.AutoSize = $true
$title.Location = New-Object Drawing.Point(16, 12)
$form.Controls.Add($title)


$lblDir = New-Object Windows.Forms.Label
$lblDir.Text = 'Папка игры:'
$lblDir.AutoSize = $true
$lblDir.Location = New-Object Drawing.Point(18, 78)
$form.Controls.Add($lblDir)

$txtDir = New-Object Windows.Forms.TextBox
$txtDir.Location = New-Object Drawing.Point(18, 98)
$txtDir.Size = New-Object Drawing.Size(490, 25)
$txtDir.Anchor = 'Top, Left, Right'
$txtDir.BackColor = $colPanel
$txtDir.ForeColor = $colText
$txtDir.BorderStyle = 'FixedSingle'
$form.Controls.Add($txtDir)

function New-DarkButton {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [string]$Anchor = 'Top, Left')
    $b = New-Object Windows.Forms.Button
    $b.Text = $Text
    $b.Location = New-Object Drawing.Point($X, $Y)
    $b.Size = New-Object Drawing.Size($W, 30)
    $b.Anchor = $Anchor
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(70, 70, 80)
    $b.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(55, 55, 65)
    $b.BackColor = $colPanel
    $b.ForeColor = $colText
    $b.UseVisualStyleBackColor = $false
    $form.Controls.Add($b)
    return $b
}

$btnBrowse = New-DarkButton 'Обзор…' 514 96 88 'Top, Right'
$btnCheck  = New-DarkButton 'Проверить целостность' 18 136 180
$btnUpdate = New-DarkButton 'Обновить' 206 136 120
$btnFix = New-DarkButton 'Конфликты' 334 136 110
$btnPlay   = New-DarkButton 'Запустить игру' 452 136 150 'Top, Right'
$btnPlay.ForeColor = $colAccent

$chkLocal = New-Object Windows.Forms.CheckBox
$chkLocal.Text = 'Брать файлы из локальной папки проекта вместо GitHub'
$chkLocal.AutoSize = $true
$chkLocal.ForeColor = $colDim
$chkLocal.Location = New-Object Drawing.Point(20, 172)
$chkLocal.Visible = [bool]$script:ProjectRoot
$form.Controls.Add($chkLocal)

$progress = New-Object Windows.Forms.ProgressBar
$progress.Location = New-Object Drawing.Point(18, 198)
$progress.Size = New-Object Drawing.Size(584, 8)
$progress.Anchor = 'Top, Left, Right'
$progress.Style = 'Continuous'
$progress.Visible = $false
$form.Controls.Add($progress)

$log = New-Object Windows.Forms.RichTextBox
$log.Location = New-Object Drawing.Point(18, 212)
$log.Size = New-Object Drawing.Size(584, 290)
$log.Anchor = 'Top, Bottom, Left, Right'
$log.ReadOnly = $true
$log.BackColor = [Drawing.Color]::FromArgb(16, 16, 20)
$log.ForeColor = $colText
$log.BorderStyle = 'None'
$log.Font = $fontLog
$log.DetectUrls = $false
$form.Controls.Add($log)

$status = New-Object Windows.Forms.StatusStrip
$status.BackColor = $colPanel
$status.SizingGrip = $false
$statusLabel = New-Object Windows.Forms.ToolStripStatusLabel
$statusLabel.ForeColor = $colText
$statusLabel.Spring = $true
$statusLabel.TextAlign = 'MiddleLeft'
[void]$status.Items.Add($statusLabel)
$form.Controls.Add($status)

$tip = New-Object Windows.Forms.ToolTip
$tip.SetToolTip($btnCheck,  'Показать, какие файлы мода будут добавлены, обновлены или убраны. Ничего не меняет.')
$tip.SetToolTip($btnUpdate, 'Применить обновление. Прежние версии файлов сохраняются в CoopLauncher\backup.')
$tip.SetToolTip($btnPlay,   'Быстрый запуск gta-sa.exe без повторного хеширования.')

# ------------------------------------------------------------ логика окна ---

$script:Job       = $null
$script:JobKind   = $null
$script:Counts    = $null
$script:PlanTotal = 0
$script:Loaded    = 0
$script:DirHintShown = $false   # в строке состояния подсказка о папке игры

$homeTab = New-DarkButton 'Запуск' 18 42 110
$modsTab = New-DarkButton 'Менеджер модов' 134 42 154
$homeTab.ForeColor = $colAccent
$modsPanel = New-Object Windows.Forms.Panel
$modsPanel.Location = New-Object Drawing.Point(0,77)
$modsPanel.Size = New-Object Drawing.Size(620,432)
$modsPanel.Anchor = 'Top, Bottom, Left, Right'
$modsPanel.Visible = $false
$form.Controls.Add($modsPanel)
$modsPanel.BringToFront()
$mainControls = @($lblDir,$txtDir,$btnBrowse,$btnCheck,$btnUpdate,$btnFix,$btnPlay,$log)

function New-ModLabel($text,$x,$y) {
    $label = New-Object Windows.Forms.Label
    $label.Text = $text
    $label.Location = New-Object Drawing.Point($x,$y)
    $label.AutoSize = $true
    $label.ForeColor = $colDim
    $modsPanel.Controls.Add($label)
    return $label
}
function New-ModList($x,$width,$anchor) {
    $list = New-Object Windows.Forms.CheckedListBox
    $list.Location = New-Object Drawing.Point($x,30)
    $list.Size = New-Object Drawing.Size($width,318)
    $list.Anchor = $anchor
    $list.IntegralHeight = $false
    $list.HorizontalScrollbar = $true
    $list.CheckOnClick = $true
    $list.BackColor = $colPanel
    $list.ForeColor = $colText
    $list.BorderStyle = 'None'
    $modsPanel.Controls.Add($list)
    return ,$list
}
$folderTitle = New-ModLabel 'Папки Mod Loader' 18 5
$asiTitle = New-ModLabel 'Плагины ASI' 294 5
$folderList = New-ModList 18 264 'Top, Bottom, Left'
$asiList = New-ModList 294 308 'Top, Bottom, Left, Right'
$modHint = New-ModLabel 'Галочка разрешает загрузку. Отключение папки выключает и её плагины.' 18 355
$modHint.Anchor = 'Bottom, Left'
$allMods = New-DarkButton 'Включить всё' 18 389 145 'Bottom, Left'
$resetMods = New-DarkButton 'Сбросить правки' 170 389 150 'Bottom, Left'
$applyMods = New-DarkButton 'Применить' 450 389 152 'Bottom, Right'
$applyMods.ForeColor = $colAccent
foreach ($control in @($allMods,$resetMods,$applyMods)) { $modsPanel.Controls.Add($control) }
$script:selection = $null
$script:modApi = $null
function Load-ModList {
    $folderList.Items.Clear()
    $asiList.Items.Clear()
    $script:selection = $null
    $applyMods.Enabled = $false
    try {
        if (!$script:modApi) {
            $script:modApi = New-Module -ArgumentList $script:LauncherScript -ScriptBlock {
                param($file)
                . $file
                Export-ModuleMember -Function Get-ModSelection,Save-ModSelection
            }
        }
        $script:selection = & $script:modApi {param($game) Get-ModSelection $game} ([IO.Path]::GetFullPath($txtDir.Text.Trim()).TrimEnd('\'))
        foreach ($name in $script:selection.Folders) {
            [void]$folderList.Items.Add($name,($name -notin $script:selection.Disabled))
        }
        $script:asiKeys = @($script:selection.Plugins.Keys | Sort-Object)
        foreach ($key in $script:asiKeys) {
            $label = [IO.Path]::GetFileName($key)
            if ($key.Contains('/')) { $label += '  ·  ' + ($key.Split('/')[-2]) }
            [void]$asiList.Items.Add($label,[bool]$script:selection.Plugins[$key])
        }
        $folderTitle.Text = "Папки Mod Loader  ·  $($folderList.Items.Count)"
        $asiTitle.Text = "Плагины ASI  ·  $($asiList.Items.Count)"
        $applyMods.Enabled = $true
        Set-Status 'Ядро SA:COOP, CLEO, MoonLoader и Mod Loader защищены.' $colDim
    } catch { Set-Status $_.Exception.Message $colRed }
}
$modsTab.Add_Click({
    if ($modsPanel.Visible) { return }
    $modsPanel.Visible = $true
    $homeTab.ForeColor = $colText
    $modsTab.ForeColor = $colAccent
    foreach ($b in $mainControls) { $b.Visible = $false }
    $chkLocal.Visible = $false
    Load-ModList
})
$homeTab.Add_Click({
    if (!$modsPanel.Visible) { return }
    $modsPanel.Visible = $false
    foreach ($b in $mainControls) { $b.Visible = $true }
    $chkLocal.Visible = [bool]$script:ProjectRoot
    $homeTab.ForeColor = $colAccent
    $modsTab.ForeColor = $colText
    Update-Buttons
    Show-BuildInfo
})
$resetMods.Add_Click({ Load-ModList })
$allMods.Add_Click({
    foreach ($list in @($folderList,$asiList)) {
        for ($i=0; $i -lt $list.Items.Count; $i++) { $list.SetItemChecked($i,$true) }
    }
})
$applyMods.Add_Click({
    if (!$script:selection) { return }
    try {
        $off = @()
        $enabled = @{}
        for ($i=0; $i -lt $folderList.Items.Count; $i++) {
            if (!$folderList.GetItemChecked($i)) { $off += $folderList.Items[$i] }
        }
        for ($i=0; $i -lt $asiList.Items.Count; $i++) { $enabled[$script:asiKeys[$i]] = $asiList.GetItemChecked($i) }
        & $script:modApi {param($game,$sel,$disabled,$active) Save-ModSelection $game $sel $disabled $active} ([IO.Path]::GetFullPath($txtDir.Text.Trim()).TrimEnd('\')) $script:selection $off $enabled
        Load-ModList
        if ($script:selection) { Set-Status 'Сохранено. Изменения вступят в силу при следующем запуске.' $colGreen }
    } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Менеджер модов','OK','Warning') }
})

function Set-Status {
    param([string]$Text, [Drawing.Color]$Color = $colText)
    $statusLabel.Text = $Text
    $statusLabel.ForeColor = $Color
}

function Add-LogLine {
    param([string]$Text, [Drawing.Color]$Color = $colText)
    $log.SelectionStart = $log.TextLength
    $log.SelectionLength = 0
    $log.SelectionColor = $Color
    $log.AppendText($Text + [Environment]::NewLine)
    $log.SelectionColor = $log.ForeColor
    $log.ScrollToCaret()
}

$script:GameProcess = $null
$script:SettingsFile = Join-Path $env:LOCALAPPDATA 'GTACoopLauncher\game-dir.txt'
if ($SelfTest) { $script:SettingsFile = Join-Path $PSScriptRoot ('test-' + [guid]::NewGuid() + '.txt') }

function Read-GameFolder {
    try {
        $path = [IO.File]::ReadAllText($script:SettingsFile).Trim()
        if (Test-GameDir $path) { return $path }
    } catch { return $null }
}

function Save-GameFolder {
    $path = $txtDir.Text.Trim()
    if (!(Test-GameDir $path)) { return }
    try {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($script:SettingsFile))
        [IO.File]::WriteAllText($script:SettingsFile, [IO.Path]::GetFullPath($path))
    } catch { Add-LogLine 'Не удалось сохранить папку игры.' $colYellow }
}

$gameTimer = New-Object Windows.Forms.Timer
$gameTimer.Interval = 500
function Update-GameStatus {
    if (!$script:GameProcess -or !$script:GameProcess.HasExited) { return }
    $gameTimer.Stop()
    $script:GameProcess.Dispose()
    $script:GameProcess = $null
    Update-Buttons
    Set-Status 'Игра закрыта. Можно запускать снова.' $colDim
}
$gameTimer.Add_Tick({ Update-GameStatus })

function Update-Buttons {
    $busy = ($null -ne $script:Job) -or ($null -ne $script:GameProcess)
    $dir  = $txtDir.Text.Trim()
    $ok   = Test-GameDir $dir
    $btnBrowse.Enabled = -not $busy
    $modsTab.Enabled = !$busy -and $ok
    $txtDir.ReadOnly   = $busy
    $chkLocal.Enabled  = -not $busy
    $btnCheck.Enabled  = (-not $busy) -and $ok
    $btnFix.Enabled = (-not $busy) -and $ok
    $btnUpdate.Enabled = (-not $busy) -and $ok
    $btnPlay.Enabled   = (-not $busy) -and [bool](Get-GameExecutable $dir)
    if (-not $busy) {
        if ([string]::IsNullOrWhiteSpace($dir)) {
            Set-Status 'Выберите папку с GTA San Andreas.' $colDim
            $script:DirHintShown = $true
        } elseif (-not $ok) {
            Set-Status 'В этой папке нет GTA San Andreas (нужны gta-sa.exe и models\gta3.img).' $colYellow
            $script:DirHintShown = $true
        } elseif ($script:DirHintShown) {
            # Подсказка о папке устарела: путь исправлен (вручную или через «Обзор…»).
            Set-Status 'Папка игры выбрана. Можно проверить обновления.' $colGreen
            $script:DirHintShown = $false
        }
    }
}

# Цвет и учёт строки вывода CoopLauncher.ps1 (цвета Write-Host при перенаправлении
# теряются, поэтому строка классифицируется по тексту).
function Show-LauncherLine {
    param([string]$Line)
    # Итог (успех или ошибка) определяется по коду выхода CoopLauncher.ps1, строки только окрашиваются.
    if ($Line.StartsWith('!ERR ')) {
        Add-LogLine $Line.Substring(5) $colRed
        return
    }
    $color = $colText
    if     ($Line -match '^Конфликт')                         { $color = $colYellow; $script:Counts.conflicts++ }
    elseif ($Line -match '^(Внимание|Пропуск удаления)')     { $color = $colYellow; $script:Counts.warnings++ }
    elseif ($Line -match '^Ошибка|^Не удалось')               { $color = $colRed }
    elseif ($Line -match '^(Журнал недоступен|state\.json некорректен)') { $color = $colYellow; $script:Counts.warnings++ }
    elseif ($Line -match '^(Готово|Все файлы мода актуальны)') { $color = $colGreen }
    elseif ($Line -match '^\+ ')                              { $color = $colGreen;  $script:Counts.plan++; $script:PlanTotal++ }
    elseif ($Line -match '^~ ')                               { $color = $colCyan;   $script:Counts.plan++; $script:PlanTotal++ }
    elseif ($Line -match '^- ')                               { $color = $colYellow; $script:Counts.plan++ }
    # Архив нужен для извлечения файлов плана, сам в план не входит.
    elseif ($Line -match '^Загрузка общей базы модов(?:\s|$)') {
        $progress.Style = 'Marquee'
        $progress.MarqueeAnimationSpeed = 30
        Set-Status $Line $colCyan
    }
    elseif ($Line -match '^Загрузка (.+)$') {
        $script:Loaded++
        if ($script:PlanTotal -gt 0) {
            $progress.Style = 'Continuous'
            $progress.Maximum = $script:PlanTotal
            $progress.Value = [Math]::Min($script:Loaded, $script:PlanTotal)
        }
        Set-Status ("Загрузка {0} из {1}: {2}" -f $script:Loaded, $script:PlanTotal, $Matches[1]) $colCyan
    }
    elseif ($Line -match '^(CoopLauncher|Источник|Версия сборки|Режим -DryRun|Прежние версии)') { $color = $colDim }
    Add-LogLine $Line $color
}

function Start-LauncherJob {
    param([ValidateSet('check', 'update', 'play', 'fix')][string]$Kind, [switch]$Confirmed)
    if ($script:Job) { return }
    $dir = $txtDir.Text.Trim()
    if (-not (Test-GameDir $dir)) { Update-Buttons; return }
    if (-not (Test-Path -LiteralPath $script:LauncherScript -PathType Leaf)) {
        [void][Windows.Forms.MessageBox]::Show($form, "Не найден CoopLauncher.ps1 рядом с окном лаунчера:`n$script:LauncherScript", 'GTA Co-op Launcher', 'OK', 'Error')
        return
    }
    if (!$Confirmed -and $Kind -in @('update','play')) {
        $operation = if ($Kind -eq 'play') { 'Обновить сборку и запустить gta-sa.exe' } else { 'Обновить файлы мода' }
        $answer = [Windows.Forms.MessageBox]::Show($form,
            "$operation в папке:`n$dir`n`nИзменённые вами файлы не заменяются (будет показан конфликт), прежние версии сохраняются в CoopLauncher\backup. Игра должна быть закрыта.`n`nПродолжить?",
            'GTA Co-op Launcher', 'YesNo', 'Question')
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }
    }

    $argList = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
                 '-File', (ConvertTo-QuotedPath $script:LauncherScript),
                 '-GameDir', (ConvertTo-QuotedPath $dir), '-NoPause')
    if ($Kind -eq 'check') { $argList += '-DryRun' } else { $argList += '-Yes' }
    if ($Kind -eq 'fix') { $argList += '-ResolveConflicts' }
    if ($Kind -eq 'play') { $argList += '-BeforePlay' }
    if ($chkLocal.Visible -and $chkLocal.Checked) { $argList += @('-Source', (ConvertTo-QuotedPath $script:ProjectRoot)) }

    $script:Counts = @{ plan = 0; conflicts = 0; warnings = 0 }
    $script:PlanTotal = 0
    $script:Loaded = 0
    $log.Clear()
    $progress.Style = 'Marquee'
    $progress.MarqueeAnimationSpeed = 30
    $progress.Visible = $true
    if ($Kind -eq 'check') { Set-Status 'Проверка обновлений…' $colCyan } else { Set-Status 'Обновление… Не закрывайте окно.' $colCyan }

    $job = New-Object CoopUiProcess
    try {
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $job.Start($psExe, ($argList -join ' '))
    } catch {
        $progress.Visible = $false
        Add-LogLine "Не удалось запустить CoopLauncher.ps1: $($_.Exception.Message)" $colRed
        Set-Status 'Ошибка запуска проверки.' $colRed
        return
    }
    $script:Job = $job
    $script:JobKind = $Kind
    Update-Buttons
    $timer.Start()
}

function Complete-LauncherJob {
    $timer.Stop()
    $code = $script:Job.ExitCode
    $kind = $script:JobKind
    $c = $script:Counts
    $script:Job = $null
    $script:JobKind = $null
    $progress.Visible = $false
    $progress.Style = 'Continuous'
    Update-Buttons

    $extra = @()
    if ($c.conflicts -gt 0) { $extra += "конфликтов: $($c.conflicts)" }
    if ($c.warnings  -gt 0) { $extra += "предупреждений: $($c.warnings)" }
    $tail = ''
    if ($extra.Count -gt 0) { $tail = ' (' + ($extra -join ', ') + ')' }

    if ($code -eq 0) {
        $script:NeedsRepair = ($kind -eq 'fix' -or $c.conflicts -gt 0 -or ($kind -eq 'check' -and $c.plan -gt 0))
    } elseif ($kind -ne 'check') { $script:NeedsRepair = $true }
    if ($code -eq 3 -and $kind -eq 'play') {
        Set-Status 'Запуск отменён. Проверьте конфликты и зависимости в журнале.' $colYellow
        return
    }
    if ($code -ne 0) {
        Set-Status "Ошибка (код $code). Подробности — в журнале выше." $colRed
        $msg = 'Операция завершилась с ошибкой. Подробности — в окне лаунчера.'
        if ($kind -ne 'check') { $msg += "`n`nОбновление могло быть применено частично. Проверьте в журнале выше и в CoopLauncher\launcher.log (папка игры), выполнен ли откат и остались ли ошибки, затем запустите «Проверить целостность»." }
        [void][Windows.Forms.MessageBox]::Show($form, $msg, 'GTA Co-op Launcher', 'OK', 'Error')
        return
    }
    if ($kind -eq 'play' -and !$c.conflicts) {
        Start-VerifiedGame
        return
    }
    if ($kind -eq 'fix') {
        Set-Status 'Проверка конфликтов завершена. После переноса нажмите «Обновить».' $colCyan
        return
    }
    $color = $colGreen
    if ($extra.Count -gt 0) { $color = $colYellow }
    if ($kind -eq 'check') {
        if ($c.conflicts -gt 0) { Set-Status "Нажмите «Конфликты», чтобы выбрать файлы.$tail" $colYellow }
        elseif ($c.plan -gt 0) { Set-Status "Доступно изменений: $($c.plan). Нажмите «Обновить».$tail" $colCyan }
        else { Set-Status "Обновлений нет, файлы мода актуальны.$tail" $color }
    } else {
        Set-Status "Обновление завершено.$tail" $color
    }
    if ($c.conflicts -gt 0) {
        [void][Windows.Forms.MessageBox]::Show($form,
            "Некоторые файлы мода изменены у вас или установлены не лаунчером, поэтому они оставлены без изменений ($($c.conflicts)).`n`nСписок — в окне лаунчера (строки «Конфликт»). Нажмите «Конфликты», отметьте файлы для резервного копирования и удаления, затем нажмите «Обновить».",
            'GTA Co-op Launcher', 'OK', 'Warning')
    }
}

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
$timer.Add_Tick({
    if (-not $script:Job) { $timer.Stop(); return }
    $line = $null
    $n = 0
    while ($n -lt 200 -and $script:Job.TryDequeue([ref]$line)) { Show-LauncherLine $line; $n++ }
    if ($script:Job.Finished -and $script:Job.Lines.IsEmpty) { Complete-LauncherJob }
})

function New-GameFolderDialog {
    param([string]$CurrentDir)
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Выберите папку GTA San Andreas (с gta-sa.exe)'
    $dlg.ShowNewFolderButton = $false
    if ([IO.Directory]::Exists($CurrentDir)) { $dlg.SelectedPath = $CurrentDir }
    return $dlg
}

$btnBrowse.Add_Click({
    $dlg = New-GameFolderDialog $txtDir.Text.Trim()
    try {
        if ($dlg.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) {
            $txtDir.Text = $dlg.SelectedPath
            if (Test-GameDir $dlg.SelectedPath) {
                Set-Status 'Папка игры выбрана. Можно проверить обновления.' $colGreen
                $script:DirHintShown = $false
            }
        }
    } finally { $dlg.Dispose() }
})
$script:RemoteBuild = $null
$script:VersionTask = $null
$script:VersionClient = $null
$script:NeedsRepair = $false
$versionTimer = New-Object Windows.Forms.Timer
$versionTimer.Interval = 250

function Read-BuildInfo([string]$json) {
    $data = ConvertFrom-Json -InputObject $json -ErrorAction Stop
    if ($data.version -notmatch '^[0-9]+(\.[0-9]+){1,4}$' -or
        $data.files -isnot [array] -or !$data.files.Count) { throw 'Invalid build' }
    return @{ Version = [string]$data.version; Count = $data.files.Count }
}

function Get-InstalledBuild {
    try {
        $path = Join-Path $txtDir.Text.Trim() 'CoopLauncher\state.json'
        if ([IO.File]::Exists($path)) { return Read-BuildInfo ([IO.File]::ReadAllText($path)) }
    } catch { return $null }
}

function Get-AvailableBuild {
    if ($chkLocal.Visible -and $chkLocal.Checked) {
        try { return Read-BuildInfo ([IO.File]::ReadAllText("$script:ProjectRoot\coop-sync\manifest\managed.json")) }
        catch { return $null }
    }
    return $script:RemoteBuild
}

function Show-BuildInfo {
    if ($modsPanel.Visible) { return }
    if ($script:Job -or $script:GameProcess -or !(Test-GameDir $txtDir.Text.Trim())) { return }
    $installed = Get-InstalledBuild
    $available = Get-AvailableBuild
    if (!$installed) { Set-Status 'Первая установка. Перед запуском нужна синхронизация.' $colYellow }
    elseif ($script:NeedsRepair) { Set-Status 'Обнаружены проблемы. Нужна синхронизация.' $colYellow }
    elseif (!$available) { Set-Status "Установлена $($installed.Version). Быстрый запуск доступен." $colDim }
    elseif ($installed.Version -ne $available.Version) {
        Set-Status "Доступна сборка $($available.Version). Установлена $($installed.Version)." $colYellow
    } elseif ($installed.Count -ne $available.Count) {
        Set-Status 'Установка неполная. Нужна синхронизация.' $colYellow
    } else { Set-Status "Сборка $($installed.Version). Быстрый запуск доступен." $colGreen }
}

function Receive-BuildInfo {
    if (!$script:VersionTask -or !$script:VersionTask.IsCompleted) { return }
    $versionTimer.Stop()
    try {
        $script:RemoteBuild = Read-BuildInfo ([Text.Encoding]::UTF8.GetString($script:VersionTask.Result))
    } catch { Add-LogLine 'Не удалось узнать версию сборки. Можно играть с установленными файлами.' $colYellow }
    finally {
        $script:VersionTask = $null
        $script:VersionClient.Dispose()
        $script:VersionClient = $null
    }
    Show-BuildInfo
}
$versionTimer.Add_Tick({ Receive-BuildInfo })
$form.Add_Shown({
    Show-BuildInfo
    if ($SelfTest) { return }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $script:VersionClient = New-Object Net.WebClient
        $script:VersionTask = $script:VersionClient.DownloadDataTaskAsync([uri]'https://raw.githubusercontent.com/myasnoemyasko/gta-coop-launcher/main/coop-sync/manifest/managed.json')
        $versionTimer.Start()
    } catch { Add-LogLine 'Версия сборки недоступна.' $colYellow }
})

function Start-SelectedGame {
    if ($script:Job -or $script:GameProcess) { return }
    Receive-BuildInfo
    $installed = Get-InstalledBuild
    $available = Get-AvailableBuild
    if (!$installed -or $script:NeedsRepair -or
        ($available -and $installed.Version -eq $available.Version -and $installed.Count -ne $available.Count)) {
        Start-LauncherJob 'play'
        return
    }
    if ($available -and $installed.Version -ne $available.Version) {
        $choice = [Windows.Forms.MessageBox]::Show($form,
            "Доступна сборка $($available.Version). Обновить моды перед запуском?`n`nДа — установить с резервным копированием.`nНет — играть на версии $($installed.Version).",
            'Обновление модов','YesNoCancel','Question')
        if ($choice -eq 'Cancel') { return }
        if ($choice -eq 'Yes') { Start-LauncherJob 'play' -Confirmed; return }
    }
    Start-VerifiedGame
}

$chkLocal.Add_CheckedChanged({ Show-BuildInfo })
$txtDir.Add_TextChanged({ $script:NeedsRepair = $false; Update-Buttons; Save-GameFolder })
$btnFix.Add_Click({ Start-LauncherJob 'fix' })
$btnCheck.Add_Click({ Start-LauncherJob 'check' })
$btnUpdate.Add_Click({ Start-LauncherJob 'update' })
$btnPlay.Add_Click({ Start-SelectedGame })
function Start-VerifiedGame {
    $dir = $txtDir.Text.Trim()
    $exe = Get-GameExecutable $dir
    if (-not $exe) { Update-Buttons; return }
    try {
        $options = @{}
        $profileFile = Join-Path $dir 'modloader\.profiles\GTACoopLauncher.ini'
        if ([IO.File]::Exists($profileFile) -and [IO.File]::ReadAllLines($profileFile,[Text.Encoding]::Default).Length -gt 4) {
            $options.ArgumentList = '-modprof GTACoopLauncher'
        }
        $script:GameProcess = Start-Process -FilePath $exe -WorkingDirectory $dir -PassThru -ErrorAction Stop @options
        Update-Buttons
        $gameTimer.Start()
        Set-Status ("Запущено: " + [IO.Path]::GetFileName($exe)) $colGreen
    } catch {
        Set-Status 'Не удалось запустить игру.' $colRed
        [void][Windows.Forms.MessageBox]::Show($form, "Не удалось запустить $([IO.Path]::GetFileName($exe)):`n$($_.Exception.Message)", 'GTA Co-op Launcher', 'OK', 'Error')
    }
}

# Во время обновления окно не закрывается: прерванный процесс не успел бы откатить изменения.
$form.Add_FormClosing({
    param($s, $e)
    if ($script:Job) {
        if ($script:JobKind -ne 'check') {
            [void][Windows.Forms.MessageBox]::Show($form, 'Дождитесь окончания обновления: прерывание может оставить файлы мода в промежуточном состоянии.', 'GTA Co-op Launcher', 'OK', 'Warning')
        }
        $e.Cancel = $true
    }
})

# ------------------------------------------------------------ старт ---------

# Папка игры: параметр -GameDir, затем папка, где лежит окно
# (если лаунчер положен прямо в папку игры).
$initial = $null
$nearbyGame = if ($script:ProjectRoot -and -not $GameDir) {
    Join-Path (Split-Path $script:ProjectRoot -Parent) 'Grand Theft Auto San Andreas'
}
foreach ($d in @($GameDir, (Read-GameFolder), $LauncherDir, $PSScriptRoot, (Split-Path $PSScriptRoot -Parent), $nearbyGame)) {
    if ($d -and (Test-GameDir $d)) { $initial = $d; break }
}
if ($initial) { $txtDir.Text = [IO.Path]::GetFullPath($initial).TrimEnd('\') }
Update-Buttons
if ($initial) { Set-Status 'Готово к работе. Нажмите «Проверить целостность».' $colDim }
Add-LogLine 'Быстрый запуск без сканирования. Для полной сверки нажмите «Проверить целостность».' $colDim
if ($chkLocal.Visible) { Add-LogLine "Найдена локальная копия проекта: $script:ProjectRoot" $colDim }

if ($SelfTest) {
    if (!(Test-Path -LiteralPath $script:LauncherScript -PathType Leaf)) { throw 'Missing updater' }
    $txtDir.Text = ''
    Update-Buttons
    if ($btnFix.Enabled -or $btnPlay.Enabled) { throw 'Empty game path' }
    $txtDir.Text = Join-Path $PSScriptRoot 'missing path'
    if ($btnFix.Enabled -or $btnUpdate.Enabled) { throw 'Invalid game path' }
    $dialog = New-GameFolderDialog ''
    $dialog.Dispose()
    $fake = Join-Path $PSScriptRoot 'test game'
    if (!(Test-Path -LiteralPath $fake)) {
        try {
            [void][IO.Directory]::CreateDirectory("$fake\models")
            [IO.File]::WriteAllText("$fake\gta-sa.exe",'')
            [IO.File]::WriteAllText("$fake\models\gta3.img",'')
            $txtDir.Text = $fake
            if ((Read-GameFolder) -ne $fake) { throw 'Saved path' }
            $txtDir.Text = ''
            if ((Read-GameFolder) -ne $fake) { throw 'Blank erased path' }
            $txtDir.Text = $fake
            if (!$btnFix.Enabled -or (Get-GameExecutable $fake) -ne "$fake\gta-sa.exe") { throw 'Game path with spaces' }
            function Start-LauncherJob { $script:route = 'sync' }
            function Start-VerifiedGame { $script:route = 'play' }
            Start-SelectedGame
            if ($script:route -ne 'sync') { throw 'Missing installation' }
            [void][IO.Directory]::CreateDirectory("$fake\CoopLauncher")
            [IO.File]::WriteAllText("$fake\CoopLauncher\state.json",'{"version":"2026.12.22.1","files":[{}]}')
            Start-SelectedGame
            if ($script:route -ne 'play') { throw 'Offline start' }
            $script:RemoteBuild = @{Version='2026.12.22.1';Count=2}
            Start-SelectedGame
            if ($script:route -ne 'sync') { throw 'Incomplete installation' }
            $script:RemoteBuild.Count = 1
            Start-SelectedGame
            if ($script:route -ne 'play') { throw 'Fast start' }
            $script:NeedsRepair = $true
            Start-SelectedGame
            if ($script:route -ne 'sync') { throw 'Repair required' }
        } finally {
            [IO.File]::Delete("$fake\CoopLauncher\state.json")
            if ([IO.Directory]::Exists("$fake\CoopLauncher")) { [IO.Directory]::Delete("$fake\CoopLauncher") }
            [IO.File]::Delete("$fake\gta-sa.exe")
            [IO.File]::Delete("$fake\models\gta3.img")
            [IO.Directory]::Delete("$fake\models")
            [IO.Directory]::Delete($fake)
        }
    }
    if (Read-GameFolder) { throw 'Stale game path' }
    [IO.File]::Delete($script:SettingsFile)
    if ($btnFix.Right -gt $btnPlay.Left) { throw 'Button overlap' }
} else { [void]$form.ShowDialog() }
$versionTimer.Dispose()
if ($script:VersionClient) { $script:VersionClient.CancelAsync(); $script:VersionClient.Dispose() }
$gameTimer.Dispose()
if ($script:GameProcess) { $script:GameProcess.Dispose() }
$timer.Dispose()
$form.Dispose()
