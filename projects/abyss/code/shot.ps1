param(
    [string]$Prefix,                 # 输出名（docs\geo\<Prefix>.png）
    [string[]]$Extra = @(),          # 追加参数，例如 --oblique / --only-ledge=2 / --geo-id
    [switch]$KeepJpgDir
)

# 2026-12-27 修：原来 -ArgumentList 直接传数组，多元素时最后一个参数会被吞
# （实测 --ao-l0 + --ao-on 只到 --ao-l0，导致 AO 开关一直没打开、零差是假通过）。
# 改为先拼成带引号的命令行字符串再传。
$godot = 'E:\Tools\engines\godot\Godot_v4.8-stable_win64_console.exe'
$proj = 'E:\AGI\games\abyss-walk\world'
$shots = 'E:\AGI\games\abyss-walk\docs\shots'
$outDir = 'E:\AGI\games\abyss-walk\docs\geo'
$log = Join-Path $outDir ("log_{0}.txt" -f $Prefix)

$list = @('--path', $proj, '--', '--shot', '--voxel') + $Extra
$argStr = ($list | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '

$p = Start-Process -FilePath $godot -ArgumentList $argStr -RedirectStandardOutput $log -RedirectStandardError ($log + '.err') -PassThru -NoNewWindow
if (-not $p.WaitForExit(240000)) { $p.Kill(); "TIMEOUT $Prefix"; return }
$txt = (Get-Content -LiteralPath $log -Raw) + (Get-Content -LiteralPath ($log + '.err') -Raw)
if ($txt -match 'SHOT_OK') {
    Copy-Item (Join-Path $shots 'shot_tex_00.png') (Join-Path $outDir ("{0}.png" -f $Prefix)) -Force
    "OK $Prefix"
} else {
    "FAIL $Prefix"
    ($txt -split "`n") | Select-Object -Last 6
}
