# dsdl GUI app: paste a URL, it queues and downloads one at a time, with a
# collapsible console-style log panel. Settings (folder/resolution/Vimeo
# login) persist across restarts. Install with Install-DsdlApp.ps1.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:ModuleDirectory = $PSScriptRoot
$script:WrapperScript = Join-Path $script:ModuleDirectory 'Invoke-DsdlDownload.ps1'
$script:SettingsPath = Join-Path $script:ModuleDirectory 'app-settings.json'

$script:Pending = New-Object System.Collections.Generic.Queue[object]
$script:CurrentProcess = $null
$script:CurrentRow = $null
$script:CurrentSubscriptionIds = @()
$global:DsdlLogQueue = New-Object System.Collections.Concurrent.ConcurrentQueue[string]

# ---------------------------------------------------------------------------
# Windows command-line argument quoting (CommandLineToArgvW rules), since we
# build the child process's argument string manually for maximum .NET
# Framework compatibility rather than relying on ProcessStartInfo.ArgumentList.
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
# Download queue
# ---------------------------------------------------------------------------
function Add-LogLine {
    param([string]$Text)
    $script:RtbLog.AppendText($Text + "`r`n")
    $script:RtbLog.SelectionStart = $script:RtbLog.TextLength
    $script:RtbLog.ScrollToCaret()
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

    $row = $script:LvQueue.Items.Add($Url)
    $row.SubItems.Add('대기중') | Out-Null
    $script:Pending.Enqueue(@{ Url = $Url; Row = $row })
    Start-NextDownloadIfIdle
    return $true
}

function Start-NextDownloadIfIdle {
    if ($script:CurrentProcess) { return }
    if ($script:Pending.Count -eq 0) { return }

    $item = $script:Pending.Dequeue()
    $script:CurrentRow = $item.Row
    $script:CurrentRow.SubItems[1].Text = '다운로드중'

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

    Add-LogLine "`r`n==== 시작: $($item.Url) ===="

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
    if ($script:CurrentRow) {
        $script:CurrentRow.SubItems[1].Text = if ($exitCode -eq 0) { '완료' } else { '실패' }
    }
    Add-LogLine "==== $(if ($exitCode -eq 0) { '완료' } else { '실패' }): $($script:CurrentRow.Text) ===="

    foreach ($id in $script:CurrentSubscriptionIds) {
        Unregister-Event -SourceIdentifier $id -ErrorAction SilentlyContinue
    }
    $script:CurrentSubscriptionIds = @()
    $script:CurrentProcess.Dispose()
    $script:CurrentProcess = $null
    $script:CurrentRow = $null
    Start-NextDownloadIfIdle
}

# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'dsdl'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(680, 400)
$form.MinimumSize = New-Object System.Drawing.Size(700, 300)
$script:Form = $form

$lblUrl = New-Object System.Windows.Forms.Label
$lblUrl.Text = 'URL:'
$lblUrl.Location = New-Object System.Drawing.Point(10, 15)
$lblUrl.AutoSize = $true
$form.Controls.Add($lblUrl)

$txtUrl = New-Object System.Windows.Forms.TextBox
$txtUrl.Location = New-Object System.Drawing.Point(50, 12)
$txtUrl.Size = New-Object System.Drawing.Size(500, 24)
$txtUrl.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($txtUrl)

$btnAdd = New-Object System.Windows.Forms.Button
$btnAdd.Text = '추가'
$btnAdd.Location = New-Object System.Drawing.Point(560, 10)
$btnAdd.Size = New-Object System.Drawing.Size(100, 28)
$btnAdd.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnAdd)

$lblFolder = New-Object System.Windows.Forms.Label
$lblFolder.Text = '다운로드 폴더:'
$lblFolder.Location = New-Object System.Drawing.Point(10, 52)
$lblFolder.AutoSize = $true
$form.Controls.Add($lblFolder)

$txtFolder = New-Object System.Windows.Forms.TextBox
$txtFolder.Location = New-Object System.Drawing.Point(110, 49)
$txtFolder.Size = New-Object System.Drawing.Size(360, 24)
$txtFolder.ReadOnly = $true
$txtFolder.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($txtFolder)
$script:TxtFolder = $txtFolder

$btnBrowseFolder = New-Object System.Windows.Forms.Button
$btnBrowseFolder.Text = '찾아보기'
$btnBrowseFolder.Location = New-Object System.Drawing.Point(480, 48)
$btnBrowseFolder.Size = New-Object System.Drawing.Size(85, 26)
$btnBrowseFolder.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnBrowseFolder)

$btnOpenFolder = New-Object System.Windows.Forms.Button
$btnOpenFolder.Text = '폴더 열기'
$btnOpenFolder.Location = New-Object System.Drawing.Point(573, 48)
$btnOpenFolder.Size = New-Object System.Drawing.Size(87, 26)
$btnOpenFolder.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnOpenFolder)

$lblResolution = New-Object System.Windows.Forms.Label
$lblResolution.Text = '해상도:'
$lblResolution.Location = New-Object System.Drawing.Point(10, 88)
$lblResolution.AutoSize = $true
$form.Controls.Add($lblResolution)

$cmbResolution = New-Object System.Windows.Forms.ComboBox
$cmbResolution.Location = New-Object System.Drawing.Point(110, 85)
$cmbResolution.Size = New-Object System.Drawing.Size(180, 24)
$cmbResolution.DropDownStyle = 'DropDownList'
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
$lblBrowser.Text = 'Vimeo 로그인:'
$lblBrowser.Location = New-Object System.Drawing.Point(310, 88)
$lblBrowser.AutoSize = $true
$form.Controls.Add($lblBrowser)

$cmbBrowser = New-Object System.Windows.Forms.ComboBox
$cmbBrowser.Location = New-Object System.Drawing.Point(400, 85)
$cmbBrowser.Size = New-Object System.Drawing.Size(260, 24)
$cmbBrowser.DropDownStyle = 'DropDownList'
$cmbBrowser.DisplayMember = 'Display'
@(
    [PSCustomObject]@{ Display = '자동 (저장된 쿠키 -> Whale -> Firefox)'; Value = 'auto' }
    [PSCustomObject]@{ Display = 'Whale'; Value = 'whale' }
    [PSCustomObject]@{ Display = 'Firefox'; Value = 'firefox' }
) | ForEach-Object { $cmbBrowser.Items.Add($_) | Out-Null }
$form.Controls.Add($cmbBrowser)
$script:CmbBrowser = $cmbBrowser

$lvQueue = New-Object System.Windows.Forms.ListView
$lvQueue.Location = New-Object System.Drawing.Point(10, 120)
$lvQueue.Size = New-Object System.Drawing.Size(650, 180)
$lvQueue.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor `
    [System.Windows.Forms.AnchorStyles]::Right
$lvQueue.View = 'Details'
$lvQueue.FullRowSelect = $true
$lvQueue.GridLines = $true
$lvQueue.Columns.Add('URL', 520) | Out-Null
$lvQueue.Columns.Add('상태', 110) | Out-Null
$form.Controls.Add($lvQueue)
$script:LvQueue = $lvQueue

$btnToggleLog = New-Object System.Windows.Forms.Button
$btnToggleLog.Text = '진행 로그 숨기기 ▼'
$btnToggleLog.Location = New-Object System.Drawing.Point(10, 308)
$btnToggleLog.Size = New-Object System.Drawing.Size(650, 26)
$btnToggleLog.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$form.Controls.Add($btnToggleLog)
$script:BtnToggleLog = $btnToggleLog

$rtbLog = New-Object System.Windows.Forms.RichTextBox
$rtbLog.Location = New-Object System.Drawing.Point(10, 338)
$rtbLog.Size = New-Object System.Drawing.Size(650, 180)
$rtbLog.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor `
    [System.Windows.Forms.AnchorStyles]::Right
$rtbLog.ReadOnly = $true
$rtbLog.BackColor = [System.Drawing.Color]::Black
$rtbLog.ForeColor = [System.Drawing.Color]::White
$rtbLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$rtbLog.WordWrap = $false
$rtbLog.ScrollBars = 'Both'
$form.Controls.Add($rtbLog)
$script:RtbLog = $rtbLog

# Vertical layout is computed explicitly here instead of leaning on Anchor
# auto-resize, since mixing Anchor=Bottom with manually setting $form.Height
# (or $form.Size, which includes the title bar/borders that ClientSize
# excludes) is what previously clipped the right/bottom edges and broke the
# log-collapse toggle. Only this function ever repositions these controls.
$script:LogVisible = $true
function Update-Layout {
    $queueTop = 120
    $queueHeight = 180
    $gap = 6
    $toggleHeight = 26
    $logHeight = 180
    $margin = 10

    $toggleTop = $queueTop + $queueHeight + $gap
    $script:BtnToggleLog.Location = New-Object System.Drawing.Point(10, $toggleTop)

    if ($script:LogVisible) {
        $logTop = $toggleTop + $toggleHeight + $gap
        $script:RtbLog.Location = New-Object System.Drawing.Point(10, $logTop)
        $script:RtbLog.Visible = $true
        $clientHeight = $logTop + $logHeight + $margin
    }
    else {
        $script:RtbLog.Visible = $false
        $clientHeight = $toggleTop + $toggleHeight + $margin
    }

    $script:Form.ClientSize = New-Object System.Drawing.Size($script:Form.ClientSize.Width, $clientHeight)
}

$btnToggleLog.Add_Click({
        $script:LogVisible = !$script:LogVisible
        $btnToggleLog.Text = if ($script:LogVisible) { '진행 로그 숨기기 ▼' } else { '진행 로그 보기 ▲' }
        Update-Layout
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

# Apply saved settings to the controls now that they all exist.
$settings = Load-AppSettings
$txtFolder.Text = $settings.DownloadDirectory
$selectedResolution = $cmbResolution.Items | Where-Object { $_.Value -eq $settings.Resolution } | Select-Object -First 1
$cmbResolution.SelectedItem = if ($selectedResolution) { $selectedResolution } else { $cmbResolution.Items[0] }
$selectedBrowser = $cmbBrowser.Items | Where-Object { $_.Value -eq $settings.Browser } | Select-Object -First 1
$cmbBrowser.SelectedItem = if ($selectedBrowser) { $selectedBrowser } else { $cmbBrowser.Items[0] }

Update-Layout

# Drains the background process-output queue and checks for a finished
# download, both on the UI thread, a few times a second.
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 150
$timer.Add_Tick({
        $line = $null
        while ($global:DsdlLogQueue.TryDequeue([ref]$line)) {
            Add-LogLine $line
        }
        Test-CurrentDownloadFinished
    })
$timer.Start()

[void]$form.ShowDialog()
$timer.Stop()
