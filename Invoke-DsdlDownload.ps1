# Thin CLI wrapper around the dsdl function, meant to be launched as its own
# child process (e.g. by DsdlApp.ps1) so each queued download is an isolated
# process with a plain 0/1 exit code.
param(
    [Parameter(Mandatory = $true)]
    [string]$Url,
    [string]$DownloadDirectory,
    [string]$Browser,
    [string]$MaxHeight
)

# Emit UTF-8 so Korean filenames in yt-dlp's output are not lost to "?" when the
# parent (DsdlApp.ps1) reads this process's stdout.
$env:PYTHONUTF8 = '1'
$env:PYTHONIOENCODING = 'utf-8'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
try { $OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$dsdlProfile = Join-Path $PSScriptRoot 'dsdl-profile.ps1'
if (!(Test-Path -LiteralPath $dsdlProfile -PathType Leaf)) {
    Write-Host "[dsdl] dsdl-profile.ps1 not found next to Invoke-DsdlDownload.ps1 ($PSScriptRoot)." -ForegroundColor Red
    exit 1
}
. $dsdlProfile

$dsdlParams = @{ Url = $Url }
if (![string]::IsNullOrWhiteSpace($DownloadDirectory)) { $dsdlParams.DownloadDirectory = $DownloadDirectory }
if (![string]::IsNullOrWhiteSpace($Browser)) { $dsdlParams.Browser = $Browser }
# Only forward -MaxHeight when the caller actually set it, so dsdl's own
# per-site default (see dsdl-profile.ps1) still applies otherwise.
if ($PSBoundParameters.ContainsKey('MaxHeight')) { $dsdlParams.MaxHeight = $MaxHeight }

dsdl @dsdlParams
if ($?) { exit 0 } else { exit 1 }
