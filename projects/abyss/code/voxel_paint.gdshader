shader_type spatial;
render_mode unshaded, cull_disabled;

// 体素风材质 v3 —— 纵深与空气透视
// 关键认知沿用 v2：体素/方块风不需要贴图的"颜色"，只需要贴图的"明暗"当石块花纹。
// 逐格采样彩色贴图 → 彩色马赛克；低频采样 → 便利贴色块。
// 正解是去色成灰度纹理 + 统一色系上色，靠深度换色系。
//
// v3 改动（针对"像一个大碗"）：
//   1) 深色介入提前：浅转中 120–780m，中转深 780–1780m（原来 156–1092 / 1092–2392，深色几乎全在看不见的地方）
//   2) 深层受光能量衰减：世界深度 180–1980m 起，乘数降到 0.42；但相机距离 <80m 的岩面保护回 1.0（下到深处近看仍可读）
//   3) 远景细节衰减：相机距离 90–700m，方块缝与逐格抖动渐隐，远处最多留 20% 量化纹理对比
//   4) 井口洗色延长到 260m
// 核心区分：换色（tint）是颜色，衰减（gain）是光能量，两者分开算。

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec2 uv_scale = vec2(1.0, 1.0);

// 一格多少 UV。UV 单位 = 21.6m（u:96 格铺 2070m 周长），所以 8m 一格 ≈ 0.37
uniform float voxel_uv : hint_range(0.01, 2.0) = 0.37;
uniform float levels : hint_range(2.0, 32.0) = 6.0;
uniform float cell_light : hint_range(0.0, 0.4) = 0.04;
uniform float edge_dark : hint_range(0.0, 0.8) = 0.16;

// 三段色系：浅段偏青绿，中段偏土黄，深段紫灰
uniform vec3 tint_top : source_color = vec3(0.720, 0.700, 0.575);
uniform vec3 tint_mid : source_color = vec3(0.585, 0.545, 0.440);
uniform vec3 tint_deep : source_color = vec3(0.235, 0.245, 0.360);

uniform float lightness : hint_range(0.0, 2.0) = 1.0;

uniform vec3 key_dir = vec3(0.337, 0.438, 0.833);
uniform float shade_floor : hint_range(0.0, 1.0) = 0.40;
// 硬切阈值：> 这个值算受光面，否则一律压到 shade_floor。体素不需要平滑过渡。
uniform float shade_hi : hint_range(-1.0, 1.0) = 0.30;

uniform float top_wash : hint_range(0.0, 1.0) = 0.20;
uniform vec3 wash_color : source_color = vec3(0.760, 0.845, 0.870);
uniform float wash_depth = 260.0;

// 世界深度分段（单位 m，井口为 0）
uniform float mid_begin = 120.0;
uniform float mid_end = 780.0;
uniform float deep_begin = 780.0;
uniform float deep_end = 1780.0;

// 深层受光衰减：按世界深度，不是整张地图一起暗
uniform float falloff_begin = 180.0;
uniform float falloff_end = 1980.0;
uniform float deep_gain : hint_range(0.0, 1.0) = 0.42;

// 近距离保护：下到深处贴脸看岩石时不压暗，否则寸步难行
uniform float local_begin = 80.0;
uniform float local_end = 600.0;

// 远景细节衰减：与几何无关，只跟相机距离走
// detail_fade=0 表示这套表面不吃距离衰减（井口外地表必须给 0：那块地面半径 3000m 以上，
// 吃了衰减整片会变成一块光滑绿毯，斑驳感全丢）
uniform float detail_fade : hint_range(0.0, 1.0) = 1.0;
uniform float detail_begin = 400.0;
uniform float detail_end = 1600.0;

// AO 开关（abyss-ao-01，默认关；关时与冻结 v3.1 基线逐像素零差）
// 只吃井壁顶点色 alpha 里烘好的遮蔽值，一次替换原 gain，不与深度压暗连乘。
// 关掉时整段分支不执行，不存在任何隐式影响。
uniform float ao_on : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_wpos;
varying vec3 v_wn;

float _hash(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 34.56);
    return fract(p.x * p.y);
}

void vertex() {
    v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    // 用正规矩阵，模型带缩放时法线才不会被拉歪
    v_wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
    // 世界深度（往下看多远）与相机距离（离开多远）必须分开算
    float depth_m = max(-v_wpos.y, 0.0);
    float dist_m = length(CAMERA_POSITION_WORLD - v_wpos);

    // 远景细节衰减：不是一刀切，是随距离渐隐
    float detail = 1.0 - smoothstep(detail_begin, detail_end, dist_m) * detail_fade;

    vec2 uv0 = UV * uv_scale;
    vec2 g = uv0 / voxel_uv;
    vec2 cell = floor(g);

    // 格中心单点采样，只要明暗
    vec2 cuv = (cell + 0.5) * voxel_uv;
    vec2 f = fract(cuv * 0.5);
    vec2 uvm = 4.0 * min(f, vec2(1.0) - f);          // 镜像折叠，避免接缝
    vec3 s = texture(albedo_tex, uvm).rgb;
    float lum = dot(s, vec3(0.299, 0.587, 0.114));

    // 明暗重映射 + 色阶量化：石块花纹只有几档
    vec2 fw = fwidth(g);
    float px = max(fw.x, fw.y);
    float pixel_mask = 1.0 - smoothstep(0.30, 0.85, px);

    float lq = floor(clamp(pow(lum, 1.15), 0.0, 1.0) * levels + 0.5) / levels;

    // 远处一格不足约 1 像素时量化会变成高频跳变（满屏径向细纹）：
    // 先按像素合并，再按距离压对比，最少留 30%（留太低整面会退成一块光板）
    float texture_mask = pixel_mask * mix(0.30, 1.0, detail);
    lum = mix(0.55, lq, texture_mask);
    float v = 0.42 + lum * 1.05;

    // 深度换色系
    float mid_weight = smoothstep(mid_begin, mid_end, depth_m);
    float deep_weight = smoothstep(deep_begin, deep_end, depth_m);

    vec3 tint = mix(tint_top, tint_mid, mid_weight);
    tint = mix(tint, tint_deep, deep_weight);

    vec3 c = tint * v;

    // 格级亮度微抖：相邻块不完全相同（远景随 detail 一起消失，不然远处满屏噪点）
    float h = _hash(cell);
    c *= 1.0 + (h - 0.5) * 2.0 * cell_light * detail * pixel_mask;

    // 方块缝：靠近格边压暗，块与块之间就有"砌"的痕迹
    // fwidth 衰减 + 距离衰减：格子投影小于约 1 像素或距离远时不再画缝，否则远景会出放射状摩尔纹
    vec2 e = fract(g);
    float d = min(min(e.x, 1.0 - e.x), min(e.y, 1.0 - e.y));
    float seam_mask = 1.0 - smoothstep(0.22, 0.55, px);
    float seam = 1.0 - smoothstep(0.0, 0.12, d);
    c *= 1.0 - edge_dark * seam * seam_mask * detail;

    // 硬光照：只有受光面和背光面两种
    vec3 L = normalize(key_dir);
    float ndl = dot(normalize(v_wn), L);
    float shade = mix(shade_floor, 1.0, step(shade_hi, ndl));

    // 深层受光衰减：世界越深，越少光；远处岩面才吃这个衰减
    float depth_weight = smoothstep(falloff_begin, falloff_end, depth_m);
    float far_weight = smoothstep(local_begin, local_end, dist_m);

    // 只在这里压一次；真正的雾交给 Environment
    float gain = mix(1.0, deep_gain, depth_weight * far_weight);

    // AO：顶点色 alpha 已烘好遮蔽（1=无遮蔽，实测下限 0.8157）。
    // 公式按 Astra 定稿：effective_gain = max(deep_gain, gain * clamp(COLOR.a, 0.8, 1.0))
    // 一次替换原 gain，不与上面任何压暗项连乘；max 保证 AO 不会把岩面压过深度下限。
    if (ao_on > 0.5) {
        gain = max(deep_gain, gain * clamp(COLOR.a, 0.8, 1.0));
    }

    vec3 col = c * lightness * shade * gain;

    // 井口洗色：只在天光能照到的地方加，不给深处打光
    if (top_wash > 0.001) {
        float wash = 1.0 - smoothstep(0.0, max(wash_depth, 0.001), depth_m);
        col = mix(col, col * 0.55 + wash_color * 0.45, wash * top_wash);
    }

    ALBEDO = max(col, vec3(0.0));
}
