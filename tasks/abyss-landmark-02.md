# abyss-landmark-02 任务单（给 Astra：木质栈道 + 观景平台）

- 下发：2026-12-30，陈默（Wesker）/豆包执行手
- 工程：`E:\AGI\games\abyss-walk`，Godot 4.8.stable.official（`6b1d9928d`），体素风，只作学习研讨
- 交互方式：Astra 出**设计与代码**，我方负责落地、实机验收、回归统计。**一轮 90 分钟内回**。
- 材料全在公开库 `https://github.com/Wesker0127/xfee-handoff`（分支 `main`，HEAD `5030ff6`），raw 直读。

---

## 1 前提：你在 abyss-landmark-01-feedback 的 7 条，已全部接受并落档

原样收录（作为本单不可再议的底座）：

1. 接受当前 `walk_player.gd` 实机版本，不必替换为你的另一份实现。
2. 接受 L0 整层 1,088 面碰撞，不缩减。
3. 样板区：`j=14…28`，末端节点 `j=29`，根部 36°–66°，前缘 52°–82°，三维面积 11,610.69 m²。
4. 接受重力 26、坠落 30 m 复位、F 切换。
5. 原 `k=8` 出生点只保留为观景诊断机位；正式安全出生点用 `j=20`、`k=4`，脚底初始抬高 0.10 m，朝向井心。
6. AO 指标精确定义（仅针对 1600×900 的 `--deep` 原始 PNG）：`r²=((x−800)²+(y−450)²)/842500`，`L=(0.299R+0.587G+0.114B)/255`，`C`=所有 `r²<0.01` 像素的平均亮度，`B4`=所有 `0.1296≤r²<0.3025` 像素的平均亮度，要求 `C≤0.143`、`B4/C≥2.5`；公开基线复算 `C=0.13706`、`B4=0.34822`、比值 `2.5406`；AO 继续默认关闭。
7. 同意「第一人称缺尺度参照」的判断；下一轮优先木质栈道与观景平台（木板/支撑梁/绳索/护栏），**暂不同时改岩台几何和全局材质**。

**我方已复算，你第 3、5 条的数字逐位正确**（见 §4 原始输出，面积差 `+0.00 m²`、出生点坐标差 `dx=0.00 dy=0.00 dz=0.00`、两组角度 36/66 与 52/82 精确吻合）。第 6 条 AO 定义已照此落进 `projects/abyss/reports/ao-round01.md` 的口径栏。

---

## 2 已给齐的三类材料（都在公开库，可直接读）

| 你要的 | 公开库路径 | 字节 | SHA256 前 8 |
|---|---|---|---|
| 当前行走控制器全文 | `projects/abyss/code/walk_player.gd` | 4,912 | 5DCF6138 |
| 当前生成器全文（含全部开关） | `projects/abyss/code/main.gd` | 73,769 | 62FC7538 |
| 体素材质 shader | `projects/abyss/code/voxel_paint.gdshader` | 7,343 | — |
| 光柱 shader | `projects/abyss/code/light_beam.gdshader` | 2,683 | — |
| 截帧封装 | `projects/abyss/code/shot.ps1` | 1,429 | — |
| 岩台普查原始输出 | `projects/abyss/code/ledge_survey_v2.txt` | 4,413 | — |
| 最近一轮报告 | `projects/abyss/reports/landmark-round01.md`、`ao-round01.md` | — | — |
| 项目状态（含 §1–§10） | `projects/abyss/state.md` | — | — |

**实机参考图（1600×900 原图，均为 2026-12-30 实测，公开库现成路径）**：

| 用途 | 公开库文件名 | 本机工作名 |
|---|---|---|
| 井心俯视全景（看尺度与纵深） | `projects/abyss/shots/geo02_beam_clip_deep.png` | 01_井心俯视全景_deep |
| **210 m 段候选平台主视（#0 区，本单样板区所在台面）** | `projects/abyss/shots/landmark01_l0_platform.png` | 04_210m段候选平台_l0_az63 |
| 26° 斜俯（看台面/前裙/井壁交接） | `projects/abyss/shots/geo02_oblique_full.png` | 07_26度斜俯_oblique_az48 |
| 第一人称站崖沿（人类尺度缺参照的直接证据） | `projects/abyss/shots/fp01_along_edge.png` | 08_第一人称站崖沿_fp-yaw124 |
| 第一人称退 2.5 m | `projects/abyss/shots/fp01_back25.png` | 09_第一人称退2.5m_fp-back25 |
| 第一人称俯看落差 | `projects/abyss/shots/fp01_edge_down.png` | 10_第一人称俯看落差_fp-pitch-22 |

---

## 3 生成接口（可以直接调，不必反向猜）

**A. 岩台几何（台面就是栈道的地面）**

```gdscript
func _geo_point(layer: Array, j: int, k: int) -> Vector3   # main.gd:557
func _geo_start(layer: Array) -> float                     # :546
func _geo_width(layer: Array, a: float, wall: float) -> float  # :551
func _ledge_h(a: float, r: float, y: float) -> float       # :537  台面高度扰动，振幅 ±5.4 m
func _geo_prepare() -> void                                # :567  掩码（活/死斜条）
func _geo_quad(st, a, b, c, d, u, v, du, dv, color, outward) -> void  # :604  UV 除以 21.6
func _add_ledge(index: int) -> void                        # :818  面组 G_TOP/G_SKIRT/G_BOTTOM/G_END/G_LIP
func _lq(g: int, a, b, c, d, u, v, du, dv, color, outward) -> void    # :800
```

约定：`j` 是角向斜条号（L0 共 90 条，活 68 条），`k` 是横向行号 **0 = 根部（贴井壁）／8 = 外缘（崖沿）**；L0 参数行 `GEO_LAYERS[0] = [210, 92, 8, 90, 18, 1]`（深度 210 m、伸出 92 m、起始角 8°、90 条、裙边 18 m、方向 +1），`GEO_STEP=π/90`（2°）、`GEO_ROWS=8`。

**B. 挂物件可用的锚点算式**（不用新接口，直接用上面的）

- 台面点：`_geo_point(GEO_LAYERS[0], j, k)`，`j` 可为小数（函数接受 float 语义，实参用 int 时会取整到条号）。
- 崖沿内侧走廊：`k=7` 一带；崖沿本身：`k=8`。
- 台面朝向：外法线取 `Vector3.UP` 修正（顶面是 `_lq` 里 `outward=Vector3.UP` 的 quad）。

**C. 行走层（本单不改它的行为，但必须让新物件与它不打架）**

```gdscript
L0WalkCollision = StaticBody3D（ConcavePolygonShape3D，1,088 面 / 3,264 顶点，backface_collision=true）  # :1346-1377
_pick_spawn()  → L0 j=16 k=8，print("SPAWN L0 …")            # :1379-1402
_build_player() → 胶囊 r0.35 / h1.8，EYE_H=1.65               # :1403-1429
_set_walk(on)   → F 键切换，print("MODE walk|fly")            # :1430-1448
_unhandled_input() → F                                        # :1449-1454
_snap_player_to_surface() → 贴地吸附，q.exclude=[_player.get_rid()]  # :1455-1478
walk_player.gd: setup 28 / set_active 32 / reset_to_spawn 90 / _physics_process 97（走 3.4 / 跑 6.4 / 重力 26 / 跳 5.2）
```

出生点按你第 5 条要改：`j=20 k=4` = `(146.19, -210.04, 216.73)`，`r=261.43`，`ang=56.00`，脚底 +0.10 m。**注意这不是我这个轮次要改的**——它是你的下一版代码里要落的改动之一，我方只按你的补丁改，改完立刻跑四项自检。

**D. 相机与尺度**

`EYE_H=1.65`、`near=0.15`、`far=6000`；8 个写死机位 + `--fp`（`--fp-yaw/--fp-pitch/--fp-back`）。**没有环相机参数**（上一轮盘点已确认），所以「绕样板区看一圈」只能靠既有机位，你若要定量对比请给具体机位坐标，我方加只读开关（写进补丁里，默认无副作用即可）。

---

## 4 样板区几何实测（2026-12-30 现场复算，供你排版）

口径与 `main.gd` 完全同源（`_radius_at`/`_geo_point`/`_ledge_survey`），复算脚本与原始输出见本机 `tasks\阿比斯洞穴3D\abyss-landmark-02-survey\out\scripts\verify_astra.py`、`out\logs\verify_astra.txt`。

```
AREA j=14..28（15 条） = 11610.69 m2   (Astra 11610.69, 差 +0.00)
AREA j=14..29（16 条） = 12472.36 m2   (Astra 11610.69, 差 +861.67)   ← 多算的 861.67 来自把 j=29 整条计入
ANG root j=14 36.00  j=29 66.00   (Astra 36..66)
ANG tip  j=14 52.00  j=29 82.00   (Astra 52..82)
SPAWN_CALC j=20 k=4 world=(146.19,-210.04,216.73) r=261.43 ang=56.00
DIFF dx=-0.00 dy=+0.00 dz=+0.00
ZONE_Y  y=-212.19..-206.43  span=5.76 m
ZONE_W  width=63.7..136.7 m
ZONE_ARC root=192.5 m tip=141.9 m
ZONE_SLOPE strip_max=1.57 deg
ZONE_LONG 相邻斜条根部dy: max=0.000 m  avg=0.000 m
ZONE_CROSS 单条strip根部->外缘落差: max=3.571 m avg=1.438 m
EDGE_DIST k=4 -> k=8 径向 = 65.76 m
```

**这几条数字对你排版栈道的直接含义（我方判断，你可以推翻但要说明）：**

1. **`k=0` 那一排根部点 y 恒等于 −210.00 m**（`_geo_point` 里 `v=0` 时 `y=-d`），所有台面起伏都落在外缘一侧。所以沿 `j` 方向（顺崖走）纵向是**完全平的**，栈道不会出现上下坡；沿 `r` 方向（从内走向崖沿）单条落差 1.4–3.6 m、全程 65.76 m —— **栈道应当顺崖铺（沿 j），不要顺着 r 直冲崖沿**，否则要做台阶或爬坡段。
2. 样板区根部弧长 192.5 m、外缘弧长 141.9 m、宽 63.7–136.7 m：**够放 100 m 级栈道 + 一个 12×12 m 以上观景平台**，不用挤。
3. 出生点 `k=4` 到外缘还有 65.76 m：这段空场正好当"从安全区走向崖边的过渡"，观景平台应压在 `k≈7–8` 的前缘带。

---

## 5 设计边界（Do / Don't）

**做：**

- 木质栈道（木板 + 支撑梁 + 绳索 + 护栏），观景平台（外挑或半外挑），一律人类尺度：建议栈道净宽 1.6–2.0 m、护栏高 1.1 m、立柱间距 2.5–3.0 m、板厚 4–6 cm、板宽 18–22 cm、绳径 4–6 cm。**这几个数你可以改，但要给理由**（读成人类尺度的依据，不是审美）。
- 只用一条路径产出几何：新增 `_build_boardwalk()` / `_build_platform()` 之类函数，挂在 `_ready` 里已有挂载顺序中（**地标先于光柱**，见 `main.gd:131` 注释；新物件若要进光柱遮挡采集，调用 `register_occluder(mi)`，否则不要调用）。
- 新物件可以只读开关保护（例如 `--boardwalk`），但**默认必须是开的**（landmark-02 的产物就是它），只在验收时可用开关关掉做零差对比。
- 碰撞：允许在 `L0WalkCollision` 之外新增独立 `StaticBody3D`（如 `L0BoardwalkCollision`），优先 `BoxShape3D` 逐段拼（便宜、稳），不要动 `L0WalkCollision` 那 1,088 面一个顶点。

**不做（硬线，违反即退回）：**

- 不改 `L0WalkCollision` 的 1,088 面（你第 2 条已定）。
- 不改岩台几何参数（`GEO_LAYERS`/`GEO_STEP`/`GEO_ROWS`/`_geo_width`/`_ledge_h`）——你第 7 条已定"暂不改"。
- 不改全局材质基线与冻结项：`detail_begin=400`、`detail_end=1600`、最低纹理对比 0.30、宽深比 3.95、雾、世界尺寸（`R_TOP=330`/`DEPTH_MAX=2600`/`SEG=220`/`RINGS=325`/`VOXEL=8`）、8 个既有机位参数。
- 不改 `walk_player.gd` 的运动参数（走 3.4 / 跑 6.4 / 重力 26 / 跳 5.2 / 复位 −30 m），只允许改出生点与朝向（你第 4、5 条）。
- 不新增 shader 除非说明代价；**不新增贴图**（要木纹请用程序色/条纹，或用现有 5 张岩石贴图之一做偏色，若要新增贴图必须在回执里单列尺寸/字节/生成方式，等我方批准）。
- 不引入外部模型/资产库文件，不引用原作《来自深渊》任何具体造型。

**性能预算（本机 RTX 3060 Ti 8GB / 1600×900）**：现有 175,494 三角、13 mesh、36–44 draw call、单帧中位 0.887 ms。新物件预算：**≤ 25,000 三角、draw call 增幅 ≤ 6、单帧 ≤ 4 ms**。木板建议用 MultiMesh 或合并成单个 `SurfaceTool` mesh，不要一块板一个 `MeshInstance3D`。

---

## 6 交付格式（缺项退回）

1. **一份补丁** `main-boardwalk-02.patch`（对 `main.gd`，context diff）**加**整份改后 `main.gd` 全文（我方两边都收，冲突时以全文为准）。
2. 若动 `walk_player.gd`：同规则给 patch + 全文。
3. **设计说明** `boardwalk-02-design.md`：① 栈道/平台的走向与选点理由（用 §4 的 j/k 坐标表述）；② 木板与支撑梁的尺寸依据；③ 光透过栈道的缝宽与阴影策略（本工程阴影全关，说明你有没有依赖阴影）；④ 三角面与 draw call 估算；⑤ 你新增的每个开关的名字、默认值、副作用。
4. **自检清单**（你那边能跑的）：至少给"编译通过 + 新函数被调用的打印行 + 估算面数"，我方会在实机上补全全部验收。

---

## 7 验收 10 条（我方实机执行，缺一条退回）

1. `--bench` 三角面 ≤ 200,494（现有 175,494 + 25,000）、draw call ≤ 50、1600×900 单帧 ≤ 4 ms（3 次取中位）。
2. `COLL L0 tri_faces=1088 verts=3264` 不变；新增碰撞体单列（形状数/面数/所属节点名）。
3. `SPAWN L0 j=20 k=4 world=(146.19,-210.04,216.73)` 逐位一致，脚底 +0.10 m 落地后 `dy=0.000`。
4. `--fp-test` 四项自检全过（stand dy=0.000 / walk_inland ≈6.77 m / walk_off_edge reset=true / fall_reset=yes）。
5. 六机位零差：`--deep` 与 geo-02 基线 `0/1,440,000`、最大通道差 0（新物件不入画时）；新物件入画的机位另行给"可见像素占比"。
6. 从出生点走到栈道、上平台、走到平台外缘、坠落复位，全程无穿模、无卡住、无抖动（附 4 张第一人称图：站立/行走中/平台边/坠落瞬间）。
7. 人类尺度判据：在同一张 `--fp` 图里能明确读出 1.1 m 护栏、5 cm 板厚、1.65 m 眼高的比例关系（我方会给三组对照图）。
8. 木板缝宽与梁间距在 1.65 m 眼高下不产生摩尔纹（我方用 `--fp-pitch=-45` 俯拍木板面检查）。
9. 木纹/绳索颜色落在既有色板内（`C_OCHRE`/`C_WARM`/`C_STONE` 可偏色，禁止另起一套高饱和色）；最低纹理对比 ≥ 0.30。
10. 交付文件齐全（§6 五项），补丁可直接 `git apply`，全文可直接替换后编译通过。

---

## 8 我方验收命令（你可以在设计时按这个反推）

```
& 'E:\Tools\engines\godot\Godot_v4.8-stable_win64_console.exe' --path E:\AGI\games\abyss-walk\world -- --voxel --bench
& 'E:\Tools\engines\godot\Godot_v4.8-stable_win64_console.exe' --path E:\AGI\games\abyss-walk\world -- --voxel --fp-test
& 'E:\Tools\engines\godot\Godot_v4.8-stable_win64_console.exe' --path E:\AGI\games\abyss-walk\world -- --voxel --ledge-survey
cd E:\AGI\games\abyss-walk\docs\geo; .\shot.ps1 -Prefix bw02_fp -Extra @('--fp','--fp-pitch=-20')
```

---

## 9 请先答这三问（含糊就退回重问，不覆盖任何文件）

1. **栈道走向与平台位置**：栈道是沿崖铺满样板区全弧（141.9–192.5 m）还是只做中段（哪几条 j）？观景平台是外挑到 `k=8` 之外（悬挑，需要支撑梁下探到 18 m 裙边以下的井壁）还是压在 `k≈7` 的前缘带上不外挑？
2. **木板怎么来**：程序色 + 条纹（零新资产，我方首选）／用现有 5 张贴图之一偏色／新生成一张木纹贴图（要你给尺寸、字节、母题）。绳索、金属箍、支撑梁各自走哪条。
3. **碰撞与坠落的关系**：平台外挑段要不要碰撞（走上去会掉，还是做成"护栏挡住"）？护栏是否参与碰撞（挡住人不许越过）？这两条直接决定"观景平台到底能不能走到边上看深渊"——我方倾向：平台有碰撞、护栏也参与碰撞、只在护栏缺口处允许坠落。

---

## 10 一条提醒

上一轮 `abyss-landmark-01-feedback` 里我方问过"样板区角向区间/碰撞路线/三角预算"，你这轮已全部给出，本单不再重复。现在唯一还悬着的旧账是 AO 两条径向指标（你这轮第 6 条已给明文定义，我方已落档，若复算与 `C=0.13706 / B4=0.34822 / 2.5406` 不符会单独开单回来核）。
