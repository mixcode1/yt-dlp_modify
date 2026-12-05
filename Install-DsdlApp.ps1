# One-shot setup for a fresh Windows computer: asks for the basic settings
# (download folder / resolution / Vimeo login browser), installs/updates
# Python, ffmpeg, Git, Deno and yt-dlp, installs the dsdl CLI profile (via
# dsdl-profile.ps1 -Install), installs the dsdl GUI app, saves the chosen
# settings for it, and adds a desktop shortcut.
# Run from the folder this file is in: .\Install-DsdlApp.ps1
# (or double-click install.bat in the same folder)
param()

$ErrorActionPreference = 'Continue'
$sourceDirectory = $PSScriptRoot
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

Write-Host "`n== 1/6: 기본 설정 ==" -ForegroundColor Cyan
$defaultDownloadDirectory = Join-Path ([Environment]::GetFolderPath('MyVideos')) 'yt-dlp'
Write-Host "다운로드 폴더 (Enter = 기본값: $defaultDownloadDirectory)"
$chosenFolder = Read-Host '폴더 경로'
if ([string]::IsNullOrWhiteSpace($chosenFolder)) { $chosenFolder = $defaultDownloadDirectory }
New-Item -ItemType Directory -Path $chosenFolder -Force -ErrorAction SilentlyContinue | Out-Null

Write-Host "`n기본 해상도:"
$chosenResolution = Read-MenuChoice -Prompt '선택 (Enter = 1)' `
    -Options @('최고화질 (제한 없음)', '1080p 이하', '720p 이하', '480p 이하') `
    -Values @('best', '1080', '720', '480') -DefaultIndex 0

Write-Host "`nVimeo 로그인 브라우저:"
$chosenBrowser = Read-MenuChoice -Prompt '선택 (Enter = 1)' `
    -Options @('자동 (저장된 쿠키 -> Whale -> Firefox)', 'Whale', 'Firefox') `
    -Values @('auto', 'whale', 'firefox') -DefaultIndex 0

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

Write-Host "`n== 2/6: 기본 프로그램 설치/업데이트 ==" -ForegroundColor Cyan

# --- winget ---
$winget = Get-Command winget -ErrorAction SilentlyContinue
if (!$winget) {
    Write-Warning 'winget이 없습니다. Microsoft Store에서 "앱 설치 관리자"를 설치한 뒤 다시 실행하면 Python/ffmpeg를 자동으로 받습니다. 지금은 두 프로그램 설치를 건너뜁니다.'
}

# --- Python ---
if ($winget) {
    try {
        Write-Host '[설치] Python...' -ForegroundColor DarkGray
        & winget install --id Python.Python.3.12 -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        & winget upgrade --id Python.Python.3.12 --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        $results['Python'] = 'winget으로 설치/업데이트 시도 완료'
    }
    catch {
        $results['Python'] = "실패: $($_.Exception.Message)"
    }
}
else {
    $results['Python'] = 'winget 없음 - 건너뜀 (py -m pip install playwright 등 FrameRate 기능에만 필요)'
}

# --- ffmpeg ---
$ffmpegReady = $false
if ($winget) {
    try {
        Write-Host '[설치] ffmpeg...' -ForegroundColor DarkGray
        & winget install --id Gyan.FFmpeg -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        & winget upgrade --id Gyan.FFmpeg --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        if (Get-Command ffmpeg -ErrorAction SilentlyContinue) {
            $ffmpegReady = $true
            $results['ffmpeg'] = 'winget으로 설치/업데이트 완료'
        }
    }
    catch { }
}
if (!$ffmpegReady -and !(Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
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
        $results['ffmpeg'] = "직접 다운로드로 설치 완료 ($binDirectory)"
    }
    catch {
        $results['ffmpeg'] = "실패: $($_.Exception.Message)"
    }
}
elseif (!$results.Contains('ffmpeg')) {
    $results['ffmpeg'] = '이미 설치되어 있음'
}

# --- Git (needed to git pull/push updates to this project) ---
if ($winget) {
    try {
        Write-Host '[설치] Git...' -ForegroundColor DarkGray
        & winget install --id Git.Git -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        & winget upgrade --id Git.Git --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        $results['Git'] = 'winget으로 설치/업데이트 시도 완료'
    }
    catch {
        $results['Git'] = "실패: $($_.Exception.Message)"
    }
}
else {
    $results['Git'] = 'winget 없음 - 건너뜀 (https://git-scm.com/download/win 에서 직접 설치 가능)'
}

# --- Deno (yt-dlp uses it to solve YouTube's JS signature/PO token challenges) ---
if (Get-Command deno -ErrorAction SilentlyContinue) {
    $results['Deno'] = '이미 설치되어 있음'
}
elseif ($winget) {
    try {
        Write-Host '[설치] Deno...' -ForegroundColor DarkGray
        & winget install --id DenoLand.Deno -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        & winget upgrade --id DenoLand.Deno --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
        if (Get-Command deno -ErrorAction SilentlyContinue) {
            $results['Deno'] = 'winget으로 설치 완료'
        }
        else {
            throw 'winget 설치 후에도 deno 명령을 찾을 수 없습니다.'
        }
    }
    catch {
        $results['Deno'] = "winget 실패, 직접 설치로 재시도: $($_.Exception.Message)"
    }
}
if (!$results.Contains('Deno') -or $results['Deno'] -like 'winget 실패*') {
    try {
        Write-Host '[설치] Deno (직접 설치 스크립트)...' -ForegroundColor DarkGray
        $env:DENO_INSTALL = Join-Path $env:LOCALAPPDATA 'dsdl\deno'
        Invoke-WebRequest -Uri 'https://deno.land/install.ps1' -UseBasicParsing | Invoke-Expression
        Add-ToUserPath -Directory (Join-Path $env:DENO_INSTALL 'bin')
        $results['Deno'] = "직접 설치 스크립트로 설치 완료 ($env:DENO_INSTALL\bin)"
    }
    catch {
        $results['Deno'] = "실패: $($_.Exception.Message) - YouTube 다운로드 시 JS 챌린지 해결이 안 될 수 있습니다."
    }
}

# --- yt-dlp (standalone exe, so dsdl's daily "-U" self-update keeps working) ---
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
    $results['dsdl 앱 파일'] = '설치 완료'
}
catch {
    $results['dsdl 앱 파일'] = "실패: $($_.Exception.Message)"
}

Write-Host "`n== 5/6: 바탕화면 바로가기 생성 ==" -ForegroundColor Cyan
try {
    $appPath = Join-Path $moduleDirectory 'DsdlApp.ps1'
    $desktop = [Environment]::GetFolderPath('Desktop')
    $shortcutPath = Join-Path $desktop 'dsdl.lnk'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe')
    $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$appPath`""
    $shortcut.WorkingDirectory = $moduleDirectory
    $shortcut.IconLocation = 'powershell.exe,0'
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
Write-Host "`n새 PowerShell 창을 열어야 PATH 변경이 완전히 적용됩니다. 바탕화면의 'dsdl' 바로가기로 앱을 실행하세요." -ForegroundColor Green
