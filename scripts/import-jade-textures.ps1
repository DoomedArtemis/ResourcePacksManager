[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$repo = Split-Path $PSScriptRoot -Parent
$art = Join-Path $repo 'art/amethyst_to_jade'
$pack = Join-Path $repo 'resource_packs/amethyst_to_jade'
$names = @('amethyst_block', 'budding_amethyst', 'small_amethyst_bud', 'medium_amethyst_bud', 'large_amethyst_bud', 'amethyst_cluster', 'amethyst_shard')
foreach ($name in $names) {
    $source = [System.Drawing.Bitmap]::FromFile((Join-Path $art "$name.png"))
    $target = New-Object System.Drawing.Bitmap 16,16
    try {
        # Sample pixel centers without interpolation; cutout textures use binary alpha.
        for ($y = 0; $y -lt 16; $y++) {
            for ($x = 0; $x -lt 16; $x++) {
                $color = $source.GetPixel([int][Math]::Floor(($x + 0.5) * $source.Width / 16), [int][Math]::Floor(($y + 0.5) * $source.Height / 16))
                if ($color.A -lt 128) { $color = [System.Drawing.Color]::FromArgb(0, 0, 0, 0) }
                else { $color = [System.Drawing.Color]::FromArgb(255, $color.R, $color.G, $color.B) }
                $target.SetPixel($x, $y, $color)
            }
        }
        $kind = if ($name -eq 'amethyst_shard') { 'item' } else { 'block' }
        $target.Save((Join-Path $pack "drop/textures/$kind/$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    }
    finally { $source.Dispose(); $target.Dispose() }
}

# Match the pack icon to the redesigned shard, retaining a vanilla 16x16 grid.
Copy-Item -LiteralPath (Join-Path $pack 'drop/textures/item/amethyst_shard.png') -Destination (Join-Path $pack 'pack.png') -Force
