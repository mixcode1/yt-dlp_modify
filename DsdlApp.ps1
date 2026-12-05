# dsdl GUI app (Peach Flow, light theme): paste a URL, it queues and downloads
# one at a time, with a collapsible console-style log panel. Settings
# (folder/resolution/Vimeo login) persist across restarts. Visual reference:
# dsdl-peach-flow.html. Install with Install-DsdlApp.ps1 (install.bat).
# -InitialUrl: optionally queue a URL as soon as the window opens.
param([string]$InitialUrl)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ---------------------------------------------------------------------------
# Custom painted controls. Each one fills its whole rectangle with its own
# BackColor (the surface it sits on) BEFORE drawing its rounded shape, so the
# corners outside the rounded path always match the background - never black.
# C# so OnPaint is reliable on Windows PowerShell 5.1 / .NET 4.
# ---------------------------------------------------------------------------
if (-not ('Dsdl.RoundButton' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace Dsdl {

    public static class Gfx {
        public static GraphicsPath Round(Rectangle r, int radius) {
            int d = radius * 2;
            GraphicsPath p = new GraphicsPath();
            if (d > r.Width) d = r.Width;
            if (d > r.Height) d = r.Height;
            if (d <= 0) { p.AddRectangle(r); p.CloseFigure(); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }
    }

    // Rounded button. Primary = filled accent with white text; otherwise a
    // white button with a hairline border. BackColor is the surface behind it.
    public class RoundButton : Button {
        public int Radius = 5;
        public bool Primary = false;
        public Color Accent = ColorTranslator.FromHtml("#b8430b");
        public Color AccentHover = ColorTranslator.FromHtml("#973708");
        public Color BorderColor = ColorTranslator.FromHtml("#cfc5bd");
        public Color HoverFill = ColorTranslator.FromHtml("#fff4ea");
        public Color HoverBorder = ColorTranslator.FromHtml("#ba8060");
        private bool _hover = false;
        public RoundButton() {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint |
                     ControlStyles.OptimizedDoubleBuffer, true);
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            FlatAppearance.MouseOverBackColor = Color.Transparent;
            FlatAppearance.MouseDownBackColor = Color.Transparent;
            BackColor = Color.White;
        }
        protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            using (SolidBrush bg = new SolidBrush(BackColor)) g.FillRectangle(bg, ClientRectangle);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = ClientRectangle; r.Width -= 1; r.Height -= 1;
            using (GraphicsPath p = Gfx.Round(r, Radius)) {
                if (Primary) {
                    using (SolidBrush br = new SolidBrush(_hover ? AccentHover : Accent)) g.FillPath(br, p);
                } else {
                    using (SolidBrush br = new SolidBrush(_hover ? HoverFill : Color.White)) g.FillPath(br, p);
                    using (Pen pen = new Pen(_hover ? HoverBorder : BorderColor, 1f)) g.DrawPath(pen, p);
                }
            }
            Color fg = Primary ? Color.White : ForeColor;
            TextRenderer.DrawText(g, Text, Font, ClientRectangle, fg,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
        }
    }

    // Rounded white field hosting a borderless TextBox.
    public class FieldBox : Panel {
        public int Radius = 5;
        public Color Border = ColorTranslator.FromHtml("#cfc5bd");
        public TextBox Inner;
        public FieldBox() {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint |
                     ControlStyles.OptimizedDoubleBuffer, true);
            BackColor = Color.White;
            Inner = new TextBox();
            Inner.BorderStyle = BorderStyle.None;
            Inner.BackColor = Color.White;
            Controls.Add(Inner);
        }
        protected override void OnResize(EventArgs e) {
            base.OnResize(e);
            int pad = 8;
            Inner.Left = pad;
            Inner.Width = Width - pad * 2;
            Inner.Top = Math.Max(1, (Height - Inner.Height) / 2);
        }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            using (SolidBrush bg = new SolidBrush(BackColor)) g.FillRectangle(bg, ClientRectangle);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = ClientRectangle; r.Width -= 1; r.Height -= 1;
            using (GraphicsPath p = Gfx.Round(r, Radius)) {
                using (SolidBrush b = new SolidBrush(Color.White)) g.FillPath(b, p);
                using (Pen pen = new Pen(Border, 1f)) g.DrawPath(pen, p);
            }
        }
    }

    // Rounded pill badge. BackColor is the row surface behind it.
    public class Pill : Control {
        public Color Fill = ColorTranslator.FromHtml("#eeeae6");
        public Color Text2 = ColorTranslator.FromHtml("#514941");
        public Pill() {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint |
                     ControlStyles.OptimizedDoubleBuffer, true);
            BackColor = Color.White;
        }
        public void SetState(Color fill, Color text) { Fill = fill; Text2 = text; Invalidate(); }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            using (SolidBrush bg = new SolidBrush(BackColor)) g.FillRectangle(bg, ClientRectangle);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Size ts = TextRenderer.MeasureText(g, Text, Font);
            int pillW = Math.Min(Width - 1, ts.Width + 16);
            int pillH = Math.Min(Height - 1, 18);
            Rectangle r = new Rectangle(0, (Height - pillH) / 2, pillW, pillH);
            using (GraphicsPath p = Gfx.Round(r, pillH / 2)) {
                using (SolidBrush b = new SolidBrush(Fill)) g.FillPath(b, p);
            }
            TextRenderer.DrawText(g, Text, Font, r, Text2,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        }
    }

    // Rounded progress bar. BackColor is the surface behind it.
    public class ProgressRound : Control {
        private int _value = 0;
        public Color Track = ColorTranslator.FromHtml("#fae1d1");
        public Color FillColor = ColorTranslator.FromHtml("#d45a17");
        public ProgressRound() {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint |
                     ControlStyles.OptimizedDoubleBuffer, true);
            BackColor = Color.White;
        }
        public int Value {
            get { return _value; }
            set { int v = value; if (v < 0) v = 0; if (v > 100) v = 100; _value = v; Invalidate(); }
        }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            using (SolidBrush bg = new SolidBrush(BackColor)) g.FillRectangle(bg, ClientRectangle);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            int h = 5;
            Rectangle r = new Rectangle(0, (Height - h) / 2, Width - 1, h);
            int rad = h / 2;
            using (GraphicsPath p = Gfx.Round(r, rad)) {
                using (SolidBrush b = new SolidBrush(Track)) g.FillPath(b, p);
            }
            int w = (int)(r.Width * (_value / 100.0));
            if (w > 2) {
                Rectangle fr = new Rectangle(r.X, r.Y, w, h);
                using (GraphicsPath p = Gfx.Round(fr, rad))
                using (SolidBrush b = new SolidBrush(FillColor)) g.FillPath(b, p);
            }
        }
    }

    // Rounded card with a colored header band (peach for the queue), header
    // text drawn clipped to the rounded top corners.
    public class HeaderCard : Panel {
        public int Radius = 7;
        public int HeaderHeight = 30;
        public Color Body = Color.White;
        public Color Border = ColorTranslator.FromHtml("#edc4ac");
        public Color HeaderFill = ColorTranslator.FromHtml("#ffead8");
        public Color HeaderText = ColorTranslator.FromHtml("#773309");
        public string HeaderString = "";
        public HeaderCard() {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint |
                     ControlStyles.OptimizedDoubleBuffer, true);
            BackColor = Color.White;
        }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            using (SolidBrush bg = new SolidBrush(BackColor)) g.FillRectangle(bg, ClientRectangle);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = ClientRectangle; r.Width -= 1; r.Height -= 1;
            using (GraphicsPath p = Gfx.Round(r, Radius)) {
                Region old = g.Clip;
                g.SetClip(p, CombineMode.Replace);
                using (SolidBrush b = new SolidBrush(Body)) g.FillRectangle(b, r);
                Rectangle hb = new Rectangle(r.X, r.Y, r.Width, HeaderHeight);
                using (SolidBrush b = new SolidBrush(HeaderFill)) g.FillRectangle(b, hb);
                using (Pen pen = new Pen(Border, 1f)) g.DrawLine(pen, r.X, r.Y + HeaderHeight, r.Right, r.Y + HeaderHeight);
                g.Clip = old;
                using (Pen pen = new Pen(Border, 1f)) g.DrawPath(pen, p);
            }
            Rectangle tr = new Rectangle(10, 0, Width - 20, HeaderHeight);
            using (Font f = new Font(Font, FontStyle.Bold))
                TextRenderer.DrawText(g, HeaderString, f, tr, HeaderText,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
        }
    }
}
'@
}

$script:ModuleDirectory = $PSScriptRoot
if ([string]::IsNullOrEmpty($script:ModuleDirectory)) {
    $script:ModuleDirectory = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
}
$script:WrapperScript = Join-Path $script:ModuleDirectory 'Invoke-DsdlDownload.ps1'
$script:SettingsPath = Join-Path $script:ModuleDirectory 'app-settings.json'
$script:IconPath = Join-Path $script:ModuleDirectory 'dsdl.ico'

$script:Pending = New-Object System.Collections.Generic.Queue[object]
$script:CurrentProcess = $null
$script:CurrentItem = $null
$script:CurrentSubscriptionIds = @()
$global:DsdlLogQueue = New-Object System.Collections.Concurrent.ConcurrentQueue[string]

# Palette (from dsdl-peach-flow.html)
$C_Ink    = [System.Drawing.ColorTranslator]::FromHtml('#27221f')
$C_Muted  = [System.Drawing.ColorTranslator]::FromHtml('#65584f')
$C_Accent = [System.Drawing.ColorTranslator]::FromHtml('#b8430b')
$C_Media  = [System.Drawing.ColorTranslator]::FromHtml('#9b4315')
$C_RowAlt = [System.Drawing.ColorTranslator]::FromHtml('#fbe4d2')   # stronger alternating row tint
$C_Row    = [System.Drawing.Color]::White
$C_RowLine = [System.Drawing.ColorTranslator]::FromHtml('#ecd6c4')  # row separator
$C_Del    = [System.Drawing.ColorTranslator]::FromHtml('#d64545')   # delete X
$C_ComboBg = [System.Drawing.ColorTranslator]::FromHtml('#f4ebe2')  # dropdown fill so the region is visible

$Font_UI     = New-Object System.Drawing.Font('Malgun Gothic', 9.5)
$Font_UIBold = New-Object System.Drawing.Font('Malgun Gothic', 9.5, [System.Drawing.FontStyle]::Bold)
$Font_Label  = New-Object System.Drawing.Font('Malgun Gothic', 9.5, [System.Drawing.FontStyle]::Bold)
$Font_Pill   = New-Object System.Drawing.Font('Malgun Gothic', 8.5, [System.Drawing.FontStyle]::Bold)
$Font_Name   = New-Object System.Drawing.Font('Malgun Gothic', 9.5)
$Font_Head   = New-Object System.Drawing.Font('Malgun Gothic', 8.5, [System.Drawing.FontStyle]::Bold)
$Font_Small  = New-Object System.Drawing.Font('Malgun Gothic', 8.5, [System.Drawing.FontStyle]::Bold)
$Font_Log    = New-Object System.Drawing.Font('Consolas', 9)
$Font_Icon   = New-Object System.Drawing.Font('Segoe MDL2 Assets', 10)
$Font_Del    = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)

# ---------------------------------------------------------------------------
# Windows command-line argument quoting (CommandLineToArgvW rules).
# ---------------------------------------------------------------------------
function ConvertTo-EscapedArgument {
    param([string]$Value)
    if ($null -eq $Value) { $Value = '' }
    if ($Value -eq '') { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    return '"' + $escaped + '"'
}

# ---------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------
function Get-DefaultSettings {
    @{
        DownloadDirectory = Join-Path ([Environment]::GetFolderPath('MyVideos')) 'yt-dlp'
        Resolution        = 'best'
        Browser           = 'auto'
    }
}

function Load-AppSettings {
    $defaults = Get-DefaultSettings
    if (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf) {
        try {
            $saved = Get-Content -LiteralPath $script:SettingsPath -Raw | ConvertFrom-Json
            foreach ($key in @('DownloadDirectory', 'Resolution', 'Browser')) {
                if ($saved.PSObject.Properties.Name -contains $key -and ![string]::IsNullOrWhiteSpace($saved.$key)) {
                    $defaults[$key] = $saved.$key
                }
            }
        }
        catch { }
    }
    return $defaults
}

function Save-AppSettings {
    $settings = @{
        DownloadDirectory = $script:TxtFolder.Text
        Resolution        = $script:CmbResolution.SelectedItem.Value
        Browser           = $script:CmbBrowser.SelectedItem.Value
    }
    try {
        New-Item -ItemType Directory -Path $script:ModuleDirectory -Force -ErrorAction SilentlyContinue | Out-Null
        $settings | ConvertTo-Json | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8
    }
    catch { }
}

# ---------------------------------------------------------------------------
# Log panel
# ---------------------------------------------------------------------------
function Add-LogLine {
    param([string]$Text)
    $rtb = $script:RtbLog
    $tagColors = @{
        '[정보]' = [System.Drawing.ColorTranslator]::FromHtml('#e3c7ad')
        '[전송]' = [System.Drawing.ColorTranslator]::FromHtml('#ffad78')
        '[병합]' = [System.Drawing.ColorTranslator]::FromHtml('#e3c7ad')
        '[완료]' = [System.Drawing.ColorTranslator]::FromHtml('#a7e4a9')
        '[오류]' = [System.Drawing.ColorTranslator]::FromHtml('#ff9b8f')
        '[실패]' = [System.Drawing.ColorTranslator]::FromHtml('#ff9b8f')
    }
    $start = $rtb.TextLength
    $rtb.AppendText($Text + "`r`n")
    foreach ($tag in $tagColors.Keys) {
        $idx = $Text.IndexOf($tag)
        if ($idx -ge 0) {
            $rtb.Select($start + $idx, $tag.Length)
            $rtb.SelectionColor = $tagColors[$tag]
        }
    }
    $rtb.Select($rtb.TextLength, 0)
    $rtb.SelectionColor = $rtb.ForeColor
    $rtb.ScrollToCaret()
}

# ---------------------------------------------------------------------------
# Queue
# ---------------------------------------------------------------------------
function Set-ItemState {
    param($Item, [string]$State)
    $Item.State = $State
    $pill = $Item.Pill
    switch ($State) {
        '다운로드 중' { $pill.SetState([System.Drawing.ColorTranslator]::FromHtml('#ffe6d3'), [System.Drawing.ColorTranslator]::FromHtml('#8b3308')); $pill.Text = '다운로드 중' }
        '대기'       { $pill.SetState([System.Drawing.ColorTranslator]::FromHtml('#eeeae6'), [System.Drawing.ColorTranslator]::FromHtml('#514941')); $pill.Text = '대기' }
        '완료'       { $pill.SetState([System.Drawing.ColorTranslator]::FromHtml('#e5f1e5'), [System.Drawing.ColorTranslator]::FromHtml('#28613b')); $pill.Text = '완료 ✓' }
        '실패'       { $pill.SetState([System.Drawing.ColorTranslator]::FromHtml('#f7d2d2'), [System.Drawing.ColorTranslator]::FromHtml('#c0392b')); $pill.Text = '실패' }
    }
    $Item.Progress.Visible = ($State -eq '다운로드 중')
    $Item.PercentLabel.Visible = ($State -eq '다운로드 중')
    $Item.Row.Invalidate($true)
    Update-QueueHeader
}

function Update-QueueHeader {
    $count = $script:RowsHost.Controls.Count
    $script:QueueCard.HeaderString = "Download Queue ($count)"
    $script:QueueCard.Invalidate()
}

function Set-RowSurface {
    param($Item, $Color)
    $Item.Row.BackColor = $Color
    foreach ($c in @($Item.Media, $Item.TitleLabel, $Item.PercentLabel, $Item.DeleteButton)) {
        if ($c) { $c.BackColor = $Color }
    }
    $Item.Pill.BackColor = $Color
    $Item.Progress.BackColor = $Color
    $Item.Pill.Invalidate(); $Item.Progress.Invalidate(); $Item.Row.Invalidate($true)
}

# Re-apply alternating row colors in visual (top-to-bottom) order.
function Update-RowStripes {
    $rows = @($script:RowsHost.Controls | Sort-Object { $_.Top })
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $it = $rows[$i].Tag
        if ($it) {
            $col = if ($i % 2 -eq 1) { $C_RowAlt } else { $C_Row }
            Set-RowSurface -Item $it -Color $col
        }
    }
}

function Remove-QueueItem {
    param($Item)
    if ($script:CurrentItem -and $script:CurrentItem.Id -eq $Item.Id) {
        if ($script:CurrentProcess -and !$script:CurrentProcess.HasExited) {
            try { $script:CurrentProcess.Kill() } catch { }
        }
        foreach ($id in $script:CurrentSubscriptionIds) { Unregister-Event -SourceIdentifier $id -ErrorAction SilentlyContinue }
        $script:CurrentSubscriptionIds = @()
        if ($script:CurrentProcess) { try { $script:CurrentProcess.Dispose() } catch { }; $script:CurrentProcess = $null }
        $script:CurrentItem = $null
    }
    if ($script:Pending.Count -gt 0) {
        $remaining = @($script:Pending.ToArray() | Where-Object { $_.Id -ne $Item.Id })
        $script:Pending.Clear()
        foreach ($r in $remaining) { $script:Pending.Enqueue($r) }
    }
    $script:RowsHost.Controls.Remove($Item.Row)
    $Item.Row.Dispose()
    Update-RowStripes
    Update-QueueHeader
    Start-NextDownloadIfIdle
}

function Clear-Queue {
    if ($script:CurrentProcess -and !$script:CurrentProcess.HasExited) {
        try { $script:CurrentProcess.Kill() } catch { }
    }
    foreach ($id in $script:CurrentSubscriptionIds) { Unregister-Event -SourceIdentifier $id -ErrorAction SilentlyContinue }
    $script:CurrentSubscriptionIds = @()
    if ($script:CurrentProcess) { try { $script:CurrentProcess.Dispose() } catch { }; $script:CurrentProcess = $null }
    $script:CurrentItem = $null
    $script:Pending.Clear()
    $script:RowsHost.Controls.Clear()
    Update-QueueHeader
}

function New-QueueRow {
    param([string]$Url, [string]$Title, [int]$Index)
    $surface = if ($Index % 2 -eq 1) { $C_RowAlt } else { $C_Row }
    $row = New-Object System.Windows.Forms.Panel
    $row.Height = 32
    $row.BackColor = $surface

    # bottom separator line for clear row-to-row contrast
    $sep = New-Object System.Windows.Forms.Panel
    $sep.Height = 1
    $sep.Dock = 'Bottom'
    $sep.BackColor = $C_RowLine
    $row.Controls.Add($sep)

    $media = New-Object System.Windows.Forms.Label
    $media.Text = [char]0xE714
    $media.Font = $Font_Icon
    $media.ForeColor = $C_Media
    $media.TextAlign = 'MiddleCenter'
    $media.Size = New-Object System.Drawing.Size(22, 31)
    $media.Location = New-Object System.Drawing.Point(5, 0)
    $media.BackColor = $surface
    $row.Controls.Add($media)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Title
    $lbl.Font = $Font_Name
    $lbl.ForeColor = $C_Ink
    $lbl.AutoEllipsis = $true
    $lbl.Location = New-Object System.Drawing.Point(30, 0)
    $lbl.Size = New-Object System.Drawing.Size(200, 31)
    $lbl.TextAlign = 'MiddleLeft'
    $lbl.BackColor = $surface
    $row.Controls.Add($lbl)

    $pill = New-Object Dsdl.Pill
    $pill.Font = $Font_Pill
    $pill.BackColor = $surface
    $pill.Size = New-Object System.Drawing.Size(84, 31)
    $pill.Location = New-Object System.Drawing.Point(236, 0)
    $row.Controls.Add($pill)

    $prog = New-Object Dsdl.ProgressRound
    $prog.BackColor = $surface
    $prog.Size = New-Object System.Drawing.Size(110, 31)
    $prog.Location = New-Object System.Drawing.Point(324, 0)
    $prog.Visible = $false
    $row.Controls.Add($prog)

    $pct = New-Object System.Windows.Forms.Label
    $pct.Text = '0%'
    $pct.Font = $Font_UI
    $pct.ForeColor = $C_Muted
    $pct.Size = New-Object System.Drawing.Size(40, 31)
    $pct.Location = New-Object System.Drawing.Point(440, 0)
    $pct.TextAlign = 'MiddleLeft'
    $pct.Visible = $false
    $pct.BackColor = $surface
    $row.Controls.Add($pct)

    $del = New-Object System.Windows.Forms.Label
    $del.Text = [char]0x2715   # ✕
    $del.Font = $Font_Del
    $del.ForeColor = $C_Del
    $del.TextAlign = 'MiddleCenter'
    $del.Size = New-Object System.Drawing.Size(22, 31)
    $del.Location = New-Object System.Drawing.Point(486, 0)
    $del.Cursor = [System.Windows.Forms.Cursors]::Hand
    $del.BackColor = $surface
    $row.Controls.Add($del)

    $item = [PSCustomObject]@{
        Id = [guid]::NewGuid().ToString('N'); Url = $Url; Title = $Title; Row = $row
        TitleLabel = $lbl; Pill = $pill; Progress = $prog; PercentLabel = $pct
        State = '대기'; Media = $media; DeleteButton = $del
    }
    $row.Tag = $item

    $del.Add_Click({ Remove-QueueItem -Item $item }.GetNewClosure())

    $row.Add_Resize({
            $w = $this.Width
            $del.Left = $w - 26
            $pct.Left = $del.Left - 42
            $prog.Left = $pct.Left - 114
            $prog.Width = 110
            $pill.Left = $prog.Left - 90
            $lbl.Width = [Math]::Max(70, $pill.Left - 36)
        }.GetNewClosure())
    return $item
}

function Add-DownloadToQueue {
    param([string]$Url)
    $Url = $Url.Trim()
    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
    $testUri = $null
    if (![uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$testUri) -or $testUri.Scheme -notin @('http', 'https')) {
        [System.Windows.Forms.MessageBox]::Show('http:// 또는 https:// 로 시작하는 URL을 입력하세요.', 'dsdl') | Out-Null
        return $false
    }
    $index = $script:RowsHost.Controls.Count
    $item = New-QueueRow -Url $Url -Title $testUri.Host -Index $index
    $item.Row.Dock = 'Top'
    $script:RowsHost.Controls.Add($item.Row)
    $script:RowsHost.Controls.SetChildIndex($item.Row, 0)
    $item.Row.Width = $script:RowsHost.ClientSize.Width
    Set-ItemState -Item $item -State '대기'
    Update-RowStripes
    $script:Pending.Enqueue($item)
    Start-NextDownloadIfIdle
    return $true
}

function Start-NextDownloadIfIdle {
    if ($script:CurrentProcess) { return }
    if ($script:Pending.Count -eq 0) { return }

    $item = $script:Pending.Dequeue()
    $script:CurrentItem = $item
    Set-ItemState -Item $item -State '다운로드 중'
    $item.Progress.Value = 0
    $item.PercentLabel.Text = '0%'

    $resolution = $script:CmbResolution.SelectedItem.Value
    $browser = $script:CmbBrowser.SelectedItem.Value
    $folder = $script:TxtFolder.Text

    $argLine = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (ConvertTo-EscapedArgument $script:WrapperScript),
        '-Url', (ConvertTo-EscapedArgument $item.Url),
        '-DownloadDirectory', (ConvertTo-EscapedArgument $folder),
        '-MaxHeight', (ConvertTo-EscapedArgument $resolution)
    )
    if ($browser -ne 'auto') {
        $argLine += @('-Browser', (ConvertTo-EscapedArgument $browser))
    }

    Add-LogLine "`r`n==== [정보] 시작: $($item.Url) ===="

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = ($argLine -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $script:ModuleDirectory
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi

    $runId = [guid]::NewGuid().ToString('N')
    $outId = "DsdlOut_$runId"
    $errId = "DsdlErr_$runId"
    Register-ObjectEvent -InputObject $proc -EventName OutputDataReceived -SourceIdentifier $outId -Action {
        if ($Event.SourceEventArgs.Data) { $global:DsdlLogQueue.Enqueue($Event.SourceEventArgs.Data) }
    } | Out-Null
    Register-ObjectEvent -InputObject $proc -EventName ErrorDataReceived -SourceIdentifier $errId -Action {
        if ($Event.SourceEventArgs.Data) { $global:DsdlLogQueue.Enqueue($Event.SourceEventArgs.Data) }
    } | Out-Null
    $script:CurrentSubscriptionIds = @($outId, $errId)

    $proc.Start() | Out-Null
    $proc.BeginOutputReadLine()
    $proc.BeginErrorReadLine()
    $script:CurrentProcess = $proc
}

function Test-CurrentDownloadFinished {
    if (!$script:CurrentProcess) { return }
    if (!$script:CurrentProcess.HasExited) { return }

    $exitCode = $script:CurrentProcess.ExitCode
    $item = $script:CurrentItem
    if ($item) {
        if ($exitCode -eq 0) {
            $item.Progress.Value = 100
            Set-ItemState -Item $item -State '완료'
            Add-LogLine "==== [완료] $($item.Title) ===="
        }
        else {
            Set-ItemState -Item $item -State '실패'
            Add-LogLine "==== [실패] $($item.Title) ===="
        }
    }

    foreach ($id in $script:CurrentSubscriptionIds) {
        Unregister-Event -SourceIdentifier $id -ErrorAction SilentlyContinue
    }
    $script:CurrentSubscriptionIds = @()
    $script:CurrentProcess.Dispose()
    $script:CurrentProcess = $null
    $script:CurrentItem = $null
    Start-NextDownloadIfIdle
}

# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'DSDL downloader'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(720, 520)
$form.MinimumSize = New-Object System.Drawing.Size(536, 438)
$form.BackColor = [System.Drawing.Color]::White
$form.Font = $Font_UI
if (Test-Path -LiteralPath $script:IconPath -PathType Leaf) {
    try { $form.Icon = New-Object System.Drawing.Icon($script:IconPath) } catch { }
}
$script:Form = $form

$M = 12

# --- URL row ---
$lblUrl = New-Object System.Windows.Forms.Label
$lblUrl.Text = 'URL:'
$lblUrl.Font = $Font_Label
$lblUrl.ForeColor = $C_Ink
$lblUrl.AutoSize = $true
$lblUrl.Location = New-Object System.Drawing.Point($M, 22)
$form.Controls.Add($lblUrl)

$btnPaste = New-Object Dsdl.RoundButton
$btnPaste.Text = [char]0xE8C8
$btnPaste.Font = $Font_Icon
$btnPaste.ForeColor = $C_Accent
$btnPaste.Size = New-Object System.Drawing.Size(30, 30)
$btnPaste.Location = New-Object System.Drawing.Point(($M + 44), 16)
$form.Controls.Add($btnPaste)

$fldUrl = New-Object Dsdl.FieldBox
$fldUrl.Height = 32
$fldUrl.Location = New-Object System.Drawing.Point(($M + 80), 15)
$fldUrl.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$fldUrl.Inner.Font = $Font_UI
$form.Controls.Add($fldUrl)
$txtUrl = $fldUrl.Inner

$btnAdd = New-Object Dsdl.RoundButton
$btnAdd.Text = '추가'
$btnAdd.Primary = $true
$btnAdd.Font = $Font_UIBold
$btnAdd.Size = New-Object System.Drawing.Size(62, 32)
$btnAdd.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnAdd)

# --- folder row ---
$lblFolder = New-Object System.Windows.Forms.Label
$lblFolder.Text = '다운로드 폴더'
$lblFolder.Font = $Font_Label
$lblFolder.ForeColor = $C_Ink
$lblFolder.AutoSize = $true
$lblFolder.Location = New-Object System.Drawing.Point($M, 58)
$form.Controls.Add($lblFolder)

$fldFolder = New-Object Dsdl.FieldBox
$fldFolder.Height = 28
$fldFolder.Location = New-Object System.Drawing.Point(($M + 92), 54)
$fldFolder.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$fldFolder.Inner.Font = $Font_UI
$fldFolder.Inner.ReadOnly = $true
$form.Controls.Add($fldFolder)
$txtFolder = $fldFolder.Inner
$script:TxtFolder = $txtFolder

$btnBrowseFolder = New-Object Dsdl.RoundButton
$btnBrowseFolder.Text = '찾아보기'
$btnBrowseFolder.Font = $Font_UI
$btnBrowseFolder.ForeColor = $C_Ink
$btnBrowseFolder.Size = New-Object System.Drawing.Size(72, 28)
$btnBrowseFolder.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnBrowseFolder)

$btnOpenFolder = New-Object Dsdl.RoundButton
$btnOpenFolder.Text = [char]0xE838
$btnOpenFolder.Font = $Font_Icon
$btnOpenFolder.ForeColor = $C_Ink
$btnOpenFolder.Size = New-Object System.Drawing.Size(30, 28)
$btnOpenFolder.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnOpenFolder)

# --- settings row ---
$lblResolution = New-Object System.Windows.Forms.Label
$lblResolution.Text = '해상도'
$lblResolution.Font = $Font_Label
$lblResolution.ForeColor = $C_Ink
$lblResolution.AutoSize = $true
$lblResolution.Location = New-Object System.Drawing.Point($M, 92)
$form.Controls.Add($lblResolution)

$cmbResolution = New-Object System.Windows.Forms.ComboBox
$cmbResolution.Location = New-Object System.Drawing.Point(($M + 54), 88)
$cmbResolution.Size = New-Object System.Drawing.Size(150, 24)
$cmbResolution.DropDownStyle = 'DropDownList'
$cmbResolution.FlatStyle = 'Flat'
$cmbResolution.Font = $Font_UI
$cmbResolution.BackColor = $C_ComboBg
$cmbResolution.DisplayMember = 'Display'
@(
    [PSCustomObject]@{ Display = '최고화질 (제한 없음)'; Value = 'best' }
    [PSCustomObject]@{ Display = '1080p 이하'; Value = '1080' }
    [PSCustomObject]@{ Display = '720p 이하'; Value = '720' }
    [PSCustomObject]@{ Display = '480p 이하'; Value = '480' }
) | ForEach-Object { $cmbResolution.Items.Add($_) | Out-Null }
$form.Controls.Add($cmbResolution)
$script:CmbResolution = $cmbResolution

$lblBrowser = New-Object System.Windows.Forms.Label
$lblBrowser.Text = 'Vimeo 로그인'
$lblBrowser.Font = $Font_Label
$lblBrowser.ForeColor = $C_Ink
$lblBrowser.AutoSize = $true
$lblBrowser.Location = New-Object System.Drawing.Point(($M + 224), 92)
$form.Controls.Add($lblBrowser)

$cmbBrowser = New-Object System.Windows.Forms.ComboBox
$cmbBrowser.Location = New-Object System.Drawing.Point(($M + 320), 88)
$cmbBrowser.Size = New-Object System.Drawing.Size(200, 24)
$cmbBrowser.DropDownStyle = 'DropDownList'
$cmbBrowser.FlatStyle = 'Flat'
$cmbBrowser.Font = $Font_UI
$cmbBrowser.BackColor = $C_ComboBg
$cmbBrowser.DisplayMember = 'Display'
@(
    [PSCustomObject]@{ Display = '자동 (권장)'; Value = 'auto' }
    [PSCustomObject]@{ Display = 'Chrome'; Value = 'chrome' }
    [PSCustomObject]@{ Display = 'Edge'; Value = 'edge' }
    [PSCustomObject]@{ Display = 'Whale'; Value = 'whale' }
    [PSCustomObject]@{ Display = 'Firefox'; Value = 'firefox' }
) | ForEach-Object { $cmbBrowser.Items.Add($_) | Out-Null }
$form.Controls.Add($cmbBrowser)
$script:CmbBrowser = $cmbBrowser

# --- queue card ---
$queueCard = New-Object Dsdl.HeaderCard
$queueCard.Font = $Font_Head
$queueCard.HeaderString = 'Download Queue (0)'
$queueCard.Location = New-Object System.Drawing.Point($M, 124)
$queueCard.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor `
    [System.Windows.Forms.AnchorStyles]::Right -bor [System.Windows.Forms.AnchorStyles]::Bottom
$form.Controls.Add($queueCard)
$script:QueueCard = $queueCard

$btnClear = New-Object Dsdl.RoundButton
$btnClear.Text = '모두 지우기'
$btnClear.Font = $Font_Small
$btnClear.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#773309')
$btnClear.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#ffead8')
$btnClear.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#e4b48f')
$btnClear.HoverFill = [System.Drawing.ColorTranslator]::FromHtml('#ffdcc2')
$btnClear.Size = New-Object System.Drawing.Size(80, 22)
$btnClear.Location = New-Object System.Drawing.Point(560, 4)
$btnClear.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$queueCard.Controls.Add($btnClear)
$script:BtnClear = $btnClear

$rowsHost = New-Object System.Windows.Forms.Panel
$rowsHost.Location = New-Object System.Drawing.Point(2, 31)
$rowsHost.AutoScroll = $true
$rowsHost.BackColor = [System.Drawing.Color]::White
$queueCard.Controls.Add($rowsHost)
$script:RowsHost = $rowsHost

# --- log toggle + card ---
$btnToggleLog = New-Object System.Windows.Forms.Label
$btnToggleLog.Text = '▾  Progress Log'
$btnToggleLog.Font = $Font_Small
$btnToggleLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#773309')
$btnToggleLog.AutoSize = $true
$btnToggleLog.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnToggleLog.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Bottom
$form.Controls.Add($btnToggleLog)
$script:BtnToggleLog = $btnToggleLog

$logCard = New-Object Dsdl.HeaderCard
$logCard.HeaderString = ''
$logCard.HeaderHeight = 1
$logCard.Body = [System.Drawing.ColorTranslator]::FromHtml('#191715')
$logCard.Border = [System.Drawing.ColorTranslator]::FromHtml('#382f29')
$logCard.HeaderFill = [System.Drawing.ColorTranslator]::FromHtml('#191715')
$logCard.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right -bor [System.Windows.Forms.AnchorStyles]::Bottom
$form.Controls.Add($logCard)
$script:LogCard = $logCard

$rtbLog = New-Object System.Windows.Forms.RichTextBox
$rtbLog.BorderStyle = 'None'
$rtbLog.ReadOnly = $true
$rtbLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#191715')
$rtbLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#f6f1ed')
$rtbLog.Font = $Font_Log
$rtbLog.WordWrap = $false
$rtbLog.ScrollBars = 'Both'
$logCard.Controls.Add($rtbLog)
$script:RtbLog = $rtbLog

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------
$script:LogVisible = $true
function Update-Layout {
    $w = $form.ClientSize.Width
    $h = $form.ClientSize.Height
    $m = 12

    $fldUrl.Width = $w - $fldUrl.Left - $m - 62 - 8
    $btnAdd.Left = $w - $m - 62
    $btnAdd.Top = 15

    $btnOpenFolder.Left = $w - $m - 30
    $btnOpenFolder.Top = 54
    $btnBrowseFolder.Left = $btnOpenFolder.Left - 72 - 6
    $btnBrowseFolder.Top = 54
    $fldFolder.Width = $btnBrowseFolder.Left - 8 - $fldFolder.Left

    $queueTop = 124
    $logHeight = 150
    $toggleH = 22
    $gap = 6

    if ($script:LogVisible) {
        $logCard.Visible = $true
        $logCard.Left = $m
        $logCard.Width = $w - $m * 2
        $logCard.Height = $logHeight
        $logCard.Top = $h - $m - $logHeight
        $rtbLog.SetBounds(8, 8, $logCard.ClientSize.Width - 16, $logCard.ClientSize.Height - 16)
        $script:BtnToggleLog.Left = $m + 2
        $script:BtnToggleLog.Top = $logCard.Top - $toggleH
        $script:BtnToggleLog.Text = '▾  Progress Log'
        $queueBottom = $script:BtnToggleLog.Top - $gap
    }
    else {
        $logCard.Visible = $false
        $script:BtnToggleLog.Left = $m + 2
        $script:BtnToggleLog.Top = $h - $m - $toggleH
        $script:BtnToggleLog.Text = '▸  Progress Log'
        $queueBottom = $script:BtnToggleLog.Top - $gap
    }

    $queueCard.Left = $m
    $queueCard.Width = $w - $m * 2
    $queueCard.Top = $queueTop
    $queueCard.Height = [Math]::Max(80, $queueBottom - $queueTop)

    $script:BtnClear.Left = $queueCard.ClientSize.Width - $script:BtnClear.Width - 8
    $script:BtnClear.Top = 4
    # leave a 2px inset at the bottom so the card's rounded border stays unbroken
    $rowsHost.SetBounds(2, 31, $queueCard.ClientSize.Width - 4, $queueCard.ClientSize.Height - 34)
    foreach ($c in $rowsHost.Controls) { $c.Width = $rowsHost.ClientSize.Width }
    $queueCard.Invalidate()
    if ($logCard.Visible) { $logCard.Invalidate() }
}

$form.Add_Resize({ Update-Layout })

$btnToggleLog.Add_Click({
        $script:LogVisible = !$script:LogVisible
        Update-Layout
    })

$btnClear.Add_Click({ Clear-Queue })

$btnPaste.Add_Click({
        try {
            if ([System.Windows.Forms.Clipboard]::ContainsText()) {
                $txtUrl.Text = [System.Windows.Forms.Clipboard]::GetText().Trim()
                $txtUrl.Focus()
                $txtUrl.SelectionStart = $txtUrl.TextLength
            }
        }
        catch { }
    })

$btnAdd.Add_Click({
        if (Add-DownloadToQueue -Url $txtUrl.Text) { $txtUrl.Clear() }
        $txtUrl.Focus()
    })
$txtUrl.Add_KeyDown({
        if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $_.SuppressKeyPress = $true
            if (Add-DownloadToQueue -Url $txtUrl.Text) { $txtUrl.Clear() }
        }
    })

$btnBrowseFolder.Add_Click({
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.SelectedPath = $txtFolder.Text
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $txtFolder.Text = $dialog.SelectedPath
            Save-AppSettings
        }
    })

$btnOpenFolder.Add_Click({
        if (!(Test-Path -LiteralPath $txtFolder.Text)) {
            New-Item -ItemType Directory -Path $txtFolder.Text -Force -ErrorAction SilentlyContinue | Out-Null
        }
        Start-Process -FilePath 'explorer.exe' -ArgumentList (ConvertTo-EscapedArgument $txtFolder.Text)
    })

$cmbResolution.Add_SelectedIndexChanged({ Save-AppSettings })
$cmbBrowser.Add_SelectedIndexChanged({ Save-AppSettings })

$form.Add_FormClosing({
        if ($script:CurrentProcess -and !$script:CurrentProcess.HasExited) {
            try { $script:CurrentProcess.Kill() } catch { }
        }
    })

# Apply saved settings.
$settings = Load-AppSettings
$txtFolder.Text = $settings.DownloadDirectory
$selectedResolution = $cmbResolution.Items | Where-Object { $_.Value -eq $settings.Resolution } | Select-Object -First 1
$cmbResolution.SelectedItem = if ($selectedResolution) { $selectedResolution } else { $cmbResolution.Items[0] }
$selectedBrowser = $cmbBrowser.Items | Where-Object { $_.Value -eq $settings.Browser } | Select-Object -First 1
$cmbBrowser.SelectedItem = if ($selectedBrowser) { $selectedBrowser } else { $cmbBrowser.Items[0] }

$form.Add_Shown({
        Update-Layout
        if (![string]::IsNullOrWhiteSpace($InitialUrl)) {
            foreach ($u in ($InitialUrl -split '[,\r\n]')) {
                if (![string]::IsNullOrWhiteSpace($u)) { [void](Add-DownloadToQueue -Url $u.Trim()) }
            }
        }
    })
Update-Layout

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 150
$timer.Add_Tick({
        $line = $null
        while ($global:DsdlLogQueue.TryDequeue([ref]$line)) {
            Add-LogLine $line
            if ($script:CurrentItem) {
                $mm = [regex]::Match($line, '\[download\]\s+([0-9]+(?:\.[0-9]+)?)%')
                if ($mm.Success) {
                    $p = [int][double]$mm.Groups[1].Value
                    $script:CurrentItem.Progress.Value = $p
                    $script:CurrentItem.PercentLabel.Text = "$p%"
                }
                $tt = [regex]::Match($line, '(?:\[download\] Destination:|\[Merger\] Merging formats into ")\s*(.+?)"?$')
                if ($tt.Success) {
                    $name = [IO.Path]::GetFileNameWithoutExtension($tt.Groups[1].Value.Trim())
                    if ($name) { $script:CurrentItem.TitleLabel.Text = $name; $script:CurrentItem.Title = $name }
                }
            }
        }
        Test-CurrentDownloadFinished
    })
$timer.Start()

[void]$form.ShowDialog()
$timer.Stop()
