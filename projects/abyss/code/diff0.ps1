param([string]$A, [string]$B, [string]$Label)
# 零阈值全通道差分（LockBits，比 GetPixel 快两个数量级）
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Drawing.Primitives
$ia = [System.Drawing.Image]::FromFile($A)
$ib = [System.Drawing.Image]::FromFile($B)
if ($ia.Width -ne $ib.Width -or $ia.Height -ne $ib.Height) { "SIZE MISMATCH"; exit 1 }
$w = $ia.Width; $h = $ia.Height; $n = $w * $h * 4
$ba = New-Object byte[] $n
$bb = New-Object byte[] $n
$ra = $ia.GetPixel(0, 0)  # 触发位图初始化
$bd = [System.Drawing.Bitmap]::new($ia)
$bd2 = [System.Drawing.Bitmap]::new($ib)
$da = $bd.LockBits([System.Drawing.Rectangle]::new(0, 0, $w, $h), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$db = $bd2.LockBits([System.Drawing.Rectangle]::new(0, 0, $w, $h), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
[System.Runtime.InteropServices.Marshal]::Copy($da.Scan0, $ba, 0, $n)
[System.Runtime.InteropServices.Marshal]::Copy($db.Scan0, $bb, 0, $n)
$bd.UnlockBits($da); $bd2.UnlockBits($db)
$diff = 0; $maxd = 0; $sum = 0.0
for ($i = 0; $i -lt $n; $i += 4) {
    $d0 = [math]::Abs($ba[$i] - $bb[$i])
    $d1 = [math]::Abs($ba[$i + 1] - $bb[$i + 1])
    $d2 = [math]::Abs($ba[$i + 2] - $bb[$i + 2])
    $m = $d0; if ($d1 -gt $m) { $m = $d1 }; if ($d2 -gt $m) { $m = $d2 }
    if ($m -gt 0) { $diff++; $sum += $m; if ($m -gt $maxd) { $maxd = $m } }
}
$lab = if ($Label) { $Label } else { "$(Split-Path $B -Leaf) 对 $(Split-Path $A -Leaf)" }
"{0}: 不同像素 {1}/{2} ({3:P3})，最大单通道差 {4}，平均差(仅差异像素) {5:N3}" -f $lab, $diff, ($w * $h), ($diff / [double]($w * $h)), $maxd, $(if ($diff -gt 0) { $sum / $diff } else { 0 })
$bd.Dispose(); $bd2.Dispose(); $ia.Dispose(); $ib.Dispose()
