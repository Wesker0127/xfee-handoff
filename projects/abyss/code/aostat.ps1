param([string]$A, [string]$B, [string]$Label = 'ao')
Add-Type -AssemblyName System.Drawing

$dir = 'E:\AGI\games\abyss-walk\docs\geo'

function Load($p) {
    $b = [System.Drawing.Bitmap]::new((Join-Path $dir $p))
    $w = $b.Width; $h = $b.Height
    $d = $b.LockBits([System.Drawing.Rectangle]::new(0, 0, $w, $h),
        [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $stride = $d.Stride
    $n = [Math]::Abs($stride) * $h
    $buf = [byte[]]::new($n)
    [System.Runtime.InteropServices.Marshal]::Copy($d.Scan0, $buf, 0, $n)
    $b.UnlockBits($d); $b.Dispose()
    return @{ w = $w; h = $h; px = $buf; stride = $stride }
}

function LumMap($img) {
    $w = [int]$img.w; $h = [int]$img.h; $s = [int]$img.stride; $px = $img.px
    $lum = [double[]]::new([int]($w * $h))
    for ($y = 0; $y -lt $h; $y++) {
        $row = $y * $s
        for ($x = 0; $x -lt $w; $x++) {
            $i = $row + $x * 3
            $lum[$y * $w + $x] = (0.299 * $px[$i + 2] + 0.587 * $px[$i + 1] + 0.114 * $px[$i]) / 255.0
        }
    }
    return $lum
}

$ia = Load $A; $ib = Load $B
$la = LumMap $ia; $lb = LumMap $ib
$w = [int]$ia.w; $h = [int]$ia.h; $n = [int]($w * $h)

$sa = 0.0; $sb = 0.0
for ($i = 0; $i -lt $n; $i++) { $sa += $la[$i]; $sb += $lb[$i] }
$ma = $sa / $n; $mb = $sb / $n

$cx0 = [int]($w * 0.3); $cx1 = [int]($w * 0.7); $cy0 = [int]($h * 0.3); $cy1 = [int]($h * 0.7)
$ca = 0.0; $cb = 0.0; $cn = 1
for ($y = $cy0; $y -lt $cy1; $y++) {
    for ($x = $cx0; $x -lt $cx1; $x++) { $ca += $la[$y * $w + $x]; $cb += $lb[$y * $w + $x]; $cn++ }
}
$cma = $ca / $cn; $cmb = $cb / $cn

$changed = 0; $sumd = 0.0; $maxd = 0.0; $dark = 0
for ($i = 0; $i -lt $n; $i++) {
    $d = $la[$i] - $lb[$i]
    if ([Math]::Abs($d) -gt 0.0019) { $changed++; $sumd += $d }
    if ($d -gt $maxd) { $maxd = $d }
    if ($d -gt 0.05) { $dark++ }
}
$chg = [Math]::Max($changed, 1)

"METRIC {0}" -f $Label
"  full_mean_A={0:F4} B={1:F4} delta_pct={2:F2}" -f $ma, $mb, (($mb - $ma) / $ma * 100)
"  center_mean_A={0:F4} B={1:F4} delta_pct={2:F2} B_abs={3:F4}" -f $cma, $cmb, (($cmb - $cma) / $cma * 100), $cmb
"  changed_px={0}/{1} ({2:F2}%) mean_drop_on_changed={3:F4} max_drop={4:F4} px_drop_gt0.05={5} ({6:F2}%)" -f `
    $changed, $n, ($changed / $n * 100), ($sumd / $chg), $maxd, $dark, ($dark / $n * 100)

$gw = [int]($w / 8); $gh = [int]($h / 6)
"  changed_by_cell(8x6):"
for ($gy = 0; $gy -lt 6; $gy++) {
    $line = ''
    for ($gx = 0; $gx -lt 8; $gx++) {
        $c = 0; $tot = 1
        for ($y = $gy * $gh; $y -lt ($gy + 1) * $gh; $y++) {
            for ($x = $gx * $gw; $x -lt ($gx + 1) * $gw; $x++) {
                $tot++
                if ([Math]::Abs($la[$y * $w + $x] - $lb[$y * $w + $x]) -gt 0.0019) { $c++ }
            }
        }
        $line += ('{0,4:F0}% ' -f ($c / $tot * 100))
    }
    "    " + $line
}
