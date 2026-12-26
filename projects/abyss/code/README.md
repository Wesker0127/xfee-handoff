# 阿比斯工程 · 源码地图（给 Astra）

逐字复制自我本机正在运行、且已出图的版本。除 `main.gd` 顶部的两个截图输出绝对路径外，无任何改动。

## 文件

| 文件 | 行数/大小 | 说明 |
|---|---|---|
| `main.gd` | 760 行 | 全部生成逻辑。几何改造只允许动第 2、3 节列出的函数 |
| `voxel_paint.gdshader` | — | 材质 v3.1，**已冻结，只读** |
| `light_beam.gdshader` | 2.7KB | **当前未被使用**。`_build_beam()` 用的是 `StandardMaterial3D`，不是这个 shader。留作参考/备选 |

## main.gd 函数地图（行号为当前版本）

| 行 | 函数 | 作用 |
|---|---|---|
| 4–12 | 常量 `SEG/RINGS/DEPTH_MAX/R_TOP/VOXEL` | 圆周 220 段、325 环（环距 8m）、井深 2600m、口径 330m |
| 42–47 | `FIS_C/FIS_W/FIS_D`、`BUT_C/BUT_W/BUT_H` | 5 条纵向裂隙 + 3 根岩柱的角度/宽度/深度 |
| 50–66 | `_ready()` | 构建顺序：env → sun → surface → wall → bottom → ledges → beam → landmark → camera → shot |
| 94–121 | `_build_env()` / `_build_sun()` | 环境与平行光（本轮禁改） |
| 125–141 | `_ang_falloff()` | 角度方向衰减核（smoothstep 型） |
| 144–174 | `_radius_at()` | **岩壁半径主函数**：base + lobe + mid + strata + wob + vert |
| 176–185 | `_pos()` / `_normal_at()` | 采样世界坐标 / 法线（法线由半径函数差分得来） |
| 188–194 | `_vertex_color()` | 按深度与朝上程度混合绿/赭/石/紫/冷五色 |
| 197–230 | `_toon_mat()` / `_rock_mat()` | 材质分派（voxel 走 `_voxel_mat`） |
| 233–257 | `_voxel_mat()` | 体素材质参数写入点（材质冻结，禁改） |
| 269–300 | `_build_surface()` | 井口外地表（半径 330→3230m） |
| 303–326 | `_push()` / `_finish()` | 顶点写入 / 建 MeshInstance |
| 331–369 | `_build_wall()` | 井壁网格：RINGS×SEG×2 三角面 ≈ 143k |
| 372–389 | `_build_bottom()` | 井底圆盘 |
| 392–399 | `_build_ledges()` | 7 层岩台参数表 |
| 402–407 | `_hash01()` / `_ledge_h()` | 断口哈希 / 顶面起伏 |
| 410–419 | `_ledge_pt()` / `_ledge_n()` | 岩台取点 / 顶面法线（只跟径向斜率） |
| 422–520 | `_add_ledge()` | 单层岩台：顶面 3 段、外缘裙边、内缘厚边、跨裂隙断口 |
| 528–567 | `_add_beam_layer()` / `_build_beam()` | 光柱：4 层同心锥，叠加混合，**无沿轴衰减** |
| 570–620 | `_build_landmark()` | 井中石柱 + 暖光 |
| 585–634 | `_build_camera()` | 机位：默认 / `--deep` / `--near` / `--far` |
| 668–710 | `_record_frames()` / `_take_shot()` | 出图与录帧（改几何不需要动） |

## 出图命令

```text
godot --path world -- --shot --voxel --deep    → docs/shots/shot_tex_00.png (1600×900)
godot --path world -- --shot --voxel --near
godot --path world -- --shot --voxel --far
```

## 三个历史坑（改几何前必读）

1. 环间半径跳变 >25m → 相邻环拉出巨大斜面，穿插岩台后近景崩成灰板。`_add_ledge()` 用该阈值做断口。
2. 中频用 `sin(ang*43)` 这种角度高频 → 俯视时整壁变竖向棱柱（蜂窝感）。现降到 9/14 两档。
3. 几何不做 8m 量化台阶 → 圆周方向会产生密集锯齿（摩尔纹）。方块感交给材质层。
