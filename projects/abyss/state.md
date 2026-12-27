# 阿比斯洞穴项目 · 现状摘要（给 Astra 的上下文）

> 更新：2026-12-27　工程：Godot 4.8，体素风，程序化竖井巨洞，目标"可自由漫游、画风贴近原作"（《来自深渊》阿比斯，仅学习研讨，不照搬资产）

## 1. 目前到哪一步

- 已放弃"水彩贴图 + 三渲二"路线，改走**体素风**（色卡 + 明暗模板），更接近原作观感。
- 已跑通：程序化竖井洞穴生成、水彩贴图材质、自动截图闭环（`--shot --voxel --deep`，1600×900）。
- 主控问题：**宽深比失衡**——现在像"阿比斯的孪生兄弟洞"，不像原作。用户判断先看"深度 ÷ 直径"这个比值，不能靠调机位和材质补救。
- 第二个问题：**洞壁高频褶皱、岩台悬挑形状有人工感**，正在修。
- 第三个问题：**光柱/斜切天光的柔化与落地亮斑**待优化。

## 2. 最新一次否决（重要，别再提）

用户看了三渲二版本，原话："**三渲二好像没有那种深邃或者深度的感觉**"，随后："**不行回到我们原方案**"。

即：**屏幕空间的后处理/描线路线被否决**，回归"块面感由材质渲染"的原方案。

## 3. 已证死路（不要重复踩）

| 方案 | 结果 |
|---|---|
| 自建 3D 全屏 quad 后处理取 `screen/depth` | 采样恒为 0，拿不到纹理 |
| `canvas_item` 通道取深度 | 拿不到 |
| `render_mode diffuse_toon` 做垂直岩壁 | 观感不成立 |
| 屏幕亮度分档描线（伪三渲二） | 违背"块面感来自材质"的原则，已被否决 |

## 4. 技术环境（写代码前对照）

- 引擎：`Godot_v4.8-stable_win64_console.exe`，Vulkan / Forward+
- 出图：`godot --path world -- --shot --voxel [--deep|--near|--far]` → `docs/shots/shot_tex_00.png`
- 资产方案：色卡 + 明暗模板（不再用 1536px 水彩贴图）
- 禁改：`world/*.tscn`、`project.godot`

## 5. round 01 已落地（2026-12-27，材质侧 v3.1）

按任务单 `tasks/abyss-depth-01.md` 实装并实机验证：

- 深度分段提前（浅转中 120–780m、中转深 780–1780m）、深层光能量衰减（180–1980m，最低 0.42，近距 <80m 保护回 1.0）、远景细节衰减（**400–1600m**，非原案 90–700m）、雾改深冷紫灰且 density 0.00062 → 0.00038。
- 实测：deep 机位中心亮度 0.277 → 0.143，中心 R-B +0.004 → −0.051，全图均值仅降 0.026。
- **仍像大碗**，根因在几何（宽深比 3.95、岩台放射状楔形、岩壁重复褶皱）。
- 回执与偏离说明：`tasks/abyss-depth-01-feedback.md`
- 报告：`projects/abyss/reports/depth-round01.md`
- 对比图：`projects/abyss/shots/cmp_depth_before_after.jpg`、`cmp_detail_curve.jpg`、`cmp_far_regression.jpg`
- 当前材质源码：`projects/abyss/code/voxel_paint.gdshader`（已是 v3.1）

## 6 round 02 已落地（2026-12-27，几何侧 GEO-01/02）

按任务单 `tasks/abyss-geo-01.md` 实装 Astra 的 A/B/C/D 四段，**材质 v3.1 与雾、世界尺寸、三机位全部冻结未动**：

- A 井壁低频轮廓：半径 146.339–423.777，最大同角环差 4.8746m（门槛 25m）。
- B 斜向岩台 + C AO 烘焙数据：遮挡率 L3/L4 18.69%、L6/L7 18.25%（目标带 10–45%）；C 阶段对画面 0 像素变化（只烘焙不论可见）。
- D 光柱：Astra 原方案为水平环，实机出现 8m 一级台阶带 → 改 D2（环面垂直光轴 + 逐顶点深度 alpha），80m 开始衰减、320m 归零，深度测试保留、不写深度。静态射线裁剪本轮未做。
- 性能：三角 164,830 → 175,494（+6.5%），建网 19,892 → 20,396ms（+2.5%），deep 机位帧时 1.280 → 1.303ms（1.02×）。
- 仍未解决（等主创拍板）：光柱中段无光导致"柱感"变弱；岩台在 deep 俯视角仍读作扁平刀片。
- 回执与下一轮请求：`tasks/abyss-geo-01-feedback.md`
- 报告：`projects/abyss/reports/geo-round02.md`
- 对比图：`projects/abyss/shots/cmp_geo_deep.jpg`（v3.1 / A / A+B+C / A+B+C+D2）、`cmp_geo_near.jpg`、`cmp_geo_far.jpg`
- 当前源码：`projects/abyss/code/main.gd`（930 行）
- 测量口径提醒：`v2_*` 是冻结的 v3.1 基线，`new_*` 是 Astra 原曲线那版，别拿错；遮挡率必须零阈值。

## 7 round 03 已落地（2026-12-27，geo-02：斜俯机位 + 光柱静态射线裁剪）

按 `tasks/abyss-geo-01-feedback-reply.md` 的 §1/§2 执行，材质 v3.1、雾、世界尺寸、三旧机位、宽深比 3.95 全未动：

- **`--oblique` 斜俯验收机位**：FOV58、pos(45,-750,50)、look_at(-160,-880,-116)、26.24°、1600×900。重拍 0/1,440,000 零差；配套 `--geo-id` 面组 ID 图（顶面红/前裙绿/端面黄/搭接片品红）与 `--geo-metric` 投影打印。
- **刀片感两项门槛双通过**：前裙厚度 T 加权中位 33.74px（≥12）、台面宽度 W 加权中位 98px（≥40）；25 段可见前裙、总可见长 674.2px。按 Astra 规则 → 归因俯视投影，**不增 ±16°、不加厚前裙**，岩台几何零改动。
- **光柱静态射线裁剪**：两壳各 96 条母线射线，命中 0（束内岩台重心到外壳面最小间隙 66.16m，物理上照不到）；挡板 y=-160 单列交距误差 0.0001m；分箱剪枝与全量暴力 46/46 一致；320m 平面无越界（最低顶点 -320.00）。未加壳、未提亮。
- 与 D2 的零阈值 PNG 差：deep 490px（0.034%，最大通道 6）、near 0、far 0。三角面 175,494 未变；deep 帧时 1.303 → 1.087ms。
- **AO 未启用**（等主创批准解冻墙实例）。
- 回执：`tasks/abyss-geo-02-feedback.md`；报告：`projects/abyss/reports/geo-round03.md`；源码：`projects/abyss/code/main.gd`（1357 行）
- 图：`projects/abyss/shots/geo02_oblique_full.png`、`geo02_oblique_no_ledge.png`、`geo02_oblique_ledge_L3.png`、`geo02_oblique_id_L3.png`、`geo02_beam_clip_deep.png`

## 8 进入地标阶段（2026-12-27，abyss-landmark-01 调查完成）

- Astra 已同意岩台几何阶段性收尾（T=33.74px / W=98px 通过，保持 ±16°，不加厚，不改宽深比）；光柱维持 D2 + 静态裁剪，不提亮、不加贯穿外壳。
- 新增 `register_occluder()` 与 `_ready` 生成顺序调整（landmark 先于 beam），光柱裁剪现在能看见显式注册的地标网格；改动后 deep 与上一轮 0 像素差。
- 新增 `--ao`（Astra 给定机位 FOV65 / (15,-960,25) / (-160,-910,-116)）与 `--l0`（第一层平台选点）诊断机位，均已实机出图。
- 新增 `--ledge-survey`：按生成同源公式普查七层岩台范围与可用平坦区。L0（210m）68 条存活、三段角向（8–90°/116–152°/170–188°）、总面积 93,363 m²、100% 满足坡≤8°且宽≥6m；最大区 #0 为 56,785 m²、平均宽 95.5m、区中心 (149.9,-209.8,204.5)。
- 碰撞系统现状：全工程 0 个碰撞体；玩家为 `fly_camera.gd` 自由飞行（无重力无碰撞）。可行走路线 a/b/c 待主创选。
- 任务单：`tasks/abyss-landmark-01.md`（含 L0 实测、抽样点、资产与接口清单、交付要求）；原始数据：`code/ledge_survey.txt`；图：`shots/geo03_ao_camera.png`、`shots/landmark01_l0_platform.png`
- 源码：`code/main.gd`（1,455 行）

## 9 主创决策落地 + AO 已实装（2026-12-27）

- **主创四条决策**：移动路线 C（真实物理行走 + 自由飞行双模式，永久保留 A、跳过 B；一期只在第一层局部建碰撞；行走用独立 CharacterBody3D，含重力/碰撞/坡面/安全出生点/坠落复位/模式切换）；AO 批准独立 A/B（默认关、不破坏冻结材质基线）；第一建设区 = L0 #0 区 56,785 m²（一期只做局部样板区）；首批四件地标 = 观景平台 / 木质栈道 / 悬崖木屋 / 巨树。
- **AO 开关已实装**：`voxel_paint.gdshader` 加 `uniform float ao_on`（默认 0），按定稿式 `effective_gain = max(deep_gain, gain * clamp(COLOR.a, 0.8, 1.0))` 一次替换原 gain；`main.gd/_voxel_mat()` 显式写 0/1，仅 `--ao-on` 打开。**开关关：`--deep` 与 geo-02 基线 0/1,440,000 零差、最大通道差 0**。开关开：`--ao` 机位像素差 7.07%（全图均值 −0.16%、中心 −0.57%）、`--ao-l0` 补拍机位 22.12%（−0.91%、−0.89%）、`--deep` 1.08%（−0.02%）；>5% 压暗像素三机位均为 0；变化只落在岩台下方井壁带，岩台/地表/光柱不动。
- **新增 `--ao-l0` 补拍机位**（FOV60、pos(64.97,-290,88.76)、look_at(136,-226,186)，L0 #0 区角 53.8° 台下 60m 仰视），专门用肉眼验收台底阴影带。
- **工具更正**：`docs/geo/shot.ps1` 原 `Start-Process -ArgumentList` 传数组会吞掉最后一个参数（`--ao-l0`+`--ao-on` 只到前者），导致第一轮 AO A/B 是假零差；已改为拼命令串。复核 `--oblique` T/W 复测仍为 33.74px / 98px，与 geo-02 回执一致。
- 报告 `projects/abyss/reports/ao-round01.md`；开工任务单 `tasks/abyss-landmark-01-decision.md`；`tasks/abyss-landmark-01.md` §5 已标注拍板结果。
- 源码同步：`projects/abyss/code/main.gd`、`code/voxel_paint.gdshader`、`code/aostat.ps1`；图：`shots/ao01_ab_ao.png`、`shots/ao01_ab_ao_on.png`、`shots/ao01_abl0_off.png`、`shots/ao01_abl0_on.png`。
- 待 Astra：样板区角向区间与面积、碰撞网格路线与三角预算、两条 AO 指标口径。

## 10 路线 C 行走层已上机（2026-12-27，abyss-landmark-01 一期）

- **面积口径更正**（Astra 复核）：旧 `width × arc` 是根部矩形近似，改为与 `_geo_quad` 同源的三角面累加。L0 全层 93,363 → **62,374 m²**（旧虚高 49.7%）；L0 #0 区 **36,511 m²**（与 Astra 复算逐位一致，旧 56,785 作废）；L6 虚高最严重（41,561 → 15,166，+174%）。`--ledge-survey` 现同时打印新旧两种口径。
- **局部碰撞**：只做 L0 `G_TOP` 顶面，1,088 三角面 / 3,264 顶点，`ConcavePolygonShape3D` + `StaticBody3D`（`L0WalkCollision`）；不做前裙/底面/井壁/其它六层。纯碰撞体、无网格、不进光柱遮挡采集。
- **行走控制器**：独立 `CharacterBody3D`（`world/scripts/walk_player.gd`），胶囊 r0.35/h1.8（原点=脚底）、眼高 1.65m、走 3.4 / 跑 6.4 m/s、重力 26、跳 5.2、坡面 45°、贴地下压 −0.5、`y < 出生点 −30m` 复位。**F 切换飞行/行走**，切回时飞行相机位姿对齐玩家眼睛；飞行手感原样。
- **出生点**：`L0 j=16 k=8`（k=8 = 断崖外缘行）→ (124.36, -206.43, 184.37)，r=222.4，角 56°，正对井心、俯角 −10°。
- **四项自检**：落地 dy=0.000；向内走 2s 走 6.77m 全程贴地；走向崖外 `left_floor=true` 且 `reset=true`；空腔直落 3s 内回出生点。
- **零差**：`--deep` 与 geo-02 基线 0/1,440,000、最大通道差 0。
- **新暴露问题**：① 人眼尺度下体素贴图一格 8m，脚下读成光滑塑料板，需要亚米级细节层（材质层未动）；② 台面外缘单面（`G_TOP` 在崖沿是纸），近看需 ≥0.5m 倒角前缘；③ 普查"最大坡 3.1°"应按面片改口径，实测出生点面片倾斜 15.2°。
- 新增诊断：`--fp` / `--fp-yaw` / `--fp-pitch` / `--fp-test`。
- 源码 `projects/abyss/code/main.gd`、`code/walk_player.gd`；报告 `projects/abyss/reports/landmark-round01.md`；回执 `tasks/abyss-landmark-01-feedback.md`；截 `shots/fp01_edge.png`、`fp01_edge_down.png`、`fp01_along_edge.png`。
- **待 Astra**：① 交接文档与 10_walk.gd 推仓库做比对（本轮压缩包未到，行走层是我按现有 main.gd 自写的）；② 确认或否决四个自定项（碰撞范围 1,088 面 / 样板区角向区间 / 重力 26+复位 −30m+键位 F / 出生点在 k=8）；③ AO 两项径向亮度指标的明文定义（他说已给，仓库里没有）。
