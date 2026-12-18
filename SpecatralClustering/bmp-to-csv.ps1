#requires -Version 5.1
<#
.SYNOPSIS
    Convert exactly black BMP pixels to x,y observations in [-5, 5].
.DESCRIPTION
    Scale each axis of the black pixels' bounding box independently, with
    y increasing upwards. Add uniform noise in [-Noise, Noise] to each
    coordinate. A constant axis is centred at zero before adding noise.
    The default output is a CSV next to the BMP with the same base name.
.EXAMPLE
    .\bmp-to-csv.ps1 .\cat.bmp .\points.csv -Noise 0.05 -Seed 42
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [string]$InputPath,

    [Parameter(Position = 1)]
    [string]$OutputPath,

    [ValidateScript({ $_ -ge 0 -and $_ -lt 5 })]
    [double]$Noise = 0.05,

    [int]$Seed = 42,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$source = (Get-Item -LiteralPath $InputPath).FullName
if ([IO.Path]::GetExtension($source) -ne '.bmp') {
    throw 'The input file must have a .bmp extension.'
}
if (!$OutputPath) {
    $OutputPath = [IO.Path]::ChangeExtension($source, '.csv')
}
$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
if ([IO.Path]::GetExtension($destination) -ne '.csv') {
    throw 'The output file must have a .csv extension.'
}
if ([IO.File]::Exists($destination) -and !$Force) {
    throw "File already exists: $destination. Choose another output path or use -Force."
}

$pixels = [System.Collections.Generic.List[System.Drawing.Point]]::new()
$bitmap = [System.Drawing.Bitmap]::new($source)
try {
    $minX = $bitmap.Width
    $minY = $bitmap.Height
    $maxX = $maxY = -1
    for ($row = 0; $row -lt $bitmap.Height; $row++) {
        for ($col = 0; $col -lt $bitmap.Width; $col++) {
            if (($bitmap.GetPixel($col, $row).ToArgb() -band 0xFFFFFF) -ne 0) {
                continue
            }
            $pixels.Add([System.Drawing.Point]::new($col, $row))
            $minX = [Math]::Min($minX, $col)
            $maxX = [Math]::Max($maxX, $col)
            $minY = [Math]::Min($minY, $row)
            $maxY = $row
        }
    }
} finally {
    $bitmap.Dispose()
}
if ($pixels.Count -eq 0) {
    throw 'The image has no black pixels (RGB 0, 0, 0).'
}

# Reserve room for the noise so that no coordinates need clipping.
$limit = 5 - $Noise
$random = [System.Random]::new($Seed)
$culture = [System.Globalization.CultureInfo]::InvariantCulture
$tempPath = [IO.Path]::Combine([IO.Path]::GetDirectoryName($destination), [IO.Path]::GetRandomFileName())
try {
    $writer = [IO.StreamWriter]::new($tempPath, $false, [Text.UTF8Encoding]::new($false))
    try {
        $writer.WriteLine('x,y')
        foreach ($pixel in $pixels) {
            $x = $y = 0.0
            if ($maxX -gt $minX) {
                $x = $limit * (2 * ($pixel.X - $minX) / ($maxX - $minX) - 1)
            }
            if ($maxY -gt $minY) {
                $y = $limit * (1 - 2 * ($pixel.Y - $minY) / ($maxY - $minY))
            }
            $x += $Noise * (2 * $random.NextDouble() - 1)
            $y += $Noise * (2 * $random.NextDouble() - 1)
            $writer.WriteLine($x.ToString('F6', $culture) + ',' + $y.ToString('F6', $culture))
        }
    } finally {
        $writer.Dispose()
    }
    if ($Force -and [IO.File]::Exists($destination)) {
        [IO.File]::Replace($tempPath, $destination, [NullString]::Value)
    } else {
        [IO.File]::Move($tempPath, $destination)
    }
} finally {
    if ([IO.File]::Exists($tempPath)) {
        [IO.File]::Delete($tempPath)
    }
}
Write-Output "Saved $($pixels.Count) observations to $destination"
