param(
    [string]$IdPng = 'E:\AGI\games\abyss-walk\docs\geo\obl_id_L3.png',
    [string]$Log   = 'E:\AGI\games\abyss-walk\docs\geo\log_metric_L3.txt',
    [int]$W = 1600, [int]$H = 900
)
Add-Type -AssemblyName System.Drawing

$bmp = [System.Drawing.Bitmap]::FromFile($IdPng)
$rect = [System.Drawing.Rectangle]::new(0, 0, $bmp.Width, $bmp.Height)
$data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$stride = $data.Stride
$bytes = New-Object byte[] ($stride * $bmp.Height)
[System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
$bmp.UnlockBits($data)
$bmp.Dispose()

function Px([int]$x, [int]$y) {
    if ($x -lt 0 -or $y -lt 0 -or $x -ge $W -or $y -ge $H) { return $null }
    $i = $y * $stride + $x * 4
    return @($bytes[$i + 2], $bytes[$i + 1], $bytes[$i])
}
function IsRed($p) { return ($p -ne $null) -and $p[0] -gt 110 -and $p[1] -lt 90 -and $p[2] -lt 90 }
function IsGreen($p) { return ($p -ne $null) -and $p[1] -gt 110 -and $p[0] -lt 90 -and $p[2] -lt 90 }

$segs = @()
foreach ($line in (Get-Content -LiteralPath $Log)) {
    if ($line -notmatch '^SEG ') { continue }
    $o = @{}
    foreach ($kv in ($line -split ' ' | Select-Object -Skip 1)) {
        $p = $kv -split '='
        if ($p.Count -eq 2) { $o[$p[0]] = [double]$p[1] }
    }
    $o['j'] = [int]$o['j']
    $segs += [pscustomobject]$o
}

# 1) 机位有效性：全部端点在画内
$inFrame = $segs | Where-Object {
    $_.cx -ge 0 -and $_.cx -lt $W -and $_.cy -ge 0 -and $_.cy -lt $H -and
    $_.dx -ge 0 -and $_.dx -lt $W -and $_.dy -ge 0 -and $_.dy -lt $H -and
    $_.tx -ge 0 -and $_.tx -lt $W -and $_.ty -ge 0 -and $_.ty -lt $H -and
    $_.bx -ge 0 -and $_.bx -lt $W -and $_.by -ge 0 -and $_.by -lt $H
}
"segs_total={0} in_frame={1}" -f $segs.Count, $inFrame.Count

# 2) 可见前裙：下端点像素为绿（前裙 ID），且投影段长 >= 4px
$valid = @()
foreach ($s in $inFrame) {
    if ($s.len -lt 4.0) { continue }
    if (-not (IsGreen (Px ([int][math]::Round($s.bx)) ([int][math]::Round($s.by))))) { continue }
    $valid += $s
}
$totLen = ($valid | Measure-Object -Property len -Sum).Sum
"segs_valid={0} total_len_px={1:N1}" -f $valid.Count, $totLen

function WeightedMedian($items, [string]$field) {
    $sorted = $items | Sort-Object {$_.$field}
    $total = ($sorted | Measure-Object -Property len -Sum).Sum
    $acc = 0.0
    foreach ($it in $sorted) {
        $acc += $it.len
        if ($acc -ge $total / 2.0) { return $it.$field }
    }
    return $null
}

# 3) T：直接用引擎投影给的像素厚度，按段长加权中位
$tmed = WeightedMedian $valid 'T'
"T_weighted_median={0:N2}px  (T<8 薄 / T>=12 通过)" -f $tmed

# 4) W：从前缘中点沿屏幕内法向数连续顶面(红)像素，容许跳过 2px 抗锯齿
$ws = @()
foreach ($s in $valid) {
    $tanx = $s.dx - $s.cx; $tany = $s.dy - $s.cy
    $l = [math]::Sqrt($tanx * $tanx + $tany * $tany)
    if ($l -lt 0.001) { continue }
    $px = -$tany / $l; $py = $tanx / $l
    # 选朝顶面（红）的那一侧
    $dir = 1
    $p3 = Px ([int][math]::Round($s.tx + $px * 3)) ([int][math]::Round($s.ty + $py * 3))
    if (-not (IsRed $p3)) {
        $dir = -1
        $p3b = Px ([int][math]::Round($s.tx - $px * 3)) ([int][math]::Round($s.ty - $py * 3))
        if (-not (IsRed $p3b)) { continue }
    }
    $count = 0; $miss = 0; $maxRun = 400
    for ($d = 1; $d -le $maxRun; $d++) {
        $pp = Px ([int][math]::Round($s.tx + $dir * $px * $d)) ([int][math]::Round($s.ty + $dir * $py * $d))
        if (IsRed $pp) { $count = $d; $miss = 0 }
        else {
            $miss++
            if ($miss -gt 2) { break }
        }
    }
    if ($count -ge 4) { $ws += [pscustomobject]@{ len = $s.len; W = $count; j = $s.j } }
}
$wmed = if ($ws.Count -gt 0) { WeightedMedian $ws 'W' } else { 0 }
"W_segments={0} W_weighted_median={1}px  (W<24 压扁 / W>=40 通过)" -f $ws.Count, $wmed
"W_values=" + (($ws | Sort-Object j | ForEach-Object { "j{0}:{1}" -f $_.j, $_.W }) -join ' ')
