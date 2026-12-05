# dsdl profile module and installer. Windows PowerShell 5.1 / PowerShell 7.
# Install: . .\dsdl-profile.ps1 -Install
param([switch]$Install)

function dsdl {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Url,
        [string]$DownloadDirectory = 'F:\youtube_dl',
        [string]$Browser,
        # Caps video height (e.g. '1080', '720'). Omit this parameter entirely to
        # keep each site's old default (YouTube capped at 1080, everything else
        # uncapped). Pass '' or 'best' explicitly to remove the cap everywhere,
        # including YouTube.
        [string]$MaxHeight
    )

    try {
        $pageUri = $null
        if (![uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$pageUri)) {
            throw 'Invalid URL.'
        }
        if ($pageUri.Scheme -notin @('http', 'https')) {
            throw 'Enter an http or https URL.'
        }
        $ytCommand = Get-Command 'yt-dlp' -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if (!$ytCommand) { throw 'yt-dlp was not found. Check installation and PATH.' }
        $ytExecutable = $ytCommand.Source

        $stateDirectory = Join-Path $env:LOCALAPPDATA 'dsdl'
        New-Item -ItemType Directory -Path $stateDirectory -Force -ErrorAction SilentlyContinue | Out-Null

        # Vimeo (and others) often break on an outdated yt-dlp, since extraction
        # logic changes often. Check for an update at most once a day; never
        # block the download if the check itself fails.
        try {
            $lastCheckPath = Join-Path $stateDirectory '.last_update_check'
            $shouldCheck = $true
            if (Test-Path -LiteralPath $lastCheckPath -PathType Leaf) {
                $elapsed = (Get-Date) - (Get-Item -LiteralPath $lastCheckPath).LastWriteTime
                if ($elapsed.TotalHours -lt 24) { $shouldCheck = $false }
            }
            if ($shouldCheck) {
                Write-Host '[dsdl] Checking for yt-dlp updates...' -ForegroundColor DarkGray
                & $ytExecutable -U 2>&1 | Out-Null
                Set-Content -LiteralPath $lastCheckPath -Value (Get-Date).ToString('o') -ErrorAction SilentlyContinue
            }
        }
        catch { }

        $siteHost = $pageUri.DnsSafeHost.ToLowerInvariant()
        $targetUrl = $Url
        $refererUrl = $null
        $outputTemplate = '%(title)s.%(ext)s'
        $formatSelector = 'bv*+ba/b'

        if (!(Test-Path -LiteralPath $DownloadDirectory -PathType Container)) {
            New-Item -ItemType Directory -Path $DownloadDirectory -Force -ErrorAction Stop | Out-Null
        }

        # Dropshot: preserve the original page-data extraction.
        if ($siteHost -eq 'match.dropshot.io' -and $pageUri.AbsolutePath -match '^/portfolio/([^/]+)/?$') {
            $portfolioId = $Matches[1]
            try {
                Write-Host 'Dropshot: reading page...' -ForegroundColor Cyan
                $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -ErrorAction Stop
                $html = [string]$response.Content
                $dataMatch = [regex]::Match($html, '(?is)<script\b[^>]*\bid\s*=\s*["'']__NEXT_DATA__["''][^>]*>(.*?)</script>')
                if (!$dataMatch.Success) { throw 'Page data not found.' }
                $pageData = $dataMatch.Groups[1].Value | ConvertFrom-Json -ErrorAction Stop
                $item = $pageData.props.pageProps.dehydratedState.queries |
                    ForEach-Object { $_.state.data } |
                    Where-Object { $_.id -eq $portfolioId -and $_.video.id } |
                    Select-Object -First 1
                $videoGuid = [guid]::Empty
                if (!$item -or ![guid]::TryParse([string]$item.video.id, [ref]$videoGuid)) {
                    throw 'Video ID not found.'
                }
                $videoTitle = [string]$item.title
                if ([string]::IsNullOrWhiteSpace($videoTitle)) { $videoTitle = $portfolioId }
                $videoTitle = $videoTitle -replace '[<>:"/\\|?*\x00-\x1F]', '_'
                $videoTitle = $videoTitle.Replace('%', '%%')
                $outputTemplate = "$videoTitle.%(ext)s"
                $targetUrl = "https://video.match.dropshot.io/$videoGuid/video.mpd"
                $refererUrl = $Url
            }
            catch {
                Write-Warning ('Dropshot parsing failed: ' + $_.Exception.Message)
                Write-Host 'Trying the original URL with yt-dlp...'
            }
        }
        elseif ($siteHost -eq 'vidfolio.kr' -or $siteHost.EndsWith('.vidfolio.kr')) {
            try {
                Write-Host 'Vidfolio: reading page...' -ForegroundColor Cyan
                $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -ErrorAction Stop
                $html = [System.Net.WebUtility]::HtmlDecode([string]$response.Content)
                $html = $html.Replace('\/', '/')
                $embedMatch = [regex]::Match($html, '(?i)(?:https?:)?//(?:player\.vimeo\.com/video/\d+|(?:www\.)?youtube(?:-nocookie)?\.com/embed/[A-Za-z0-9_-]+)[^"''<>\s\\]*')
                if ($embedMatch.Success) {
                    $targetUrl = $embedMatch.Value
                    if ($targetUrl.StartsWith('//')) { $targetUrl = 'https:' + $targetUrl }
                    $refererUrl = $Url
                    Write-Host 'Vidfolio: embedded player found.'
                }
                else { Write-Host 'No player found. Trying yt-dlp on the page...' }
            }
            catch {
                Write-Warning ('Vidfolio parsing failed: ' + $_.Exception.Message)
                Write-Host 'Trying the original URL with yt-dlp...'
            }
        }
        elseif ($siteHost -eq 'framerate.tv' -or $siteHost.EndsWith('.framerate.tv')) {
            Write-Host 'FrameRate: finding the video stream and page title...' -ForegroundColor Cyan
            $pythonCommand = Get-Command 'py' -CommandType Application -ErrorAction SilentlyContinue |
                Select-Object -First 1
            if (!$pythonCommand) { throw 'Python launcher not found. Install Python and Playwright.' }
            $extractScript = @'
import json
import sys
try:
    from playwright.sync_api import sync_playwright
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        try:
            page = browser.new_page()
            page.goto(sys.argv[1], wait_until='domcontentloaded', timeout=60000)
            player = page.locator('mux-player').first
            player.wait_for(state='attached', timeout=30000)
            player.evaluate('''el => {
                el.muted = true;
                try {
                    const result = el.play();
                    if (result && result.catch) result.catch(() => {});
                } catch (_) {}
            }''')
            stream_handle = page.wait_for_function(r'''() => {
                function findStream(root) {
                    for (const el of root.querySelectorAll('*')) {
                        const tag = el.tagName.toLowerCase();
                        if (['mux-video', 'video', 'source'].includes(tag)) {
                            const src = el.getAttribute('src');
                            if (src && /^https?:\/\//i.test(src)) return src;
                        }
                        if (el.shadowRoot) {
                            const found = findStream(el.shadowRoot);
                            if (found) return found;
                        }
                    }
                    return null;
                }
                const player = document.querySelector('mux-player');
                if (!player) return null;
                const src = player.getAttribute('src');
                if (src && /^https?:\/\//i.test(src)) return src;
                return findStream(player.shadowRoot || player);
            }''', timeout=30000)
            stream_url = stream_handle.json_value()

            # Prefer the displayed work heading over site navigation headings.
            page_title = page.title().rsplit(' | FrameRate', 1)[0].strip()
            work_title = page_title.rsplit(' \u2014 ', 1)[0].strip()
            headings = []
            for heading in page.locator('h1, h2, h3').all():
                if heading.is_visible():
                    text = heading.inner_text().strip()
                    if text:
                        headings.append(text)
            title = next((text for text in headings if text == work_title), None)
            if not title:
                title = next((text for text in headings if text == page_title), None)
            if not title:
                title = work_title
            if not title:
                raise RuntimeError('The page video title could not be found.')
            print(json.dumps({'url': stream_url, 'title': title}, ensure_ascii=True))
        finally:
            browser.close()
except Exception as exc:
    print('FrameRate extraction failed: ' + str(exc), file=sys.stderr)
    sys.exit(1)
'@
            $extractResult = $extractScript | & $pythonCommand.Source - $Url
            if ($LASTEXITCODE -ne 0) {
                throw 'FrameRate extraction failed. Check the error above. Setup: py -m pip install playwright; py -m playwright install chromium'
            }
            $videoInfo = ($extractResult -join "`n") | ConvertFrom-Json -ErrorAction Stop
            $streamUri = $null
            if (![uri]::TryCreate([string]$videoInfo.url, [System.UriKind]::Absolute, [ref]$streamUri)) {
                throw 'FrameRate returned an invalid video URL.'
            }
            if ($streamUri.Scheme -notin @('http', 'https')) {
                throw 'FrameRate did not return an HTTP video stream.'
            }
            $targetUrl = $streamUri.AbsoluteUri
            $refererUrl = $Url
            $videoTitle = [string]$videoInfo.title
            if ([string]::IsNullOrWhiteSpace($videoTitle)) { throw 'FrameRate page title was empty.' }
            $videoTitle = $videoTitle -replace '[<>:"/\\|?*\x00-\x1F]', '_'
            $videoTitle = $videoTitle.Replace('%', '%%')
            $outputTemplate = "$videoTitle.%(ext)s"
            Write-Host ('FrameRate title: ' + $videoInfo.title) -ForegroundColor Green
        }

        $targetUri = [uri]$targetUrl
        $targetHost = $targetUri.DnsSafeHost.ToLowerInvariant()
        $isVimeo = ($targetHost -eq 'vimeo.com' -or $targetHost.EndsWith('.vimeo.com'))
        $isYouTube = (
            $targetHost -eq 'youtu.be' -or $targetHost -eq 'youtube.com' -or
            $targetHost.EndsWith('.youtube.com') -or $targetHost -eq 'youtube-nocookie.com' -or
            $targetHost.EndsWith('.youtube-nocookie.com')
        )
        # Height cap: only overrides a site's default when the caller actually
        # passed -MaxHeight (even as '' or 'best', meaning "no cap"). Not
        # passing it at all keeps each site's original default below.
        $heightWasSpecified = $PSBoundParameters.ContainsKey('MaxHeight')
        $explicitHeight = $null
        if ($heightWasSpecified -and ![string]::IsNullOrWhiteSpace($MaxHeight) -and $MaxHeight -ne 'best') {
            $explicitHeight = $MaxHeight
        }

        if ($isYouTube) {
            $youTubeHeight = if ($heightWasSpecified) { $explicitHeight } else { '1080' }
            $formatSelector = if ($youTubeHeight) { "bv[height<=$youTubeHeight]+ba/b[height<=$youTubeHeight]" } else { 'bv+ba/b' }
        }
        elseif ($isVimeo) {
            # Prefer H.264 video + AAC audio so Premiere/After Effects can import
            # the file as-is. Falls back to whatever is available otherwise;
            # Normalize-ForNle.ps1 catches anything still incompatible below.
            $heightFilter = if ($explicitHeight) { "[height<=$explicitHeight]" } else { '' }
            $formatSelector = "bv*[vcodec~='^(avc1|h264)']$heightFilter+ba[acodec~='^(mp4a|aac)']/b[vcodec~='^(avc1|h264)']$heightFilter/bv*$heightFilter+ba/b"
        }
        elseif ($targetHost -eq 'videocon.io' -or $targetHost.EndsWith('.videocon.io')) {
            $heightFilter = if ($explicitHeight) { "[height<=$explicitHeight]" } else { '' }
            $formatSelector = "bv*[ext=mp4]$heightFilter+ba[ext=m4a]/b[ext=mp4]$heightFilter/bv*$heightFilter+ba/b"
        }
        else {
            $heightFilter = if ($explicitHeight) { "[height<=$explicitHeight]" } else { '' }
            $formatSelector = "bv*$heightFilter+ba/b"
        }

        $downloadArgs = @(
            '--no-playlist', '--windows-filenames', '--trim-filenames', '180',
            '--encoding', 'utf-8',
            '-P', $DownloadDirectory, '-o', $outputTemplate,
            '-f', $formatSelector, '--merge-output-format', 'mp4',
            '--concurrent-fragments', '4', '--retries', '10', '--fragment-retries', '10'
        )
        if ($refererUrl) { $downloadArgs += @('--referer', $refererUrl) }

        if ($isVimeo) {
            # After the file lands, verify it is H.264/AAC/yuv420p/CFR and
            # re-encode with ffmpeg only if it isn't (Premiere/After Effects fix).
            $normalizeScript = Join-Path $PSScriptRoot 'Normalize-ForNle.ps1'
            if (Test-Path -LiteralPath $normalizeScript -PathType Leaf) {
                $downloadArgs += @('--exec', "after_move:powershell -NoProfile -ExecutionPolicy Bypass -File `"$normalizeScript`" %(filepath)q")
            }
            else {
                Write-Warning "[dsdl] Normalize-ForNle.ps1 not found next to dsdl-profile.ps1; skipping codec check."
            }
        }

        # Cookie fallback chain: for most sites, try with no cookies first (the
        # fast path that already works for public videos). If that fails, and
        # the caller didn't force a specific browser, fall back through a
        # saved cookies file (works even while the browser is open, since it
        # never touches the browser), then Whale, then Firefox. Vimeo skips
        # the no-cookie attempt since it almost always needs a login. Whatever
        # browser attempt succeeds also dumps its cookies to the shared file,
        # so once one run succeeds, later runs use the file first and only
        # fall back to the browser again once those cookies expire. Each
        # attempt is itself retried once, since a transient failure (e.g. a
        # signed download URL expiring on a slow connection) often succeeds on
        # a fresh try that re-extracts new URLs.
        $cookiesFile = Join-Path $stateDirectory 'browser-cookies.txt'
        $legacyCookiesFile = Join-Path $stateDirectory 'vimeo-cookies.txt'
        if (!(Test-Path -LiteralPath $cookiesFile -PathType Leaf) -and (Test-Path -LiteralPath $legacyCookiesFile -PathType Leaf)) {
            Copy-Item -LiteralPath $legacyCookiesFile -Destination $cookiesFile -ErrorAction SilentlyContinue
        }
        if (![string]::IsNullOrWhiteSpace($Browser)) {
            $cookieAttempts = @(@{ Mode = 'browser'; Name = $Browser })
        }
        else {
            # Auto chain for general users: try with no cookies first (fast path),
            # then a saved cookies file, then each common browser in turn. The
            # browser order favors what most people use (Chrome/Edge) before the
            # ones this project's original author prefers (Whale/Firefox).
            $cookieAttempts = @()
            if (!$isVimeo) { $cookieAttempts += @{ Mode = 'none'; Name = 'no cookies' } }
            if (Test-Path -LiteralPath $cookiesFile -PathType Leaf) {
                $cookieAttempts += @{ Mode = 'file'; Name = 'saved cookies file' }
            }
            $cookieAttempts += @{ Mode = 'browser'; Name = 'chrome' }
            $cookieAttempts += @{ Mode = 'browser'; Name = 'edge' }
            $cookieAttempts += @{ Mode = 'browser'; Name = 'whale' }
            $cookieAttempts += @{ Mode = 'browser'; Name = 'firefox' }
        }
        Write-Host "`nSite: $targetHost" -ForegroundColor Cyan
        Write-Host "Save to: $DownloadDirectory`n" -ForegroundColor Cyan
        $usedCookieFallback = $false
        $downloadExitCode = 1
        for ($i = 0; $i -lt $cookieAttempts.Count; $i++) {
            $attempt = $cookieAttempts[$i]
            $attemptArgs = @($downloadArgs)
            if ($attempt.Mode -eq 'file') {
                Write-Host "Login cookies: $($attempt.Name)" -ForegroundColor Cyan
                $attemptArgs += @('--cookies', $cookiesFile)
                $usedCookieFallback = $true
            }
            elseif ($attempt.Mode -eq 'browser') {
                Write-Host "Login cookies: $($attempt.Name)" -ForegroundColor Cyan
                # Persist whatever cookies this attempt ends up using, so a
                # success here refreshes the saved file for next time.
                $attemptArgs += @('--cookies-from-browser', $attempt.Name, '--cookies', $cookiesFile)
                $usedCookieFallback = $true
            }
            $attemptArgs += @('--', $targetUrl)
            for ($retry = 0; $retry -lt 2; $retry++) {
                if ($retry -gt 0) {
                    Write-Warning "Retrying this attempt once more (fresh URLs may fix an expired/transient 403)..."
                    Start-Sleep -Seconds 2
                }
                & $ytExecutable @attemptArgs
                $downloadExitCode = $LASTEXITCODE
                if ($downloadExitCode -eq 0) { break }
            }
            if ($downloadExitCode -eq 0) { break }
            if ($i -lt $cookieAttempts.Count - 1) {
                $nextName = $cookieAttempts[$i + 1].Name
                Write-Warning "$($attempt.Name) attempt failed. Retrying with: $nextName"
            }
        }
        if ($downloadExitCode -ne 0) {
            if ($usedCookieFallback) {
                throw "Download failed (exit code: $downloadExitCode). Sign in on this site in Whale or Firefox, then retry - a successful run saves working cookies to '$cookiesFile' so later downloads won't need the browser. For cookie-copy errors, close that browser (including background processes), then retry. See the original errors above."
            }
            throw "yt-dlp failed (exit code: $downloadExitCode). See the error above."
        }
        Write-Host "`nCompleted." -ForegroundColor Green
    }
    catch { Write-Error -Message $_.Exception.Message }
}

if ($Install) {
    # Validate this complete module before touching the user's profile.
    $parseTokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile(
        $PSCommandPath, [ref]$parseTokens, [ref]$parseErrors
    ) | Out-Null
    if ($parseErrors.Count -gt 0) { throw ($parseErrors | Out-String) }
    if (!$env:LOCALAPPDATA) { throw 'This installer requires Windows LOCALAPPDATA.' }

    $sourceDirectory = Split-Path -Parent $PSCommandPath
    $sourceNormalizeScript = Join-Path $sourceDirectory 'Normalize-ForNle.ps1'
    if (!(Test-Path -LiteralPath $sourceNormalizeScript -PathType Leaf)) {
        throw "Normalize-ForNle.ps1 was not found next to dsdl-profile.ps1 in $sourceDirectory."
    }
    $normalizeParseTokens = $null
    $normalizeParseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile(
        $sourceNormalizeScript, [ref]$normalizeParseTokens, [ref]$normalizeParseErrors
    ) | Out-Null
    if ($normalizeParseErrors.Count -gt 0) { throw ($normalizeParseErrors | Out-String) }

    $moduleDirectory = Join-Path $env:LOCALAPPDATA 'dsdl'
    $modulePath = Join-Path $moduleDirectory 'dsdl-profile.ps1'
    New-Item -ItemType Directory -Path $moduleDirectory -Force -ErrorAction Stop | Out-Null
    if ([IO.Path]::GetFullPath($PSCommandPath) -ne [IO.Path]::GetFullPath($modulePath)) {
        Copy-Item -LiteralPath $PSCommandPath -Destination $modulePath -Force -ErrorAction Stop
    }
    Copy-Item -LiteralPath $sourceNormalizeScript -Destination (Join-Path $moduleDirectory 'Normalize-ForNle.ps1') -Force -ErrorAction Stop

    $profilePath = [string]$PROFILE
    $profileDirectory = Split-Path -Parent $profilePath
    New-Item -ItemType Directory -Path $profileDirectory -Force -ErrorAction Stop | Out-Null
    $profileText = ''
    if (Test-Path -LiteralPath $profilePath) {
        $profileText = [IO.File]::ReadAllText($profilePath)
    }
    $loader = ". '" + $modulePath.Replace("'", "''") + "' # dsdl-managed-loader"
    # Reinstall moves our one loader to the end, so it overrides old dsdl definitions.
    $profileText = [regex]::Replace($profileText, '(?m)^.*# dsdl-managed-loader\r?$\n?', '')
    $newProfileText = $profileText.TrimEnd("`r", "`n") + "`r`n`r`n" + $loader + "`r`n"
    $profileTokens = $null
    $profileErrors = $null
    [System.Management.Automation.Language.Parser]::ParseInput(
        $newProfileText, [ref]$profileTokens, [ref]$profileErrors
    ) | Out-Null
    if ($profileErrors.Count -gt 0) {
        throw 'Existing profile contains syntax errors; it was not changed.'
    }
    if (Test-Path -LiteralPath $profilePath) {
        $backupPath = $profilePath + '.dsdl-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.bak'
        Copy-Item -LiteralPath $profilePath -Destination $backupPath -ErrorAction Stop
        Write-Host "Profile backup: $backupPath"
    }
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [IO.File]::WriteAllText($profilePath, $newProfileText, $utf8Bom)
    Write-Host "Installed: $modulePath" -ForegroundColor Green
    Write-Host 'dsdl is ready in this dot-sourced session and new PowerShell sessions.' -ForegroundColor Green
}
