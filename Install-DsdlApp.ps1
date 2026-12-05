# Terminal setup for a fresh Windows computer. Double-click install.bat (or run
# this file in PowerShell). Asks for the basic settings, installs the programs
# dsdl needs, installs the dsdl CLI + GUI app, and adds a desktop shortcut.
#
# Programs installed (my pick for what dsdl actually needs):
#   - ffmpeg  (required: merges video+audio, fixes codecs for Premiere/After Effects)
#   - yt-dlp  (required: the downloader; standalone exe so its daily -U self-update works)
#   - Deno    (required for YouTube: solves YouTube's JS / PO-token challenges)
#   - Python + Playwright (optional: only for FrameRate.tv; asked, default No)
# Git is intentionally NOT installed - a normal user doesn't need it (yt-dlp self-updates).
param()

$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue

$sourceDirectory = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($sourceDirectory)) { $sourceDirectory = (Get-Location).Path }
$moduleDirectory = Join-Path $env:LOCALAPPDATA 'dsdl'
$binDirectory = Join-Path $moduleDirectory 'bin'
$settingsPath = Join-Path $moduleDirectory 'app-settings.json'
New-Item -ItemType Directory -Path $moduleDirectory -Force -ErrorAction Stop | Out-Null
New-Item -ItemType Directory -Path $binDirectory -Force -ErrorAction Stop | Out-Null

$results = [ordered]@{}

function Add-ToUserPath {
    param([string]$Directory)
    $current = [Environment]::GetEnvironmentVariable('PATH', 'User')
    $parts = @()
    if ($current) { $parts = $current.Split(';') | Where-Object { $_ } }
    if ($parts -notcontains $Directory) {
        $new = (@($parts) + $Directory) -join ';'
        [Environment]::SetEnvironmentVariable('PATH', $new, 'User')
    }
    if (($env:PATH -split ';') -notcontains $Directory) {
        $env:PATH = "$env:PATH;$Directory"
    }
}

function Read-MenuChoice {
    param([string]$Prompt, [string[]]$Options, [string[]]$Values, [int]$DefaultIndex)
    for ($i = 0; $i -lt $Options.Count; $i++) {
        $marker = if ($i -eq $DefaultIndex) { ' (기본값)' } else { '' }
        Write-Host ("  {0}) {1}{2}" -f ($i + 1), $Options[$i], $marker)
    }
    $raw = Read-Host $Prompt
    if ([string]::IsNullOrWhiteSpace($raw)) { return $Values[$DefaultIndex] }
    $index = 0
    if ([int]::TryParse($raw.Trim(), [ref]$index) -and $index -ge 1 -and $index -le $Values.Count) {
        return $Values[$index - 1]
    }
    Write-Host '입력을 이해하지 못해 기본값을 사용합니다.' -ForegroundColor DarkGray
    return $Values[$DefaultIndex]
}

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "  DSDL downloader 설치" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

Write-Host "`n== 1/6: 기본 설정 ==" -ForegroundColor Cyan

# --- download folder (folder-browse dialog; Enter = default) ---
$defaultDownloadDirectory = Join-Path ([Environment]::GetFolderPath('MyVideos')) 'yt-dlp'
$chosenFolder = $defaultDownloadDirectory
Write-Host "다운로드 폴더를 선택하세요. 잠시 후 '폴더 찾아보기' 창이 열립니다 (취소하면 기본값 사용)."
Write-Host "기본값: $defaultDownloadDirectory" -ForegroundColor DarkGray
$dialogShown = $false
try {
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = '동영상을 저장할 폴더를 선택하세요'
    if (Test-Path -LiteralPath $defaultDownloadDirectory) { $dlg.SelectedPath = $defaultDownloadDirectory }
    $dialogShown = $true
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and ![string]::IsNullOrWhiteSpace($dlg.SelectedPath)) {
        $chosenFolder = $dlg.SelectedPath
    }
}
catch { }
if (!$dialogShown) {
    $typed = Read-Host "폴더 경로 (Enter = 기본값)"
    if (![string]::IsNullOrWhiteSpace($typed)) { $chosenFolder = $typed }
}
New-Item -ItemType Directory -Path $chosenFolder -Force -ErrorAction SilentlyContinue | Out-Null
Write-Host "다운로드 폴더: $chosenFolder" -ForegroundColor Green

Write-Host "`n기본 해상도:"
$chosenResolution = Read-MenuChoice -Prompt '선택 (Enter = 1)' `
    -Options @('최고화질 (제한 없음)', '1080p 이하', '720p 이하', '480p 이하') `
    -Values @('best', '1080', '720', '480') -DefaultIndex 0

Write-Host "`nVimeo 로그인 브라우저 (로그인이 필요한 영상에서 이 브라우저의 쿠키를 사용):"
$chosenBrowser = Read-MenuChoice -Prompt '선택 (Enter = 1)' `
    -Options @('자동 (권장)', 'Chrome', 'Edge', 'Whale', 'Firefox') `
    -Values @('auto', 'chrome', 'edge', 'whale', 'firefox') -DefaultIndex 0

Write-Host "`nFrameRate.tv 지원을 추가할까요? (Python + Playwright 설치, 시간이 오래 걸림)"
$frameRateChoice = Read-MenuChoice -Prompt '선택 (Enter = 2)' `
    -Options @('예 - 설치', '아니오 - 건너뜀') -Values @('yes', 'no') -DefaultIndex 1
$installPython = ($frameRateChoice -eq 'yes')

try {
    @{
        DownloadDirectory = $chosenFolder
        Resolution        = $chosenResolution
        Browser           = $chosenBrowser
    } | ConvertTo-Json | Set-Content -LiteralPath $settingsPath -Encoding UTF8
    $results['설정'] = "저장 완료 ($settingsPath)"
}
catch {
    $results['설정'] = "저장 실패: $($_.Exception.Message)"
}

Write-Host "`n== 2/6: 필요한 프로그램 설치/업데이트 ==" -ForegroundColor Cyan

$winget = Get-Command winget -ErrorAction SilentlyContinue
if (!$winget) {
    Write-Warning 'winget이 없습니다. ffmpeg / Deno는 직접 다운로드로 설치를 시도합니다. (Microsoft Store의 "앱 설치 관리자"를 설치하면 더 매끄럽습니다.)'
}

# --- ffmpeg (required) ---
Write-Host '[설치] ffmpeg...' -ForegroundColor DarkGray
$ffmpegReady = [bool](Get-Command ffmpeg -ErrorAction SilentlyContinue)
if (!$ffmpegReady -and $winget) {
    try {
        & winget install --id Gyan.FFmpeg -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        $ffmpegReady = [bool](Get-Command ffmpeg -ErrorAction SilentlyContinue)
    }
    catch { }
}
if (!$ffmpegReady) {
    try {
        Write-Host '[설치] ffmpeg (직접 다운로드)...' -ForegroundColor DarkGray
        $zipPath = Join-Path $env:TEMP 'ffmpeg-dsdl.zip'
        Invoke-WebRequest -Uri 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip' -OutFile $zipPath -ErrorAction Stop
        $extractDir = Join-Path $env:TEMP 'ffmpeg-dsdl-extract'
        if (Test-Path -LiteralPath $extractDir) { Remove-Item -LiteralPath $extractDir -Recurse -Force }
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
        $binSource = Get-ChildItem -Path $extractDir -Filter 'bin' -Recurse -Directory | Select-Object -First 1
        if (!$binSource) { throw 'bin 폴더를 찾지 못했습니다.' }
        Copy-Item -LiteralPath (Join-Path $binSource.FullName 'ffmpeg.exe') -Destination $binDirectory -Force
        Copy-Item -LiteralPath (Join-Path $binSource.FullName 'ffprobe.exe') -Destination $binDirectory -Force
        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $extractDir -Recurse -Force -ErrorAction SilentlyContinue
        Add-ToUserPath -Directory $binDirectory
        $ffmpegReady = $true
        $results['ffmpeg'] = "직접 다운로드로 설치 완료 ($binDirectory)"
    }
    catch {
        $results['ffmpeg'] = "실패: $($_.Exception.Message)"
    }
}
if ($ffmpegReady -and !$results.Contains('ffmpeg')) { $results['ffmpeg'] = '설치/확인 완료' }

# --- Deno (required for YouTube) ---
Write-Host '[설치] Deno...' -ForegroundColor DarkGray
if (Get-Command deno -ErrorAction SilentlyContinue) {
    $results['Deno'] = '이미 설치되어 있음'
}
else {
    $denoOk = $false
    if ($winget) {
        try {
            & winget install --id DenoLand.Deno -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
            $denoOk = [bool](Get-Command deno -ErrorAction SilentlyContinue)
        }
        catch { }
    }
    if (!$denoOk) {
        try {
            Write-Host '[설치] Deno (직접 설치 스크립트)...' -ForegroundColor DarkGray
            $env:DENO_INSTALL = Join-Path $moduleDirectory 'deno'
            Invoke-WebRequest -Uri 'https://deno.land/install.ps1' -UseBasicParsing | Invoke-Expression
            Add-ToUserPath -Directory (Join-Path $env:DENO_INSTALL 'bin')
            $denoOk = $true
        }
        catch { }
    }
    $results['Deno'] = if ($denoOk) { '설치 완료' } else { '실패 - YouTube 다운로드 시 JS 챌린지 해결이 안 될 수 있습니다.' }
}

# --- yt-dlp (required) ---
try {
    Write-Host '[설치] yt-dlp...' -ForegroundColor DarkGray
    $ytdlpPath = Join-Path $binDirectory 'yt-dlp.exe'
    Invoke-WebRequest -Uri 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe' -OutFile $ytdlpPath -ErrorAction Stop
    Add-ToUserPath -Directory $binDirectory
    $results['yt-dlp'] = "최신 버전 다운로드 완료 ($ytdlpPath)"
}
catch {
    $results['yt-dlp'] = "실패: $($_.Exception.Message)"
}

# --- Python + Playwright (optional, FrameRate only) ---
if ($installPython) {
    Write-Host '[설치] Python...' -ForegroundColor DarkGray
    if ($winget) {
        try {
            & winget install --id Python.Python.3.12 -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        }
        catch { }
    }
    $pythonCommand = Get-Command 'py' -ErrorAction SilentlyContinue
    if ($pythonCommand) {
        try {
            Write-Host '[설치] Playwright (시간이 걸립니다)...' -ForegroundColor DarkGray
            & $pythonCommand.Source -m pip install --quiet playwright 2>&1 | Out-Null
            & $pythonCommand.Source -m playwright install chromium 2>&1 | Out-Null
            $results['Python/Playwright'] = '설치 완료 (FrameRate 지원)'
        }
        catch {
            $results['Python/Playwright'] = "실패: $($_.Exception.Message)"
        }
    }
    else {
        $results['Python/Playwright'] = '실패 - Python을 찾지 못했습니다.'
    }
}
else {
    $results['Python/Playwright'] = '건너뜀 (FrameRate 지원 선택 안 함)'
}

Write-Host "`n== 3/6: dsdl CLI 설치 ==" -ForegroundColor Cyan
try {
    $dsdlProfileSource = Join-Path $sourceDirectory 'dsdl-profile.ps1'
    if (!(Test-Path -LiteralPath $dsdlProfileSource -PathType Leaf)) { throw 'dsdl-profile.ps1을 찾을 수 없습니다.' }
    & $dsdlProfileSource -Install
    $results['dsdl CLI'] = '설치 완료'
}
catch {
    $results['dsdl CLI'] = "실패: $($_.Exception.Message)"
}

Write-Host "`n== 4/6: dsdl 앱 파일 설치 ==" -ForegroundColor Cyan
try {
    foreach ($file in @('Invoke-DsdlDownload.ps1', 'DsdlApp.ps1')) {
        $src = Join-Path $sourceDirectory $file
        if (!(Test-Path -LiteralPath $src -PathType Leaf)) { throw "$file 을 찾을 수 없습니다." }
        $parseTokens = $null; $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($src, [ref]$parseTokens, [ref]$parseErrors) | Out-Null
        if ($parseErrors.Count -gt 0) { throw "$file 문법 오류: $($parseErrors | Out-String)" }
        Copy-Item -LiteralPath $src -Destination (Join-Path $moduleDirectory $file) -Force -ErrorAction Stop
    }
    $iconSrc = Join-Path $sourceDirectory 'dsdl.ico'
    if (Test-Path -LiteralPath $iconSrc -PathType Leaf) {
        Copy-Item -LiteralPath $iconSrc -Destination (Join-Path $moduleDirectory 'dsdl.ico') -Force -ErrorAction SilentlyContinue
    }
    $results['dsdl 앱 파일'] = '설치 완료'
}
catch {
    $results['dsdl 앱 파일'] = "실패: $($_.Exception.Message)"
}

Write-Host "`n== 5/6: 바탕화면 바로가기 생성 ==" -ForegroundColor Cyan
try {
    $appPath = Join-Path $moduleDirectory 'DsdlApp.ps1'
    $iconPath = Join-Path $moduleDirectory 'dsdl.ico'
    $desktop = [Environment]::GetFolderPath('Desktop')
    $shortcutPath = Join-Path $desktop 'dsdl.lnk'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe')
    $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$appPath`""
    $shortcut.WorkingDirectory = $moduleDirectory
    if (Test-Path -LiteralPath $iconPath -PathType Leaf) { $shortcut.IconLocation = $iconPath } else { $shortcut.IconLocation = 'powershell.exe,0' }
    $shortcut.Save()
    $results['바로가기'] = $shortcutPath
}
catch {
    $results['바로가기'] = "실패: $($_.Exception.Message)"
}

Write-Host "`n== 6/6: 결과 ==" -ForegroundColor Cyan
foreach ($key in $results.Keys) {
    Write-Host ("- {0}: {1}" -f $key, $results[$key])
}
Write-Host "`n설치가 끝났습니다. 새 PowerShell 창을 열면 PATH 변경이 완전히 적용됩니다." -ForegroundColor Green
Write-Host "바탕화면의 'dsdl' 바로가기로 앱을 실행하거나, 새 창에서  dsdl `"URL`"  로 바로 받을 수 있습니다." -ForegroundColor Green
