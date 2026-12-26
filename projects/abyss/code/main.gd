extends Node3D

# ---------- 世界常量 ----------
const SEG: int = 220            # 圆周分段
const RINGS: int = 325          # 深度分段（2600/325 = 每环 8m，与体素格对齐）
const DEPTH_MAX: float = 2600.0
const R_TOP: float = 330.0
const VOXEL: float = 8.0        # 体素块尺寸（材质层用）

const SHOT_DIR: String = "E:/AGI/games/abyss-walk/docs/shots"
const REC_DIR: String = "E:/AGI/games/abyss-walk/docs/shots/rec"
const REC_FRAMES: int = 120

# ---------- 色板 ----------
const C_GREEN := Color(0.361, 0.478, 0.290)
const C_OCHRE := Color(0.725, 0.608, 0.420)
const C_STONE := Color(0.541, 0.522, 0.467)
const C_PURPLE := Color(0.231, 0.180, 0.290)
const C_COOL := Color(0.784, 0.863, 0.878)
const C_WARM := Color(0.910, 0.773, 0.416)

# ---------- 贴图 ----------
const TEX_STRATA: String = "E:/AGI/games/abyss-walk/world/textures/rock_strata.png"
const TEX_RUBBLE: String = "E:/AGI/games/abyss-walk/world/textures/rock_rubble.png"
const TEX_DIAG: String = "E:/AGI/games/abyss-walk/world/textures/rock_diag.png"
const TEX_COLUMN: String = "E:/AGI/games/abyss-walk/world/textures/rock_column.png"
const TEX_BRECCIA: String = "E:/AGI/games/abyss-walk/world/textures/rock_breccia.png"

# ---------- 成员 ----------
var _voxel: bool = false
var _cam: Camera3D
var _post_mat: ShaderMaterial
var _output_post_mat: ShaderMaterial

var _tex_strata: Texture2D
var _tex_rubble: Texture2D
var _tex_diag: Texture2D
var _tex_column: Texture2D
var _tex_breccia: Texture2D

# ---------- 参数 ----------
const FIS_C: Array[float] = [0.42, 1.86, 3.10, 4.62, 5.72]
const FIS_W: Array[float] = [0.20, 0.14, 0.23, 0.13, 0.18]
const FIS_D: Array[float] = [96.0, 62.0, 108.0, 54.0, 80.0]
const BUT_C: Array[float] = [1.24, 2.62, 5.10]
const BUT_W: Array[float] = [0.22, 0.17, 0.20]
const BUT_H: Array[float] = [70.0, 50.0, 58.0]


func _ready() -> void:
    _voxel = _has_arg("--voxel")
    _load_textures()
    _build_env()
    _build_sun()
    if _voxel:
        _build_surface()
    _build_wall()
    _build_bottom()
    _build_ledges()
    _build_beam()
    _build_landmark()
    _build_camera()
    if _has_arg("--record"):
        await _record_frames()
    if _has_arg("--shot"):
        await _take_shot()


func _has_arg(n: String) -> bool:
    return OS.get_cmdline_user_args().has(n)


func _load_textures() -> void:
    _tex_strata = _imgtex(TEX_STRATA)
    _tex_rubble = _imgtex(TEX_RUBBLE)
    _tex_diag = _imgtex(TEX_DIAG)
    _tex_column = _imgtex(TEX_COLUMN)
    _tex_breccia = _imgtex(TEX_BRECCIA)


func _imgtex(path: String) -> Texture2D:
    # 直接读 PNG 建纹理，绕开 Godot 导入系统：
    # --shot 这类无编辑器启动下，没有 .import 的新贴图 load() 会直接失败（曾表现为三张新贴图全黑/报错）
    var img := Image.new()
    if img.load(path) != OK:
        push_warning("TEX_FAIL " + path)
        return null
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)


# ---------- environment ----------

func _build_env() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.515, 0.635, 0.720)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.250, 0.195, 0.310)
    env.ambient_light_energy = 0.70
    env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
    env.tonemap_exposure = 1.0
    # 2026-12-27 纵深改造：雾改深冷紫灰 + 密度降下来。
    # 原来 fog_density=0.00062 时 1500m 就有 60% 颜色是雾，井心糊成一团灰；
    # 现在 0.00038，1500m 约 43%，2600m 约 63%，深段换色才看得见。
    env.fog_enabled = true
    env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
    env.fog_light_color = Color(0.205, 0.225, 0.310)
    env.fog_light_energy = 0.32
    env.fog_density = 0.00038
    # 高度雾按"海拔"算，会把整个竖井当同一高度层，等于没有纵深——关掉
    env.fog_height_density = 0.0
    env.fog_aerial_perspective = 0.0
    env.fog_sun_scatter = 0.0
    env.volumetric_fog_enabled = false
    env.glow_enabled = false
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)


func _build_sun() -> void:
    # 俯角 26°：光接近水平，只照亮对面的崖壁，岩台顶面转暗——这是"深渊"而不是"梯田"的关键。
    # 注意：voxel 材质是 unshaded 手算光照，改这里的角度必须同步改 key_dir。
    var sun := DirectionalLight3D.new()
    sun.light_color = Color(0.870, 0.935, 0.950)
    sun.light_energy = 1.55
    sun.shadow_enabled = false
    sun.rotation_degrees = Vector3(-26.0, 22.0, 0.0)
    add_child(sun)


# ---------- geometry ----------
func _ang_falloff(ang: float, c: float, w: float) -> float:
    # 角度方向衰减：中心 1，边缘 0。指数不能太陡——
    # 用 2.2 时崖面几乎垂直、环间半径跳变，会被拉成大块斜面并穿插岩台（近景崩成大三角）
    var d: float = absf(fposmod(ang - c + PI, TAU) - PI)
    if d >= w:
        return 0.0
    var k: float = 1.0 - d / w
    return k * k * (3.0 - 2.0 * k)


func _radius_at(t: float, ang: float) -> float:
    # 近乎垂直的巨井：半径在 520m 深度内只收 8%，形成竖井而不是漏斗
    var base: float = R_TOP * (1.0 - 0.11 * sin(t * PI * 0.5))
    # 低频大凹龛：井不是正圆，几个方向大幅凹进去，形成侧龛和凸嘴
    var lobe: float = sin(ang * 3.0 + 0.7) * 44.0 + sin(ang * 5.0 - 1.1) * 21.0
    # 中频崖面：原来用 sin(ang*43) 这种角度高频，俯视时会变成满壁竖向棱柱（蜂窝感）。
    # 降到 9/14 两档，并让相位随深度漂移，竖向就不会一柱到底。
    var mid: float = sin(ang * 9.0 + t * 6.0) * 16.0 + sin(ang * 14.0 - t * 3.2) * 8.0
    # 横向岩层：沿深度做阶梯，给崖壁水平层理
    var sp: float = fposmod(t * 34.0, 1.0)
    var strata: float = (smoothstep(0.0, 0.42, sp) - 0.55) * 13.0
    var wob: float = sin(t * 23.0) * 12.0 + sin(t * 7.0 + 1.7) * 26.0
    # ---- 纵向大形：贯通全深的大裂隙 + 巨型岩柱 ----
    # 横向岩层把画面切成等高线，必须有一个"竖直方向"的大形把水平节奏打断。
    # 裂隙中心角不等距、宽度不等、深度不等，中心随深度低频蜿蜒（保证纵向贯通感）。
    var vert: float = 0.0
    # 裂隙中心随深度只做很小摆动（0.02rad）：摆到 0.10 时，r=300m 处每环位移 30m 而环高只有 8m，
    # 环间半径跳跃会把洞壁拉成一整块巨大斜面，穿插岩台后近景直接崩掉。
    for k in FIS_C.size():
        var c: float = FIS_C[k] + sin(t * 2.6 + float(k) * 1.9) * 0.02
        var w: float = FIS_W[k] * (1.0 + 0.06 * sin(t * 5.0 + float(k) * 1.3))
        # 顶部收窄（原岩未被冲刷）、中段最深，两端留 55% 让它不断成孤坑
        var prof: float = 0.55 + 0.45 * sin(clampf(t * 1.15, 0.0, 1.0) * PI)
        vert -= _ang_falloff(ang, c, w) * FIS_D[k] * prof
    for k in 3:
        var c2: float = BUT_C[k] + sin(t * 2.1 + float(k) * 2.4) * 0.02
        var w2: float = BUT_W[k] * (1.0 + 0.05 * sin(t * 3.7 + float(k) * 1.1))
        vert += _ang_falloff(ang, c2, w2) * BUT_H[k]
    # 半径不做几何量化：8m 台阶在远景看不出好处，却会在圆周方向产生密集锯齿（摩尔纹）。
    # 方块感交给材质层（voxel_paint 的 8m 色块 + 缝），几何保持光滑。
    return base + lobe + mid + strata + wob + vert

func _pos(t: float, ang: float) -> Vector3:
    var r: float = _radius_at(t, ang)
    return Vector3(cos(ang) * r, -t * DEPTH_MAX, sin(ang) * r)


func _normal_at(t: float, ang: float) -> Vector3:
    var e: float = 0.0025
    var t_lo: float = maxf(t - e, 0.0)
    var t_hi: float = minf(t + e, 1.0)
    var da: Vector3 = _pos(t, ang + e) - _pos(t, ang - e)
    var dt: Vector3 = _pos(t_hi, ang) - _pos(t_lo, ang)
    var n: Vector3 = da.cross(dt)
    var inward := Vector3(-cos(ang), 0.0, -sin(ang))
    if n.length() < 0.000001:
        return inward
    n = n.normalized()
    if n.dot(inward) < 0.0:
        n = -n
    return n


func _vertex_color(t: float, ang: float, upward: float) -> Color:
    var c: Color = C_GREEN.lerp(C_OCHRE, 0.5 + 0.5 * sin(ang * 2.0 + t * 9.0))
    c = c.lerp(C_OCHRE, 0.22)
    c = c.lerp(C_STONE, clampf(1.0 - upward, 0.0, 1.0) * 0.45)
    c = c.lerp(C_PURPLE, smoothstep(0.42, 1.0, t) * 0.70)
    c = c.lerp(C_COOL, (1.0 - smoothstep(0.0, 0.30, t)) * 0.14)
    return c


func _toon_mat(use_vc: bool, base: Color) -> ShaderMaterial:
    var m := ShaderMaterial.new()
    m.shader = load("res://shaders/toon_surface.gdshader")
    m.set_shader_parameter("vertex_color_mix", 1.0 if use_vc else 0.0)
    m.set_shader_parameter("base_color", Vector3(base.r, base.g, base.b))
    m.set_shader_parameter("depth_fade_end", DEPTH_MAX)
    return m


func _rock_mat(tex: Texture2D, light_v: float, dim_v: float, bump_v: float, warm_v: float, bands: bool = false) -> ShaderMaterial:
    if _voxel:
        return _voxel_mat(tex, light_v, dim_v)
    var m := ShaderMaterial.new()
    m.shader = load("res://shaders/textured_paint.gdshader")
    m.set_shader_parameter("albedo_tex", tex)
    # 第三层永远用"另一张"贴图，两层互为破重复的素材
    var alt: Texture2D = _tex_strata if tex == _tex_rubble else _tex_rubble
    m.set_shader_parameter("albedo_tex2", alt)
    m.set_shader_parameter("albedo_tex3", _tex_diag)
    m.set_shader_parameter("albedo_tex4", _tex_breccia)
    m.set_shader_parameter("band_depth", DEPTH_MAX)
    m.set_shader_parameter("bands_enable", 1.0 if bands else 0.0)
    m.set_shader_parameter("lightness", light_v)
    m.set_shader_parameter("bump_strength", bump_v)


    m.set_shader_parameter("top_wash", 0.32)
    m.set_shader_parameter("wash_depth", 150.0)
    m.set_shader_parameter("key_dir", Vector3(0.337, 0.438, 0.833))
    m.set_shader_parameter("shade_floor", 0.64)
    m.set_shader_parameter("warm_pos", Vector3(150.0, -300.0, -190.0))
    m.set_shader_parameter("warm_energy", warm_v)
    m.set_shader_parameter("warm_range", 320.0)
    return m


func _voxel_mat(tex: Texture2D, light_v: float, dim_v: float, tint_a: Vector3 = Vector3.ZERO, cell_uv: float = 0.0) -> ShaderMaterial:
    var m := ShaderMaterial.new()
    m.shader = load("res://shaders/voxel_paint.gdshader")
    m.set_shader_parameter("albedo_tex", tex)
    m.set_shader_parameter("lightness", light_v)


    # 2026-12-27 纵深改造：这几个值原来写死在脚本里，会盖掉 shader 里的默认值，改 shader 时必须同步改这里
    m.set_shader_parameter("top_wash", 0.20)
    m.set_shader_parameter("wash_depth", 260.0)
    m.set_shader_parameter("key_dir", Vector3(0.337, 0.438, 0.833))
    m.set_shader_parameter("shade_floor", 0.40)
    m.set_shader_parameter("shade_hi", 0.30)
    m.set_shader_parameter("levels", 7.0)
    m.set_shader_parameter("voxel_uv", VOXEL / 21.6)
    m.set_shader_parameter("cell_light", 0.04)
    m.set_shader_parameter("edge_dark", 0.16)
    # 地表等需要换色系的表面：覆盖三段 tint，并关掉头顶洗白（否则近地表的绿会被洗成天蓝）
    if tint_a != Vector3.ZERO:
        m.set_shader_parameter("tint_top", tint_a)
        m.set_shader_parameter("tint_mid", tint_a * 0.90)
        m.set_shader_parameter("tint_deep", tint_a * 0.72)
        m.set_shader_parameter("top_wash", 0.0)
    if cell_uv > 0.0:
        m.set_shader_parameter("voxel_uv", cell_uv)
    return m


func _surf_h(r: float, a: float) -> float:
    var k: float = clampf((r - R_TOP) / 2400.0, 0.0, 1.0)
    var hill: float = sin(a * 3.0 + r * 0.004) * 16.0 + sin(a * 7.0 + 1.3) * 8.0 + sin(r * 0.012) * 11.0
    # 中频起伏：近处也有缓缓的地包，不然是一块干净地毯
    hill += sin(a * 19.0 + r * 0.006) * 5.5 + sin(r * 0.045 + a * 3.0) * 2.8
    # 越远起伏越大，远景才有山峦轮廓
    return hill * (0.20 + k * 1.6) + k * k * 120.0


func _build_surface() -> void:
    # 井口外围的地表：没有它，从洞外远景看就只剩一根裸锥面（像柱子而不是地上的洞）
    var segs: int = 128
    # 环距按半径递增，保持三角形接近方形，否则地表会被拉成放射状长条（贴图出放射条纹）
    var ring_r: PackedFloat64Array = []
    var rr: float = R_TOP - 1.0
    while rr < R_TOP + 2900.0:
        ring_r.append(rr)
        rr += 26.0 + (rr - R_TOP) * 0.055
    ring_r.append(R_TOP + 2900.0)
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for k in ring_r.size() - 1:
        var r0: float = ring_r[k]
        var r1: float = ring_r[k + 1]
        for j in segs:
            var a0: float = TAU * float(j) / float(segs)
            var a1: float = TAU * float(j + 1) / float(segs)
            var p00 := Vector3(cos(a0) * r0, _surf_h(r0, a0), sin(a0) * r0)
            var p01 := Vector3(cos(a1) * r0, _surf_h(r0, a1), sin(a1) * r0)
            var p10 := Vector3(cos(a0) * r1, _surf_h(r1, a0), sin(a0) * r1)
            var p11 := Vector3(cos(a1) * r1, _surf_h(r1, a1), sin(a1) * r1)
            var c := Color(1.0, 1.0, 1.0)
            _push(st, p00, Vector3.UP, c, p00.x / 21.6, p00.z / 21.6)
            _push(st, p10, Vector3.UP, c, p10.x / 21.6, p10.z / 21.6)
            _push(st, p01, Vector3.UP, c, p01.x / 21.6, p01.z / 21.6)
            _push(st, p01, Vector3.UP, c, p01.x / 21.6, p01.z / 21.6)
            _push(st, p10, Vector3.UP, c, p10.x / 21.6, p10.z / 21.6)
            _push(st, p11, Vector3.UP, c, p11.x / 21.6, p11.z / 21.6)
    var sm := _voxel_mat(_tex_rubble, 1.02, 0.0, Vector3(0.232, 0.318, 0.158), 0.185)
    sm.set_shader_parameter("cell_light", 0.16)   # 地表斑驳感靠这个，不然像人工草皮
    sm.set_shader_parameter("detail_fade", 0.0)   # 地表半径 3000m+，吃距离衰减会整片变光滑绿毯
    _finish(st, sm)


func _push(st: SurfaceTool, p: Vector3, n: Vector3, c: Color, u: float, v: float) -> void:
    st.set_normal(n)
    st.set_color(c)
    st.set_uv(Vector2(u, v))
    st.add_vertex(p)


func _finish(st: SurfaceTool, mat: ShaderMaterial) -> void:
    var mi := MeshInstance3D.new()
    mi.mesh = st.commit()
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)


# ---------- geometry ----------

func _build_wall() -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in RINGS:
        var t0: float = float(i) / float(RINGS)
        var t1: float = float(i + 1) / float(RINGS)
        var y0: float = -t0 * DEPTH_MAX
        var y1: float = -t1 * DEPTH_MAX
        for j in SEG:
            var a0: float = TAU * float(j) / float(SEG)
            var a1: float = TAU * float(j + 1) / float(SEG)
            var r00: float = _radius_at(t0, a0)
            var r01: float = _radius_at(t1, a0)
            var r10: float = _radius_at(t0, a1)
            var r11: float = _radius_at(t1, a1)
            var n00 := _normal_at(t0, a0)
            var n01 := _normal_at(t1, a0)
            var n10 := _normal_at(t0, a1)
            var n11 := _normal_at(t1, a1)
            var p00 := Vector3(cos(a0) * r00, y0, sin(a0) * r00)
            var p01 := Vector3(cos(a0) * r01, y1, sin(a0) * r01)
            var p10 := Vector3(cos(a1) * r10, y0, sin(a1) * r10)
            var p11 := Vector3(cos(a1) * r11, y1, sin(a1) * r11)
            var c00 := _vertex_color(t0, a0, 0.0)
            var c01 := _vertex_color(t1, a0, 0.0)
            var c10 := _vertex_color(t0, a1, 0.0)
            var c11 := _vertex_color(t1, a1, 0.0)
            var u0: float = a0 / TAU * 96.0
            var u1: float = a1 / TAU * 96.0
            var v0: float = t0 * 120.0
            var v1: float = t1 * 120.0
            _push(st, p00, n00, c00, u0, v0)
            _push(st, p01, n01, c01, u0, v1)
            _push(st, p10, n10, c10, u1, v0)

            _push(st, p01, n01, c01, u0, v1)
            _push(st, p11, n11, c11, u1, v1)
            _push(st, p10, n10, c10, u1, v0)
    _finish(st, _rock_mat(_tex_strata, 0.95, 0.40, 8.0, 0.0, true))


func _build_bottom() -> void:
    var y: float = -DEPTH_MAX
    var segs: int = 144
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var c: Color = C_PURPLE.lerp(C_STONE, 0.25)
    var center := Vector3(0.0, y, 0.0)
    for j in segs:
        var a0: float = TAU * float(j) / float(segs)
        var a1: float = TAU * float(j + 1) / float(segs)
        var r0: float = _radius_at(1.0, a0)
        var r1: float = _radius_at(1.0, a1)
        var p0 := Vector3(cos(a0) * r0, y, sin(a0) * r0)
        var p1 := Vector3(cos(a1) * r1, y, sin(a1) * r1)
        _push(st, center, Vector3.UP, c, 0.0, 0.0)
        _push(st, p0, Vector3.UP, c, p0.x / 22.0, p0.z / 22.0)
        _push(st, p1, Vector3.UP, c, p1.x / 22.0, p1.z / 22.0)
    _finish(st, _rock_mat(_tex_rubble, 0.72, 0.55, 6.5, 0.0))


func _build_ledges() -> void:
    _add_ledge(210.0, 218.0, 310.0, 0.15, TAU * 0.50, 18.0)
    _add_ledge(520.0, 196.0, 286.0, TAU * 0.58, TAU * 0.42, 24.0)
    _add_ledge(880.0, 176.0, 262.0, 1.95, TAU * 0.46, 20.0)
    _add_ledge(1260.0, 156.0, 236.0, TAU * 0.52, TAU * 0.40, 28.0)
    _add_ledge(1660.0, 138.0, 208.0, 1.10, TAU * 0.38, 22.0)
    _add_ledge(2040.0, 120.0, 182.0, TAU * 0.60, TAU * 0.34, 16.0)
    _add_ledge(2380.0, 104.0, 158.0, TAU * 0.44, TAU * 0.30, 14.0)


func _hash01(n: float) -> float:
    return fposmod(sin(n * 12.9898) * 43758.5453, 1.0)


func _ledge_h(a: float, r: float, y: float) -> float:
    return sin(a * 7.0 + y * 0.05) * 2.4 + sin(a * 19.0 + 0.9) * 1.1 + sin(r * 0.09) * 1.9


func _ledge_pt(a: float, ri: float, ro: float, g: float, y: float) -> Vector3:
    var r: float = ri + (ro - ri) * g
    return Vector3(cos(a) * r, y + _ledge_h(a, r, y) - g * 1.8, sin(a) * r)


func _ledge_n(a: float, r: float) -> Vector3:
    # 顶面法线跟着起伏的斜率走，否则整块板只有一个朝向，光照完全均匀 = 一块白塑料
    var dhdr: float = cos(r * 0.09) * 1.9 * 0.09
    var base := Vector3(cos(a), 0.0, sin(a))
    return (Vector3.UP - base * dhdr).normalized()


func _add_ledge(depth: float, r_in: float, r_out: float, a_start: float, a_span: float, skirt: float) -> void:
    # segs 从 44 提到 96：断口和边缘起伏都要有足够分段才看得出来
    var segs: int = 96
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var t: float = clampf(depth / DEPTH_MAX, 0.0, 1.0)
    var y: float = -depth
    var base_w: float = r_out - r_in
    var prev_ro: float = -1.0
    for j in segs:
        var f0: float = float(j) / float(segs)
        var f1: float = float(j + 1) / float(segs)
        var a0: float = a_start + a_span * f0
        var a1: float = a_start + a_span * f1
        var amid: float = (a0 + a1) * 0.5

        # 外缘贴壁：岩台是从崖壁凸出来的，半径必须跟着洞壁走，否则会悬空
        var ro0: float = _radius_at(t, a0) - 2.0
        var ro1: float = _radius_at(t, a1) - 2.0
        # 跨裂隙断口：纵向大裂隙处洞壁半径会骤降近百米，岩台若跨过去，
        # 相邻两段外缘差 100m，顶面会被拉成一大条无纹理的长斜面（近景直接崩成一块灰板）。
        var jump: bool = prev_ro > 0.0 and absf(ro0 - prev_ro) > 25.0
        prev_ro = ro1

        # 断口：岩台不能是一条完整环带，中间必须有塌掉的地方
        var gid: int = int(floor(amid * 2.2 + depth * 0.017))
        if jump or _hash01(float(gid)) < 0.24:
            continue
        # 宽度随机 + 多频起伏：避免一条光滑等宽的弧线
        var kw: float = 0.80 + _hash01(float(gid) * 3.1) * 0.50
        var w0: float = base_w * kw + sin(f0 * 23.0 + depth * 0.03) * 7.0
        var w1: float = base_w * kw + sin(f1 * 23.0 + depth * 0.03) * 7.0
        var ri0: float = ro0 - w0
        var ri1: float = ro1 - w1

        # 边缘点（裙边要用）：顶面按宽度再拆 3 段，否则一块岩台上只有 4 个顶点，永远是一块平板
        var p00 := _ledge_pt(a0, ri0, ro0, 0.0, y)
        var p01 := _ledge_pt(a1, ri1, ro1, 0.0, y)
        var p10 := _ledge_pt(a0, ri0, ro0, 1.0, y)
        var p11 := _ledge_pt(a1, ri1, ro1, 1.0, y)
        var c := _vertex_color(t, a0, 1.0)
        # UV 按实际弧长给（单位 21.6m），否则整圈只铺 6 次、宽度方向铺 1 次，看起来像一片布
        var uu0: float = a0 * ro0 / 21.6
        var uu1: float = a1 * ro1 / 21.6
        var vv0: float = w0 / 21.6
        var vv1: float = w1 / 21.6
        for k in 3:
            var g0: float = float(k) / 3.0
            var g1: float = float(k + 1) / 3.0
            var ra0: float = ri0 + (ro0 - ri0) * g0
            var ra1: float = ri1 + (ro1 - ri1) * g0
            var rb0: float = ri0 + (ro0 - ri0) * g1
            var rb1: float = ri1 + (ro1 - ri1) * g1
            var q00 := _ledge_pt(a0, ri0, ro0, g0, y)
            var q01 := _ledge_pt(a1, ri1, ro1, g0, y)
            var q10 := _ledge_pt(a0, ri0, ro0, g1, y)
            var q11 := _ledge_pt(a1, ri1, ro1, g1, y)
            var na0 := _ledge_n(a0, ra0)
            var na1 := _ledge_n(a1, ra1)
            var nb0 := _ledge_n(a0, rb0)
            var nb1 := _ledge_n(a1, rb1)
            var gv0: float = vv0 * g0
            var gv1: float = vv0 * g1
            _push(st, q00, na0, c, uu0, gv0)
            _push(st, q01, na1, c, uu1, gv0)
            _push(st, q10, nb0, c, uu0, gv1)

            _push(st, q01, na1, c, uu1, gv0)
            _push(st, q11, nb1, c, uu1, gv1)
            _push(st, q10, nb0, c, uu0, gv1)

        # 外缘裙边
        var s0 := Vector3(cos(a0) * ro0, y - skirt, sin(a0) * ro0)
        var s1 := Vector3(cos(a1) * ro1, y - skirt, sin(a1) * ro1)
        var n0 := Vector3(cos(a0), 0.0, sin(a0))
        var n1 := Vector3(cos(a1), 0.0, sin(a1))
        var cs: Color = c.lerp(C_PURPLE, 0.45)
        var vs: float = skirt / 21.6
        _push(st, p10, n0, cs, uu0, 0.0)
        _push(st, s0, n0, cs, uu0, vs)
        _push(st, p11, n1, cs, uu1, 0.0)

        _push(st, s0, n0, cs, uu0, vs)
        _push(st, s1, n1, cs, uu1, vs)
        _push(st, p11, n1, cs, uu1, 0.0)

        # 内缘下垂的厚边：只做外侧裙边的话，岩台近看就是一片薄布
        var q0 := Vector3(cos(a0) * ri0, y - skirt * 0.66, sin(a0) * ri0)
        var q1 := Vector3(cos(a1) * ri1, y - skirt * 0.66, sin(a1) * ri1)
        var m0 := Vector3(-cos(a0), 0.0, -sin(a0))
        var m1 := Vector3(-cos(a1), 0.0, -sin(a1))
        _push(st, p00, m0, cs, uu0, 0.0)
        _push(st, q0, m0, cs, uu0, vs * 0.66)
        _push(st, p01, m1, cs, uu1, 0.0)

        _push(st, q0, m0, cs, uu0, vs * 0.66)
        _push(st, q1, m1, cs, uu1, vs * 0.66)
        _push(st, p01, m1, cs, uu1, 0.0)
    _finish(st, _rock_mat(_tex_rubble, 0.44, 0.42, 7.0, 0.85))

func _pushc(st: SurfaceTool, p: Vector3, n: Vector3, c: Color) -> void:
    st.set_normal(n)
    st.set_color(c)
    st.add_vertex(p)


func _add_beam_layer(center: Vector3, rot: Basis, height: float, r_top: float, r_bot: float, alpha: float) -> void:
    var cm := CylinderMesh.new()
    cm.top_radius = r_top
    cm.bottom_radius = r_bot
    cm.height = height
    cm.radial_segments = 48
    cm.rings = 16
    cm.cap_top = false
    cm.cap_bottom = false

    var mi := MeshInstance3D.new()
    mi.mesh = cm
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    mi.position = center
    mi.basis = rot

    var m := StandardMaterial3D.new()
    m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    m.albedo_color = Color(0.720, 0.885, 1.0, alpha)
    m.cull_mode = BaseMaterial3D.CULL_DISABLED
    m.disable_receive_shadows = true
    mi.material_override = m
    add_child(mi)


func _build_beam() -> void:
    # 沿主光方向斜切下来的光柱。三层同心锥叠出体积层次，
    # 沿轴衰减写进顶点色——自定义 shader 的 ALPHA 这条路走不通，实测不出图。
    var dir := -Vector3(0.231, 0.788, 0.571).normalized()
    var height: float = 2500.0
    var start := Vector3(-24.0, -6.0, 14.0)
    var center := start + dir * (height * 0.5)
    var rot := Basis(Quaternion(Vector3.UP, -dir))

    _add_beam_layer(center, rot, height, 38.0, 116.0, 0.13)
    _add_beam_layer(center, rot, height, 29.0, 88.0, 0.17)
    _add_beam_layer(center, rot, height, 20.0, 62.0, 0.21)
    _add_beam_layer(center, rot, height, 12.0, 37.0, 0.25)


func _build_landmark() -> void:
    var cm := CylinderMesh.new()
    cm.top_radius = 3.0
    cm.bottom_radius = 6.5
    cm.height = 82.0
    cm.radial_segments = 14
    cm.rings = 5
    var tower := MeshInstance3D.new()
    tower.mesh = cm
    tower.material_override = _toon_mat(false, Color(0.700, 0.665, 0.590))
    tower.position = Vector3(110.0, -880.0, -140.0)
    tower.rotation_degrees = Vector3(3.0, 20.0, -4.0)
    tower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(tower)

    var lamp := OmniLight3D.new()
    lamp.light_color = C_WARM
    lamp.light_energy = 8.0
    lamp.omni_range = 300.0
    lamp.omni_attenuation = 1.6
    lamp.position = Vector3(110.0, -880.0, -140.0)
    add_child(lamp)


# ---------- camera ----------

func _build_camera() -> void:
    _cam = Camera3D.new()
    _cam.near = 0.15
    _cam.far = 6000.0
    _cam.fov = 68.0
    _cam.set_script(load("res://scripts/fly_camera.gd"))
    add_child(_cam)
    if _has_arg("--far"):
        # 洞口外远景：看整个巨洞的轮廓与尺度
        _cam.fov = 46.0
        _cam.position = Vector3(160.0, 560.0, 1720.0)
        _cam.look_at(Vector3(-10.0, -300.0, 0.0), Vector3.UP)
    elif _has_arg("--near"):
        # 贴壁近景：看体素色块与块缝的近距离质感
        # 机位不能真贴到裂隙壁上——离墙 1-2m 时一块 8m 体素占满屏幕，材质会退化成一片纯色（像 bug）
        _cam.fov = 72.0
        _cam.position = Vector3(150.0, -330.0, 90.0)
        _cam.look_at(Vector3(-90.0, -880.0, -60.0), Vector3.UP)
    elif _has_arg("--deep"):
        # 井内向下看机位：这才是判断"深渊"的机位
        _cam.fov = 78.0
        _cam.position = Vector3(40.0, 30.0, 30.0)
        _cam.look_at(Vector3(-30.0, -1400.0, -20.0), Vector3.UP)
    else:
        _cam.position = Vector3(96.0, -150.0, 48.0)
        _cam.look_at(Vector3(-150.0, -60.0, -60.0), Vector3.UP)
    _cam.call("sync_from_rotation")

    # 2026-12-26 实测两条都废：
    # 自建全屏 quad 用 hint_screen_texture / hint_depth_texture 采样一律为 0（透明、不透明通道都试过），
    # 也就是说斜体"3D quad 后处理"这条路在本工程从来没真正出过图（早期看到的"后处理效果"其实是原图）。
    # 现在三渲二改走 CanvasLayer + BackBufferCopy + canvas_item shader，这是 Godot 2D 后处理的标准通道。
    if _has_arg("--toon"):
        _build_toon_canvas()
        return
    if not _has_arg("--post"):
        return

    var qm := QuadMesh.new()
    qm.size = Vector2(2.0, 2.0)
    var quad := MeshInstance3D.new()
    quad.mesh = qm
    quad.position = Vector3(0.0, 0.0, -1.0)
    quad.extra_cull_margin = 16384.0
    quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _post_mat = ShaderMaterial.new()
    _post_mat.shader = load("res://shaders/post_abyss.gdshader")
    _post_mat.render_priority = 127
    quad.material_override = _post_mat
    _cam.add_child(quad)


func _build_toon_canvas() -> void:
    var cl := CanvasLayer.new()
    cl.layer = 128
    add_child(cl)
    # BackBufferCopy 必须排在 ColorRect 前面，否则 shader 采到的 screen texture 是空的
    var bbc := BackBufferCopy.new()
    bbc.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
    cl.add_child(bbc)
    var rect := ColorRect.new()
    rect.set_anchors_preset(Control.PRESET_FULL_RECT)
    rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var m := ShaderMaterial.new()
    m.shader = load("res://shaders/post_toon_canvas.gdshader")
    rect.material = m
    cl.add_child(rect)
    _output_post_mat = m


# ---------- headless frame recording ----------

func _record_frames() -> void:
    # 沿井轴螺旋下潜，逐帧落盘，交给 ffmpeg 合成。这不是"预渲染演示片"，
    # 而是引擎真实输出的画面——AI 视频会编出不存在的运动，这里不会。
    var n: int = REC_FRAMES
    DirAccess.make_dir_recursive_absolute(REC_DIR)
    # 关掉飞行相机自己的输入与更新，否则每帧位置会被它改回去
    _cam.set_process(false)
    _cam.set_physics_process(false)
    _cam.set_process_input(false)
    _cam.set_process_unhandled_input(false)
    _cam.fov = 74.0
    # 第一版从井心 440m 直落，实看几乎像原地旋转——因为四周壁面是周期性的，
    # 没有近景掠过就没有位移信号。改成"贴壁起手、滑入井心"：
    # 起点 r=260 靠第一层岩台外缘(内缘218)上方 70m，向下掉 700m，同时收到 r=60。
    for i in n:
        var t: float = float(i) / float(n - 1)
        var ang: float = 0.6 + t * 0.8
        var r: float = 260.0 - 200.0 * t
        var y: float = 20.0 - 700.0 * t
        _cam.position = Vector3(cos(ang) * r, y, sin(ang) * r)
        var la: float = ang + 0.30
        var lr: float = r * 0.5
        _cam.look_at(Vector3(cos(la) * lr, y - 260.0, sin(la) * lr), Vector3.UP)
        await get_tree().process_frame
        await RenderingServer.frame_post_draw
        var img: Image = get_viewport().get_texture().get_image()
        img.save_png(REC_DIR + "/f%04d.png" % i)
    print("REC_OK %d frames -> %s" % [n, REC_DIR])
    get_tree().quit()


# ---------- headless screenshot ----------

func _take_shot() -> void:
    for i in 40:
        await get_tree().process_frame
    await RenderingServer.frame_post_draw
    var img: Image = get_viewport().get_texture().get_image()
    DirAccess.make_dir_recursive_absolute(SHOT_DIR)
    var p: String = SHOT_DIR + ("/shot_post.png" if _has_arg("--post") else "/shot_tex_00.png")
    img.save_png(p)
    print("SHOT_OK %s %dx%d" % [p, img.get_width(), img.get_height()])
    get_tree().quit()





























































