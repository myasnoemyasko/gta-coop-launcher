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

$colBack   = [Drawing.Color]::FromArgb(16, 20, 30)
$colPanel  = [Drawing.Color]::FromArgb(32, 39, 55)
$colText   = [Drawing.Color]::FromArgb(230, 230, 230)
$colDim    = [Drawing.Color]::FromArgb(169, 181, 202)
$colAccent = [Drawing.Color]::FromArgb(255, 183, 91)
$colGreen  = [Drawing.Color]::FromArgb(110, 200, 120)
$colYellow = [Drawing.Color]::FromArgb(240, 200, 80)
$colRed    = [Drawing.Color]::FromArgb(240, 95, 90)
$colCyan   = [Drawing.Color]::FromArgb(110, 190, 230)
$fontMain  = New-Object Drawing.Font('Segoe UI', 9.5)
$fontTitle = New-Object Drawing.Font('Segoe UI Semibold', 15)
$fontLog   = New-Object Drawing.Font('Consolas', 9)

$form = New-Object Windows.Forms.Form
$form.Text = 'GTA Co-op Launcher 0.9.1'
$form.ClientSize = New-Object Drawing.Size(860, 620)
$form.MinimumSize = New-Object Drawing.Size(810, 596)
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
$title.Location = New-Object Drawing.Point(19, 16)
$form.Controls.Add($title)
$motto=New-Object Windows.Forms.Label
$motto.Text='зАТО нє пєшком'
$motto.Font=New-Object Drawing.Font('Segoe UI Semibold',11)
$motto.ForeColor=$colText
$motto.AutoSize=$true
$motto.Location=New-Object Drawing.Point(($title.Right+12),20)
$form.Controls.Add($motto)


$lblDir = New-Object Windows.Forms.Label
$lblDir.Text = 'Папка игры'
$lblDir.AutoSize = $true
$lblDir.Location = New-Object Drawing.Point(22, 262)
$form.Controls.Add($lblDir)

$txtDir = New-Object Windows.Forms.TextBox
$txtDir.Location = New-Object Drawing.Point(24, 287)
$txtDir.Size = New-Object Drawing.Size(693, 25)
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
    $b.Size = New-Object Drawing.Size($W, 35)
    $b.Anchor = $Anchor
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(55, 66, 87)
    $b.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(48, 60, 82)
    $b.BackColor = $colPanel
    $b.ForeColor = $colText
    $b.UseVisualStyleBackColor = $false
    $form.Controls.Add($b)
    return $b
}

$btnBrowse = New-DarkButton 'Обзор…' 728 281 108 'Top, Right'
$btnCheck  = New-DarkButton 'Проверить целостность' 24 328 210
$btnUpdate = New-DarkButton 'Обновить' 244 328 122
$btnFix = New-DarkButton 'Конфликты' 376 328 132
$btnPlay   = New-DarkButton 'Запустить игру' 452 136 150 'Top, Right'
$btnPlay.ForeColor = $colAccent

$chkLocal = New-Object Windows.Forms.CheckBox
$chkLocal.Text = 'Локальная сборка вместо GitHub'
$chkLocal.AutoSize = $true
$chkLocal.ForeColor = $colDim
$chkLocal.Location = New-Object Drawing.Point(554, 335)
$chkLocal.Visible = [bool]$script:ProjectRoot
$form.Controls.Add($chkLocal)

$progress = New-Object Windows.Forms.ProgressBar
$progress.Location = New-Object Drawing.Point(24, 376)
$progress.Size = New-Object Drawing.Size(812, 5)
$progress.Anchor = 'Top, Left, Right'
$progress.Style = 'Continuous'
$progress.Visible = $false
$form.Controls.Add($progress)

$log = New-Object Windows.Forms.RichTextBox
$log.Location = New-Object Drawing.Point(24, 431)
$log.Size = New-Object Drawing.Size(812, 151)
$log.Anchor = 'Top, Bottom, Left, Right'
$log.ReadOnly = $true
$log.BackColor = [Drawing.Color]::FromArgb(22, 28, 41)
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
$script:CancelSignal = $null
$script:Counts    = $null
$script:PlanTotal = 0
$script:Loaded    = 0
$script:DirHintShown = $false   # в строке состояния подсказка о папке игры

if (!('CoopSky' -as [type])) {
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
public static class CoopSky {
    static Color C(string code) { return ColorTranslator.FromHtml("#"+code); }
    static void Palm(Graphics g, float x, float y, float scale) {
        var old = g.Save();
        g.TranslateTransform(x,y); g.ScaleTransform(scale,scale);
        using (var ink = new SolidBrush(C("101525"))) {
            var trunk = new GraphicsPath();
            trunk.AddBezier(0,0,-12,44,-4,102,4,162);
            trunk.AddLine(4,162,17,162); trunk.AddBezier(17,162,3,100,-6,39,3,0);
            g.FillPath(ink,trunk); trunk.Dispose();
            for(int i=0;i<10;i++) {
                var t=g.Save(); g.RotateTransform(-162+i*19);
                float len=42+(i*13)%26;
                for(int j=0;j<20;j++){
                    float a=j/20f, px=a*len, py=32*a*a-13*a;
                    float h=3+9*(float)Math.Sin(a*Math.PI);
                    g.FillPolygon(ink,new PointF[]{new PointF(px,py),new PointF(px+5,py+2*a),new PointF(px+8,py+h)});
                }
                g.Restore(t);
            }
        }
        g.Restore(old);
    }
    public static Bitmap Render() {
        var image=new Bitmap(1200,180);
        using(var g=Graphics.FromImage(image)) {
            g.SmoothingMode=SmoothingMode.AntiAlias;
            using(var sky=new LinearGradientBrush(new Rectangle(0,0,1200,180),C("594680"),C("ff8466"),90f))
                g.FillRectangle(sky,0,0,1200,180);
            using(var sun=new SolidBrush(C("ffdf98"))) g.FillEllipse(sun,902,26,126,126);
            using(var haze=new SolidBrush(Color.FromArgb(145,C("ed846f"))))
                for(int i=0;i<6;i++)g.FillRectangle(haze,898,85+10*i,140,1+i);
            using(var hill=new SolidBrush(C("975278"))) g.FillPolygon(hill,new Point[]{new Point(550,154),new Point(780,83),new Point(822,104),new Point(883,91),new Point(932,115),new Point(1040,90),new Point(1123,59),new Point(1200,88),new Point(1200,180),new Point(550,180)});
            var rng=new Random(31);
            using(var light=new SolidBrush(C("ffbe83")))
            for(int k=0;k<3;k++)using(var city=new SolidBrush(C(new[]{"693c63","362748","181a30"}[k]))) {
                for(int x=590;x<1200;) {
                    int w=rng.Next(12,39),y=rng.Next(94,138)+k*18;
                    if(x>754 && x<892 && k==1)y-=rng.Next(32,85);
                    g.FillRectangle(city,x,y,w,180-y);
                    g.FillRectangle(city,x+4,y-5,w/2,6);
                    if(y<90)g.FillRectangle(city,x+8,y-18,1,16);
                    for(int i=x+3;i<x+w-2;i+=5)for(int j=y+5;j<175;j+=7)
                        if(rng.Next(7)==1)g.FillRectangle(light,i,j,2,2);
                    x+=w+1;
                }
            }
            Palm(g,1110,49,1.05f); Palm(g,1047,95,.63f); Palm(g,1165,112,.6f);
            using(var fade=new LinearGradientBrush(new Rectangle(0,0,1200,180),C("1e2639"),Color.Transparent,0f)){
                fade.InterpolationColors=new ColorBlend{Positions=new float[]{0,.47f,.75f,1},Colors=new[]{C("1e2639"),C("242c43"),Color.Transparent,Color.Transparent}};
                g.FillRectangle(fade,0,0,1200,180);
            }
        }
        return image;
    }
}
'@
}
$hero = New-Object Windows.Forms.Panel
$hero.Location = New-Object Drawing.Point(24,70)
$hero.Size = New-Object Drawing.Size(812,180)
$hero.Anchor = 'Top, Left, Right'
$skyline = [CoopSky]::Render()
$hero.BackColor = [Drawing.Color]::FromArgb(30,38,57)
$hero.Add_Paint({
    param($sender,$eventArgs)
    $eventArgs.Graphics.DrawImageUnscaled($skyline, $sender.Width-1200,0)
})
$hero.Add_Resize({ $hero.Invalidate($true) })
$form.Controls.Add($hero)
function New-Caption($parent,$text,$x,$y,$font,$color) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text
    $l.AutoSize = $true
    $l.Location = New-Object Drawing.Point($x,$y)
    $l.BackColor = 'Transparent'
    $l.ForeColor = $color
    $l.Font = $font
    $parent.Controls.Add($l)
    return $l
}
$bold = New-Object Drawing.Font('Segoe UI Semibold',10)
$gameTitle = New-Caption $hero 'San Andreas' 21 15 (New-Object Drawing.Font('Segoe UI Semibold',24)) $colText
$buildLine = New-Caption $hero 'SA:COOP  /  Выберите папку игры' 25 65 $fontMain $colText
function Set-Primary($button) {
    $button.BackColor = $colAccent
    $button.ForeColor = $colBack
    $button.Font = $bold
    $button.FlatAppearance.BorderSize = 0
    $button.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(255,209,127)
    $button.FlatAppearance.MouseDownBackColor = [Drawing.Color]::FromArgb(239,154,66)
}
$hero.Controls.Add($btnPlay)
$btnPlay.Location = New-Object Drawing.Point(26,107)
$btnPlay.Size = New-Object Drawing.Size(213,46)
$btnPlay.Anchor = 'Top, Left'
$btnPlay.Text = '▶   Запустить игру'
Set-Primary $btnPlay
$logTitle = New-Caption $form 'Журнал запуска' 22 397 $bold $colText
$copyLog = New-DarkButton 'Копировать журнал' 658 388 178 'Top, Right'
$saveReport = New-DarkButton 'Диагностика ZIP' 484 388 166 'Top, Right'
$tip.SetToolTip($copyLog,'Скопировать журнал окна, логи игры и сведения о ПК. Проверьте личные данные перед отправкой.')
$tip.SetToolTip($saveReport,'Сохранить тот же отчёт в ZIP и показать в проводнике. Ничего не отправляется.')
$script:reportWorker = $null
$reportTimer = New-Object Windows.Forms.Timer
$reportTimer.Interval = 150
function Reset-Report {
    $reportTimer.Stop()
    if ($script:reportWorker) { $script:reportWorker.Dispose(); $script:reportWorker = $null }
    $saveReport.Enabled = $copyLog.Enabled = $true
}
function Start-Report([bool]$save) {
    if ($script:reportWorker) { return }
    $saveReport.Enabled = $copyLog.Enabled = $false
    Set-Status 'Собираю журналы и сведения о ПК…' $colDim
    try {
        $params = @{ WindowLog=$log.Text; Title=$form.Text; GameRoot='' }
        if ($SelfTest) { $params.SkipHardware = $true }
        if (Test-GameDir $txtDir.Text.Trim()) { $params.GameRoot = $txtDir.Text.Trim() }
        if ($save) { $params.ArchiveDir = Join-Path $env:LOCALAPPDATA 'GTACoopLauncher\Reports' }
        $script:reportWorker = [powershell]::Create()
        [void]$script:reportWorker.AddCommand((Join-Path $PSScriptRoot 'Diagnostics.ps1')).AddParameters($params)
        $script:reportTask = $script:reportWorker.BeginInvoke()
        $reportTimer.Start()
    } catch { Reset-Report; Set-Status 'Не удалось начать диагностику.' $colRed }
}
$copyLog.Add_Click({ Start-Report $false })
$saveReport.Add_Click({ Start-Report $true })
$reportTimer.Add_Tick({
    if (!$script:reportTask.IsCompleted) { return }
    try {
        $result = $script:reportWorker.EndInvoke($script:reportTask)[0]
        if (!$result) { throw 'Empty report' }
        if ($result.Zip) {
            Set-Status "ZIP сохранён в %LOCALAPPDATA%\GTACoopLauncher\Reports. Файлов логов: $($result.CountFiles)." $colGreen
            Start-Process explorer.exe -ArgumentList ('/select,"' + $result.Zip + '"')
        } elseif ($SelfTest) {
            $script:testReport = $result
        } else {
            try { [Windows.Forms.Clipboard]::SetText($result.Text) }
            catch { Set-Status 'Буфер обмена занят. Повторите копирование или сохраните ZIP.' $colYellow; return }
            Set-Status "Отчёт скопирован. Файлов логов: $($result.CountFiles). Проверьте личные данные перед отправкой." $colGreen
        }
    } catch { Set-Status "Ошибка диагностики: $($_.Exception.Message)" $colRed }
    finally { Reset-Report }
})
$script:scareActive=$false
$script:scareRandom=New-Object System.Random
$scareClock=New-Object Windows.Forms.Timer
$scareClock.Interval=1000
$scareEnd=New-Object Windows.Forms.Timer
$scareEnd.Interval=5700
$scareImage=[Drawing.Image]::FromFile((Join-Path $PSScriptRoot 'scare.png'))
$script:overlays=@()
$script:scareSound=$null
function Stop-Scare {
    $scareEnd.Stop()
    $script:scareActive=$false
    if($script:scareSound){$script:scareSound.Stop()}
    foreach($screenWindow in $script:overlays){$screenWindow.Dispose()}
    $script:overlays=@()
}
function Start-Scare {
    if($script:scareActive -or !$form.Visible -or !$form.Enabled){return}
    $script:scareActive=$true
    try {
        foreach($display in [Windows.Forms.Screen]::AllScreens){
            $overlay=New-Object Windows.Forms.Form
            $script:overlays+= $overlay
            $overlay.FormBorderStyle='None'
            $overlay.ShowInTaskbar=$false
            $overlay.StartPosition='Manual'
            $overlay.AutoScaleMode='None'
            $overlay.Bounds=$display.Bounds
            $overlay.BackColor=[Drawing.Color]::Black
            $overlay.BackgroundImage=$scareImage
            $overlay.BackgroundImageLayout='Stretch'
            $overlay.TopMost=$true
            $overlay.KeyPreview=$true
            $overlay.Add_KeyDown({param($sender,$e) if($e.KeyCode -eq 'Escape'){$e.SuppressKeyPress=$true;Stop-Scare}})
            $overlay.Add_Click({Stop-Scare})
            $overlay.Add_FormClosed({if($script:scareActive){Stop-Scare}})
            $overlay.Show()
        }
        $scareEnd.Start()
        if($script:scareSound){$script:scareSound.Play()}
    } catch {Stop-Scare}
}
$scareClock.Add_Tick({if($script:scareRandom.Next(50000) -eq 0){Start-Scare}})
$scareEnd.Add_Tick({Stop-Scare})

$form.Add_Shown({
    if(!$SelfTest){
        try{
            Add-Type -AssemblyName PresentationCore
            $script:scareSound=New-Object System.Windows.Media.MediaPlayer
            $script:scareSound.Volume=0.25
            $script:scareSound.Open([uri](Join-Path $PSScriptRoot 'scare.mp3'))
        }catch{$script:scareSound=$null}
        $scareClock.Start()
    }
})
$form.Add_FormClosed({
    $scareClock.Stop()
    Stop-Scare
    if($script:scareSound){$script:scareSound.Close()}
    $scareImage.Dispose()
    $scareEnd.Dispose()
    $scareClock.Dispose()
})

$form.KeyPreview = $true
$form.Add_KeyDown({
    param($sender,$eventArgs)
    if($script:scareActive -and $eventArgs.KeyCode -eq 'Escape'){$eventArgs.SuppressKeyPress=$true;Stop-Scare;return}
    if ($modsPanel.Visible -and $eventArgs.Control -and $eventArgs.KeyCode -eq 'F') {
        $eventArgs.SuppressKeyPress = $true
        [void]$search.Focus()
        $search.SelectAll()
    } elseif ($modsPanel.Visible -and $eventArgs.KeyCode -eq 'Escape') {
        $eventArgs.SuppressKeyPress = $true
        if ($search.TextLength -or $offOnly.Checked) { $clearFilter.PerformClick() }
        else { $homeTab.PerformClick() }
    } elseif ($modsPanel.Visible -and $eventArgs.Control -and $eventArgs.KeyCode -eq 'S') {
        $eventArgs.SuppressKeyPress = $true
        $applyMods.PerformClick()
    }
})

$homeTab = New-DarkButton 'Запуск' 524 17 132 'Top, Right'
$modsTab = New-DarkButton 'Менеджер модов' 656 17 180 'Top, Right'
foreach($tab in @($homeTab,$modsTab)){
    $tab.FlatAppearance.BorderSize=0
    $tab.Cursor=[Windows.Forms.Cursors]::Hand
    $tab.Font=New-Object Drawing.Font('Segoe UI Semibold',10)
    $tab.Add_Paint({
        param($s,$e)
        if($s.Tag -eq 'current'){
            $e.Graphics.FillRectangle([Drawing.Brushes]::Orange,0,($s.Height-3),$s.Width,3)
        }
    })
}
function Select-PageStyle($selected,$other){
    $selected.Tag='current'
    $selected.BackColor=[Drawing.Color]::FromArgb(41,51,71)
    $selected.ForeColor=$colAccent
    $other.Tag=''
    $other.BackColor=$form.BackColor
    $other.ForeColor=$colDim
    $selected.Invalidate()
    $other.Invalidate()
}
Select-PageStyle $homeTab $modsTab
$modsPanel = New-Object Windows.Forms.Panel
$modsPanel.Location = New-Object Drawing.Point(0,70)
$modsPanel.Size = New-Object Drawing.Size(860,518)
$modsPanel.Anchor = 'Top, Bottom, Left, Right'
$modsPanel.Visible = $false
$form.Controls.Add($modsPanel)
$modsPanel.BringToFront()
$mainControls = @($lblDir,$txtDir,$btnBrowse,$btnCheck,$btnUpdate,$btnFix,$hero,$log,$logTitle,$copyLog,$saveReport)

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
    $list.Location = New-Object Drawing.Point($x,94)
    $list.Size = New-Object Drawing.Size($width,336)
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
$folderTitle = New-ModLabel 'Папки Mod Loader' 24 66
$asiTitle = New-ModLabel 'Плагины ASI' 392 66
$folderList = New-ModList 24 354 'Top, Bottom, Left'
$asiList = New-ModList 392 444 'Top, Bottom, Left, Right'
$modHint = New-ModLabel 'Галочка разрешает загрузку. Отключение папки выключает и её плагины.' 24 441
$modHint.Anchor = 'Bottom, Left'
$allMods = New-DarkButton 'Включить всё' 24 475 144 'Bottom, Left'
$resetMods = New-DarkButton 'Сбросить правки' 180 475 162 'Bottom, Left'
$applyMods = New-DarkButton 'Применить' 641 475 195 'Bottom, Right'
Set-Primary $applyMods
foreach ($control in @($allMods,$resetMods,$applyMods)) { $modsPanel.Controls.Add($control) }
$script:selection = $null
$script:modApi = $null
$searchLabel = New-ModLabel 'Поиск' 24 19
$search = New-Object Windows.Forms.TextBox
$search.BackColor = $colPanel
$search.ForeColor = $colText
$search.BorderStyle = 'FixedSingle'
$search.Location = New-Object Drawing.Point(87,17)
$search.Width = 270
$modsPanel.Controls.Add($search)
$offOnly = New-Object Windows.Forms.CheckBox
$offOnly.Location = New-Object Drawing.Point(393,16)
$offOnly.Text = 'Только отключённые'
$offOnly.AutoSize = $true
$modsPanel.Controls.Add($offOnly)
$clearFilter = New-DarkButton 'Сбросить фильтры' 641 10 195 'Top, Right'
$modsPanel.Controls.Add($clearFilter)
$script:rendering = $false
$script:dirtyCount = 0

function Update-ModCounts {
    $count = 0
    $foldersOn = 0
    $asiOn = 0
    foreach ($key in $script:folders.Keys) {
        if ($script:folders[$key]) { $foldersOn++ }
        if ($script:folders[$key] -ne ($key -notin $script:selection.Disabled)) { $count++ }
    }
    foreach ($key in $script:plugins.Keys) {
        if ($script:plugins[$key]) { $asiOn++ }
        if ($script:plugins[$key] -ne $script:selection.Plugins[$key]) { $count++ }
    }
    $script:dirtyCount = $count
    $folderTitle.Text = "Папки Mod Loader    $foldersOn / $($script:folders.Count)"
    $asiTitle.Text = "Плагины ASI    $asiOn / $($script:plugins.Count)"
    $applyMods.Enabled = $count -gt 0
    $resetMods.Enabled = $count -gt 0
    $applyMods.Text = if ($count) { "Применить  ($count)" } else { 'Применить' }
    $modHint.Text = if (!$folderList.Items.Count -and !$asiList.Items.Count) { 'Нет совпадений. Сбросьте фильтры или проверьте папку игры.' }
        elseif ($count) { "Изменений: $count. Сохраните выбор перед запуском игры." }
        else { 'Галочка разрешает загрузку. Отключение папки выключает и её плагины.' }
}

function Render-ModList {
    if (!$script:selection) { return }
    $script:rendering = $true
    $folderList.BeginUpdate()
    $asiList.BeginUpdate()
    try {
        $folderList.Items.Clear()
        $asiList.Items.Clear()
        $filter = $search.Text.Trim()
        foreach ($name in $script:selection.Folders) {
            if ($name.IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -lt 0 -or ($offOnly.Checked -and $script:folders[$name])) { continue }
            [void]$folderList.Items.Add($name,[bool]$script:folders[$name])
        }
        $script:asiKeys = @($script:plugins.Keys | Where-Object {
            $_.IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -ge 0 -and (!$offOnly.Checked -or !$script:plugins[$_])
        } | Sort-Object)
        foreach ($key in $script:asiKeys) {
            $label = [IO.Path]::GetFileName($key)
            if ($key.Contains('/')) { $label += '  ·  ' + ($key.Split('/')[-2]) }
            [void]$asiList.Items.Add($label,[bool]$script:plugins[$key])
        }
    } finally { $folderList.EndUpdate(); $asiList.EndUpdate(); $script:rendering = $false }
    Update-ModCounts
}
$search.Add_TextChanged({ Render-ModList })
$offOnly.Add_CheckedChanged({ Render-ModList })
$clearFilter.Add_Click({ $search.Clear(); $offOnly.Checked = $false; $search.Focus() | Out-Null })
$folderList.Add_ItemCheck({
    param($sender,$eventArgs)
    if ($script:rendering) { return }
    $script:folders[$sender.Items[$eventArgs.Index]] = $eventArgs.NewValue -eq 'Checked'
    Update-ModCounts
    if ($offOnly.Checked) { [void]$form.BeginInvoke([Action]{ Render-ModList }) }
})
$asiList.Add_ItemCheck({
    param($sender,$eventArgs)
    if ($script:rendering) { return }
    $script:plugins[$script:asiKeys[$eventArgs.Index]] = $eventArgs.NewValue -eq 'Checked'
    Update-ModCounts
    if ($offOnly.Checked) { [void]$form.BeginInvoke([Action]{ Render-ModList }) }
})
function Confirm-Discard {
    if (!$script:dirtyCount) { return $true }
    return [Windows.Forms.MessageBox]::Show($form,'Отменить несохранённые изменения модов?', 'Менеджер модов','YesNo','Question','Button2') -eq 'Yes'
}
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
        $script:folders = @{}
        foreach ($name in $script:selection.Folders) { $script:folders[$name] = $name -notin $script:selection.Disabled }
        $script:plugins = $script:selection.Plugins.Clone()
        Render-ModList
        Set-Status 'Ядро SA:COOP, CLEO, MoonLoader и Mod Loader защищены.' $colDim
    } catch { Set-Status $_.Exception.Message $colRed }
}
$modsTab.Add_Click({
    if ($modsPanel.Visible) { return }
    $script:selection = $null
    $search.Clear()
    $offOnly.Checked = $false
    $modsPanel.Visible = $true
    $homeTab.ForeColor = $colText
    Select-PageStyle $modsTab $homeTab
    foreach ($b in $mainControls) { $b.Visible = $false }
    $chkLocal.Visible = $false
    Load-ModList
})
$homeTab.Add_Click({
    if (!$modsPanel.Visible) { return }
    if (!(Confirm-Discard)) { return }
    $script:dirtyCount = 0
    $modsPanel.Visible = $false
    foreach ($b in $mainControls) { $b.Visible = $true }
    $chkLocal.Visible = [bool]$script:ProjectRoot
    $homeTab.ForeColor = $colAccent
    Select-PageStyle $homeTab $modsTab
    Update-Buttons
    Show-BuildInfo
})
$resetMods.Add_Click({ Load-ModList })
$allMods.Add_Click({
    if (!$script:selection) { return }
    foreach ($key in @($script:folders.Keys)) { $script:folders[$key] = $true }
    foreach ($key in @($script:plugins.Keys)) { $script:plugins[$key] = $true }
    Render-ModList
})
$applyMods.Add_Click({
    if (!$script:selection) { return }
    try {
        $off = @($script:selection.Folders | Where-Object { !$script:folders[$_] })
        $enabled = $script:plugins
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
    $btnPlay.Text = if ($script:GameProcess) { 'Игра запущена' } elseif ($script:Job) { 'Подождите…' } else { '▶   Запустить игру' }
    $btnBrowse.Enabled = -not $busy
    $modsTab.Enabled = !$busy -and $ok
    $txtDir.ReadOnly   = $busy
    $chkLocal.Enabled  = -not $busy
    $btnCheck.Enabled  = (-not $busy) -and $ok
    $btnFix.Enabled = (-not $busy) -and $ok
    $canCancel = $null -ne $script:CancelSignal
    $btnUpdate.Text = if (!$canCancel) { 'Обновить' } elseif ($script:CancelSignal.WaitOne(0)) { 'Отмена…' } else { 'Отменить' }
    $btnUpdate.Enabled = (!$busy -and $ok) -or ($canCancel -and !$script:CancelSignal.WaitOne(0))
    if ($canCancel) { $tip.SetToolTip($btnUpdate,'Остановить операцию и вернуть файлы в прежнее состояние.') }
    else { $tip.SetToolTip($btnUpdate,'Применить обновление. Прежние версии файлов сохраняются в CoopLauncher\backup.') }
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
    elseif ($Line -match '^(Загрузка общей базы модов|Проверка |Получение списка|Применение изменений|Для файла )') {
        $progress.Style = 'Marquee'
        $progress.MarqueeAnimationSpeed = 30
        Set-Status $Line $colCyan
    }
    elseif ($Line -match '^(Загрузка|Распаковка|Копирование) (.+)$') {
        $script:Loaded++
        if ($script:PlanTotal -gt 0) {
            $progress.Style = 'Continuous'
            $progress.Maximum = $script:PlanTotal
            $progress.Value = [Math]::Min($script:Loaded, $script:PlanTotal)
        }
        Set-Status ("{0} {1} из {2}: {3}" -f $Matches[1], $script:Loaded, $script:PlanTotal, $Matches[2]) $colCyan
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
        if ($LauncherDir) { $argList += @('-BaseArchiveDir',(ConvertTo-QuotedPath $LauncherDir)) }
        if ($Kind -ne 'fix') {
            $name = 'CoopCancel'+[guid]::NewGuid().ToString('N')
            $script:CancelSignal = [Threading.EventWaitHandle]::new($false,'ManualReset',$name)
            $argList += @('-CancelEvent',$name)
        }
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $job.Start($psExe, ($argList -join ' '))
    } catch {
        if ($script:CancelSignal) { $script:CancelSignal.Dispose(); $script:CancelSignal = $null }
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

function Request-JobCancel {
    if (!$script:CancelSignal) { return }
    [void]$script:CancelSignal.Set()
    Update-Buttons
    Set-Status 'Отмена… Дождитесь завершения отката.' $colYellow
}

function Complete-LauncherJob {
    $timer.Stop()
    $code = $script:Job.ExitCode
    $kind = $script:JobKind
    $requested = $script:CancelSignal -and $script:CancelSignal.WaitOne(0)
    if ($script:CancelSignal) { $script:CancelSignal.Dispose(); $script:CancelSignal = $null }
    $c = $script:Counts
    $script:Job = $null
    $script:JobKind = $null
    $progress.Visible = $false
    $progress.Style = 'Continuous'
    Update-Buttons
    if ($kind -eq 'update' -or $kind -eq 'play') { Show-BuildInfo }

    $extra = @()
    if ($c.conflicts -gt 0) { $extra += "конфликтов: $($c.conflicts)" }
    if ($c.warnings  -gt 0) { $extra += "предупреждений: $($c.warnings)" }
    $tail = ''
    if ($extra.Count -gt 0) { $tail = ' (' + ($extra -join ', ') + ')' }

    if ($code -eq 2) {
        Set-Status 'Отменено. Файлы модов остались в прежнем состоянии.' $colYellow
        return
    }
    if ($code -eq 0) {
        $script:NeedsRepair = ($kind -eq 'fix' -or $c.conflicts -gt 0 -or ($kind -eq 'check' -and $c.plan -gt 0))
        if ($requested) {
            Set-Status 'Операция завершилась до получения отмены. Игра не запускалась.' $colYellow
            return
        }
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
    if ($script:CancelSignal -and $script:CancelSignal.WaitOne(0)) { Set-Status 'Отмена… Дождитесь завершения отката.' $colYellow }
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

$script:videoRoll=New-Object Random
$btnBrowse.Add_Click({
    $openClip=($script:videoRoll.Next(2) -eq 1)
    if($openClip){
        try { Start-Process 'https://www.youtube.com/watch?v=ypPcjw4pKBc' -ErrorAction Stop }
        catch { Set-Status 'Не удалось открыть видео в браузере.' $colDim }
        return
    }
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
    $buildLine.Text = if ($installed) { "SA:COOP   /   Сборка $($installed.Version)   /   Файлов: $($installed.Count)" } else { 'SA:COOP   /   Первая установка' }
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
    if(!$SelfTest){
        $script:video=$null
        try {
            foreach($assembly in 'Microsoft.Web.WebView2.Core','Microsoft.Web.WebView2.WinForms','HeroVideo'){
                [void][Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot "$assembly.dll"))
            }
            $script:video=New-Object HeroVideo
            $video.SetBounds(0,0,($hero.Width),$hero.Height)
            $video.Anchor='Left,Right,Top,Bottom'
            $hero.Controls.Add($video)
            $video.BringToFront()
            $video.StartVideo($buildLine,$btnPlay)
        } catch { if($script:video){$script:video.Dispose()} }
    }
    if ($btnPlay.Enabled) { [void]$btnPlay.Focus() }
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
$txtDir.Add_TextChanged({ $buildLine.Text = 'SA:COOP   /   Выберите папку игры'; $script:NeedsRepair = $false; Update-Buttons; Save-GameFolder })
$txtDir.Add_Leave({ Show-BuildInfo })
$btnFix.Add_Click({ Start-LauncherJob 'fix' })
$btnCheck.Add_Click({ Start-LauncherJob 'check' })
$btnUpdate.Add_Click({
    if ($script:Job) { Request-JobCancel }
    else { Start-LauncherJob 'update' }
})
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
    if ($modsPanel.Visible -and !(Confirm-Discard)) { $e.Cancel = $true; return }
    if ($script:Job) {
        if ($script:CancelSignal) {
            $e.Cancel = $true
            if (!$script:CancelSignal.WaitOne(0) -and [Windows.Forms.MessageBox]::Show($form,'Отменить операцию и дождаться отката в этом окне?', 'GTA Co-op Launcher','YesNo','Question') -eq 'Yes') {
                Request-JobCancel
            }
        } elseif ($script:JobKind -ne 'check') {
            [void][Windows.Forms.MessageBox]::Show($form, 'Дождитесь окончания обновления: прерывание может оставить файлы мода в промежуточном состоянии.', 'GTA Co-op Launcher', 'OK', 'Warning')
        }
        $e.Cancel = $true
    }
})

# ------------------------------------------------------------ старт ---------

# Папка игры параметр -GameDir, затем папка, где лежит окно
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
            [IO.File]::WriteAllText("$fake\cleo.log",'test diagnostic')
            Start-Report $false
            $deadline = (Get-Date).AddSeconds(25)
            while ($script:reportWorker -and (Get-Date) -lt $deadline) {
                [Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 30
            }
            if ($script:testReport.Text -notmatch 'test diagnostic' -or !$copyLog.Enabled) { throw 'Diagnostics failed' }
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
            [IO.File]::Delete("$fake\cleo.log")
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
    if ($btnFix.Right -gt $chkLocal.Left) { throw 'Button overlap' }
} else { [void]$form.ShowDialog() }
Reset-Report
$reportTimer.Dispose()
$versionTimer.Dispose()
if ($script:VersionClient) { $script:VersionClient.CancelAsync(); $script:VersionClient.Dispose() }
$skyline.Dispose()
$gameTimer.Dispose()
if ($script:GameProcess) { $script:GameProcess.Dispose() }
$timer.Dispose()
$form.Dispose()
