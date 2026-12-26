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
var _geo_masks: Array[PackedByteArray] = []

# ---------- 参数 ----------
const FIS_C: Array[float] = [0.42, 1.86, 3.10, 4.62, 5.72]
const FIS_W: Array[float] = [0.20, 0.14, 0.23, 0.13, 0.18]
const FIS_D: Array[float] = [96.0, 62.0, 108.0, 54.0, 80.0]
const BUT_C: Array[float] = [1.24, 2.62, 5.10]
const BUT_W: Array[float] = [0.22, 0.17, 0.20]
const BUT_H: Array[float] = [70.0, 50.0, 58.0]

# ---------- 斜向岩台参数（GEO-02）----------
# [深度, 伸出量, 起始角(度), 斜条数, 裙边, 方向]；方向 ±1 决定斜向朝哪边
const GEO_LAYERS := [
    [210, 92, 8, 90, 18, 1],
    [520, 90, 208, 76, 24, -1],
    [880, 122, 112, 83, 20, 1],
    [1260, 80, 166, 72, 28, -1],
    [1660, 70, 62, 68, 22, 1],
    [2040, 94, 216, 61, 16, -1],
    [2380, 54, 158, 54, 14, 1],
]
const GEO_STEP := PI / 90.0
const GEO_ROWS := 8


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
    if _has_arg("--bench"):
        await _bench()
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
    # 横向岩层（2026-12-27 GEO-01）：旧版是 34 层等距阶梯，全周同相位，
    # 从井心往下看所有层理同步起伏 = "连续同步波浪褶皱"。
    # 新版把相位 p 变成 t 与 ang 的函数：层理沿圆周错开（1.35/0.85 rad 两个角度项），
    # 层间距也不再等距（TAU*19 的 t 项让环不落在整数倍上）。
    # k 让井口 t<0.12 完全保持旧轮廓（t=0 时 strata=-7.15、wob 相位不变），井口边缘不能被改形。
    var bl: float = smoothstep(0.0, 0.12, t)
    var ph: float = TAU * 19.0 * t + 1.35 * sin(2.0 * ang + 5.0 * t) + 0.85 * sin(5.0 * ang - 7.0 * t)
    var strata: float = lerpf(-7.15, 4.0 * sin(ph) + 1.5 * sin(2.0 * ph + 0.6), bl)
    # 沿深度起伏也加角度相位：原来 wob 只是 t 的函数，整圈同步上下
    var wob: float = sin(t * 23.0 + 1.8 * bl * sin(3.0 * ang + 0.3)) * 12.0
    wob += sin(t * 7.0 + 1.7 + 1.6 * bl * sin(2.0 * ang - 3.0 * t)) * 26.0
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


# ---------- 假 AO（GEO-C：只烘焙数据，不改冻结材质）----------
# v3.1 材质是 unshaded，不读 COLOR，所以这里烘出的 alpha 本轮不产生任何可见变化。
# 值存进墙顶点的颜色 alpha（RGB 原样保留），将来解冻时按
#   effective_gain = max(0.42, gain * clamp(COLOR.a, 0.8, 1.0))
# 一次性替代原 gain（不与全局深度压暗连乘）。
func _geo_baked_ao(t: float, ang: float) -> float:
    _geo_prepare()
    var depth: float = t * DEPTH_MAX
    for i in GEO_LAYERS.size():
        var layer: Array = GEO_LAYERS[i]
        var top: float = float(layer[0])
        var skirt: float = float(layer[4])
        # 只在这一层岩台下方 skirt+48m 内算遮蔽
        if depth < top or depth > top + skirt + 54.0:
            continue
        var wall: float = _radius_at(top / DEPTH_MAX, ang)
        var r: float = _radius_at(t, ang)
        var inset: float = wall - 2.0 - r
        var width: float = _geo_width(layer, ang, wall)
        var v: float = clampf(inset / width, 0.0, 1.0)
        var a_root: float = ang - float(layer[5]) * GEO_STEP * float(GEO_ROWS) * v
        var delta: float = fposmod((a_root - _geo_start(layer)) * float(layer[5]), TAU)
        var j: int = floori(delta / GEO_STEP)
        if j >= _geo_masks[i].size() or _geo_masks[i][j] == 0:
            return 1.0
        var underside: float = top - v * _ledge_h(ang, r, -top) + skirt * (1.0 - 0.34 * v)
        var h: float = depth - underside
        if h < 0.0 or h >= 48.0:
            return 1.0
        var contact: float = smoothstep(-12.0, 16.0, minf(inset, width - inset))
        var vertical: float = 1.0 - smoothstep(8.0, 48.0, h)
        return 1.0 - 0.20 * contact * vertical
    return 1.0


func _vertex_color(t: float, ang: float, upward: float) -> Color:
    var c: Color = C_GREEN.lerp(C_OCHRE, 0.5 + 0.5 * sin(ang * 2.0 + t * 9.0))
    c = c.lerp(C_OCHRE, 0.22)
    c = c.lerp(C_STONE, clampf(1.0 - upward, 0.0, 1.0) * 0.45)
    c = c.lerp(C_PURPLE, smoothstep(0.42, 1.0, t) * 0.70)
    c = c.lerp(C_COOL, (1.0 - smoothstep(0.0, 0.30, t)) * 0.14)
    # 只有体素墙（upward==0）烘焙 AO；非体素路径与岩台不碰 alpha
    if _voxel and upward == 0.0:
        c.a = _geo_baked_ao(t, ang)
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


func _hash01(n: float) -> float:
    return fposmod(sin(n * 12.9898) * 43758.5453, 1.0)


func _ledge_h(a: float, r: float, y: float) -> float:
    return sin(a * 7.0 + y * 0.05) * 2.4 + sin(a * 19.0 + 0.9) * 1.1 + sin(r * 0.09) * 1.9


# ---------- 斜向岩台（GEO-02）----------
# 旧做法：7 层同心环带，前缘垂直指向井心 → 从井心往下看所有前缘收束到同一点，读成漏斗。
# 新做法：每层拆成若干 2° 斜条，角向与横向同时偏转 2°，前缘共偏 ±16°，
# 上层岩台因此会在下层上方投影出遮挡带（A/B 遮挡率 10%–45%）。

func _geo_start(layer: Array) -> float:
    var lo: float = deg_to_rad(float(layer[2]))
    return lo if int(layer[5]) > 0 else lo + GEO_STEP * int(layer[3])


func _geo_width(layer: Array, a: float, wall: float) -> float:
    var d: float = float(layer[0])
    var shape: float = 1.0 + 0.12 * sin(4.0 * a + 0.003 * d) + 0.07 * sin(7.0 * a - 0.005 * d)
    return minf(float(layer[1]) * shape, wall - 82.0)


func _geo_point(layer: Array, j: int, k: int) -> Vector3:
    var d: float = float(layer[0])
    var a: float = _geo_start(layer) + float(layer[5]) * GEO_STEP * float(j + k)
    var v: float = float(k) / float(GEO_ROWS)
    var wall: float = _radius_at(d / DEPTH_MAX, a)
    var r: float = wall - 2.0 - v * _geo_width(layer, a, wall)
    var y: float = -d + v * _ledge_h(a, r, -d)
    return Vector3(cos(a) * r, y, sin(a) * r)


func _geo_prepare() -> void:
    if not _geo_masks.is_empty():
        return
    for layer in GEO_LAYERS:
        var mask := PackedByteArray()
        mask.resize(int(layer[3]))
        for j in mask.size():
            var mid: float = _geo_start(layer) + float(layer[5]) * GEO_STEP * (float(j) + 0.5)
            var gid: float = floorf(mid * 2.2 + float(layer[0]) * 0.017)
            if _hash01(gid) < 0.24:
                continue
            mask[j] = 1
            # 斜条跨到裂隙时半径会骤降：任一条横向采样线上的两端半径差 >25m 就整片断掉，
            # 否则顶面会被拉成一条无纹理长斜面（近景崩成灰板）
            for k in range(GEO_ROWS + 1):
                var pa := _geo_point(layer, j, k)
                var pb := _geo_point(layer, j + 1, k)
                if absf(Vector2(pa.x, pa.z).length() - Vector2(pb.x, pb.z).length()) > 25.0:
                    mask[j] = 0
                    break
        _geo_masks.append(mask)


func _geo_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
        ua: Vector2, ub: Vector2, uc: Vector2, color: Color, outward: Vector3) -> void:
    var n: Vector3 = (b - a).cross(c - a).normalized()
    # Godot 正面按顺时针绕序判定，这里统一把法线朝 outward 翻
    if n.dot(outward) > 0.0:
        _push(st, a, n, color, ua.x, ua.y)
        _push(st, c, n, color, uc.x, uc.y)
        _push(st, b, n, color, ub.x, ub.y)
    else:
        _push(st, a, -n, color, ua.x, ua.y)
        _push(st, b, -n, color, ub.x, ub.y)
        _push(st, c, -n, color, uc.x, uc.y)


func _geo_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
        u: float, v: float, du: float, dv: float, color: Color, outward: Vector3) -> void:
    var p: Vector2 = Vector2(u, v) / 21.6
    var x: Vector2 = Vector2(du, 0.0) / 21.6
    var y: Vector2 = Vector2(0.0, dv) / 21.6
    _geo_tri(st, a, b, c, p, p + x, p + y, color, outward)
    _geo_tri(st, b, d, c, p + x, p + x + y, p + y, color, outward)


func _build_ledges() -> void:
    _geo_prepare()
    var only := _only_layers()
    for i in GEO_LAYERS.size():
        if not only.is_empty() and not only.has(i):
            continue
        _add_ledge(i)


# 验收专用：--only-ledge=1,3 只保留指定层（0 基），用于量 A/B 遮挡率。不带参数时完全无副作用。
func _only_layers() -> Array:
    var out: Array = []
    for a in OS.get_cmdline_user_args():
        if a.begins_with("--only-ledge="):
            for s in a.substr(13).split(",", false):
                out.append(int(s))
    return out


# 验收专用：--bench 打印帧时、三角面、几何自检与 AO 数据。不带参数时完全不执行。
func _bench() -> void:
    print("BENCH build_ms=%d" % Time.get_ticks_msec())
    var total_tris: int = 0
    var meshes: int = 0
    for c in get_children():
        if c is MeshInstance3D and c.mesh != null:
            meshes += 1
            for si in c.mesh.get_surface_count():
                var arr: Array = c.mesh.surface_get_arrays(si)
                var idx = arr[Mesh.ARRAY_INDEX]
                if idx != null and idx.size() > 0:
                    total_tris += int(idx.size() / 3)
                else:
                    total_tris += int(arr[Mesh.ARRAY_VERTEX].size() / 3)
    print("BENCH meshes=%d triangles=%d" % [meshes, total_tris])

    # 半径自检：同角相邻环的最大半径差（>25m 会把洞壁拉成大斜面）
    var max_ring: float = 0.0
    var rmin: float = 1e9
    var rmax: float = -1e9
    for i in RINGS:
        var t0: float = float(i) / float(RINGS)
        var t1: float = float(i + 1) / float(RINGS)
        for j in SEG:
            var a: float = TAU * float(j) / float(SEG)
            var r0: float = _radius_at(t0, a)
            var r1: float = _radius_at(t1, a)
            max_ring = maxf(max_ring, absf(r1 - r0))
            rmin = minf(rmin, r0)
            rmax = maxf(rmax, r0)
    print("BENCH radius_min=%.3f radius_max=%.3f max_ring_step=%.4f" % [rmin, rmax, max_ring])

    # AO 数据自检：墙顶点色 alpha
    for c in get_children():
        if c is MeshInstance3D and c.mesh != null and c.mesh.get_surface_count() > 0:
            var arr2: Array = c.mesh.surface_get_arrays(0)
            var col = arr2[Mesh.ARRAY_COLOR]
            if col == null or col.size() == 0:
                continue
            var amin: float = 1.0
            var below: int = 0
            for v in col:
                if v.a < amin:
                    amin = v.a
                if v.a < 0.99:
                    below += 1
            if below > 0:
                print("BENCH ao_mesh verts=%d alpha_min=%.4f below099=%d" % [col.size(), amin, below])

    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    for i in 120:
        await get_tree().process_frame
    var t1: int = Time.get_ticks_msec()
    for i in 300:
        await RenderingServer.frame_post_draw
    var t2: int = Time.get_ticks_msec()
    print("BENCH ms_per_frame=%.3f fps=%.1f" % [float(t2 - t1) / 300.0, 300000.0 / float(t2 - t1)])
    get_tree().quit()


func _add_ledge(index: int) -> void:
    var layer: Array = GEO_LAYERS[index]
    var mask: PackedByteArray = _geo_masks[index]
    var depth: float = float(layer[0])
    var skirt: float = float(layer[4])
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var u: float = 0.0
    for j in mask.size():
        var root_a := _geo_point(layer, j, 0)
        var root_b := _geo_point(layer, j + 1, 0)
        var du: float = root_a.distance_to(root_b)
        if mask[j] == 0:
            u += du
            continue
        var color := _vertex_color(depth / DEPTH_MAX, atan2(root_a.z, root_a.x), 1.0)
        var side: Color = color.lerp(C_PURPLE, 0.45)
        var radial := Vector3(root_a.x + root_b.x, 0.0, root_a.z + root_b.z).normalized()
        # 根部本来就在名义壁内 2m；再往外 6m 作为埋进岩体的搭接片，避免斜条与解析壁面之间漏缝
        var lip_a := root_a + Vector3(root_a.x, 0.0, root_a.z).normalized() * 6.0
        var lip_b := root_b + Vector3(root_b.x, 0.0, root_b.z).normalized() * 6.0
        _geo_quad(st, lip_a, lip_b, root_a, root_b, u, -6.0, du, 6.0, color, Vector3.UP)
        # 外缘裙边
        _geo_quad(st, root_a, root_b, root_a + Vector3.DOWN * skirt,
                root_b + Vector3.DOWN * skirt, u, 0.0, du, skirt, side, radial)
        var v: float = 0.0
        for k in GEO_ROWS:
            var a := _geo_point(layer, j, k)
            var b := _geo_point(layer, j + 1, k)
            var c := _geo_point(layer, j, k + 1)
            var d := _geo_point(layer, j + 1, k + 1)
            # 底面裙随横向内收而变薄（前端 0.66 倍），近看不至于是一张纸
            var h0: float = skirt * (1.0 - 0.34 * float(k) / float(GEO_ROWS))
            var h1: float = skirt * (1.0 - 0.34 * float(k + 1) / float(GEO_ROWS))
            var aa := a + Vector3.DOWN * h0
            var bb := b + Vector3.DOWN * h0
            var cc := c + Vector3.DOWN * h1
            var dd := d + Vector3.DOWN * h1
            var dv: float = float(layer[1]) / float(GEO_ROWS)
            _geo_quad(st, a, b, c, d, u, v, du, dv, color, Vector3.UP)
            _geo_quad(st, aa, bb, cc, dd, u, v, du, dv, side, Vector3.DOWN)
            if k == GEO_ROWS - 1:
                var inward := -Vector3(c.x + d.x, 0.0, c.z + d.z).normalized()
                _geo_quad(st, c, d, cc, dd, u, 0.0, du, h1, side, inward)
            if j == 0 or mask[j - 1] == 0:
                _geo_quad(st, a, c, aa, cc, v, 0.0, dv, h0, side, a - b)
            if j == mask.size() - 1 or mask[j + 1] == 0:
                _geo_quad(st, b, d, bb, dd, v, 0.0, dv, h0, side, b - a)
            v += dv
        u += du
    _finish(st, _rock_mat(_tex_rubble, 0.44, 0.42, 7.0, 0.85))


func _pushc(st: SurfaceTool, p: Vector3, n: Vector3, c: Color) -> void:
    st.set_normal(n)
    st.set_color(c)
    st.add_vertex(p)


func _add_beam_layer(start: Vector3, axis: Vector3, r0: float, r1: float, opacity: float) -> void:
    # 2026-12-27 GEO-D：原来整根倾斜 CylinderMesh 恒定 alpha，没法沿深度衰减。
    # 沿轴每 10m 一圈，把深度曲线写进每个顶点的 alpha；扩张斜率仍按 2500m 全长算，不把锥体压成喇叭。
    # 与任务单的差别：环面垂直于光轴，不是水平面。
    # 水平环在斜轴上会变成 8m 一级的台阶，顶端贴近相机处能看出"玻璃管一层层"，实测不可接受。
    # 环心世界深度与该环所有顶点同值，所以 alpha 曲线与任务的 80/320m 判据完全一致。
    var segs: int = 48
    var rings: int = 40
    var axis_len: float = (320.0 + start.y) / -axis.y
    var ref: Vector3 = Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
    var e1: Vector3 = axis.cross(ref).normalized()
    var e2: Vector3 = axis.cross(e1).normalized()
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in rings + 1:
        var f: float = float(i) / float(rings)
        var length_m: float = f * axis_len
        var center: Vector3 = start + axis * length_m
        var radius: float = lerpf(r0, r1, length_m / 2500.0)
        # 80m 内满强度，320m 处归零
        var fade: float = 1.0 - smoothstep(80.0, 320.0, -center.y)
        for j in segs:
            var a: float = TAU * float(j) / float(segs)
            st.set_color(Color(1.0, 1.0, 1.0, opacity * fade))
            st.add_vertex(center + radius * (e1 * cos(a) + e2 * sin(a)))
    for i in rings:
        for j in segs:
            var a: int = i * segs + j
            var b: int = i * segs + (j + 1) % segs
            for idx in [a, b, a + segs, b, b + segs, a + segs]:
                st.add_index(idx)
    var m := StandardMaterial3D.new()
    m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    # 不写深度、但保留深度测试：光柱会被岩台正确遮挡
    m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
    m.no_depth_test = false
    m.cull_mode = BaseMaterial3D.CULL_DISABLED
    m.vertex_color_use_as_albedo = true
    m.albedo_color = Color(0.720, 0.885, 1.0, 1.0)
    var mi := MeshInstance3D.new()
    mi.mesh = st.commit()
    mi.material_override = m
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)


func _build_beam() -> void:
    # 两层同心壳，双面叠加出体积层次；深度衰减由顶点 alpha 承担
    var axis := -Vector3(0.231, 0.788, 0.571).normalized()
    var start := Vector3(-24.0, -6.0, 14.0)
    _add_beam_layer(start, axis, 38.0, 116.0, 0.030)
    _add_beam_layer(start, axis, 20.0, 62.0, 0.045)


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





























































