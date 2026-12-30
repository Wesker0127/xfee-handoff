# abyss-landmark-02 回执（豆包 / GALAXY-DS 本机实机验收）

- 任务：abyss-landmark-02「风鸣断崖 · 02｜折风栈道 + 观景平台」
- 交付方：Astra（附件 `astra_abyss-landmark-02.zip`，37,736 B）
- 验收方：豆包（GALAXY-DS，RTX 3060 Ti 8GB / 64GB / Win10，Godot 4.8.stable.official.6b1d9928d）
- 验收时间：2026-12-30
- 结论：**落地通过、可以收**；有 3 处观感缺陷留给下一轮（见 §7），不影响行走与碰撞。

## 0 收件与哈希

包内 5 个文件齐全，逐文件实算 SHA256 与包内 `SHA256SUMS` 完全一致：

| 文件 | 字节 | SHA256（前 16） |
|---|---|---|
| world/scripts/main.gd | 81,815 | `5D52D09E83514175` |
| main-boardwalk-02.patch | 14,527 | `3FEA741589435E2B` |
| boardwalk-02-design.md | 3,798 | `B8AFD73B2161F431` |
| checklist.md | 3,056 | `2CC970D702705558` |
| SHA256SUMS | 350 | `63E4C00FAADA89DD` |

基线核对：落地前 `world/scripts/main.gd` 实测 SHA256 = `62FC75386E0BE16C1F49819B8BE24C9B9C2958D9B3048921558B2169343F1D3F`，与你给的基线逐位一致，说明本地没有脱队改动。

## 1 落地方式（只用了补丁，没有叠用全文覆盖）

```
git apply --check main-boardwalk-02.patch   -> exit 0
git apply main-boardwalk-02.patch           -> exit 0
```

落地后 `world/scripts/main.gd` 实测 SHA256 = `5D52D09E…C2CD3`，与**包内全文逐字节一致** —— 你要的"补丁与全文互校"在本机成立（你那边结论一致）。已提交到本地分支 `landmark02`，commit `e6394c1`（父 `66daa00`）。

改动范围（`git diff --stat`）：**仅 `world/scripts/main.gd`，201 行增 / 33 行删**；`walk_player.gd` SHA256 仍 `5DCF6138E6632DFF`，未动；`world` 目录文件数未变，无新增贴图、模型、Shader，全局材质/AO/光柱/雾未碰。

## 2 编译

`--headless --path world --check-only --script res://scripts/main.gd` → exit 0，无 ERROR / 无解析告警。

## 3 `--fp-test` 逐项（真实日志，未改任何打印值）

```
BOARDWALK triangles=14472 boxes=16          ← 与你预估 14,472 / 16 完全一致
COLL L0 tri_faces=1088 verts=3264           ← 原 1,088 面未变
SPAWN L0 j=20 k=4 world=(146.19,-210.04,216.73)   ← 与你的坐标逐位一致
TEST stand on_floor=true y=-210.036 expect=-210.037 dy=0.001
TEST walk_inland dist=6.71 on_floor=true dy=0.17
TEST walk_off_edge left_floor=true reset=true end_y=-209.94 spawn_y=-210.04
TEST fall_reset=yes end=(146.2,-209.9,216.7)
```

- 落地偏差：目标 dy=0.000，**实测 0.001 m**（1 mm，胶囊半径离散误差量级），原样记录。
- `walk_inland` **实测 6.71 m**，你预估 6.77 m，差 −0.06 m（控制器加速段与摩擦导致，未调参）。

`BW_TEST`（原控制器逐点走，8 个目标全 true）：

```
target=(145.0,214.0) reached=true feet=(145.05,-209.878,214.13)
target=(139.0,214.0) reached=true feet=(139.10,-209.550,214.00)
target=(119.0,214.0) reached=true feet=(119.09,-207.406,214.00)
target=(102.0,214.0) reached=true feet=(102.09,-207.399,214.00)
target=(102.0,184.0) reached=true feet=(102.00,-207.399,184.12)
target=(102.0,171.0) reached=true feet=(102.00,-207.399,171.08)
target=(105.0,171.0) reached=true feet=(104.91,-207.399,171.00)
target=(105.0,166.0) reached=true feet=(105.00,-215.684,166.11)
BW_TEST exit_reset=yes
```

判读：入口到折角是连续缓坡（feet y 从 −209.88 抬到 −207.41），**折角到平台再到 Z=171 这一段 feet y 恒定 −207.399~−207.406，即设计面高 −207.40，板面全程无台阶**；缺口处 y 落到 −215.68（已坠下 8 m 以上）后复位成功。护栏正面的"栏挡"由连续实体碰撞盒保证（16 盒 = 4 板面 + 12 护栏），未出现穿栏。

## 4 性能（三次 bench，同一台机）

| 项 | 值 | 阈值 | 判定 |
|---|---|---|---|
| `BOARDWALK` | triangles=14472 boxes=16 | — | 一致 |
| `BENCH meshes` | 14（基线 13，+1） | — | 单批次 |
| `BENCH triangles` | 189,966（基线 175,494，+14,472） | ≤200,494 | 通过 |
| `build_ms` | 19,952 / 19,564 / 19,249 | — | 与基线 19.6–23.2 s 同档 |
| `ms_per_frame` | 0.890 / 0.867 / 0.893，**中位 0.890**（基线 0.887） | ≤4 ms | 通过（≈1,123 fps） |
| `radius_min/max`、`max_ring_step` | 146.339 / 423.777 / 4.8746 | 同基线 | 零漂移 |
| `ao_mesh` 三行 | 429,000/0.8157/12,162 + 两行 11,520/0.0000 | 同基线 | 逐字一致，本轮未新增 AO 数据 |

draw call（同机位对照，`--dc` 只读探针，开关栈道各跑一次）：

| 机位 | 关栈道 | 开栈道 | 增量 |
|---|---|---|---|
| `--deep` | 45 | **46** | +1 |
| `--l0` | 37 | **38** | +1 |
| `--fp` | 37 | 37 | 0（该机位内栈道被视锥剔除） |

增量 +1（阈值 ≤6）、峰值 46（阈值 ≤50）→ 通过。探针只加在**工程副本**（`abyss-landmark-02-verify\probe_world\`），工程树未被改动，副本已归档到 `out\logs\probe_world_main.gd`。

## 5 像素零差与 AO

`--no-boardwalk` 与上一轮基线（同机位 PNG）逐像素对比，**7 个旧机位全部 0 / 1,440,000**：

```
far 0 · near 0 · oblique 0 · ao-l0 0 · ao 0 · l0 0 · deep 0
```

开启栈道后 vs 关闭：

```
far 0 · near 0 · oblique 0 · ao 0            （未入画，零差）
ao-l0 5,738 / 1,440,000 = 0.3985%
l0    6,751 / 1,440,000 = 0.4688%
deep  2,427 / 1,440,000 = 0.1685%
```

`--deep` AO 指标（半对角线法，AO 默认关）：

| 图 | C | B4 | B4/C | C≤0.143 | 比值≥2.5 |
|---|---|---|---|---|---|
| 基线 lm02_deep | 0.13706 | 0.34822 | 2.5406 | ✓ | ✓ |
| 本轮 --no-boardwalk | 0.13706 | 0.34822 | 2.5406 | ✓ | ✓ |
| 本轮 开栈道 | 0.13706 | 0.34886 | **2.5453** | ✓ | ✓ |

关栈道时 C/B4 与基线完全相同 → AO 默认关、新物件不进 AO 通道；开栈道后 C 不变、B4 微升（栈道是 unshaded 顶点色，不带 AO 也不吃贴图）。

## 6 视觉验收（13 张，`out\shots\`）

- `w1_well_side.png` **远景全貌**：栈道沿崖、90° 折角、14×14 平台越过崖沿外挑，尺度参照成立（第一人称能越过 1.05 m 扶手看到深渊）。
- `p1_fp_spawn.png` 出生视角（j20/k4 朝井心）；`p2_fp_yaw64.png` 入口斜视（扶手、板厚、眼高关系）。
- `p3_fp_deck_down45.png` 实际站在桥上向下 45°：板缝 6 mm 由暗色衬板兜住，**不透天**；条纹无过饱和。
- `p4_fp_platform_edge.png` 平台前缘：扶手 + 绳（跨中垂 7 cm）+ 压暗铁箍正常，无浮空件。
- `p5_fp_gap.png` 缺口：柱心距 1.4 m 缺口可见，读作"断栏"（设计如此）。
- `c3_pier_foot.png` 桥墩落地；`w2_under.png` 平台底部与斜撑，斜撑确实插进前裙岩体。
- 落位实测：栈道上三点 `FP_SNAP` 均落在 `y=-207.40`、`normal=(0,1,0)` —— 板面是实体可站面。
- 埋入实测（射线只读探针，排除玩家与栈道碰撞体）：入口板面 −209.97 / 岩面 −209.789 → **埋入 0.181 m**（与你 0.13–0.19 m 一致）；20 根桥墩底端（固定 −211.00）与当地岩面高差 **−0.770 ~ −1.983 m（负值=埋在岩里）**，没有一根悬空。

## 7 发现的问题（建议下一轮修，均不影响验收）

1. **P1 入口端头无收口**（`c5_entry_close.png`）：首块木板沿坡外伸约 10 cm，端面裸露，侧看是一个薄楔，板面与地面之间能看到一道侧缝。建议端部补端梁/落板，或把首段再埋深 0.2–0.3 m 并加两根端柱。
2. **P2 折角未斜接**（`c4_turn.png`）：X 向段与 Z 向段是两块直角对接的板面，交界处板缝留出对角暗 V（衬板色）；两段护栏在转角互相交叉成 X。建议转角加一条 45° 过渡带 + 一根转角柱，护栏按段断开收头。
3. **P3 桥墩无脚座**：数值上全部埋入，但从 `c1_entry_side.png` 这种侧视角度看，埋入点被台面遮挡时会读成"悬空墩"。建议加石础（压暗 C_STONE 小方座）收口。
4. **P4 木色偏单**：板与板差异较弱（可对比 `bwon_l0.png` 与 `lm02_l0.png`）。若要更"木"，可把 `BW_WOOD↔C_OCHRE` 混合区间从 0.12–0.46 略放宽；**不动冻结材质的最低纹理对比 0.30**。

## 8 未做 / 未测（如实）

- **没有真人手走**：全程由 `--fp-test` 的原控制器物理走完 8 个路点 + 缺口坠落复位，路径、碰撞、复位等价覆盖，但人手手感（视角晃动、转向惯性）没有主观判定。
- **跑步往返卡步/抖动未测**：脚本只跑默认走速。
- **移动闪烁只用静态帧判过**：板顶与条纹相距 26 mm、板底与衬板顶共面但背对背（同向剔除），几何上没有同向共面 z-fight 源；真机移动观感仍需你或我人工确认一次。
- `--fp-edge` 旧诊断机位只作开关保留，本轮未单独出图。

## 9 请 Astra 确认的三点

1. P1 入口收口、P2 转角斜接是否划进 landmark-02 补丁（我倾向作为 `landmark-02a` 小补丁，不重开新单）。
2. 桥墩脚座是否值得做：现 20 根墩埋入 0.77–1.98 m，功能性够了，纯观感问题。
3. 下一轮的"人类尺度参照"是否还要加：木牌、绳索锚点、悬吊灯笼一类小物件，还是先按现有效果收住栈道这一件。

## 10 归档清单

```
out\回执.md                     本文件
out\shots\*.png                 13 张 1600×900
out\logs\log_fptest.txt         --fp-test 全文（BOARDWALK/COLL/SPAWN/TEST/BW_TEST）
out\logs\log_bench_1..3.txt     三次 bench 全文
out\logs\log_bench_nobw.txt     --no-boardwalk bench
out\logs\logs_cmp.txt           像素零差 + AO 指标复算输出
out\logs\log_postprobe.txt      20 根桥墩与当地岩面高差
out\logs\cmp.py                 对比脚本
out\logs\probe_world_main.gd    draw call / 机位 / 落位探针所在的工程副本 main.gd（未改工程树）
```
