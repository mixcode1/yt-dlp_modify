# Checks whether a downloaded video is already safe to import into
# Premiere Pro / After Effects (H.264 video, AAC audio, yuv420p, constant
# frame rate). If not, re-encodes it in place with ffmpeg.
# Called by dsdl via yt-dlp's "--exec after_move:...".
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$FilePath
)

if (!(Test-Path -LiteralPath $FilePath -PathType Leaf)) { exit 0 }

$extension = [IO.Path]::GetExtension($FilePath).TrimStart('.').ToLowerInvariant()
if ($extension -notin @('mp4', 'mov', 'mkv', 'webm', 'avi')) { exit 0 }

function Get-StreamProperty {
    param([string]$Path, [string]$Select, [string]$Entry)
    $probeArgs = @('-v', 'error', '-select_streams', $Select, '-show_entries', "stream=$Entry", '-of', 'csv=p=0', $Path)
    $output = & ffprobe @probeArgs 2>$null
    if ($LASTEXITCODE -ne 0 -or !$output) { return $null }
    return ($output | Select-Object -First 1)
}

$videoCodec = Get-StreamProperty -Path $FilePath -Select 'v:0' -Entry 'codec_name'
$pixelFormat = Get-StreamProperty -Path $FilePath -Select 'v:0' -Entry 'pix_fmt'
$audioCodec = Get-StreamProperty -Path $FilePath -Select 'a:0' -Entry 'codec_name'
$realFrameRate = Get-StreamProperty -Path $FilePath -Select 'v:0' -Entry 'r_frame_rate'
$avgFrameRate = Get-StreamProperty -Path $FilePath -Select 'v:0' -Entry 'avg_frame_rate'

$needsReencode = $false
if ($videoCodec -ne 'h264') { $needsReencode = $true }
if ($pixelFormat -and $pixelFormat -ne 'yuv420p') { $needsReencode = $true }
if ($audioCodec -and $audioCodec -ne 'aac') { $needsReencode = $true }
# A mismatch usually means a variable frame rate, which causes audio-sync
# problems in Premiere/After Effects.
if ($realFrameRate -and $avgFrameRate -and $realFrameRate -ne $avgFrameRate) { $needsReencode = $true }

if (!$needsReencode) {
    Write-Host "[dsdl] Codec already Premiere/After Effects compatible (H.264/AAC, CFR) - skipping re-encode: $FilePath" -ForegroundColor DarkGray
    exit 0
}

$tempPath = [IO.Path]::ChangeExtension($FilePath, '.nle_tmp.mp4')
Write-Host "[dsdl] Re-encoding for Premiere/After Effects compatibility (source: video=$videoCodec audio=$audioCodec)..." -ForegroundColor Cyan

$ffmpegArgs = @(
    '-y', '-hide_banner', '-loglevel', 'error',
    '-i', $FilePath,
    '-c:v', 'libx264', '-crf', '18', '-preset', 'slow', '-pix_fmt', 'yuv420p', '-vsync', 'cfr',
    '-c:a', 'aac', '-b:a', '192k',
    '-movflags', '+faststart',
    $tempPath
)
& ffmpeg @ffmpegArgs

if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $tempPath -PathType Leaf)) {
    Write-Warning "[dsdl] Re-encode failed; keeping the original file as downloaded: $FilePath"
    if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
    exit 1
}

$finalPath = [IO.Path]::ChangeExtension($FilePath, '.mp4')
Move-Item -LiteralPath $tempPath -Destination $finalPath -Force
if ($finalPath -ne $FilePath) { Remove-Item -LiteralPath $FilePath -Force -ErrorAction SilentlyContinue }
Write-Host "[dsdl] Re-encode complete: $finalPath" -ForegroundColor Green
