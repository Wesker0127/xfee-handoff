shader_type spatial;
render_mode unshaded, cull_disabled;

// 体素风材质 v2
// 关键认知：体素/方块风不需要贴图的"颜色"，只需要贴图的"明暗"当石块花纹。
// 逐格采样彩色贴图 → 彩色马赛克；低频采样 → 便利贴色块。
// 正解是去色成灰度纹理 + 统一色系上色，靠深度换色系。

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec2 uv_scale = vec2(1.0, 1.0);

// 一格多少 UV。UV 单位 = 21.6m（u:96 格铺 2070m 周长），所以 8m 一格 ≈ 0.37
uniform float voxel_uv : hint_range(0.01, 2.0) = 0.37;
uniform float levels : hint_range(2.0, 32.0) = 6.0;
uniform float cell_light : hint_range(0.0, 0.4) = 0.05;
uniform float edge_dark : hint_range(0.0, 0.8) = 0.26;

// 三段色系：浅段偏青绿，中段偏土黄，深段紫灰
uniform vec3 tint_top : source_color = vec3(0.720, 0.700, 0.575);
uniform vec3 tint_mid : source_color = vec3(0.585, 0.545, 0.440);
uniform vec3 tint_deep : source_color = vec3(0.235, 0.245, 0.360);

uniform float lightness : hint_range(0.0, 2.0) = 1.0;

uniform vec3 key_dir = vec3(0.337, 0.438, 0.833);
uniform float shade_floor : hint_range(0.0, 1.0) = 0.44;
// 硬切阈值：> 这个值算受光面，否则一律压到 shade_floor。体素不需要平滑过渡。
uniform float shade_hi : hint_range(-1.0, 1.0) = 0.30;

uniform float top_wash : hint_range(0.0, 1.0) = 0.22;
uniform vec3 wash_color : source_color = vec3(0.760, 0.845, 0.870);
uniform float wash_depth = 180.0;

varying vec3 v_wpos;
varying vec3 v_wn;

float _hash(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 34.56);
    return fract(p.x * p.y);
}

void vertex() {
    v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
    vec2 uv0 = UV * uv_scale;
    vec2 g = uv0 / voxel_uv;
    vec2 cell = floor(g);

    // 格中心单点采样，只要明暗
    vec2 cuv = (cell + 0.5) * voxel_uv;
    vec2 f = fract(cuv * 0.5);
    vec2 uvm = 2.0 * min(f, vec2(1.0) - f) * 2.0;   // 镜像折叠，避免接缝
    vec3 s = texture(albedo_tex, uvm).rgb;
    float lum = dot(s, vec3(0.299, 0.587, 0.114));

    // 明暗重映射 + 色阶量化：石块花纹只有几档
    vec2 fw0 = fwidth(g);
    float px0 = max(fw0.x, fw0.y);
    float lq = floor(clamp(pow(lum, 1.15), 0.0, 1.0) * levels + 0.5) / levels;
    // 远处一格不足约 1 像素时，量化本身会变成高频跳变（满屏径向细纹），拉回中灰
    lum = mix(0.55, lq, 1.0 - smoothstep(0.30, 0.85, px0));
    float v = 0.42 + lum * 1.05;

    // 深度换色系
    float z = clamp(-v_wpos.y / 2600.0, 0.0, 1.0);
    vec3 tint = mix(tint_top, tint_mid, smoothstep(0.06, 0.42, z));
    tint = mix(tint, tint_deep, smoothstep(0.42, 0.92, z));

    vec3 c = tint * v;

    // 格级亮度微抖：相邻块不完全相同
    float h = _hash(cell);
    c *= 1.0 + (h - 0.5) * 2.0 * cell_light;

    // 方块缝：靠近格边压暗，块与块之间就有"砌"的痕迹
    // fwidth 衰减：格子投影小于约 1 像素时不再画缝，否则远景会出放射状摩尔纹
    vec2 e = fract(g);
    float d = min(min(e.x, 1.0 - e.x), min(e.y, 1.0 - e.y));
    float seam = mix(1.0 - edge_dark, 1.0, smoothstep(0.0, 0.12, d));
    vec2 fw = fwidth(g);
    float near_mask = 1.0 - smoothstep(0.22, 0.55, max(fw.x, fw.y));
    c *= mix(1.0, seam, near_mask);

    // 硬光照：只有受光面和背光面两种
    vec3 L = normalize(key_dir);
    float ndl = dot(normalize(v_wn), L);
    float shade = mix(shade_floor, 1.0, step(shade_hi, ndl));

    vec3 col = c * lightness * shade;

    if (top_wash > 0.001) {
        float dd = max(-v_wpos.y, 0.0);
        float w = 1.0 - smoothstep(0.0, wash_depth, dd);
        col = mix(col, col * 0.55 + wash_color * 0.45, w * top_wash);
    }

    ALBEDO = max(col, vec3(0.0));
}





