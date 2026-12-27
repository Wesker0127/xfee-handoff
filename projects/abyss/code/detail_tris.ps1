$ErrorActionPreference = 'Stop'
$g = 'E:\Tools\engines\godot\Godot_v4.8-stable_win64_console.exe'
$proj = 'E:\AGI\games\abyss-walk'
$f = "$proj\world\scripts\main.gd"
$git = 'E:\Tools\git\cmd\git.exe'
$tmp = 'E:\AGI\games\abyss-walk\docs\geo\main_current.gd'

$detail = @'

func _bench_detail() -> void:
    var i: int = 0
    for c in get_children():
        if c is MeshInstance3D and c.mesh != null:
            var tris: int = 0
            var verts: int = 0
            for si in c.mesh.get_surface_count():
                var arr: Array = c.mesh.surface_get_arrays(si)
                var idx = arr[Mesh.ARRAY_INDEX]
                if idx != null and idx.size() > 0:
                    tris += int(idx.size() / 3)
                else:
                    tris += int(arr[Mesh.ARRAY_VERTEX].size() / 3)
                verts += arr[Mesh.ARRAY_VERTEX].size()
            var kind: String = "unknown"
            if c.material_override is ShaderMaterial:
                kind = "shader"
            elif c.material_override is StandardMaterial3D:
                kind = "std"
            print("DETAIL i=%d tris=%d verts=%d mat=%s" % [i, tris, verts, kind])
        i += 1
    get_tree().quit()
'@

function Run-Detail([string]$label) {
    $log = "E:\AGI\games\abyss-walk\docs\geo\log_detail_$label.txt"
    $p = Start-Process -FilePath $g -ArgumentList @('--path', "$proj\world", '--', '--voxel', '--bench-detail') `
        -RedirectStandardOutput $log -RedirectStandardError ($log + '.err') -PassThru -NoNewWindow
    $p.WaitForExit(240000) | Out-Null
    $lines = Get-Content -LiteralPath $log | Select-String 'DETAIL'
    "== $label =="
    $sum = 0
    foreach ($l in $lines) {
        $l.Line
        if ($l.Line -match 'tris=(\d+)') { $sum += [int]$matches[1] }
    }
    "SUM tris=$sum"
}

# 当前版本
Copy-Item $f $tmp -Force
$cur = Get-Content -LiteralPath $f -Raw
$cur2 = $cur.Replace('    if _has_arg("--shot"):', "    if _has_arg(`"--bench-detail`"):`n        _bench_detail()`n    if _has_arg(`"--shot`"):")
Set-Content -LiteralPath $f -Value ($cur2.TrimEnd() + "`n" + $detail) -NoNewline -Encoding utf8
Run-Detail 'cur'

# 基线 e014a72
& $git -C $proj show 'e014a72:world/scripts/main.gd' | Set-Content -LiteralPath $f -Encoding utf8
$base = Get-Content -LiteralPath $f -Raw
$base2 = $base.Replace('    if _has_arg("--shot"):', "    if _has_arg(`"--bench-detail`"):`n        _bench_detail()`n    if _has_arg(`"--shot`"):")
Set-Content -LiteralPath $f -Value ($base2.TrimEnd() + "`n" + $detail) -NoNewline -Encoding utf8
Run-Detail 'base'

Copy-Item $tmp $f -Force
"restored lines=" + (Get-Content -LiteralPath $f).Count
