# =====================================================================
#  Makes an app icon (.ico): the llama of Llama Chat with a round badge
#  in the bottom right corner that shows a short text, such as "</>".
#
#  Llama Code's code.ico was made with it:
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\make-app-icon.ps1 `
#      -BadgeText '</>' -BadgeColor '#2E9E6B' -OutFile 'Llama Code\code.ico'
#
#  The .ico holds 6 sizes (256, 64, 48, 32, 24, 16 pixels), each stored as a
#  PNG picture, as Windows 10 and 11 read them. Paths are from Llama Studio.
# =====================================================================

param(
    [string]$BaseIcon = 'Llama Chat\llama.ico',   # its first picture is the 256 pixel llama
    [Parameter(Mandatory)][string]$BadgeText,
    [string]$BadgeColor = '#2E9E6B',
    [Parameter(Mandatory)][string]$OutFile
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$StudioDir = Split-Path -Parent $PSScriptRoot
$BaseIcon = Join-Path $StudioDir $BaseIcon
$OutFile  = Join-Path $StudioDir $OutFile
$Sizes = @(256, 64, 48, 32, 24, 16)

# The first picture inside an .ico file, as a bitmap. The file starts with a
# 6 byte header; then 16 bytes per picture, with its length and where it starts.
function Read-FirstIconPicture($path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $length = [BitConverter]::ToUInt32($bytes, 6 + 8)
    $start  = [BitConverter]::ToUInt32($bytes, 6 + 12)
    $stream = New-Object IO.MemoryStream(, $bytes[$start..($start + $length - 1)])
    return [Drawing.Bitmap]::FromStream($stream)
}

# The llama with the badge, 256 x 256
function New-BadgePicture($llama) {
    $picture = New-Object Drawing.Bitmap 256, 256
    $graphics = [Drawing.Graphics]::FromImage($picture)
    $graphics.SmoothingMode = 'AntiAlias'
    $graphics.TextRenderingHint = 'AntiAliasGridFit'
    $graphics.InterpolationMode = 'HighQualityBicubic'
    $graphics.DrawImage($llama, 0, 0, 256, 256)

    # A circle in the corner, with a white ring so it stands out from the llama
    $color = [Drawing.ColorTranslator]::FromHtml($BadgeColor)
    $graphics.FillEllipse([Drawing.Brushes]::White, 116, 116, 136, 136)
    $graphics.FillEllipse((New-Object Drawing.SolidBrush $color), 124, 124, 120, 120)

    # The text, as big as fits in the circle
    $format = New-Object Drawing.StringFormat
    $format.Alignment = 'Center'; $format.LineAlignment = 'Center'
    $fontSize = 54
    do {
        $font = New-Object Drawing.Font('Consolas', $fontSize, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
        $width = $graphics.MeasureString($BadgeText, $font).Width
        $fontSize -= 2
    } while ($width -gt 104 -and $fontSize -gt 10)
    $graphics.DrawString($BadgeText, $font, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF 124, 126, 120, 120), $format)
    $graphics.Dispose()
    return $picture
}

# One size of the picture, as the bytes an .ico keeps: PNG for 256 pixels; a
# plain bitmap for the smaller sizes, because .NET Framework's Drawing.Icon
# (used by window\Window.ps1) can't read small PNG pictures.
function Get-IconPictureBytes($picture, $size) {
    $small = New-Object Drawing.Bitmap $size, $size
    $graphics = [Drawing.Graphics]::FromImage($small)
    $graphics.InterpolationMode = 'HighQualityBicubic'
    $graphics.DrawImage($picture, 0, 0, $size, $size)
    $graphics.Dispose()
    $stream = New-Object IO.MemoryStream
    if ($size -ge 256) {
        $small.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
        return , $stream.ToArray()   # the comma keeps it one byte array (PowerShell would unroll it)
    }
    $writer = New-Object IO.BinaryWriter $stream
    # The bitmap header (40 bytes). The height is counted twice: colors, then the mask.
    $writer.Write([uint32]40); $writer.Write([int32]$size); $writer.Write([int32]($size * 2))
    $writer.Write([uint16]1); $writer.Write([uint16]32)              # 1 plane, 32 bits per pixel
    $writer.Write([uint32]0); $writer.Write([uint32]0)               # not compressed; size unused
    $writer.Write([int32]0); $writer.Write([int32]0); $writer.Write([uint32]0); $writer.Write([uint32]0)
    # The colors: blue, green, red, alpha; the bottom row first
    for ($y = $size - 1; $y -ge 0; $y--) {
        for ($x = 0; $x -lt $size; $x++) {
            $color = $small.GetPixel($x, $y)
            $writer.Write([byte]$color.B); $writer.Write([byte]$color.G); $writer.Write([byte]$color.R); $writer.Write([byte]$color.A)
        }
    }
    # The old see-through mask: all 0 (alpha says it), 1 bit per pixel, rows of 4 bytes
    $maskRowBytes = [int]([math]::Ceiling($size / 32) * 4)
    $writer.Write((New-Object byte[] ($maskRowBytes * $size)))
    $writer.Flush()
    return , $stream.ToArray()
}

# The .ico file: header, one 16 byte entry per size, then the pictures
function Write-IconFile($picture, $path) {
    $pngs = @(foreach ($size in $Sizes) { , (Get-IconPictureBytes $picture $size) })
    $file = New-Object IO.MemoryStream
    $writer = New-Object IO.BinaryWriter $file
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$Sizes.Count)
    $start = 6 + 16 * $Sizes.Count
    for ($i = 0; $i -lt $Sizes.Count; $i++) {
        $side = if ($Sizes[$i] -ge 256) { 0 } else { $Sizes[$i] }   # 0 means 256 in an .ico
        $writer.Write([byte]$side); $writer.Write([byte]$side)
        $writer.Write([byte]0); $writer.Write([byte]0)               # no palette
        $writer.Write([uint16]1); $writer.Write([uint16]32)          # 1 plane, 32 bits per pixel
        $writer.Write([uint32]([byte[]]$pngs[$i]).Length); $writer.Write([uint32]$start)
        $start += $pngs[$i].Length
    }
    foreach ($png in $pngs) { $writer.Write([byte[]]$png) }
    $writer.Flush()
    [IO.File]::WriteAllBytes($path, $file.ToArray())
}

$llama = Read-FirstIconPicture $BaseIcon
$picture = New-BadgePicture $llama
Write-IconFile $picture $OutFile
$picture.Save([IO.Path]::ChangeExtension($OutFile, '.preview.png'), [Drawing.Imaging.ImageFormat]::Png)
Write-Output "Made $OutFile (and a .preview.png next to it, to look at; delete it after)."
