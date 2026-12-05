# Renders the dsdl app icon (rounded square, orange->violet gradient, white
# download arrow into a tray) at several sizes and packs them into dsdl.ico.
# PNG-compressed .ico entries (supported on Vista+). Run: .\Make-Icon.ps1
param(
    [string]$OutputPath = (Join-Path $PSScriptRoot 'dsdl.ico')
)

Add-Type -AssemblyName System.Drawing

function New-IconBitmap {
    param([int]$Size)
    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.Clear([System.Drawing.Color]::Transparent)

    # Rounded square tile (leave a little padding).
    $pad = [Math]::Round($Size * 0.06)
    $rect = New-Object System.Drawing.Rectangle($pad, $pad, ($Size - $pad * 2), ($Size - $pad * 2))
    $radius = [int]($Size * 0.24)
    $d = $radius * 2
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc($rect.X, $rect.Y, $d, $d, 180, 90)
    $path.AddArc($rect.Right - $d, $rect.Y, $d, $d, 270, 90)
    $path.AddArc($rect.Right - $d, $rect.Bottom - $d, $d, $d, 0, 90)
    $path.AddArc($rect.X, $rect.Bottom - $d, $d, $d, 90, 90)
    $path.CloseFigure()

    # Orange gradient to match the design handoff (#ffae64 -> #e96628 -> #a6380b).
    $cTop = [System.Drawing.ColorTranslator]::FromHtml('#ffae64')
    $cMid = [System.Drawing.ColorTranslator]::FromHtml('#e96628')
    $cBot = [System.Drawing.ColorTranslator]::FromHtml('#a6380b')
    $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $cTop, $cBot, 55.0)
    $blend = New-Object System.Drawing.Drawing2D.ColorBlend(3)
    $blend.Colors = @($cTop, $cMid, $cBot)
    $blend.Positions = @(0.0, 0.45, 1.0)
    $brush.InterpolationColors = $blend
    $g.FillPath($brush, $path)

    # White download glyph: a downward arrow above a tray (open box).
    $white = [System.Drawing.Color]::White
    $wb = New-Object System.Drawing.SolidBrush($white)
    $cx = $Size / 2.0
    $cy = $Size / 2.0

    # Arrow shaft
    $shaftW = $Size * 0.12
    $shaftTop = $Size * 0.26
    $shaftBot = $Size * 0.52
    $shaft = New-Object System.Drawing.RectangleF(($cx - $shaftW / 2), $shaftTop, $shaftW, ($shaftBot - $shaftTop))
    $g.FillRectangle($wb, $shaft)

    # Arrow head (triangle)
    $headW = $Size * 0.30
    $headTipY = $Size * 0.66
    $headTopY = $Size * 0.48
    $pts = @(
        (New-Object System.Drawing.PointF(($cx - $headW / 2), $headTopY)),
        (New-Object System.Drawing.PointF(($cx + $headW / 2), $headTopY)),
        (New-Object System.Drawing.PointF($cx, $headTipY))
    )
    $g.FillPolygon($wb, $pts)

    # Tray (open box under the arrow)
    $penW = [float]($Size * 0.075)
    $pen = New-Object System.Drawing.Pen($white, $penW)
    $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $trayY = $Size * 0.72
    $trayLX = $Size * 0.30
    $trayRX = $Size * 0.70
    $trayDrop = $Size * 0.12
    $g.DrawLine($pen, [float]$trayLX, [float]($trayY - $trayDrop), [float]$trayLX, [float]$trayY)
    $g.DrawLine($pen, [float]$trayLX, [float]$trayY, [float]$trayRX, [float]$trayY)
    $g.DrawLine($pen, [float]$trayRX, [float]$trayY, [float]$trayRX, [float]($trayY - $trayDrop))

    $pen.Dispose(); $wb.Dispose(); $brush.Dispose(); $path.Dispose(); $g.Dispose()
    return $bmp
}

# Convert a 32bpp bitmap into a DIB icon image (BITMAPINFOHEADER + bottom-up
# BGRA XOR bitmap + a zero AND mask). DIB entries work with System.Drawing.Icon
# and ps2exe's -iconFile, unlike PNG-compressed entries.
function ConvertTo-DibIconBytes {
    param([System.Drawing.Bitmap]$Bitmap)
    $w = $Bitmap.Width; $h = $Bitmap.Height
    $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
    $data = $Bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    $buf = New-Object byte[] ($stride * $h)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $buf.Length)
    $Bitmap.UnlockBits($data)

    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    $andStride = [int]([Math]::Floor(($w + 31) / 32) * 4)
    $xorSize = $w * 4 * $h
    $andSize = $andStride * $h
    # BITMAPINFOHEADER
    $bw.Write([uint32]40)
    $bw.Write([int32]$w)
    $bw.Write([int32]($h * 2))     # height = XOR + AND
    $bw.Write([uint16]1)
    $bw.Write([uint16]32)
    $bw.Write([uint32]0)
    $bw.Write([uint32]($xorSize + $andSize))
    $bw.Write([int32]0); $bw.Write([int32]0)
    $bw.Write([uint32]0); $bw.Write([uint32]0)
    # XOR bitmap, bottom-up
    for ($y = $h - 1; $y -ge 0; $y--) {
        $bw.Write($buf, $y * $stride, $w * 4)
    }
    # AND mask, all zero (alpha channel handles transparency)
    $zero = New-Object byte[] $andStride
    for ($y = 0; $y -lt $h; $y++) { $bw.Write($zero, 0, $andStride) }
    $bw.Flush()
    $bytes = $ms.ToArray()
    $bw.Close(); $ms.Dispose()
    return , $bytes
}

$sizes = @(16, 24, 32, 48, 64, 128, 256)
$images = @()
foreach ($s in $sizes) {
    $bmp = New-IconBitmap -Size $s
    $images += , @{ Size = $s; Bytes = (ConvertTo-DibIconBytes -Bitmap $bmp) }
    $bmp.Dispose()
}

# Write ICO: ICONDIR header + one ICONDIRENTRY per image + DIB payloads.
$fs = New-Object System.IO.FileStream($OutputPath, [System.IO.FileMode]::Create)
$bw = New-Object System.IO.BinaryWriter($fs)
$bw.Write([uint16]0)              # reserved
$bw.Write([uint16]1)              # type = icon
$bw.Write([uint16]$images.Count)

$offset = 6 + (16 * $images.Count)
foreach ($p in $images) {
    $dim = if ($p.Size -ge 256) { 0 } else { $p.Size }
    $bw.Write([byte]$dim)         # width
    $bw.Write([byte]$dim)         # height
    $bw.Write([byte]0)            # palette
    $bw.Write([byte]0)            # reserved
    $bw.Write([uint16]1)          # color planes
    $bw.Write([uint16]32)         # bits per pixel
    $bw.Write([uint32]$p.Bytes.Length)
    $bw.Write([uint32]$offset)
    $offset += $p.Bytes.Length
}
foreach ($p in $images) { $bw.Write([byte[]]$p.Bytes, 0, $p.Bytes.Length) }
$bw.Flush(); $bw.Close(); $fs.Close()

Write-Host "Icon written: $OutputPath" -ForegroundColor Green
