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

# ---------- 行走/碰撞（LANDMARK-01 路线 C，一期只做 L0）----------
var _l0_body: StaticBody3D
var _player: CharacterBody3D
var _player_cam: Camera3D
var _walk_on: bool = false
var _spawn_pt: Vector3 = Vector3.ZERO
const EYE_H: float = 1.65

# ---------- GEO-02 验收用（默认全部惰性）----------
var _wall_mi: MeshInstance3D               # 井壁网格引用（光柱静态裁剪求交用）
var _ledge_mis: Array[MeshInstance3D] = [] # 岩台网格引用
var _lq_tools: Array[SurfaceTool] = []           # 岩台面组输出通道：正常=1 个，--geo-id=5 个
var _lq_n: Array[int] = []                       # 各通道已写入顶点数（SurfaceTool 无 get_vertex_count）
const G_TOP := 0
const G_SKIRT := 1
const G_BOTTOM := 2
const G_END := 3
const G_LIP := 4
const G_ID_COLORS := [Color(1, 0, 0), Color(0, 1, 0), Color(0, 0, 1), Color(1, 1, 0), Color(1, 0, 1)]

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


func _geo_metric() -> void:
    # GEO-02 验收：把 --only-ledge 选中层的「前裙每段上下端」投影到屏幕并打印，
    # 供外部按 T（前裙厚度 px）/ W（可见台面宽度 px）两个试验门槛判定刀片感。
    var only := _only_layers()
    if only.is_empty():
        print("METRIC_ERR need --only-ledge=<index>")
        return
    var idx: int = int(only[0])
    var layer: Array = GEO_LAYERS[idx]
    var mask: PackedByteArray = _geo_masks[idx]
    var skirt: float = float(layer[4])
    var h1: float = skirt * (1.0 - 0.34)
    var n: int = 0
    for j in mask.size():
        if mask[j] == 0:
            continue
        var c := _geo_point(layer, j, GEO_ROWS)
        var d := _geo_point(layer, j + 1, GEO_ROWS)
        var cc := c + Vector3.DOWN * h1
        var dd := d + Vector3.DOWN * h1
        var pc: Vector2 = _cam.unproject_position(c)
        var pd: Vector2 = _cam.unproject_position(d)
        var pcc: Vector2 = _cam.unproject_position(cc)
        var pdd: Vector2 = _cam.unproject_position(dd)
        var tan: Vector2 = (pd - pc).normalized()
        var perp := Vector2(-tan.y, tan.x)
        var mt: Vector2 = (pc + pd) * 0.5
        var mb: Vector2 = (pcc + pdd) * 0.5
        var t_px: float = absf((mb - mt).dot(perp))
        var seg_px: float = pc.distance_to(pd)
        print("SEG layer=%d j=%d cx=%.2f cy=%.2f dx=%.2f dy=%.2f tx=%.2f ty=%.2f bx=%.2f by=%.2f T=%.3f len=%.3f" % [
            idx, j, pc.x, pc.y, pd.x, pd.y, mt.x, mt.y, mb.x, mb.y, t_px, seg_px])
        n += 1
    print("METRIC_DONE layer=%d segments=%d" % [idx, n])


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
    # 地标先于光柱：光柱静态裁剪采集遮挡体（含 register_occluder 注册的地标）时它们必须已存在
    _build_landmark()
    var shown := _only_layers()
    if not _has_arg("--no-boardwalk") and (shown.is_empty() or shown.has(0)):
        _build_boardwalk()
    _build_beam()
    _build_camera()
    # 路线 C：L0 局部碰撞 + 行走控制器（不渲染，不影响任何既有出图）
    _build_l0_collision()
    _build_player()
    if _has_arg("--fp-test"):
        await _fp_test()
        return
    if _has_arg("--fp") or _has_arg("--fp-edge"):
        # 第一人称验收：站到台面上、眼高 1.65m、朝崖外
        _set_walk(true)
        for i in 3:
            await get_tree().physics_frame
        _snap_player_to_surface()
        _fp_aim_default()
    if _has_arg("--geo-metric"):
        for i in 3:
            await get_tree().process_frame
        _geo_metric()
        get_tree().quit()
        return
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
    # AO 开关：显式写死 0/1，避免 shader 默认值被历史实例带偏（--ao-on 才开，默认关）
    m.set_shader_parameter("ao_on", 1.0 if _has_arg("--ao-on") else 0.0)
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


func _finish(st: SurfaceTool, mat: ShaderMaterial) -> MeshInstance3D:
    var mi := MeshInstance3D.new()
    mi.mesh = st.commit()
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)
    return mi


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
    _wall_mi = _finish(st, _rock_mat(_tex_strata, 0.95, 0.40, 8.0, 0.0, true))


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
    if _has_arg("--ledge-survey"):
        _ledge_survey()
        get_tree().quit()
        return


# 验收/选点专用：按网格同源公式普查每层岩台的实际范围、可用平坦区，供地标选点。
# 只读 _geo_masks 与 _geo_point，不生成任何网格，不带参数时完全不执行。
func _ledge_survey() -> void:
    for li in GEO_LAYERS.size():
        var layer: Array = GEO_LAYERS[li]
        var mask: PackedByteArray = _geo_masks[li]
        var d: float = float(layer[0])
        var strips: int = 0
        var r_root_min: float = 1e9
        var r_root_max: float = -1e9
        var r_tip_min: float = 1e9
        var r_tip_max: float = -1e9
        var y_min: float = 1e9
        var y_max: float = -1e9
        var a_min: float = 1e9
        var a_max: float = -1e9
        var area_total: float = 0.0
        var area_rect_total: float = 0.0
        var area_flat: float = 0.0
        var flat_runs: Array = []
        var run: Dictionary = {}
        for j in mask.size():
            var p0: Vector3 = _geo_point(layer, j, 0)
            var p1: Vector3 = _geo_point(layer, j + 1, 0)
            var p2: Vector3 = _geo_point(layer, j, GEO_ROWS)
            var r0: float = Vector2(p0.x, p0.z).length()
            var r1: float = Vector2(p2.x, p2.z).length()
            if mask[j] == 0:
                if not run.is_empty():
                    flat_runs.append(run)
                    run = {}
                continue
            strips += 1
            var ac: float = rad_to_deg(atan2(p0.z + p1.z, p0.x + p1.x))
            a_min = minf(a_min, ac)
            a_max = maxf(a_max, ac)
            r_root_min = minf(r_root_min, r0)
            r_root_max = maxf(r_root_max, r0)
            r_tip_min = minf(r_tip_min, r1)
            r_tip_max = maxf(r_tip_max, r1)
            y_min = minf(y_min, minf(p0.y, p2.y))
            y_max = maxf(y_max, maxf(p0.y, p2.y))
            var width: float = r0 - r1
            var arc: float = p0.distance_to(p1)
            var slope: float = rad_to_deg(atan2(absf(p2.y - p0.y), maxf(width, 0.001)))
            # 2026-12-27 修正（Astra 复核指出）：旧口径 width*arc 是「根部矩形近似」，
            # 把斜条当成等宽直条，实际台面从根部到外缘是收窄的（r_tip 比 r_root 小 60–103m），
            # 而且斜条的弧长按根部半径算、偏大，所以面积虚高约 35%。
            # 现口径：按真实三角形面片累加（与 _geo_quad 完全同源：(a,b,c) + (b,d,c)）。
            var area_rect: float = width * arc
            var area: float = 0.0
            for k in GEO_ROWS:
                var qa: Vector3 = _geo_point(layer, j, k)
                var qb: Vector3 = _geo_point(layer, j + 1, k)
                var qc: Vector3 = _geo_point(layer, j, k + 1)
                var qd: Vector3 = _geo_point(layer, j + 1, k + 1)
                area += 0.5 * (qb - qa).cross(qc - qa).length() + 0.5 * (qd - qb).cross(qc - qb).length()
            area_rect_total += area_rect
            area_total += area
            var flat: bool = slope <= 8.0 and width >= 6.0
            if flat:
                area_flat += area
            if not run.is_empty() and (not flat or j != int(run["j1"]) + 1):
                flat_runs.append(run)
                run = {}
            if flat:
                if run.is_empty():
                    run = {"j0": j, "j1": j, "area": 0.0, "slope": 0.0, "width": 0.0, "n": 0,
                        "mid": (p0 + p2) * 0.5, "ang": 0.0}
                run["j1"] = j
                run["area"] = float(run["area"]) + area
                run["slope"] = maxf(float(run["slope"]), slope)
                run["width"] = float(run["width"]) + width
                run["n"] = int(run["n"]) + 1
                run["mid"] = (Vector3(run["mid"]) * float(int(run["n"]) - 1) + (p0 + p2) * 0.5) / float(int(run["n"]))
                run["ang"] = ac
        if not run.is_empty():
            flat_runs.append(run)
        print("SURVEY L%d depth=%.0f strips=%d ang=%.1f..%.1f r_root=%.1f..%.1f r_tip=%.1f..%.1f y=%.2f..%.2f" % [
            li, d, strips, a_min, a_max, r_root_min, r_root_max, r_tip_min, r_tip_max, y_min, y_max])
        print("SURVEY L%d area_total=%.0f m2 area_flat=%.0f m2 (%.1f%%) runs=%d" % [
            li, area_total, area_flat, 100.0 * area_flat / maxf(area_total, 1.0), flat_runs.size()])
        print("SURVEY L%d area_formula new_tri=%.0f old_rect=%.0f diff=%.1f%%" % [
            li, area_total, area_rect_total, 100.0 * (area_rect_total - area_total) / maxf(area_total, 1.0)])
        flat_runs.sort_custom(func(x, y): return float(x["area"]) > float(y["area"]))
        for i in mini(6, flat_runs.size()):
            var r: Dictionary = flat_runs[i]
            var n: int = int(r["n"])
            var mid: Vector3 = r["mid"]
            print("ZONE L%d #%d j=%d..%d n=%d ang=%.1f area=%.0f width_avg=%.1f slope_max=%.1f mid=(%.1f,%.1f,%.1f) r=%.1f" % [
                li, i, int(r["j0"]), int(r["j1"]), n, float(r["ang"]), float(r["area"]),
                float(r["width"]) / float(maxi(n, 1)), float(r["slope"]), mid.x, mid.y, mid.z,
                Vector2(mid.x, mid.z).length()])
        # 第一层抽样点：给地标选点用的真实台面坐标（j 为角向条号，k 为横向行号 0=根部 8=外缘）
        if li == 0:
            for j in [4, 12, 20, 28, 36]:
                for k in [2, 6]:
                    var sp: Vector3 = _geo_point(layer, j, k)
                    print("SPOT L0 j=%d k=%d ang=%.1f world=(%.1f,%.1f,%.1f) r=%.1f" % [
                        j, k, rad_to_deg(atan2(sp.z, sp.x)), sp.x, sp.y, sp.z,
                        Vector2(sp.x, sp.z).length()])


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


func _lq(g: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
        u: float, v: float, du: float, dv: float, color: Color, outward: Vector3) -> void:
    # 面组路由：正常模式 5 个面组共用一个 SurfaceTool（等价于旧行为）；
    # --geo-id 模式下每组一个通道，各自用纯色 unshaded 材质，用于量前裙厚度/台面宽度
    var gi: int = 0 if _lq_tools.size() == 1 else g
    _lq_n[gi] += 6
    _geo_quad(_lq_tools[gi], a, b, c, d, u, v, du, dv, color, outward)


func _id_mat(col: Color) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    m.albedo_color = col
    m.vertex_color_use_as_albedo = false
    m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    return m


func _add_ledge(index: int) -> void:
    var layer: Array = GEO_LAYERS[index]
    var mask: PackedByteArray = _geo_masks[index]
    var depth: float = float(layer[0])
    var skirt: float = float(layer[4])
    var only := _only_layers()
    var id_mode: bool = _has_arg("--geo-id") and (only.is_empty() or only.has(index))
    _lq_tools = []
    _lq_n = []
    var n_tools: int = 5 if id_mode else 1
    for i in n_tools:
        var s := SurfaceTool.new()
        s.begin(Mesh.PRIMITIVE_TRIANGLES)
        _lq_tools.append(s)
        _lq_n.append(0)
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
        _lq(G_LIP, lip_a, lip_b, root_a, root_b, u, -6.0, du, 6.0, color, Vector3.UP)
        # 外缘裙边
        _lq(G_END, root_a, root_b, root_a + Vector3.DOWN * skirt,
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
            _lq(G_TOP, a, b, c, d, u, v, du, dv, color, Vector3.UP)
            _lq(G_BOTTOM, aa, bb, cc, dd, u, v, du, dv, side, Vector3.DOWN)
            if k == GEO_ROWS - 1:
                var inward := -Vector3(c.x + d.x, 0.0, c.z + d.z).normalized()
                _lq(G_SKIRT, c, d, cc, dd, u, 0.0, du, h1, side, inward)
            if j == 0 or mask[j - 1] == 0:
                _lq(G_END, a, c, aa, cc, v, 0.0, dv, h0, side, a - b)
            if j == mask.size() - 1 or mask[j + 1] == 0:
                _lq(G_END, b, d, bb, dd, v, 0.0, dv, h0, side, b - a)
            v += dv
        u += du
    if id_mode:
        for g in _lq_tools.size():
            if _lq_n[g] == 0:
                continue
            var mi := MeshInstance3D.new()
            mi.mesh = _lq_tools[g].commit()
            mi.material_override = _id_mat(G_ID_COLORS[g])
            mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(mi)
            _ledge_mis.append(mi)
    else:
        _ledge_mis.append(_finish(_lq_tools[0], _rock_mat(_tex_rubble, 0.44, 0.42, 7.0, 0.85)))
    _lq_tools = []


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
    var segs: int = BEAM_SEGS
    var rings: int = BEAM_RINGS
    var axis_len: float = (320.0 + start.y) / -axis.y
    var ref: Vector3 = Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
    var e1: Vector3 = axis.cross(ref).normalized()
    var e2: Vector3 = axis.cross(e1).normalized()
    # GEO-02 静态射线裁剪：96 条/壳（48 顶点方向 + 48 边中点），取每列最近遮挡
    var t_clip: int = Time.get_ticks_msec()
    var hits: Array = [0, INF, -INF]
    var ends := _beam_end(start, axis, e1, e2, r0, r1, axis_len, hits)
    var clip_ms: int = Time.get_ticks_msec() - t_clip

    var pos := PackedVector3Array()
    var col := PackedColorArray()
    pos.resize((rings + 1) * segs)
    col.resize((rings + 1) * segs)
    for i in rings + 1:
        var f: float = float(i) / float(rings)
        var length_m: float = f * axis_len
        var center: Vector3 = start + axis * length_m
        # 80m 内满强度，320m 处归零（环心世界深度，与上一轮判据一致）
        var fade: float = 1.0 - smoothstep(80.0, 320.0, -center.y)
        for j in segs:
            var a: float = TAU * float(j) / float(segs)
            var u: Vector3 = e1 * cos(a) + e2 * sin(a)
            var e: float = ends[j]
            var se: float = minf(length_m, e)
            var radius: float = r0 + se * ((r1 - r0) / 2500.0)
            var p: Vector3 = start + axis * se + u * radius
            var al: float = opacity * fade
            var off: bool = false
            if e < axis_len:
                al *= 1.0 - smoothstep(e - 12.0, e, length_m)
                if length_m >= e:
                    off = true
            # 世界深度硬截止：与原环心 fade 取 min（Astra 规格）；越过 y=-320 的顶点压回平面，该处 alpha 已为 0
            var df: float = 1.0 - smoothstep(288.0, 320.0, -p.y)
            al = minf(al, opacity * df)
            if off:
                al = 0.0
            if p.y < -320.0:
                p.y = -320.0
                al = 0.0
            pos[i * segs + j] = p
            col[i * segs + j] = Color(1.0, 1.0, 1.0, al)

    var dropped: int = 0
    var straddle: int = 0
    var _beam_min_y: float = 0.0
    for v in pos:
        _beam_min_y = minf(_beam_min_y, v.y)
    for j in segs:
        if absf(ends[j] - ends[(j + 1) % segs]) > 16.0:
            straddle += 1
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in rings:
        var s1: float = float(i + 1) / float(rings) * axis_len
        for j in segs:
            var jn: int = (j + 1) % segs
            # 截止差 >16m 的桥接面跨越遮挡物时直接丢掉（Astra 允许的兜底，不伪造截止）
            if absf(ends[j] - ends[jn]) > 16.0 and minf(ends[j], ends[jn]) < s1:
                dropped += 1
                continue
            var i00: int = i * segs + j
            var i01: int = i * segs + jn
            var i10: int = (i + 1) * segs + j
            var i11: int = (i + 1) * segs + jn
            if (pos[i00] - pos[i10]).length_squared() < 1e-6 and (pos[i01] - pos[i11]).length_squared() < 1e-6:
                continue
            for idx in [i00, i01, i10, i01, i11, i10]:
                st.set_color(col[idx])
                st.add_vertex(pos[idx])
    print("CLIP r0=%.1f hits=%d min_s=%.2f max_s=%.2f straddle_cols=%d dropped_tris=%d clip_ms=%d depth_min_y=%.2f" % [
        r0, hits[0], hits[1], hits[2], straddle, dropped, clip_ms, _beam_min_y])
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
    _collect_occ()
    var pr: Vector3 = start
    if _has_arg("--clip-dbg"):
        print("OCC wall_v=%d ledge_tris=%d bins=%d" % [_wall_verts.size(), _ledge_tris.size() / 3, _ledge_bins.size()])
        for dd in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(0, -1, 0)]:
            print("PROBE %s wall=%.2f ledge=%.2f" % [dd, _hit_wall(pr, dd, 1200.0), _hit_ledge(pr, dd, 1200.0)])
        # 1) 光柱圆锥与最近岩台的间隙：束内岩台重心到光轴的距离 vs 当地外壳半径
        var min_gap: float = INF
        var gap_s: float = 0.0
        for ti in range(0, _ledge_tris.size() / 3, 7):
            var i1: int = ti * 3
            var c2: Vector3 = (_ledge_tris[i1] + _ledge_tris[i1 + 1] + _ledge_tris[i1 + 2]) / 3.0
            var s2: float = (c2.y - pr.y) / axis.y
            if s2 < 0.0 or s2 > 398.5:
                continue
            var ax_pt: Vector3 = pr + axis * s2
            var r_shell: float = 38.0 + s2 * (78.0 / 2500.0)
            var gap: float = Vector2(c2.x - ax_pt.x, c2.z - ax_pt.z).length() - r_shell
            if gap < min_gap:
                min_gap = gap
                gap_s = s2
        print("LEDGE-GAP min_clearance_to_outer_shell=%.2f m at s=%.1f" % [min_gap, gap_s])
    if _has_arg("--clip-test"):
        # T1：y=-160 水平挡板精度验收（48 个楔形，注册进全部分箱，只验交距数学）
        var p0: Vector3 = pr + axis * ((-160.0 - pr.y) / axis.y)
        var nold: int = _ledge_tris.size()
        var NB: int = 48
        for k in NB:
            var a1: float = TAU * float(k) / float(NB)
            var a2: float = TAU * float(k + 1) / float(NB)
            _ledge_tris.append(p0)
            _ledge_tris.append(p0 + Vector3(cos(a1), 0.0, sin(a1)) * 200.0)
            _ledge_tris.append(p0 + Vector3(cos(a2), 0.0, sin(a2)) * 200.0)
        var allb := PackedInt32Array()
        for ti in NB:
            allb.append(nold / 3 + ti)
        for b in ANG_BINS:
            _ledge_bins[b] = allb
        var e1b: Vector3 = axis.cross(Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
        var e2b: Vector3 = axis.cross(e1b).normalized()
        var maxerr: float = 0.0
        var ncol: int = 0
        for j in BEAM_SEGS:
            var a: float = TAU * float(j) / float(BEAM_SEGS)
            var u: Vector3 = e1b * cos(a) + e2b * sin(a)
            var got: float = _cast_s(pr, axis, 38.0, 116.0, u, 398.5)
            # Astra 给的理论交距：(-160-P(0).y)/(axis.y+(r1-r0)*u.y/2500)，y 关于 s 线性
            var want: float = (-160.0 - (pr + u * 38.0).y) / (axis.y + u.y * (78.0 / 2500.0))
            if got == INF:
                print("T1 MISS j=%d want=%.3f" % [j, want])
            else:
                maxerr = maxf(maxerr, absf(got - want))
                ncol += 1
        print("T1 plane_y=-160 cols=%d max_err=%.4f m" % [ncol, maxerr])
        _ledge_tris.resize(nold)
        _collect_occ()
        # T2：分箱剪枝正确性（抽检 45 个真实岩台三角形，剪枝结果 vs 全量暴力）
        var ntest2: int = 0
        var nmatch: int = 0
        for ti in range(0, _ledge_tris.size() / 3, 331):
            var i0: int = ti * 3
            var a0: Vector3 = _ledge_tris[i0]
            var b0: Vector3 = _ledge_tris[i0 + 1]
            var c0: Vector3 = _ledge_tris[i0 + 2]
            var cen: Vector3 = (a0 + b0 + c0) / 3.0
            var nrm: Vector3 = (b0 - a0).cross(c0 - a0)
            if nrm.length() < 1e-6:
                continue
            nrm = nrm.normalized()
            if nrm.dot(cen - pr) < 0.0:
                nrm = -nrm
            var o2: Vector3 = cen + nrm * 6.0
            var hp: float = _hit_ledge(o2, -nrm, 50.0)
            var hb: float = INF
            for tq in _ledge_tris.size() / 3:
                var j0: int = tq * 3
                var t: float = _tri_hit(o2, -nrm, _ledge_tris[j0], _ledge_tris[j0 + 1], _ledge_tris[j0 + 2])
                if t > 0.0 and t <= 50.0 and t < hb:
                    hb = t
            ntest2 += 1
            if (hp == INF and hb == INF) or absf(hp - hb) <= 0.05:
                nmatch += 1
        print("T2 prune_chk tested=%d match=%d pct=%.1f" % [ntest2, nmatch, 100.0 * float(nmatch) / float(maxi(ntest2, 1))])
    _add_beam_layer(start, axis, 38.0, 116.0, 0.030)
    _add_beam_layer(start, axis, 20.0, 62.0, 0.045)


# ---------- GEO-02：光柱静态射线裁剪 ----------
# 思路（按 Astra 规格）：沿真实锥面母线发 48 个顶点方向 + 48 个相邻中线，共 96 条/壳；
# 每条求最近遮挡交点，列 j 取自身与左右半列最小 hit_s；顶点放在 P(min(s_i,end))，
# 命中处乘 1-smoothstep(end-12,end,s_i) 并把 s_i>=end 的 alpha 强制归零。
# 不做贯穿全井的外壳，不加光强。

var _wall_verts: PackedVector3Array = PackedVector3Array()
var _ledge_tris: PackedVector3Array = PackedVector3Array()
var _ledge_bins: Dictionary = {}
var _occ_reg: Array = []   # 显式注册的遮挡网格（地标/地物），_collect_occ 按 mi.transform 归到根坐标

const BEAM_SEGS := 48
const BEAM_RINGS := 40
const ANG_BINS := 720


# 新增地标（木屋/栈道/吊桥/巨树/瀑布/平台）必须调用本函数，否则光柱静态裁剪看不见它。
# 另外 _build_beam 必须晚于所有遮挡体生成（见 _ready 调用顺序），否则采集时网格还不存在。
func register_occluder(mi: MeshInstance3D) -> void:
    _occ_reg.append(mi)


func _collect_occ() -> void:
    # 墙体：按 (环 i, 分段 j) 顺序写入的 6 顶点/格，无索引数组
    if _wall_mi != null and _wall_mi.mesh != null:
        var a: Array = _wall_mi.mesh.surface_get_arrays(0)
        _wall_verts = a[Mesh.ARRAY_VERTEX]
    # 岩台：全部层合并成一串三角形，另建角向分箱粗筛
    _ledge_tris = PackedVector3Array()
    _ledge_bins = {}
    for mi in _ledge_mis:
        if mi.mesh == null:
            continue
        var arr: Array = mi.mesh.surface_get_arrays(0)
        var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
        var base: int = _ledge_tris.size()
        for v in vs:
            _ledge_tris.append(v)
        var ntri: int = int(vs.size() / 3)
        for k in ntri:
            var p0: Vector3 = _ledge_tris[base + k * 3]
            var p1: Vector3 = _ledge_tris[base + k * 3 + 1]
            var p2: Vector3 = _ledge_tris[base + k * 3 + 2]
            var cen: Vector3 = (p0 + p1 + p2) / 3.0
            var b: int = int(floor((atan2(cen.z, cen.x) + PI) / TAU * float(ANG_BINS)))
            b = posmod(b, ANG_BINS)
            if not _ledge_bins.has(b):
                _ledge_bins[b] = PackedInt32Array()
            var list: PackedInt32Array = _ledge_bins[b]
            list.append(int(base / 3) + k)
            _ledge_bins[b] = list
    # 显式注册的遮挡网格（地标）：按 mi.transform 变换到根坐标后并入同一三角形池
    for mi in _occ_reg:
        if mi == null or mi.mesh == null:
            continue
        var xf: Transform3D = mi.transform
        for si in mi.mesh.get_surface_count():
            var arr2: Array = mi.mesh.surface_get_arrays(si)
            var vs2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
            var ix2 = arr2[Mesh.ARRAY_INDEX]
            var b2: int = _ledge_tris.size()
            if ix2 != null and ix2.size() > 0:
                for ii in ix2:
                    _ledge_tris.append(xf * vs2[ii])
            else:
                for v2 in vs2:
                    _ledge_tris.append(xf * v2)
            var nt2: int = int((_ledge_tris.size() - b2) / 3)
            for k2 in nt2:
                var q0: Vector3 = _ledge_tris[b2 + k2 * 3]
                var q1: Vector3 = _ledge_tris[b2 + k2 * 3 + 1]
                var q2: Vector3 = _ledge_tris[b2 + k2 * 3 + 2]
                var cq: Vector3 = (q0 + q1 + q2) / 3.0
                var bb: int = posmod(int(floor((atan2(cq.z, cq.x) + PI) / TAU * float(ANG_BINS))), ANG_BINS)
                if not _ledge_bins.has(bb):
                    _ledge_bins[bb] = PackedInt32Array()
                var lb: PackedInt32Array = _ledge_bins[bb]
                lb.append(int(b2 / 3) + k2)
                _ledge_bins[bb] = lb


# Möller–Trumbore（双面：取绝对值判平行，t>eps 即算命中）
func _tri_hit(o: Vector3, d: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
    var e1: Vector3 = b - a
    var e2: Vector3 = c - a
    var pv: Vector3 = d.cross(e2)
    var det: float = e1.dot(pv)
    if absf(det) < 1e-9:
        return -1.0
    var inv: float = 1.0 / det
    var tv: Vector3 = o - a
    var u: float = tv.dot(pv) * inv
    if u < -1e-6 or u > 1.0 + 1e-6:
        return -1.0
    var qv: Vector3 = tv.cross(e1)
    var v: float = d.dot(qv) * inv
    if v < -1e-6 or u + v > 1.0 + 1e-6:
        return -1.0
    var t: float = e2.dot(qv) * inv
    return t if t > 1e-4 else -1.0


func _hit_ledge(o: Vector3, d: Vector3, maxlen: float) -> float:
    # 角向分箱粗筛：沿线段取 9 个采样点的角度 bin（±1）并集，只精测这些格里的三角形
    var bins := {}
    for q in 9:
        var p: Vector3 = o + d * (maxlen * float(q) / 8.0)
        var b: int = int(floor((atan2(p.z, p.x) + PI) / TAU * float(ANG_BINS)))
        for k in range(b - 1, b + 2):
            bins[posmod(k, ANG_BINS)] = true
    var best: float = INF
    for key in bins.keys():
        if not _ledge_bins.has(key):
            continue
        var list: PackedInt32Array = _ledge_bins[key]
        for ti in list:
            var i0: int = ti * 3
            var t: float = _tri_hit(o, d, _ledge_tris[i0], _ledge_tris[i0 + 1], _ledge_tris[i0 + 2])
            if t > 0.0 and t < best and t <= maxlen:
                best = t
    return best


func _hit_wall(o: Vector3, d: Vector3, maxlen: float) -> float:
    # 用解析半径做粗定位（与网格顶点同源），再只测候选格的真实三角形
    if _wall_verts.size() == 0:
        return INF
    var prev_s: float = 0.0
    var prev_f: float = _rad_f(o, d, 0.0)
    var hit_s: float = -1.0
    for q in range(1, 97):
        var s: float = maxlen * float(q) / 96.0
        var f: float = _rad_f(o, d, s)
        if prev_f < 0.0 and f >= 0.0:
            var lo: float = prev_s
            var hi: float = s
            for it in 20:
                var mid: float = (lo + hi) * 0.5
                if _rad_f(o, d, mid) < 0.0:
                    lo = mid
                else:
                    hi = mid
            hit_s = hi
            break
        prev_s = s
        prev_f = f
    if hit_s < 0.0:
        return INF
    var p: Vector3 = o + d * hit_s
    var t0: float = clampf(-p.y / DEPTH_MAX, 0.0, 1.0)
    var i0: int = clampi(int(t0 * RINGS), 0, RINGS - 1)
    var j0: int = posmod(int(floor((atan2(p.z, p.x) / TAU) * SEG)), SEG)
    var best: float = INF
    for di in [-1, 0, 1]:
        var i: int = i0 + di
        if i < 0 or i >= RINGS:
            continue
        for dj in [-1, 0, 1]:
            var j: int = posmod(j0 + dj, SEG)
            var base: int = (i * SEG + j) * 6
            for half in 2:
                var x: int = base + half * 3
                if x + 2 >= _wall_verts.size():
                    continue
                var t: float = _tri_hit(o, d, _wall_verts[x], _wall_verts[x + 1], _wall_verts[x + 2])
                if t > 0.0 and t < best:
                    best = t
    if best == INF:
        return hit_s
    return best


func _rad_f(o: Vector3, d: Vector3, s: float) -> float:
    var p: Vector3 = o + d * s
    var t: float = clampf(-p.y / DEPTH_MAX, 0.0, 1.0)
    var a: float = atan2(p.z, p.x)
    return Vector2(p.x, p.z).length() - _radius_at(t, a)


func _seg_hit(o: Vector3, d: Vector3, maxlen: float) -> float:
    var hw: float = _hit_wall(o, d, maxlen)
    var hl: float = _hit_ledge(o, d, maxlen)
    return minf(hw, hl)


func _beam_end(start: Vector3, axis: Vector3, e1: Vector3, e2: Vector3,
        r0: float, r1: float, L: float, hits: Array) -> PackedFloat32Array:
    var n: int = BEAM_SEGS
    var hi := PackedFloat32Array()
    var hh := PackedFloat32Array()
    hi.resize(n)
    hh.resize(n)
    var ur: Array[Vector3] = []
    for j in n:
        var a: float = TAU * float(j) / float(n)
        ur.append(e1 * cos(a) + e2 * sin(a))
    for j in n:
        var a2: float = TAU * (float(j) + 0.5) / float(n)
        var uh: Vector3 = (ur[j] + ur[(j + 1) % n]) * 0.5   # 正好落在多边形边中点，不归一化
        hi[j] = _cast_s(start, axis, r0, r1, ur[j], L)
        hh[j] = _cast_s(start, axis, r0, r1, uh, L)
    var ends := PackedFloat32Array()
    ends.resize(n)
    for j in n:
        var m: float = minf(hi[j], minf(hh[posmod(j - 1, n)], hh[j]))
        if m < INF:
            hits[0] = int(hits[0]) + 1
            if m < hits[1]:
                hits[1] = m
            if m > hits[2]:
                hits[2] = m
            ends[j] = maxf(0.0, m - 1.0)
        else:
            ends[j] = L
    return ends


func _cast_s(start: Vector3, axis: Vector3, r0: float, r1: float, u: Vector3, L: float) -> float:
    var k: Vector3 = axis + u * ((r1 - r0) / 2500.0)
    var o: Vector3 = start + u * r0
    var kl: float = k.length()
    if kl < 1e-6:
        return INF
    var d: Vector3 = k / kl
    var maxlen: float = L * kl
    var h: float = _seg_hit(o, d, maxlen)
    if h == INF:
        return INF
    return h / kl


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
    register_occluder(tower)

    var lamp := OmniLight3D.new()
    lamp.light_color = C_WARM
    lamp.light_energy = 8.0
    lamp.omni_range = 300.0
    lamp.omni_attenuation = 1.6
    lamp.position = Vector3(110.0, -880.0, -140.0)
    add_child(lamp)


# ---------- 行走 + 局部碰撞（LANDMARK-01 路线 C）----------
# 一期只在第一层（210m）建碰撞：整层 68 条活斜条 × 8 行 × 2 三角 = 1,088 面，
# 只做 G_TOP 顶面，不碰前裙/底面/井壁——走出台面外缘就是要掉下去，由坠落复位接住。

func _build_l0_collision() -> void:
    _geo_prepare()
    var layer: Array = GEO_LAYERS[0]
    var mask: PackedByteArray = _geo_masks[0]
    var faces := PackedVector3Array()
    var tris: int = 0
    for j in mask.size():
        if mask[j] == 0:
            continue
        for k in GEO_ROWS:
            var a: Vector3 = _geo_point(layer, j, k)
            var b: Vector3 = _geo_point(layer, j + 1, k)
            var c: Vector3 = _geo_point(layer, j, k + 1)
            var d: Vector3 = _geo_point(layer, j + 1, k + 1)
            faces.append(a)
            faces.append(b)
            faces.append(c)
            faces.append(b)
            faces.append(d)
            faces.append(c)
            tris += 2
    var shape := ConcavePolygonShape3D.new()
    shape.set_faces(faces)
    shape.backface_collision = true
    var cs := CollisionShape3D.new()
    cs.shape = shape
    _l0_body = StaticBody3D.new()
    _l0_body.name = "L0WalkCollision"
    _l0_body.add_child(cs)
    add_child(_l0_body)
    print("COLL L0 tri_faces=%d verts=%d" % [tris, faces.size()])


# L0: one opaque vertex-colour batch. Boxes use local X along the member.
const BW_Y := -207.40
const BW_WOOD := Color(0.60, 0.44, 0.28)
const BW_BEAM := Color(0.34, 0.245, 0.17)
var _bw_body: StaticBody3D
var _bw_posts: Dictionary = {}


func _bw_member(st: SurfaceTool, a: Vector3, b: Vector3, height: float,
        width: float, color: Color, solid: bool = false) -> void:
    var x := (b - a).normalized()
    var ref := Vector3.RIGHT if absf(x.y) > 0.99 else Vector3.UP
    var z := x.cross(ref).normalized()
    var y := z.cross(x)
    var axes := Basis(x, y, z)
    var center := (a + b) * 0.5
    var size := Vector3(a.distance_to(b), height, width)
    if solid:
        var box := BoxShape3D.new()
        box.size = size
        var shape := CollisionShape3D.new()
        shape.shape = box
        shape.transform = Transform3D(axes, center)
        _bw_body.add_child(shape)
        return
    var half_size := size * 0.5
    for i in 3:
        var u := (i + 1) % 3
        var v := (i + 2) % 3
        var du := axes[u] * half_size[u]
        var dv := axes[v] * half_size[v]
        for sign_i in [-1.0, 1.0]:
            var n: Vector3 = axes[i] * sign_i
            var p := center + n * half_size[i]
            var light := clampf(0.76 + 0.24 * n.y + 0.08 * n.x, 0.48, 1.0)
            _geo_quad(st, p - du - dv, p + du - dv, p - du + dv, p + du + dv,
                    0.0, 0.0, size[u], size[v], color.darkened(1.0 - light), n)


func _bw_plank(seed_value: float) -> Color:
    var wood := BW_WOOD.lerp(C_OCHRE, 0.05 + 0.57 * _hash01(seed_value))
    var wear := _hash01(seed_value * 2.71 + 0.31)
    if wear < 0.035:
        wood = wood.lerp(BW_BEAM, 0.28)
    return wood.darkened(0.12 - 0.18 * wear)


func _bw_landing(st: SurfaceTool, start: Vector3, finish: Vector3) -> void:
    # The first metres intersect sloping rock. Keep the walking plane continuous.
    var up := (finish - start).normalized().cross(Vector3.UP).cross(finish - start).normalized()
    for i in 5:
        var offset := Vector3.BACK * ((i - 2) * 0.4) - up * 0.055
        _bw_member(st, start + offset, finish + offset, 0.11, 0.394, _bw_plank(30.0 + i))
    var sill := finish - up * 0.26
    _bw_member(st, sill - Vector3.BACK * 1.08, sill + Vector3.BACK * 1.08, 0.42, 0.24, BW_BEAM)
    for side in [-1.0, 1.0]:
        var edge := Vector3.BACK * (float(side) * 0.99) - up * 0.28
        _bw_member(st, start + edge, finish + edge, 0.46, 0.08, BW_BEAM)


func _bw_mitre(st: SurfaceTool) -> void:
    # Split the 2 m square on x+z=316. Both fans end 3 mm short of centre.
    var corner := Vector3(101.0, BW_Y, 213.0)
    var drop := Vector3.DOWN * 0.05
    for i in 10:
        var lo := i * 0.2 + 0.003
        var hi := lo + 0.194
        if i == 0:
            lo = 0.008
        if i == 9:
            hi = 1.992
        for row in 2:
            var axis := Vector3.RIGHT if row == 0 else Vector3.BACK
            var across := Vector3.BACK if row == 0 else Vector3.RIGHT
            var a := corner + axis * lo + across * (2.0 - lo)
            var b := corner + axis * hi + across * (2.0 - hi)
            var end_v := 2.0 if row == 0 else 0.0
            var inset := across * (0.00425 if row == 0 else -0.00425)
            a += inset
            b += inset
            var c := corner + axis * lo + across * end_v
            var d := corner + axis * hi + across * end_v
            var wood := _bw_plank(70.0 + i + 10 * row)
            _geo_quad(st, a, b, c, d, 0, 0, 1, 1, wood, Vector3.UP)
            var rim := wood.darkened(0.30)
            var outward := across if row == 0 else -across
            _geo_quad(st, c, d, c + drop, d + drop, 0, 0, 1, 1, rim, outward)
            _geo_quad(st, a, b, a + drop, b + drop, 0, 0, 1, 1, rim, -outward)
            _geo_quad(st, a, c, a + drop, c + drop, 0, 0, 1, 1, rim, -axis)
            _geo_quad(st, b, d, b + drop, d + drop, 0, 0, 1, 1, rim, axis)


func _bw_deck(st: SurfaceTool, a: Vector3, b: Vector3, width: float,
        landing: bool = false, mitre: bool = false) -> void:
    var along := (b - a).normalized()
    var crossway := along.cross(Vector3.UP).normalized()
    var up := crossway.cross(along)
    # Continuous collider and recessed dark backing under the narrow joints.
    _bw_member(st, a - up * 0.09, b - up * 0.09, 0.18, width, BW_BEAM, true)
    _bw_member(st, a - up * 0.105, b - up * 0.105, 0.11, width - 0.08, BW_BEAM)
    var count := roundi(a.distance_to(b) / 0.20)
    var pitch := a.distance_to(b) / count
    var first := 22 if landing else 0
    if landing:
        _bw_landing(st, a, a + along * (first * pitch - 0.003))
    if mitre:
        _bw_mitre(st)
    for i in range(first, count - 10 if mitre else count):
        var c := a.lerp(b, (i + 0.5) / count) - up * 0.025
        var plank := _bw_plank(float(i) + a.x + a.z * 0.37)
        var reach := crossway * (width * 0.5)
        # Keep the plank normal parallel to the slope.
        var half_plank := along * (0.5 * (pitch - 0.006))
        _bw_member(st, c - half_plank, c + half_plank, 0.05, width, plank)
        var line := c + up * 0.026 + along * (0.04 * sin(i * 1.7))
        _bw_member(st, line - reach * 0.86, line + reach * 0.86, 0.003, 0.012, plank.darkened(0.13))
    for side in [-1.0, 1.0]:
        var shift: Vector3 = crossway * (width * 0.5 - 0.23) * side - up * 0.31
        _bw_member(st, a + shift, b + shift, 0.32, 0.24, BW_BEAM)


func _bw_rail(st: SurfaceTool, a: Vector3, b: Vector3,
        trim_a: float = 0.0, trim_b: float = 0.0) -> void:
    var spans := maxi(1, roundi(a.distance_to(b) / 2.75))
    var lift := Vector3.UP * 0.55
    # Full invisible guard, not a set of thin rope colliders.
    _bw_member(st, a + lift, b + lift, 1.10, 0.14, BW_BEAM, true)
    var cap := Vector3.UP * 1.05
    var axis := (b - a).normalized()
    _bw_member(st, a + cap + axis * trim_a, b + cap - axis * trim_b, 0.10, 0.14, BW_WOOD)
    for i in range(spans + 1):
        var p := a.lerp(b, float(i) / spans)
        var key := p.snapped(Vector3.ONE * 0.01)
        if not _bw_posts.has(key):
            _bw_posts[key] = true
            var end_post := (i == 0 and trim_a > 0.0) or (i == spans and trim_b > 0.0)
            var size := 0.20 if end_post else 0.13
            var bottom := 0.45 if end_post else 0.18
            var top := 1.16 if end_post else 1.0
            _bw_member(st, p - Vector3.UP * bottom, p + Vector3.UP * top, size, size, BW_BEAM)
            _bw_member(st, p + Vector3.UP * 0.83, p + Vector3.UP * 0.90, size + 0.015, size + 0.015, C_STONE.darkened(0.40))
        if i == spans:
            break
        var q := a.lerp(b, float(i + 1) / spans)
        var mid := (p + q) * 0.5 + Vector3.UP * 0.48
        var rope := C_OCHRE.lerp(C_WARM, 0.20)
        _bw_member(st, p + lift, mid, 0.05, 0.05, rope)
        _bw_member(st, mid, q + lift, 0.05, 0.05, rope)


func _bw_plinth(st: SurfaceTool, p: Vector3, rock_y: float, rise: float = 0.10) -> void:
    var top := Vector3(p.x, rock_y + rise, p.z)
    _bw_member(st, top - Vector3.UP * 0.32, top, 0.66, 0.66, C_STONE.darkened(0.23))


func _bw_sign(st: SurfaceTool) -> void:
    var center := Vector3(144.6, -208.47, 217.4)
    var right := Vector3(0.28, 0.0, -0.96)
    var face := right.cross(Vector3.UP)
    for side in [-1.0, 1.0]:
        var p := center + right * (float(side) * 0.42)
        _bw_member(st, p - Vector3.UP * 2.1, p + Vector3.UP * 0.39, 0.10, 0.10, BW_BEAM)
    for i in 3:
        var p := center + face * 0.085 + Vector3.UP * ((i - 1) * 0.232)
        _bw_member(st, p - right * 0.60, p + right * 0.60, 0.226, 0.06, _bw_plank(101.0 + i))
    var groove := center + face * 0.119
    var tip := groove + right * 0.43
    _bw_member(st, groove - right * 0.45, tip, 0.055, 0.012, BW_BEAM)
    for side in [-1.0, 1.0]:
        var tail := groove + right * 0.19 + Vector3.UP * (float(side) * 0.18)
        _bw_member(st, tail, tip, 0.063, 0.016, BW_BEAM)


func _bw_lantern(st: SurfaceTool, base: Vector3, out_dir: Vector3) -> void:
    var up := Vector3.UP
    var hook := base + up * 2.46
    var end := hook + out_dir * 0.64
    _bw_member(st, base + up * 1.16, hook, 0.105, 0.105, BW_BEAM)
    _bw_member(st, hook - out_dir * 0.08, end + out_dir * 0.08, 0.10, 0.10, BW_WOOD)
    _bw_member(st, end, end - up * 0.30, 0.05, 0.05, C_OCHRE)
    _bw_member(st, end - up * 0.30, end - up * 0.36, 0.34, 0.34, BW_BEAM)
    _bw_member(st, end - up * 0.36, end - up * 0.76, 0.27, 0.27, Color(1.0, 0.84, 0.43))
    _bw_member(st, end - up * 0.76, end - up * 0.82, 0.32, 0.32, BW_BEAM)


func _build_boardwalk() -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    _bw_body = StaticBody3D.new()
    _bw_body.name = "L0BoardwalkCollision"
    add_child(_bw_body)
    var entry := Vector3(143.0, -209.97, 214.0)
    var crest := Vector3(119.0, BW_Y, 214.0)
    _bw_deck(st, entry, crest, 2.0, true)
    _bw_deck(st, crest, Vector3(101.0, BW_Y, 214.0), 2.0, false, true)
    _bw_deck(st, Vector3(102.0, BW_Y, 213.0), Vector3(102.0, BW_Y, 183.0), 2.0)
    _bw_deck(st, Vector3(102.0, BW_Y, 183.0), Vector3(102.0, BW_Y, 169.0), 14.0)
    for side in [-1.0, 1.0]:
        var offset := Vector3(0.0, 0.0, float(side) * 0.93)
        var stop_x: float = 101.07 if side > 0 else 102.93
        _bw_rail(st, entry + offset, crest + offset, 0.1)
        _bw_rail(st, crest + offset, Vector3(stop_x, BW_Y, 214.0) + offset, 0.0, 0.1)
        var x := 102.0 + float(side) * 0.93
        var outer := 102.0 + float(side) * 6.93
        var turn_z: float = 214.93 if side < 0 else 213.07
        _bw_rail(st, Vector3(x, BW_Y, turn_z), Vector3(x, BW_Y, 182.93), 0.1)
        _bw_rail(st, Vector3(x, BW_Y, 182.93), Vector3(outer, BW_Y, 182.93))
        var cut := 0.1 if side < 0 else 0.0
        _bw_rail(st, Vector3(outer, BW_Y, 182.93), Vector3(outer, BW_Y, 169.07), 0.0, cut)
    # Offset exit: keep the approach axis protected.
    _bw_rail(st, Vector3(95.07, BW_Y, 169.07), Vector3(104.3, BW_Y, 169.07), 0.1)
    _bw_rail(st, Vector3(105.7, BW_Y, 169.07), Vector3(108.93, BW_Y, 169.07))
    for x in [97.0, 102.0, 107.0]:
        var foot := Vector3(float(x), -211.0, 181.0)
        var head := Vector3(float(x), BW_Y - 0.24, 181.0)
        _bw_member(st, foot, head, 0.42, 0.42, BW_BEAM)
        _bw_member(st, Vector3(float(x), -218.0, 181.0), Vector3(float(x), BW_Y - 0.58, 169.3), 0.35, 0.35, BW_BEAM)
    for z in [170.0, 175.5, 181.0]:
        _bw_member(st, Vector3(95.0, BW_Y - 0.64, float(z)), Vector3(109.0, BW_Y - 0.64, float(z)), 0.38, 0.32, BW_BEAM)
    # The survey's x=143 point is the entrance, not a pier. Keep its centre walkable.
    var rock_x := [-209.749, -209.757, -209.688, -209.591, -209.654,
            -209.723, -209.770, -209.824, -209.914, -210.005, -210.095, -210.230]
    _bw_plinth(st, entry + Vector3.FORWARD * 0.93, -209.781)
    _bw_plinth(st, entry + Vector3.BACK * 0.93, -209.839)
    for i in range(1, 13):
        var p := entry.lerp(crest, float(i) / 6.0) if i < 6 else Vector3(119.0 - (i - 6) * 2.8, BW_Y, 214.0)
        _bw_member(st, Vector3(p.x, -211.0, p.z), p - Vector3.UP * 0.14, 0.32, 0.32, BW_BEAM)
        _bw_plinth(st, p, rock_x[i - 1])
    var rock_z := [-209.947, -209.584, -209.234, -209.017, -209.088, -209.249, -209.377]
    for i in 7:
        var p := Vector3(102.0, BW_Y, 211.0 - 4.5 * i)
        _bw_member(st, p - Vector3.UP * 3.5, p - Vector3.UP * 0.14, 0.32, 0.32, BW_BEAM)
        _bw_plinth(st, p, rock_z[i])
    _bw_sign(st)
    _bw_lantern(st, Vector3(101.07, BW_Y, 214.93), Vector3.LEFT)
    _bw_lantern(st, Vector3(95.07, BW_Y, 169.07), Vector3.FORWARD)
    var mi := MeshInstance3D.new()
    mi.name = "WindbreakBoardwalk"
    mi.mesh = st.commit()
    var m := StandardMaterial3D.new()
    m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    m.vertex_color_use_as_albedo = true
    m.vertex_color_is_srgb = true
    mi.material_override = m
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)
    register_occluder(mi)
    print("BOARDWALK triangles=%d boxes=%d" % [int(mi.mesh.surface_get_array_len(0) / 3), _bw_body.get_child_count()])
    print("BOARDWALK2 landing=5 mitre=20 plinths=19+2 sign=1 lanterns=2 lights=0")


func _pick_spawn() -> Vector3:
    var sp := _geo_point(GEO_LAYERS[0], 20, 4)
    print("SPAWN L0 j=20 k=4 world=(%.2f,%.2f,%.2f)" % [sp.x, sp.y, sp.z])
    return sp
    return sp


func _build_player() -> void:
    _spawn_pt = _pick_spawn()
    _player = CharacterBody3D.new()
    _player.name = "Walker"
    _player.set_script(load("res://scripts/walk_player.gd"))
    var cs := CollisionShape3D.new()
    var cap := CapsuleShape3D.new()
    cap.radius = 0.35
    cap.height = 1.8
    cs.shape = cap
    cs.position = Vector3(0.0, 0.9, 0.0)   # 胶囊中心抬到 0.9，节点原点即脚底
    _player.add_child(cs)
    var pcam := Camera3D.new()
    pcam.name = "Cam"
    pcam.position = Vector3(0.0, EYE_H, 0.0)
    pcam.near = 0.12
    pcam.far = 6000.0
    pcam.fov = 68.0
    _player.add_child(pcam)
    _player_cam = pcam
    _player.position = _spawn_pt + Vector3.UP * 0.10
    add_child(_player)
    _player.call("setup", _spawn_pt + Vector3.UP * 0.10)
    _fp_aim_default()
    _player.call("set_active", false)
    _player_cam.current = false


func _set_walk(on: bool) -> void:
    if _player == null:
        return
    _walk_on = on
    _player.call("set_active", on)
    # 飞行相机在行走模式下彻底停手，否则每帧位置会被它写回去
    _cam.set_process(not on)
    _cam.set_process_unhandled_input(not on)
    if on:
        _cam.current = false
        _player_cam.current = true
    else:
        _cam.global_transform = _player_cam.global_transform
        _cam.call("sync_from_rotation")
        _player_cam.current = false
        _cam.current = true
    print("MODE %s" % ("walk" if on else "fly"))


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F:
        _set_walk(not _walk_on)


# 站上去的头一件事：沿脚下垂直射线找台面，把脚底精确落到面上
func _snap_player_to_surface() -> void:
    var base: Vector3 = _geo_point(GEO_LAYERS[0], 16, 8) if _has_arg("--fp-edge") else _spawn_pt
    for a in OS.get_cmdline_user_args():
        if a.begins_with("--fp-back="):
            var back: float = float(a.substr(10))
            var radial := Vector3(base.x, 0.0, base.z).normalized()
            base += radial * back
    var from: Vector3 = base + Vector3.UP * 12.0
    var q := PhysicsRayQueryParameters3D.create(from, base + Vector3.DOWN * 40.0)
    # 必须排除玩家自己：射线起点在 12m 高处，会先打到自己胶囊的顶端（实测 −205.07 = 脚底 +1.85）
    if _player != null:
        q.exclude = [_player.get_rid()]
    var hit := get_world_3d().direct_space_state.intersect_ray(q)
    if hit.is_empty():
        print("FP_ERR no_surface_under_spawn")
        _player.global_position = _spawn_pt
        return
    var p: Vector3 = hit["position"]
    _player.global_position = p + Vector3.UP * 0.10
    print("FP_SNAP pos=(%.2f,%.2f,%.2f) normal=(%.3f,%.3f,%.3f)" % [
        p.x, p.y, p.z, hit["normal"].x, hit["normal"].y, hit["normal"].z])


func _fp_aim_default() -> void:
    # 朝向井心（崖外），俯角默认 −10°：站在崖边往下看的那一眼；可用 --fp-pitch/--fp-yaw 覆写
    var inv: Vector3 = -Vector3(_spawn_pt.x, 0.0, _spawn_pt.z).normalized()
    var yaw: float = rad_to_deg(atan2(-inv.x, -inv.z))
    var pitch: float = -10.0
    for a in OS.get_cmdline_user_args():
        if a.begins_with("--fp-pitch="):
            pitch = float(a.substr(11))
        elif a.begins_with("--fp-yaw="):
            yaw = float(a.substr(9))
    _player.call("aim", yaw, pitch)


func _fp_test() -> void:
    # 三项自检：落到台面 / 能沿台面走 / 掉出去会复位
    _set_walk(true)
    await get_tree().physics_frame
    _snap_player_to_surface()
    _player.call("aim", 0.0, 0.0)
    for i in 30:
        await get_tree().physics_frame
    var p0: Vector3 = _player.global_position
    print("TEST stand on_floor=%s y=%.3f expect=%.3f dy=%.3f" % [
        _player.is_on_floor(), p0.y, _spawn_pt.y, p0.y - _spawn_pt.y])

    # 走路①：朝壁面方向（往台面里侧）走 2 秒，应保持贴地并有位移
    var inv: Vector3 = -Vector3(p0.x, 0.0, p0.z).normalized()
    _player.set("test_dir", -inv)
    for i in 120:
        await get_tree().physics_frame
    var p1: Vector3 = _player.global_position
    print("TEST walk_inland dist=%.2f on_floor=%s dy=%.2f" % [
        p0.distance_to(p1), _player.is_on_floor(), p1.y - p0.y])
    _player.set("test_dir", Vector3.ZERO)

    # Start the fall test 2 m inland; the safe spawn is no longer on the rim.
    var rim := _geo_point(GEO_LAYERS[0], 16, 8)
    var outward := -Vector3(rim.x, 0.0, rim.z).normalized()
    _player.global_position = rim - outward * 2.0 + Vector3.UP * 0.10
    _player.velocity = Vector3.ZERO
    for i in 20:
        await get_tree().physics_frame
    var started_on_floor := _player.is_on_floor()
    _player.set("test_dir", outward)
    var left: bool = false
    var reset2: bool = false
    for i in 240:
        await get_tree().physics_frame
        if started_on_floor and not _player.is_on_floor() and _player.global_position.y < rim.y - 1.0:
            left = true
        if left and _player.global_position.distance_to(_spawn_pt) < 1.0:
            reset2 = true
            break
    print("TEST walk_off_edge left_floor=%s reset=%s end_y=%.2f spawn_y=%.2f" % [
        left, reset2, _player.global_position.y, _spawn_pt.y])
    _player.set("test_dir", Vector3.ZERO)

    # 坠落复位：直接放到井心空腔上方，3 秒内应回到出生点
    _player.global_position = Vector3(p1.x * 0.15, p1.y, p1.z * 0.15)
    _player.velocity = Vector3.ZERO
    var resets: int = 0
    for i in 180:
        await get_tree().physics_frame
        if _player.global_position.distance_to(_spawn_pt) < 1.0:
            resets += 1
            break
    print("TEST fall_reset=%s end=(%.1f,%.1f,%.1f)" % [
        "yes" if resets > 0 else "no", _player.global_position.x, _player.global_position.y, _player.global_position.z])
    var passed := started_on_floor and reset2 and resets > 0
    if _bw_body != null:
        var route_ok: bool = await _bw_test_route()
        passed = passed and route_ok
    get_tree().quit(0 if passed else 1)


func _bw_test_route() -> bool:
    # Drive the real controller, not a camera animation. Each target is XZ.
    var targets: Array[Vector2] = [
        Vector2(145.0, 214.0), Vector2(139.0, 214.0), Vector2(119.0, 214.0),
        Vector2(102.0, 214.0), Vector2(102.0, 184.0), Vector2(102.0, 171.0),
        Vector2(105.0, 171.0), Vector2(105.0, 166.0)
    ]
    for target in targets:
        var reached := false
        for frame in range(Engine.physics_ticks_per_second * 14):
            var pos := _player.global_position
            var delta_xz := Vector3(target.x - pos.x, 0.0, target.y - pos.z)
            if delta_xz.length() < 0.14:
                reached = true
                break
            _player.set("test_dir", delta_xz.normalized())
            await get_tree().physics_frame
        _player.set("test_dir", Vector3.ZERO)
        print("BW_TEST target=", target, " reached=", reached, " feet=", _player.global_position)
        if not reached:
            push_error("BW_TEST route blocked or fall before exit")
            return false
    for frame in range(Engine.physics_ticks_per_second * 3):
        await get_tree().physics_frame
        if _player.global_position.distance_to(_spawn_pt) < 1.0:
            print("BW_TEST exit_reset=yes")
            return true
    push_error("BW_TEST exit did not return to spawn")
    return false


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
    elif _has_arg("--oblique"):
        # GEO-02 验收机位：26.24° 斜俯，同时看见 L3 台面与前裙（诊断用，不替代游览视角）
        _cam.fov = 58.0
        _cam.position = Vector3(45.0, -750.0, 50.0)
        _cam.look_at(Vector3(-160.0, -880.0, -116.0), Vector3.UP)
    elif _has_arg("--ao-l0"):
        # AO 补拍机位（自拟，2026-12-27）：从 L0 #0 区（角 53.8°、r≈253）下方 60m 仰视，
        # 画面下半部就是「岩台下方 skirt+48m 的井壁」，AO 遮蔽最重的一带。
        # 注意：Astra 给的 --ao 机位本身也是有效的（实测改像素 6.07%，集中在画面中带），
        # 早期"该机位 A/B 零差"是 shot.ps1 吞参数的假结论，与本机位无关。
        _cam.fov = 60.0
        _cam.position = Vector3(64.97, -290.0, 88.76)
        _cam.look_at(Vector3(136.0, -226.0, 186.0), Vector3.UP)
    elif _has_arg("--ao"):
        # GEO-03 诊断机位（Astra 建议，2026-12-27）：从 960m 仰视，看岩台底面与遮蔽关系
        _cam.fov = 65.0
        _cam.position = Vector3(15.0, -960.0, 25.0)
        _cam.look_at(Vector3(-160.0, -910.0, -116.0), Vector3.UP)
    elif _has_arg("--l0"):
        # LANDMARK-01 选点机位：第一层 210m 最大平台（ZONE L0 #0，中心约 (150,-210,205)，r=253）
        _cam.fov = 58.0
        _cam.position = Vector3(30.0, -140.0, 60.0)
        _cam.look_at(Vector3(150.0, -215.0, 200.0), Vector3.UP)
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





























































