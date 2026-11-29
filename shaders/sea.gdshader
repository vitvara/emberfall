shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;
// The sea round the island, painted rather than realistic: clear turquoise over the sand, deepening to
// blue-green and then deep blue further out (from how much water lies over the sea floor: the depth
// buffer), soft drifting ripples, and bands of white foam that wash up and down where it meets the beach.

uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 shallow : source_color = vec3(0.42, 0.82, 0.76);
uniform vec3 mid : source_color = vec3(0.13, 0.56, 0.62);
uniform vec3 deep : source_color = vec3(0.06, 0.27, 0.45);
uniform vec3 foam_color : source_color = vec3(0.96, 0.98, 0.95);
uniform vec4 hole = vec4(0.0);   // world x0, z0, x1, z1: no sea in here (the lava)

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (wpos.x > hole.x && wpos.x < hole.z && wpos.z > hole.y && wpos.z < hole.w) {
		discard;
	}
	// Water depth: how far below the surface the sea floor behind this pixel lies (metres)
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	vec3 floor_w = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	float down = max(wpos.y - floor_w.y, 0.0);
	// Ripples: two drifting noise layers (normal and a little colour)
	vec2 uv = wpos.xz;
	float n1 = texture(noise_tex, uv * 0.018 + vec2(TIME * 0.006, TIME * 0.004)).r;
	float n2 = texture(noise_tex, uv * 0.041 - vec2(TIME * 0.009, -TIME * 0.005)).r;
	float n3 = texture(noise_tex, uv * 0.11 + vec2(TIME * 0.02, TIME * 0.013)).r;
	vec2 slope = vec2(n1 - texture(noise_tex, uv * 0.018 + vec2(0.01, 0.0) + vec2(TIME * 0.006, TIME * 0.004)).r,
		n2 - texture(noise_tex, uv * 0.041 + vec2(0.0, 0.01) - vec2(TIME * 0.009, -TIME * 0.005)).r) * 18.0;
	vec3 col = mix(shallow, mid, smoothstep(0.2, 2.2, down));
	col = mix(col, deep, smoothstep(2.0, 9.0, down));
	col *= 0.93 + 0.14 * (n2 * 0.6 + n3 * 0.4);
	// Foam: a ragged line at the waterline and a second band that washes in and out behind it
	float wash = sin(TIME * 0.8 + n1 * 6.0) * 0.5 + 0.5;
	float edge = (1.0 - smoothstep(0.0, 0.06 + 0.1 * n3, down)) * (0.75 + 0.25 * n2);
	float band = smoothstep(0.04, 0.0, abs(down - (0.18 + 0.22 * wash))) * smoothstep(0.5, 0.65, n3);
	float foam = clamp(edge + band * 0.55, 0.0, 1.0);
	ALBEDO = mix(col, foam_color, foam);
	ALPHA = clamp(mix(0.55, 0.96, smoothstep(0.0, 3.5, down)) + foam, 0.0, 1.0);
	ROUGHNESS = mix(0.06, 0.6, foam);
	SPECULAR = 0.55;
	NORMAL_MAP = normalize(vec3(slope.x * 0.5 + 0.5, slope.y * 0.5 + 0.5, 1.0));
	NORMAL_MAP_DEPTH = 0.5;
}
