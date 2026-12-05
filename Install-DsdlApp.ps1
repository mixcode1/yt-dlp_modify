# One-shot setup for a fresh Windows computer: installs/updates Python,
# ffmpeg and yt-dlp, installs the dsdl CLI profile (via dsdl-profile.ps1
# -Install), installs the dsdl GUI app, and adds a desktop shortcut for it.
# Run from the folder this file is in: .\Install-DsdlApp.ps1
param()

$ErrorActionPreference = 'Continue'
$sourceDirectory = $PSScriptRoot
$moduleDirectory = Join-Path $env:LOCALAPPDATA 'dsdl'
$binDirectory = Join-Path $moduleDirectory 'bin'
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

Write-Host "`n== 1/5: 기본 프로그램 설치/업데이트 ==" -ForegroundColor Cyan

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

Write-Host "`n== 2/5: dsdl CLI 설치 ==" -ForegroundColor Cyan
try {
    $dsdlProfileSource = Join-Path $sourceDirectory 'dsdl-profile.ps1'
    if (!(Test-Path -LiteralPath $dsdlProfileSource -PathType Leaf)) { throw 'dsdl-profile.ps1을 찾을 수 없습니다.' }
    & $dsdlProfileSource -Install
    $results['dsdl CLI'] = '설치 완료'
}
catch {
    $results['dsdl CLI'] = "실패: $($_.Exception.Message)"
}

Write-Host "`n== 3/5: dsdl 앱 파일 설치 ==" -ForegroundColor Cyan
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

Write-Host "`n== 4/5: 바탕화면 바로가기 생성 ==" -ForegroundColor Cyan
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

Write-Host "`n== 5/5: 결과 ==" -ForegroundColor Cyan
foreach ($key in $results.Keys) {
    Write-Host ("- {0}: {1}" -f $key, $results[$key])
}
Write-Host "`n새 PowerShell 창을 열어야 PATH 변경이 완전히 적용됩니다. 바탕화면의 'dsdl' 바로가기로 앱을 실행하세요." -ForegroundColor Green
