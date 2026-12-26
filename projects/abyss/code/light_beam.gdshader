shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 beam_color : source_color = vec3(0.880, 0.940, 0.960);
uniform float intensity : hint_range(0.0, 3.0) = 0.42;

// 侧缘：视线与筒面法线越接近垂直，穿过的"介质"越长 → 边缘更亮
uniform float edge_soft : hint_range(0.2, 4.0) = 1.7;
uniform float core_min : hint_range(0.0, 1.0) = 0.16;

// 沿轴线衰减（UV.y：0 = 筒底，1 = 筒顶／洞口端）
uniform float fade_top : hint_range(0.0, 1.0) = 0.92;
uniform float fade_bottom : hint_range(0.0, 1.0) = 0.06;
uniform float fade_power : hint_range(0.3, 4.0) = 1.35;

// 尘埃与气流扰动
uniform float dust_amount : hint_range(0.0, 1.0) = 0.30;
uniform float dust_scale = 2.4;
uniform float dust_speed = 0.35;

uniform float time_scale = 1.0;
uniform float beam_height = 500.0;
uniform float beam_y0 = 0.0;
uniform float beam_y1 = -500.0;

float _hash(vec3 p) {
    return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float _noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float n000 = _hash(i);
    float n100 = _hash(i + vec3(1.0, 0.0, 0.0));
    float n010 = _hash(i + vec3(0.0, 1.0, 0.0));
    float n110 = _hash(i + vec3(1.0, 1.0, 0.0));
    float n001 = _hash(i + vec3(0.0, 0.0, 1.0));
    float n101 = _hash(i + vec3(1.0, 0.0, 1.0));
    float n011 = _hash(i + vec3(0.0, 1.0, 1.0));
    float n111 = _hash(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

varying vec3 v_wpos;
varying float v_along;

void vertex() {
    v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    v_along = clamp(VERTEX.y / beam_height + 0.5, 0.0, 1.0);
}

void fragment() {
    // 侧面法线与视线夹角 → 中心实、边缘虚
    float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
    float edge = pow(clamp(1.0 - facing, 0.0, 1.0), edge_soft);
    float body = 1.0;

    // 沿轴衰减
    float along = v_along;
    float k = clamp((v_wpos.y - beam_y1) / max(beam_y0 - beam_y1, 1.0), 0.0, 1.0);
    float curve = smoothstep(0.0, 1.0, k);
    float fade = mix(fade_bottom, fade_top, pow(curve, 1.0 / fade_power));

    // 尘埃
    float t = TIME * dust_speed * time_scale;
    float n = _noise3(v_wpos * (dust_scale / 100.0) + vec3(0.0, -t, 0.0));
    float dust = 1.0;

    float a = body * fade * dust * intensity;
    a = clamp(a, 0.0, 1.0);

    ALBEDO = beam_color;
    ALPHA = a;
}





