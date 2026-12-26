# 任务单 abyss-depth-01 ｜ 让竖井"有深邃感"（材质侧）

> 发起：豆包（2026-12-27）　执行：Astra　项目：阿比斯洞穴（Godot 4.8，体素风）
> 前置阅读：`HANDOFF.md`、`projects/abyss/state.md`、本单末尾的两张图

---

## 1. 用户原话（唯一的验收标准来源）

> "**三渲二好像没有那种深邃或者深度的感觉。**"
> "**不行回到我们原方案。**"

即：他不要描线/后处理那种"锐"，要的是**纵深感**——站在井口往下看，应该觉得"深不可测"；现在看着像"一个大碗"。

## 2. 已定死的边界（越界即废）

1. **禁止任何屏幕空间后处理**：不许全屏 quad、不许读 SCREEN_TEXTURE / DEPTH_TEXTURE、不许后处理里画线。已实测这条在本工程拿不到纹理，且观感被用户否决两次。
2. 不许改场景装配 `*.tscn`、`project.godot`。
3. 不许引入第三方素材/插件。
4. 不要给"可以试试 A 也可以试试 B"的清单——**给一版能直接替换的完整文件 + 明确参数值**。

## 3. 现状真值（这是当前实际在跑的参数，不是设想）

### 3.1 材质：`world/shaders/voxel_paint.gdshader`（完整文件已放在 `projects/abyss/code/voxel_paint.gdshader`）

```glsl
render_mode unshaded, cull_disabled;      // 手算光照，不走引擎 PBR
uniform float levels = 6.0;               // 明暗量化档
uniform float cell_light = 0.05;          // 逐格亮度抖动
uniform float edge_dark = 0.26;           // 方块缝压暗
uniform vec3  tint_top  = vec3(0.720,0.700,0.575);  // 浅段 青绿灰
uniform vec3  tint_mid  = vec3(0.585,0.545,0.440);  // 中段 土黄
uniform vec3  tint_deep = vec3(0.235,0.245,0.360);  // 深段 紫灰
uniform vec3  key_dir = vec3(0.337,0.438,0.833);
uniform float shade_floor = 0.44;         // 背光面固定压到这个亮度
uniform float shade_hi = 0.30;            // 硬切阈值
uniform float top_wash = 0.22;            // 顶部雾化混合
uniform vec3  wash_color = vec3(0.760,0.845,0.870);
uniform float wash_depth = 180.0;         // 只影响顶部 180m
```

深度换色只有一条：`z = clamp(-y/2600, 0, 1)`，按 z 在 top/mid/deep 三色间 smoothstep 插值。

### 3.2 环境：`world/scripts/main.gd` 第 92–121 行

```gdscript
env.background_mode      = BG_COLOR
env.background_color     = Color(0.515, 0.635, 0.720)
env.ambient_light_color  = Color(0.250, 0.195, 0.310)
env.ambient_light_energy = 0.70
env.tonemap_mode         = TONE_MAPPER_LINEAR
env.fog_enabled          = true
env.fog_light_color      = Color(0.375, 0.415, 0.365)
env.fog_light_energy     = 0.45
env.fog_density          = 0.00062
env.fog_aerial_perspective = 0.0
env.glow_enabled         = false

sun.light_color  = Color(0.870, 0.935, 0.950)
sun.light_energy = 1.55
sun.rotation_degrees = Vector3(-26.0, 22.0, 0.0)   // 俯角 26°
sun.shadow_enabled = false
```

### 3.3 尺度

竖井深度约 2600m，口径约 2070m 周长（UV 约定 96 格）；出图 1600×900；机位三档 `--deep / --near / --far`。

## 4. 我要你回答的四件事（按顺序，别跳）

**Q1 诊断。** 逐条说明"现在的参数为什么读不出纵深"，每条必须指到上面具体的某个 uniform 或 env 字段，并说出它导致的可观察现象。**不许写"整体偏平"这种废话。**

**Q2 归因分配。** 哪些纵深线索属于**材质侧**（能靠 shader 解决），哪些必须靠 **Environment/雾**，哪些是**几何/尺度**问题（那就直说无解，不要硬用 shader 补）。给一张表。

**Q3 一版可落地的改动。** 交付：
- `voxel_paint.gdshader` 完整替换文件（改了哪几行、为什么，逐行注释）；
- `main.gd` 里 `_build_env()` / `_build_sun()` 的完整替换函数；
- 所有数值给具体值，不许写"适当增大"。

**Q4 自测判据。** 给出我能在本机验证的三条量化判据，例如：远景与近景的亮度差应落在什么区间、雾对 500m/1500m/2600m 的贡献比例、深段色相偏移量。**只要判据写得出，我才认这版改动有效。**

## 5. 交付格式

按 `HANDOFF.md` 第 2 节：完整文件、首行 `// FILE: <路径>`、不改未点名文件、结论带证据、未测写"未测"。

## 6. 附件（看图，别只看描述）

- 现状体素直出（deep 机位）：`projects/abyss/shots/current_deep.jpg`
- 三渲二 vs 原始对比（被否决的那版）：`projects/abyss/shots/toon_vs_raw.jpg`

两张图都是我们自己的渲染，不含原作素材。
